--!strict
-- Desenha a piscina bolinha por bolinha: a coluna com N itens tem os níveis 1..N em bolinhas
-- desenhadas, e cada coletada tira exatamente aquela quantidade. A contagem é real (1 item = 1
-- item), mas desenhar 1 milhão de Parts é impossível no Roblox: cada bolinha desenhada vale
-- `renderUnit` itens (só visual; a economia nunca vê isso), e só são criadas as Parts que dá
-- para ver (o topo e as laterais expostas pelo buraco); as enterradas aparecem quando ficam à mostra.
-- O fundo do poço fica no máximo a PoolShapes.depthForPhase da fase, e o nível visual desce
-- proporcionalmente a remaining/total.
--
-- A piscina tem um formato (PoolShapes): só as células ativas da máscara guardam itens e ganham
-- apoios e enchimento; as inativas são chão sólido no servidor e não são desenhadas aqui.
--
-- Também cria, só neste cliente, apoios invisíveis para o jogador afundar um pouco nas bolinhas
-- e descer junto com o buraco.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Game = require(ReplicatedStorage.Shared.Config.Game)
local Layout = require(ReplicatedStorage.Shared.Logic.Layout)
local PoolRules = require(ReplicatedStorage.Shared.Logic.PoolRules)
local PoolShapes = require(ReplicatedStorage.Shared.Logic.PoolShapes)
local Rules = require(ReplicatedStorage.Shared.Logic.Rules)
local Net = require(ReplicatedStorage.Shared.Net)
local Items = require(script.Parent.Parent.Lib.Items)
local Vacuum = require(script.Parent.VacuumController)

local PoolController = {}

local SIZE = Game.Pool.CellSize
local LAYER = Game.Pool.LayerHeight
local DIAMETER = SIZE * 1.1
-- celular (só toque) fica sem os detalhes para não pesar
local DETAILED = not (UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled)
local FLYING_LIMIT = if DETAILED then 12 else 6 -- itens voando para o sugador por atualização
-- camadas desenhadas a partir do topo; abaixo delas um enchimento escuro tampa o que sobrar de fresta.
-- Este é o limite real de desenho: mesmo com 1 milhão de itens, cada coluna tem no máximo
-- DRAWN_LAYERS Parts de bolinha + 1 enchimento + 1 apoio.
local DRAWN_LAYERS = if DETAILED then 6 else 4
local fillers: { BasePart } = {}

local localPlayer = Players.LocalPlayer
local folder: Folder
local counts: { number } = {} -- bolinhas desenhadas por coluna (itens / renderUnit, arredondado para cima)
local items: { number } = {} -- itens reais por coluna, como o servidor manda (para o escorrimento exato)
local renderUnit = 1 -- quantos itens cada bolinha desenhada vale (só visual; não afeta a economia)
local cells = Game.Pool.Cells -- lado da grade da fase atual (28/32/36)
local shape = "Quadrada"
local mask: { { boolean } } = {}
local drawn: { { [number]: BasePart } } = {} -- drawn[coluna][nível]
local supports: { BasePart } = {}
local theme: any = nil
local origin = Vector3.zero -- centro da piscina, na altura do fundo
local myPlot: number? = nil
local built = ""
type OtherItem = { part: BasePart, x: number, z: number, dy: number, rotation: CFrame }
type OtherPool = {
	block: BasePart,
	folder: Folder,
	items: { OtherItem },
	key: string,
	depth: number,
	surfaceY: number,
	targetY: number,
}
local otherPools: { [number]: OtherPool } = {}
local grid: any = nil -- grade só para converter célula em posição (PoolRules.cellCenter)

type Roll = { from: CFrame, to: Vector3, age: number, duration: number, axis: Vector3 }
local rolling: { [BasePart]: Roll } = {} -- itens escorrendo
local pushed: { [BasePart]: Vector3 } = {} -- itens afastados por quem passa; guarda o lugar de descanso
local settling: { [BasePart]: number } = {} -- apoios a caminho da altura nova
local SUPPORT_SPEED = 7 -- studs por segundo: sem trancos enquanto os itens escorrem

local function decoration(): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.CastShadow = false
	return p
end

local function isActive(cell: number): boolean
	local col = (cell - 1) % cells + 1
	local row = (cell - 1) // cells + 1
	return PoolShapes.contains(mask, col, row)
end

-- Onde descansa o item do nível `level` da coluna.
local function slot(cell: number, level: number, rng: Random): Vector3
	local x, z = PoolRules.cellCenter(grid, cell)
	-- camadas alternadas deslocadas, como tijolos: a de baixo tampa a fresta da de cima
	local shift = if level % 2 == 0 then SIZE * 0.12 else -SIZE * 0.12
	return origin + Vector3.new(
		x + shift + rng:NextNumber(-0.08, 0.08),
		(level - 0.5) * LAYER + rng:NextNumber(-0.08, 0.08),
		z + shift + rng:NextNumber(-0.08, 0.08)
	)
end

-- Cada posição (coluna, nível) nasce sempre com a mesma cor, formato e jeito.
local function createItem(cell: number, level: number): BasePart
	local rng = Random.new(cell * 1000 + level)
	local position = slot(cell, level, rng)
	return Items.create(folder, theme, position, DIAMETER, rng)
end

local function forget(item: BasePart)
	rolling[item] = nil
	pushed[item] = nil
end

-- Menor nível desenhado: algumas camadas abaixo do topo, ou mais fundo se um vizinho estiver mais baixo.
-- Vizinhos inativos não contam: eles são chão sólido, não buraco.
local function lowestVisible(cell: number): number
	local col = (cell - 1) % cells
	local row = (cell - 1) // cells
	local lowest = counts[cell] - (DRAWN_LAYERS - 1)
	if col > 0 and isActive(cell - 1) then
		lowest = math.min(lowest, counts[cell - 1] - 1)
	end
	if col < cells - 1 and isActive(cell + 1) then
		lowest = math.min(lowest, counts[cell + 1] - 1)
	end
	if row > 0 and isActive(cell - cells) then
		lowest = math.min(lowest, counts[cell - cells] - 1)
	end
	if row < cells - 1 and isActive(cell + cells) then
		lowest = math.min(lowest, counts[cell + cells] - 1)
	end
	return math.max(1, lowest)
end

-- Enchimento da parte enterrada de uma coluna, do fundo até a primeira camada desenhada.
local function fill(cell: number, lowest: number)
	local filler = fillers[cell]
	local height = (math.min(lowest, counts[cell] + 1) - 1) * LAYER
	if height < 0.1 then
		filler.Transparency = 1
		return
	end
	local x, z = PoolRules.cellCenter(grid, cell)
	filler.Transparency = 0
	filler.Size = Vector3.new(SIZE, height, SIZE)
	filler.Position = origin + Vector3.new(x, height / 2, z)
end

-- O apoio segue a média da coluna e das vizinhas ATIVAS, para o jogador não quicar a cada item que cai.
local function supportTop(cell: number): number
	local col = (cell - 1) % cells
	local total, n = counts[cell] * 2, 2
	for _, other in { cell - cells, cell + cells, if col > 0 then cell - 1 else 0, if col < cells - 1 then cell + 1 else 0 } do
		if other >= 1 and other <= cells * cells and isActive(other) then
			total += counts[other]
			n += 1
		end
	end
	return total / n * LAYER - Game.Visual.SinkDepth
end

local function placeSupport(support: BasePart, y: number)
	support.Position = Vector3.new(support.Position.X, y, support.Position.Z)
end

-- Ajusta as Parts e o apoio de uma coluna. `budget` = quantas bolinhas retiradas podem voar.
local function redraw(cell: number, budget: number): number
	if not isActive(cell) then
		return budget -- célula inativa: chão sólido no servidor, nada para desenhar
	end
	local list = drawn[cell]
	local height = counts[cell]
	local lowest = lowestVisible(cell)

	local removed: { number } = {}
	for level in list do
		if level > height or level < lowest then
			table.insert(removed, level)
		end
	end
	for _, level in removed do
		local ball = list[level]
		list[level] = nil
		forget(ball)
		if level > height and budget > 0 then
			budget -= 1
			Vacuum.Suck(ball)
		else
			ball:Destroy()
		end
	end
	for level = lowest, height do
		if not list[level] then
			list[level] = createItem(cell, level)
		end
	end
	-- só o item do topo de cada coluna ganha os detalhes: é o que se vê de cima
	local summit = list[height]
	if DETAILED and summit and not summit:GetAttribute("Detailed") then
		summit:SetAttribute("Detailed", true)
		summit.CastShadow = true -- a camada de cima faz sombra nos de baixo
		Items.decorate(summit, theme, Random.new(cell * 1000 + height + 7))
	end

	fill(cell, lowest)

	local support = supports[cell]
	local top = supportTop(cell)
	support.CanCollide = top > 0
	settling[support] = origin.Y + math.max(0, top) - support.Size.Y / 2
	return budget
end

local function clearOwn()
	folder:ClearAllChildren()
	table.clear(drawn)
	table.clear(supports)
	table.clear(fillers)
	table.clear(otherPools)
	table.clear(rolling)
	table.clear(pushed)
	table.clear(settling)
end

local function buildOwn(data: any)
	theme = Rules.theme(data.phase)
	shape = data.shape or "Quadrada"
	cells = data.gridSize or Game.Pool.Cells
	mask = PoolShapes.mask(shape, cells)
	grid = PoolRules.new(cells, SIZE, 0, shape)
	local depth = Rules.phaseDepth(data.phase, data.rebirths or 0)
	renderUnit = Rules.renderUnit(data.phase, data.rebirths or 0)
	local plot = Layout.plot(Game, data.plot)
	local key = string.format("%d:%d:%d:%s:%d", data.plot, data.phase, data.total, shape, cells)
	items = table.create(#data.counts, 0)
	counts = table.create(#data.counts, 0)
	for i, itemCount in data.counts do
		items[i] = itemCount
		counts[i] = math.ceil(itemCount / renderUnit)
	end

	if key ~= built then
		built = key
		clearOwn()
		origin = Vector3.new(plot.x, -depth, plot.z)
		for cell = 1, cells * cells do
			drawn[cell] = {}
			if not isActive(cell) then
				continue -- sem apoio nem enchimento: a célula é chão sólido no servidor
			end
			local x, z = PoolRules.cellCenter(grid, cell)
			local support = decoration()
			support.Name = "Support"
			support.Transparency = 1
			support.Size = Vector3.new(SIZE, 1, SIZE)
			support.Position = origin + Vector3.new(x, -1, z)
			support.Parent = folder
			supports[cell] = support

			-- cor do tema escurecida, variando por coluna: parece mais item na sombra
			local rgb = theme.Colors[(cell * 7 + cell // cells) % #theme.Colors + 1]
			local filler = decoration()
			filler.Name = "Filler"
			filler.Material = Enum.Material.SmoothPlastic
			filler.Color = Color3.fromRGB(rgb[1], rgb[2], rgb[3]):Lerp(Color3.new(0, 0, 0), 0.2)
			filler.Transparency = 1
			filler.Parent = folder
			fillers[cell] = filler
		end
	end
	for cell = 1, cells * cells do
		redraw(cell, 0)
	end
	-- piscina recém-montada: os apoios já nascem no lugar
	for support, y in settling do
		placeSupport(support, y)
	end
	table.clear(settling)
end

local function onDelta(delta: { number }, fromPets: boolean)
	if not myPlot or #supports == 0 then
		return
	end
	local dirty: { [number]: boolean } = {}
	local changed: { number } = {}
	for i = 1, #delta, 2 do
		local cell = delta[i]
		items[cell] = delta[i + 1]
		counts[cell] = math.ceil(delta[i + 1] / renderUnit)
		table.insert(changed, cell)
	end
	-- a coleta dos pets não manda bolinhas voando até você
	local budget = if fromPets then 0 else FLYING_LIMIT
	for _, cell in changed do
		budget = redraw(cell, budget)
		dirty[cell] = true
	end
	-- os vizinhos podem ter ganhado uma lateral à mostra
	for _, cell in changed do
		local col = (cell - 1) % cells
		for _, neighbor in { cell - cells, cell + cells, if col > 0 then cell - 1 else 0, if col < cells - 1 then cell + 1 else 0 } do
			if neighbor >= 1 and neighbor <= cells * cells and isActive(neighbor) and not dirty[neighbor] then
				dirty[neighbor] = true
				redraw(neighbor, 0)
			end
		end
	end
end

local function neighbors(cell: number): { number }
	local col = (cell - 1) % cells
	local list = {}
	if col > 0 and isActive(cell - 1) then
		table.insert(list, cell - 1)
	end
	if col < cells - 1 and isActive(cell + 1) then
		table.insert(list, cell + 1)
	end
	if cell > cells and isActive(cell - cells) then
		table.insert(list, cell - cells)
	end
	if cell <= cells * (cells - 1) and isActive(cell + cells) then
		table.insert(list, cell + cells)
	end
	return list
end

-- O servidor disse quem escorreu para onde: cada movimento é um bloco de itens (trios
-- origem/destino/quantidade; o bloco é uma camada desenhada nas piscinas grandes). A bolinha
-- desenhada só rola quando o movimento cruza a fronteira de uma bolinha (itens[from] ou
-- itens[to] muda de ceil(itens/renderUnit)); dentro da mesma bolinha, o escorrimento é
-- invisível — e é isso que mantém as contagens desenhadas exatas em vez de derivarem.
local function onFlow(moves: { number })
	if not myPlot or #supports == 0 then
		return
	end
	local flow = theme.Flow
	local dirty: { [number]: boolean } = {}
	for i = 1, #moves, 3 do
		local from, to, amount = moves[i], moves[i + 1], moves[i + 2] or 1
		if items[from] and items[from] > 0 then
			items[from] -= amount
			items[to] += amount
			local newFrom = math.ceil(items[from] / renderUnit)
			local newTo = math.ceil(items[to] / renderUnit)
			if newFrom < counts[from] and newTo > counts[to] then
				-- uma bolinha desenhada rolou de uma coluna para a outra: anima o rolamento
				local level = counts[from]
				local item = drawn[from][level] or createItem(from, level)
				drawn[from][level] = nil
				counts[from] = newFrom
				counts[to] = newTo
				local old = drawn[to][counts[to]]
				if old then
					forget(old)
					old:Destroy()
				end
				drawn[to][counts[to]] = item
				pushed[item] = nil
				local target = slot(to, counts[to], Random.new(to * 1000 + counts[to]))
				local travel = (target - item.Position) * Vector3.new(1, 0, 1)
				local axis = if travel.Magnitude > 0.05 then Vector3.yAxis:Cross(travel.Unit) else Vector3.xAxis
				rolling[item] = {
					from = item.CFrame,
					to = target,
					age = -((i // 3) % 5) * 0.03, -- não caem todos no mesmo instante
					duration = flow.Seconds,
					axis = axis,
				}
			elseif newFrom < counts[from] then
				-- a coluna perdeu uma bolinha desenhada sem a vizinha ganhar uma: some com a do topo
				local item = drawn[from][counts[from]]
				if item then
					forget(item)
					item:Destroy()
					drawn[from][counts[from]] = nil
				end
				counts[from] = newFrom
			elseif newTo > counts[to] then
				-- a vizinha ganhou uma bolinha desenhada: o redraw a cria
				counts[to] = newTo
			end
			dirty[from] = true
			dirty[to] = true
		end
	end
	local all = table.clone(dirty)
	for cell in dirty do
		for _, other in neighbors(cell) do
			all[other] = true
		end
	end
	for cell in all do
		redraw(cell, 0)
	end
end

local function animateSupports(dt: number)
	local step = SUPPORT_SPEED * dt
	for support, y in settling do
		local gap = y - support.Position.Y
		if math.abs(gap) <= step then
			placeSupport(support, y)
			settling[support] = nil
		else
			placeSupport(support, support.Position.Y + math.sign(gap) * step)
		end
	end
end

local function animateRolls(dt: number)
	local flow = theme and theme.Flow
	for item, roll in rolling do
		roll.age += dt
		local t = math.clamp(roll.age / roll.duration, 0, 1)
		-- começa devagar e acelera, como algo caindo
		local fall = t * t
		local position = Vector3.new(
			roll.from.Position.X + (roll.to.X - roll.from.Position.X) * t,
			roll.from.Position.Y + (roll.to.Y - roll.from.Position.Y) * fall + math.sin(math.pi * t) * flow.Hop,
			roll.from.Position.Z + (roll.to.Z - roll.from.Position.Z) * t
		)
		local spin = CFrame.fromAxisAngle(roll.axis, t * math.pi * flow.Roll)
		item:PivotTo(CFrame.new(position) * spin * roll.from.Rotation) -- leva os detalhes junto
		if t >= 1 then
			rolling[item] = nil
		end
	end
end

-- Quem anda no meio afasta os itens de cima, que voltam quando ele passa.
local function animatePush(dt: number)
	local character = localPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root or #supports == 0 then
		return
	end
	local flow = theme.Flow
	local reach = 2.6
	local near: { [BasePart]: Vector3 } = {}
	local relative = root.Position - origin
	local half = cells * SIZE / 2
	local col = math.floor((relative.X + half) / SIZE)
	local row = math.floor((relative.Z + half) / SIZE)
	for r = math.max(0, row - 2), math.min(cells - 1, row + 2) do
		for c = math.max(0, col - 2), math.min(cells - 1, col + 2) do
			local cell = r * cells + c + 1
			if not isActive(cell) then
				continue
			end
			for level = math.max(1, counts[cell] - 2), counts[cell] do
				local item = drawn[cell][level]
				if item and not rolling[item] then
					local rest = pushed[item] or item.Position
					local away = (rest - root.Position) * Vector3.new(1, 0, 1)
					local distance = away.Magnitude
					if distance < reach and math.abs(rest.Y - (root.Position.Y - 2)) < 3 then
						local strength = (1 - distance / reach) * flow.Push
						local direction = if distance > 0.05 then away.Unit else Vector3.xAxis
						near[item] = direction * strength * 0.8 + Vector3.new(0, strength * 0.3, 0)
						pushed[item] = rest
					end
				end
			end
		end
	end
	local alpha = math.min(1, dt * 12)
	for item, rest in pushed do
		local goal = rest + (near[item] or Vector3.zero)
		local position = item.Position:Lerp(goal, alpha)
		item:PivotTo(CFrame.new(position) * item.CFrame.Rotation)
		if not near[item] and (position - rest).Magnitude < 0.03 then
			item:PivotTo(CFrame.new(rest) * item.CFrame.Rotation)
			pushed[item] = nil
		end
	end
end

-- Altura (no mundo) do topo de uma coluna da própria piscina; usada para os itens raros.
function PoolController.SurfaceY(cell: number): number
	return origin.Y + (counts[cell] or 0) * LAYER
end

-- Piscinas dos outros: enchimento escuro com uma camada de itens de verdade do tema
-- por cima, no formato da piscina do dono, afundando conforme ele limpa. Antes era um
-- bloco liso de uma cor só (a piscina do amigo parecia uma laje vazia, sem item
-- nenhum). Os itens são amostrados (1 a cada 2 células, maiores) e só existem nas
-- piscinas perto do jogador, para não pesar: longe, fica só o enchimento.
local function otherPool(plotIndex: number): OtherPool
	local existing = otherPools[plotIndex]
	if existing then
		return existing
	end
	local block = decoration()
	block.CanCollide = true -- dá para andar por cima da piscina dos outros, em vez de atravessar
	block.Material = Enum.Material.SmoothPlastic
	block.Parent = folder
	local itemsFolder = Instance.new("Folder")
	itemsFolder.Name = "OtherPoolItems"
	itemsFolder.Parent = folder
	local pool: OtherPool = {
		block = block,
		folder = itemsFolder,
		items = {},
		key = "",
		depth = 0,
		surfaceY = 0,
		targetY = 0,
	}
	otherPools[plotIndex] = pool
	return pool
end

local function buildOtherItems(pool: OtherPool, info: any, plot: any)
	pool.folder:ClearAllChildren()
	table.clear(pool.items)
	local otherTheme = Rules.theme(info.phase)
	local gridSize = PoolShapes.gridSizeForPhase(info.phase)
	local otherMask = PoolShapes.mask(PoolShapes.shapeForPhase(info.phase, info.rebirths or 0), gridSize)
	local step = if DETAILED then 2 else 3
	local diameter = SIZE * step * 1.08
	local half = gridSize * SIZE / 2
	for row = 1, gridSize, step do
		for col = 1, gridSize, step do
			if not PoolShapes.contains(otherMask, col, row) then
				continue
			end
			local cell = (row - 1) * gridSize + col
			local rng = Random.new(info.plot * 100000 + cell)
			local x = (col - 0.5) * SIZE - half + rng:NextNumber(-0.3, 0.3)
			local z = (row - 0.5) * SIZE - half + rng:NextNumber(-0.3, 0.3)
			local dy = rng:NextNumber(-0.45, -0.1)
			local part = Items.create(pool.folder, otherTheme, Vector3.new(plot.x + x, pool.surfaceY + dy, plot.z + z), diameter, rng)
			-- detalhe em metade dos itens (cristal, em todos: sem a ponta vira um bloco)
			if DETAILED and (otherTheme.Item == "cristais" or cell % 2 == 0) then
				Items.decorate(part, otherTheme, Random.new(info.plot * 100000 + cell + 7))
			end
			table.insert(pool.items, { part = part, x = plot.x + x, z = plot.z + z, dy = dy, rotation = part.CFrame.Rotation })
		end
	end
end

local function placeOther(pool: OtherPool)
	local height = math.max(0.1, pool.surfaceY + pool.depth - 1)
	pool.block.Size = Vector3.new(pool.block.Size.X, height, pool.block.Size.Z)
	pool.block.Position = Vector3.new(pool.block.Position.X, -pool.depth + height / 2, pool.block.Position.Z)
	for _, item in pool.items do
		item.part:PivotTo(CFrame.new(item.x, pool.surfaceY + item.dy, item.z) * item.rotation)
	end
end

-- A superfície dos outros afunda deslizando até a altura nova, sem pular a cada resumo.
local function animateOthers(dt: number)
	for _, pool in otherPools do
		local gap = pool.targetY - pool.surfaceY
		if math.abs(gap) > 0.01 then
			pool.surfaceY += math.clamp(gap, -dt * 6, dt * 6)
			placeOther(pool)
		end
	end
end

local function onPools(list: { any })
	local present: { [number]: boolean } = {}
	local character = localPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	for _, info in list do
		if info.userId ~= localPlayer.UserId then
			present[info.plot] = true
			local plot = Layout.plot(Game, info.plot)
			local gridSize = PoolShapes.gridSizeForPhase(info.phase)
			local depth = Rules.phaseDepth(info.phase, info.rebirths or 0)
			local fraction = math.clamp(info.fraction or 0, 0, 1)
			local pool = otherPool(info.plot)
			pool.depth = depth
			pool.targetY = -depth + depth * fraction
			if pool.key == "" then
				pool.surfaceY = pool.targetY -- primeira vez: já nasce no lugar
			end
			local rgb = Rules.theme(info.phase).Colors[1]
			pool.block.Color = Color3.fromRGB(rgb[1], rgb[2], rgb[3]):Lerp(Color3.new(0, 0, 0), 0.3)
			pool.block.Size = Vector3.new(gridSize * SIZE - 4.2, pool.block.Size.Y, gridSize * SIZE - 4.2)
			pool.block.Position = Vector3.new(plot.x, pool.block.Position.Y, plot.z)
			-- itens só nas piscinas perto (e com item sobrando); longe fica o enchimento
			local near = root == nil
				or (Vector3.new(plot.x, root.Position.Y, plot.z) - root.Position).Magnitude < 230
			local key = string.format("%d:%d:%s", info.phase, info.rebirths or 0, if near and fraction > 0.005 then "items" else "bare")
			if key ~= pool.key then
				pool.key = key
				if near and fraction > 0.005 then
					buildOtherItems(pool, info, plot)
				else
					pool.folder:ClearAllChildren()
					table.clear(pool.items)
				end
			end
			placeOther(pool)
		end
	end
	for index, pool in otherPools do
		if not present[index] then
			pool.block:Destroy()
			pool.folder:Destroy()
			otherPools[index] = nil
		end
	end
end

function PoolController.Start()
	folder = Instance.new("Folder")
	folder.Name = "PoolVisuals"
	folder.Parent = workspace

	Net.OnClientEvent("PoolFull", function(data: any)
		if data.plot then
			myPlot = data.plot
			buildOwn(data)
		end
	end)
	Net.OnClientEvent("PoolDelta", onDelta)
	Net.OnClientEvent("PoolFlow", onFlow)
	RunService.Heartbeat:Connect(function(dt: number)
		animateSupports(dt)
		animateRolls(dt)
		animatePush(dt)
		animateOthers(dt)
	end)
	Net.OnClientEvent("Pools", onPools)
end

return PoolController
