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
local fullLayers = 1 -- camadas da piscina cheia: o teto visual, a superfície nunca passa da borda
local cells = Game.Pool.Cells -- lado da grade da fase atual (28/32/36)
local shape = "Quadrada"
local mask: { { boolean } } = {}
local drawn: { { [number]: BasePart } } = {} -- drawn[coluna][nível]
local supports: { BasePart } = {}
local theme: any = nil
local origin = Vector3.zero -- centro da piscina, na altura do fundo
local myPlot: number? = nil
local built = ""
type OtherItem = { part: BasePart, x: number, z: number, dy: number, rotation: CFrame, sunk: boolean }
type OtherFiller = { part: BasePart, x: number, z: number }
type OtherPool = {
	ownerId: number,
	block: BasePart,
	folder: Folder,
	items: { OtherItem },
	fillers: { OtherFiller },
	key: string,
	depth: number,
	surfaceY: number,
	targetY: number,
}
local otherPools: { [number]: OtherPool } = {}
local grid: any = nil -- grade só para converter célula em posição (PoolRules.cellCenter)

-- Física das bolinhas da superfície (v0.17.5): cada item que rola, cai ou é
-- empurrado vira um corpo com posição e velocidade, integrado a cada frame —
-- gravidade, quique no topo da pilha, atrito, colisão com as outras bolinhas
-- em movimento e rolamento de verdade. As enterradas são o campo de alturas
-- (counts); simular milhões de Parts é impossível no Roblox, mas tudo que se
-- vê se mexendo se mexe por física, não por animação pronta.
type Body = {
	pos: Vector3,
	vel: Vector3,
	rest: Vector3, -- lugar de descanso na pilha (topo da coluna)
	axis: Vector3,
	angle: number,
	base: CFrame,
	age: number,
}
local rolling: { [BasePart]: Body } = {} -- itens escorrendo para a coluna vizinha
local pushed: { [BasePart]: Body } = {} -- itens empurrados por quem anda no meio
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
	-- teto visual: coluna nenhuma desenha acima do nível da borda (o fundo é
	-- que cresce com a fase). Monte acima disso é só dado esperando escorrer.
	local active = PoolShapes.activeCount(mask)
	fullLayers = math.max(1, math.ceil(math.ceil(data.total / math.max(active, 1)) / renderUnit))
	local plot = Layout.plot(Game, data.plot)
	local key = string.format("%d:%d:%d:%s:%d", data.plot, data.phase, data.total, shape, cells)
	items = table.create(#data.counts, 0)
	counts = table.create(#data.counts, 0)
	for i, itemCount in data.counts do
		items[i] = itemCount
		counts[i] = math.min(fullLayers, math.ceil(itemCount / renderUnit))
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
		counts[cell] = math.min(fullLayers, math.ceil(delta[i + 1] / renderUnit))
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
			local newFrom = math.min(fullLayers, math.ceil(items[from] / renderUnit))
			local newTo = math.min(fullLayers, math.ceil(items[to] / renderUnit))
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
				-- nasce com velocidade em direção ao destino e um pulinho do tema;
				-- o resto é gravidade, quique e atrito (ver animatePhysics)
				local seconds = math.max(flow.Seconds, 0.1)
				rolling[item] = {
					pos = item.Position,
					vel = travel / seconds + Vector3.new(0, 4 + flow.Hop * 6, 0),
					rest = target,
					axis = if travel.Magnitude > 0.05 then Vector3.yAxis:Cross(travel.Unit) else Vector3.xAxis,
					angle = 0,
					base = item.CFrame.Rotation,
					age = -((i // 3) % 5) * 0.03, -- não caem todos no mesmo instante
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

local GRAVITY = 75

-- Quem anda no meio empurra os itens de cima: eles ganham velocidade de
-- verdade, quicam, colidem entre si e rolam de volta para o lugar.
local function pushNearPlayer()
	-- teto de corpos: além disso, quem já está em física continua e o resto
	-- espera assentarem (a física visível não muda, o custo fica limitado)
	local bodyCount = 0
	for _ in pushed do
		bodyCount += 1
	end
	for _ in rolling do
		bodyCount += 1
	end
	if bodyCount > 110 then
		return
	end
	local character = localPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root or #supports == 0 or not theme then
		return
	end
	local flow = theme.Flow
	local reach = 2.8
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
				if item and not rolling[item] and not pushed[item] then
					local away = (item.Position - root.Position) * Vector3.new(1, 0, 1)
					local distance = away.Magnitude
					if distance < reach and math.abs(item.Position.Y - (root.Position.Y - 2)) < 3 then
						local direction = if distance > 0.05 then away.Unit else Vector3.xAxis
						local strength = (1 - distance / reach) * flow.Push
						pushed[item] = {
							pos = item.Position,
							vel = direction * (3 + strength * 7) + Vector3.new(0, 2 + strength * 5, 0),
							rest = item.Position,
							axis = Vector3.yAxis:Cross(direction),
							angle = 0,
							base = item.CFrame.Rotation,
							age = 0,
						}
					end
				end
			end
		end
	end
	-- piscina do vizinho: a mesma física para quem anda nela (v0.17.7)
	for _, pool in otherPools do
		for _, entry in pool.items do
			local item = entry.part
			if not pushed[item] and not rolling[item] then
				local dx = entry.x - root.Position.X
				local dz = entry.z - root.Position.Z
				if dx * dx + dz * dz < reach * reach then
					local rest = Vector3.new(entry.x, pool.surfaceY + entry.dy, entry.z)
					if math.abs(rest.Y - (root.Position.Y - 2)) < 3 then
						local away = Vector3.new(dx, 0, dz)
						local distance = away.Magnitude
						local direction = if distance > 0.05 then away.Unit else Vector3.xAxis
						local strength = (1 - distance / reach) * flow.Push
						pushed[item] = {
							pos = item.Position,
							vel = direction * (3 + strength * 7) + Vector3.new(0, 2 + strength * 5, 0),
							rest = rest,
							axis = Vector3.yAxis:Cross(direction),
							angle = 0,
							base = entry.rotation,
							age = 0,
						}
					end
				end
			end
		end
	end
end

local pushClock = 0
local function animatePhysics(dt: number)
	if not theme then
		return
	end
	-- procurar quem empurrar a 30Hz basta; a integração segue todo frame
	pushClock += dt
	if pushClock >= 1 / 30 then
		pushClock = 0
		pushNearPlayer()
	end
	local bodies: { { item: BasePart, body: Body, rolling: boolean } } = {}
	for item, body in rolling do
		table.insert(bodies, { item = item, body = body, rolling = true })
	end
	for item, body in pushed do
		table.insert(bodies, { item = item, body = body, rolling = false })
	end
	if #bodies == 0 then
		return
	end
	local steps = math.max(1, math.ceil(dt / (1 / 30)))
	local h = dt / steps
	for _ = 1, steps do
		for _, entry in bodies do
			local body = entry.body
			body.age += h
			if body.age < 0 then
				continue
			end
			-- gravidade
			body.vel -= Vector3.new(0, GRAVITY * h, 0)
			-- mola para o lugar de descanso quando está sobre a pilha: é o que
			-- faz a bolinha rolar de volta e assentar no monte
			if body.pos.Y <= body.rest.Y + 0.1 then
				local toRest = (body.rest - body.pos) * Vector3.new(1, 0, 1)
				body.vel += (toRest * 30 - body.vel * Vector3.new(1, 0, 1) * 7) * h
			end
			body.pos += body.vel * h
			-- chão = topo da pilha na coluna de descanso: quica e perde energia
			if body.pos.Y < body.rest.Y then
				body.pos = Vector3.new(body.pos.X, body.rest.Y, body.pos.Z)
				if body.vel.Y < -6 then
					body.vel = Vector3.new(body.vel.X * 0.8, -body.vel.Y * 0.38, body.vel.Z * 0.8)
				else
					body.vel = Vector3.new(body.vel.X, 0, body.vel.Z)
				end
			end
			-- atrito rolando sobre a pilha
			if body.pos.Y <= body.rest.Y + 0.05 then
				local damp = math.max(0, 1 - 5 * h)
				body.vel = Vector3.new(body.vel.X * damp, body.vel.Y, body.vel.Z * damp)
			end
		end
		-- colisão bolinha com bolinha (só entre as que estão se mexendo)
		for i = 1, #bodies - 1 do
			for j = i + 1, #bodies do
				local a, b = bodies[i].body, bodies[j].body
				if a.age < 0 or b.age < 0 then
					continue
				end
				local delta = b.pos - a.pos
				local distance = delta.Magnitude
				if distance > 0.01 and distance < DIAMETER then
					local normal = delta / distance
					local overlap = (DIAMETER - distance) / 2
					a.pos -= normal * overlap
					b.pos += normal * overlap
					local relative = (b.vel - a.vel):Dot(normal)
					if relative < 0 then
						local impulse = normal * (-relative * 0.6)
						a.vel -= impulse
						b.vel += impulse
					end
				end
			end
		end
	end
	for _, entry in bodies do
		local body = entry.body
		if body.age < 0 then
			continue
		end
		-- rolamento: gira em torno do eixo perpendicular ao movimento
		local flat = body.vel * Vector3.new(1, 0, 1)
		if flat.Magnitude > 0.2 then
			body.axis = Vector3.yAxis:Cross(flat.Unit)
			body.angle += flat.Magnitude / (DIAMETER / 2) * dt
		end
		entry.item:PivotTo(CFrame.new(body.pos) * CFrame.fromAxisAngle(body.axis, body.angle) * body.base)
		if body.age > 0.35 and (body.pos - body.rest).Magnitude < 0.07 and body.vel.Magnitude < 0.9 then
			entry.item:PivotTo(CFrame.new(body.rest) * CFrame.fromAxisAngle(body.axis, body.angle) * body.base)
			if entry.rolling then
				rolling[entry.item] = nil
			else
				pushed[entry.item] = nil
			end
		end
	end
end

-- Altura (no mundo) do topo de uma coluna da própria piscina; usada para os itens raros.
function PoolController.SurfaceY(cell: number): number
	return math.min(0, origin.Y + (counts[cell] or 0) * LAYER)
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
		ownerId = 0,
		block = block,
		folder = itemsFolder,
		items = {},
		fillers = {},
		key = "",
		depth = 0,
		surfaceY = 0,
		targetY = 0,
	}
	otherPools[plotIndex] = pool
	return pool
end

-- Mesma visualização da própria piscina (v0.17.5): item do mesmo tamanho,
-- duas camadas desenhadas com o monte irregular do topo, enchimento por
-- coluna no formato do dono e superfície no nível da borda afundando
-- conforme ele limpa. Antes era uma camada de itens gigantes amostrados
-- sobre uma laje — a piscina do amigo não parecia a mesma piscina.
local function buildOtherItems(pool: OtherPool, info: any, plot: any)
	pool.folder:ClearAllChildren()
	table.clear(pool.items)
	table.clear(pool.fillers)
	local otherTheme = Rules.theme(info.phase)
	local gridSize = PoolShapes.gridSizeForPhase(info.phase)
	local otherMask = PoolShapes.mask(PoolShapes.shapeForPhase(info.phase, info.rebirths or 0), gridSize)
	local step = if DETAILED then 1 else 2
	local half = gridSize * SIZE / 2
	for row = 1, gridSize, step do
		for col = 1, gridSize, step do
			if not PoolShapes.contains(otherMask, col, row) then
				continue
			end
			local cell = (row - 1) * gridSize + col
			local rng = Random.new(info.plot * 100000 + cell)
			local x = (col - 0.5) * SIZE - half
			local z = (row - 0.5) * SIZE - half
			-- monte irregular: centro um pouco mais alto, borda mais baixa,
			-- como a pilha de verdade depois do escorrimento
			local mound = math.max(0, 1 - (x / half) ^ 2 - (z / half) ^ 2) * LAYER * 0.7
			local dy = -0.6 + mound + rng:NextNumber(-0.22, 0.22)
			local part = Items.create(pool.folder, otherTheme,
				Vector3.new(plot.x + x + rng:NextNumber(-0.1, 0.1), pool.surfaceY + dy, plot.z + z + rng:NextNumber(-0.1, 0.1)),
				DIAMETER * step, rng)
			if DETAILED and (otherTheme.Item == "cristais" or cell % 2 == 0) then
				Items.decorate(part, otherTheme, Random.new(info.plot * 100000 + cell + 7))
			end
			table.insert(pool.items, { part = part, x = plot.x + x, z = plot.z + z, dy = dy, rotation = part.CFrame.Rotation })
			-- segunda camada, deslocada meia célula, tampando as frestas
			if DETAILED and col < gridSize and row < gridSize then
				local rng2 = Random.new(info.plot * 100000 + cell + 50000)
				local part2 = Items.create(pool.folder, otherTheme,
					Vector3.new(plot.x + x + SIZE / 2, pool.surfaceY + dy - LAYER, plot.z + z + SIZE / 2),
					DIAMETER, rng2)
				table.insert(pool.items, { part = part2, x = plot.x + x + SIZE / 2, z = plot.z + z + SIZE / 2, dy = dy - LAYER, rotation = part2.CFrame.Rotation })
			end
		end
	end
	-- enchimento por coluna (2x2 células), na cor do tema escurecida e
	-- variando por coluna, igual ao enchimento da própria piscina
	for row = 1, gridSize, 2 do
		for col = 1, gridSize, 2 do
			if not PoolShapes.contains(otherMask, col, row) then
				continue
			end
			local cell = (row - 1) * gridSize + col
			local rgb = otherTheme.Colors[(cell * 7 + cell // gridSize) % #otherTheme.Colors + 1]
			local filler = decoration()
			filler.Name = "OtherFiller"
			filler.Material = Enum.Material.SmoothPlastic
			filler.Color = Color3.fromRGB(rgb[1], rgb[2], rgb[3]):Lerp(Color3.new(0, 0, 0), 0.2)
			filler.Size = Vector3.new(SIZE * 2, 1, SIZE * 2)
			filler.Parent = pool.folder
			local x: number = col * SIZE - half
			local z: number = row * SIZE - half
			local entry: OtherFiller = { part = filler, x = plot.x + x, z = plot.z + z }
			table.insert(pool.fillers, entry)
		end
	end
end

local function placeOther(pool: OtherPool, force: boolean?)
	-- apoio invisível no nível da superfície: dá para andar na piscina do
	-- amigo sem atravessar, e ele afunda junto com o nível
	pool.block.Transparency = 1
	pool.block.Size = Vector3.new(pool.block.Size.X, 1, pool.block.Size.Z)
	pool.block.Position = Vector3.new(pool.block.Position.X, pool.surfaceY - 0.5, pool.block.Position.Z)
	local height = math.max(0.1, pool.surfaceY + pool.depth - 1.2)
	for _, filler in pool.fillers do
		filler.part.Size = Vector3.new(filler.part.Size.X, height, filler.part.Size.Z)
		filler.part.Position = Vector3.new(filler.x, -pool.depth + height / 2, filler.z)
	end
	-- cratera onde o dono está sugando: os itens perto dele afundam e são
	-- puxados para o sugador, igual à própria piscina — sem isso, quem
	-- assiste não vê a piscina do amigo afundar (v0.17.8)
	local owner = Players:GetPlayerByUserId(pool.ownerId)
	local ownerRoot = owner and owner.Character and owner.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	for _, item in pool.items do
		local sink = 0
		local pullX, pullZ = 0, 0
		if ownerRoot then
			local dx = ownerRoot.Position.X - item.x
			local dz = ownerRoot.Position.Z - item.z
			local distance = math.sqrt(dx * dx + dz * dz)
			local reach = 9
			if distance < reach and math.abs(ownerRoot.Position.Y - 2 - pool.surfaceY) < 6 then
				local strength = 1 - distance / reach
				sink = strength * strength * LAYER * 2.2
				if distance > 0.1 then
					pullX = dx / distance * strength * 0.7
					pullZ = dz / distance * strength * 0.7
				end
			end
		end
		local body = pushed[item.part]
		if body then
			-- em física: o lugar de descanso afunda junto com a superfície
			body.rest = Vector3.new(item.x, pool.surfaceY + item.dy - sink, item.z)
		elseif force or sink > 0 or item.sunk then
			-- parado e fora da cratera não redesenha: é o que pesava (v0.17.10)
			item.part:PivotTo(CFrame.new(item.x + pullX, pool.surfaceY + item.dy - sink, item.z + pullZ) * item.rotation)
		end
		item.sunk = sink > 0
	end
end

-- A superfície dos outros afunda deslizando até a altura nova, sem pular a cada resumo.
local function animateOthers(dt: number)
	for _, pool in otherPools do
		local gap = pool.targetY - pool.surfaceY
		if math.abs(gap) > 0.005 then
			-- segue o nível real sem atraso perceptível
			pool.surfaceY += math.clamp(gap * math.min(1, dt * 4), -dt * 14, dt * 14)
		end
		-- cratera acompanha o dono; o resto só redesenha se a superfície desceu
		if #pool.items > 0 then
			placeOther(pool, math.abs(gap) > 0.005)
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
			pool.ownerId = info.userId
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
					table.clear(pool.fillers)
				end
			end
			placeOther(pool, true)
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
		animatePhysics(dt)
		animateOthers(dt)
	end)
	Net.OnClientEvent("Pools", onPools)
end

return PoolController
