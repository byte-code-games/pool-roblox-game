--!strict
-- Monta o mundo por código (chão, piscinas, áreas de venda) e distribui um terreno por jogador.
-- Nenhuma bolinha é criada aqui: elas são desenhadas no cliente (ver PoolController).
-- v0.17.0 (ver D-049): ninguém nasce mais com lote. O jogador entra na praça central e
-- escolhe a piscina no menu (PlotChoiceController), toda vez que entra: o lote NÃO
-- fica guardado no save (decisão do dono na v0.17.5, ver D-053). O claim é atômico
-- (ver Logic/Plots.claim). Dentro da sessão, a troca de lote nunca é permitida (D-050).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = require(ReplicatedStorage.Shared.Config.Game)
local Layout = require(ReplicatedStorage.Shared.Logic.Layout)
local Net = require(ReplicatedStorage.Shared.Net)
local PoolShapes = require(ReplicatedStorage.Shared.Logic.PoolShapes)
local Plots = require(ReplicatedStorage.Shared.Logic.Plots)
local Scenery = require(script.Parent.Parent.Lib.Scenery)

local PlotService = {}

local alloc = Plots.new(Game.Server.Plots) -- um terreno por jogador; ver Logic/Plots.luau
local spawns: { SpawnLocation } = {}
local plazaSpawns: { SpawnLocation } = {}
local signs: { TextLabel } = {}

local RIM = 1 -- borda baixa em volta do buraco
local ENTRANCE = 14
-- Tamanho do gramado e da cerca, derivados dos lotes (ver Logic/Layout.groundHalf):
-- com o espaçamento 160 e as fileiras a 140, o gramado é 800x640 e a cerca 680x520
-- (antes 700x580 e 452x296). O mapa cresce sem multiplicar parts: chão e cerca são
-- as mesmas poucas lajes, só maiores — o custo de FPS do mapa maior é desprezível;
-- o que pesa continua sendo bolinhas desenhadas e luzes, que não mudaram.
local GROUND = Layout.groundHalf(Game)
local PLAY = Layout.playHalf(Game)
-- o terreno é cortado no tamanho MÁXIMO da grade (fases 7+); piscinas menores ganham um avental
-- de grama entre a borda atual e o buraco do gramado (ver buildPit)
local MAX_CELLS = Game.Pool.Cells
local MAX_HALF = MAX_CELLS * Game.Pool.CellSize / 2

local function part(parent: Instance, name: string, size: Vector3, position: Vector3, color: Color3): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.Position = position
	p.Color = color
	p.Material = Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

-- `maxDistance` é até onde a placa aparece: a "VENDER" continua visível de longe (300);
-- a placa da piscina só aparece de perto (90), para o "Piscina livre" do vizinho não
-- invadir a vista de quem está na própria piscina — os lotes agora ficam a 160 studs.
local function label(adornee: BasePart, text: string, offset: number, width: number, maxDistance: number?): TextLabel
	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromScale(width, width / 4)
	gui.StudsOffsetWorldSpace = Vector3.new(0, offset, 0)
	gui.MaxDistance = maxDistance or 300
	gui.Parent = adornee
	local t = Instance.new("TextLabel")
	t.Size = UDim2.fromScale(1, 1)
	t.BackgroundTransparency = 1
	t.Font = Enum.Font.FredokaOne
	t.TextScaled = true
	t.TextColor3 = Color3.new(1, 1, 1)
	t.TextStrokeTransparency = 0
	t.Text = text
	t.Parent = gui
	return t
end

local pitModels: { Model } = {}

-- O buraco segue o formato da fase: o fundo móvel fica na profundidade da fase, as paredes
-- externas ficam na borda da grade, e as células INATIVAS da máscara viram colunas sólidas de
-- grama do chão até o fundo — sem elas, o buraco quadrado do gramado ficaria aberto fora da
-- piscina. As laterais dessas colunas são as paredes internas do poço, então nenhuma parede
-- atravessa célula ativa: o contorno aberto é exatamente a máscara. Reconstruído a cada troca
-- de fase (ver SetPool); o resto do terreno é fixo, no tamanho máximo da grade.
local function buildPit(index: number, shape: string, gridSize: number, depth: number)
	local pit = pitModels[index]
	pit:ClearAllChildren()
	local plot = Layout.plot(Game, index)
	local size = gridSize * Game.Pool.CellSize
	local half = size / 2
	local cell = Game.Pool.CellSize
	local wall = Color3.fromRGB(40, 120, 220)
	local tile = Color3.fromRGB(70, 170, 225)
	local grass = Color3.fromRGB(100, 180, 75)
	local mask = PoolShapes.mask(shape, gridSize)

	-- fundo (desce a cada fase) e paredes do buraco
	part(pit, "PoolFloor", Vector3.new(size, 1, size),
		Vector3.new(plot.x, -depth - 0.5, plot.z), Color3.fromRGB(150, 215, 255))
	local wallHeight = depth + 2
	for _, dir in { -1, 1 } do
		local sideWall = part(pit, "PitSide", Vector3.new(1, wallHeight, size + 2), Vector3.new(plot.x + dir * (half + 0.5), -wallHeight / 2, plot.z), tile)
		local endWall = part(pit, "PitEnd", Vector3.new(size, wallHeight, 1), Vector3.new(plot.x, -wallHeight / 2, plot.z + dir * (half + 0.5)), tile)
		sideWall.Material = Enum.Material.Marble
		endWall.Material = Enum.Material.Marble
	end

	-- células inativas: colunas sólidas de grama, fundidas em trechos por linha
	for row = 1, gridSize do
		local col = 1
		while col <= gridSize do
			if mask[row][col] then
				col += 1
			else
				local start = col
				while col <= gridSize and not mask[row][col] do
					col += 1
				end
				local run = col - start
				-- corpo de azulejo azul + tampo fino de grama: a coluna inteira de
				-- grama deixava faixas verdes verticais na parede azul do poço
				local cover = part(pit, "PitCover",
					Vector3.new(run * cell, depth, cell),
					Vector3.new(plot.x + ((start - 1) + run / 2) * cell - half, -depth / 2, plot.z + (row - 0.5) * cell - half),
					tile)
				cover.Material = Enum.Material.Marble
				local top = part(pit, "PitCoverTop",
					Vector3.new(run * cell, 0.3, cell),
					Vector3.new(plot.x + ((start - 1) + run / 2) * cell - half, -0.15, plot.z + (row - 0.5) * cell - half),
					grass)
				top.Material = Enum.Material.Grass
			end
		end
	end

	-- faixas a cada 5 studs: dá para ver o quanto já desceu (atrás das colunas elas ficam escondidas)
	for mark = 1, math.floor(depth / 5) do
		local y = -mark * 5
		local color = if mark % 2 == 0 then Color3.fromRGB(245, 247, 250) else Color3.fromRGB(35, 100, 190)
		for _, dir in { -1, 1 } do
			part(pit, "Mark", Vector3.new(0.1, 0.5, size), Vector3.new(plot.x + dir * (half - 0.05), y, plot.z), color).CanCollide = false
			part(pit, "Mark", Vector3.new(size, 0.5, 0.1), Vector3.new(plot.x, y, plot.z + dir * (half - 0.05)), color).CanCollide = false
		end
	end

	-- luminárias nas paredes para o fundo não ficar escuro
	for y = -9, -depth, -18 do
		for _, dir in { -1, 1 } do
			local light = part(pit, "PitLamp", Vector3.new(0.3, 1.2, 2.4), Vector3.new(plot.x + dir * (half - 0.15), y, plot.z),
				Color3.fromRGB(255, 240, 200))
			light.CanCollide = false
			local glow = Instance.new("PointLight")
			glow.Color = light.Color
			glow.Brightness = 0.9
			glow.Range = 24
			glow.Parent = light
		end
	end

	-- escadas nos meios das bordas que são ativas no formato. O meio da borda esquerda é ativo
	-- nos 6 formatos (garantido por PoolShapes), então há sempre ao menos uma escada; os outros
	-- meios entram quando o formato os tem (Quadrada/Redonda/Cruz/Losango: 4; Retangular:
	-- esquerda+direita; L: esquerda+baixo). O botão Subir continua existindo para qualquer formato.
	local mid = math.floor(gridSize / 2) + 1
	for _, spot in { { row = mid, col = 1 }, { row = mid, col = gridSize }, { row = 1, col = mid }, { row = gridSize, col = mid } } do
		if PoolShapes.contains(mask, spot.col, spot.row) then
			local ladder = Instance.new("TrussPart")
			ladder.Name = "Ladder"
			ladder.Anchored = true
			ladder.Size = Vector3.new(2, depth + 2, 2)
			ladder.Position = Vector3.new(
				plot.x + (spot.col - 0.5) * cell - half,
				(2 - depth) / 2,
				plot.z + (spot.row - 0.5) * cell - half)
			ladder.Color = Color3.fromRGB(235, 235, 235)
			ladder.Parent = pit
		end
	end

	-- Borda de mármore com friso azul e parede interna de azulejo seguindo o CONTORNO
	-- LISO do formato (PoolShapes.outline), não a escadinha das células: Losango vira
	-- diagonal reta, Redonda vira círculo, Cruz/L ganham borda no próprio desenho.
	-- Antes a borda era um quadrado em volta da grade e o contorno do buraco era a
	-- máscara — diagonal e curva pareciam pixel art, com pontas quadradas. A parede
	-- interna cobre as laterais das colunas de grama; a frente mantém a entrada.
	local outline = PoolShapes.outline(shape, gridSize, cell)
	local area = 0
	for i, p in outline do
		local q = outline[i % #outline + 1]
		area += p.x * q.z - q.x * p.z
	end
	local function segment(name: string, length: number, height: number, thickness: number, x: number, y: number, z: number, yaw: number, color: Color3): Part
		local p = part(pit, name, Vector3.new(length, height, thickness), Vector3.new(x, y, z), color)
		p.CFrame = CFrame.new(x, y, z) * CFrame.Angles(0, yaw, 0)
		return p
	end
	for i, a in outline do
		local b = outline[i % #outline + 1]
		local dx, dz = b.x - a.x, b.z - a.z
		local length = math.sqrt(dx * dx + dz * dz)
		if length < 0.01 then
			continue
		end
		local yaw = math.atan2(-dz, dx)
		-- normal para fora do formato (o sinal sai da área do polígono)
		local nx, nz = dz / length, -dx / length
		if area < 0 then
			nx, nz = -nx, -nz
		end
		local chunks = math.max(1, math.ceil(length / 8))
		local chunkLength = length / chunks
		for c = 1, chunks do
			local t = (c - 0.5) / chunks
			local mx, mz = a.x + dx * t, a.z + dz * t
			-- parede interna: do chão até o fundo, cobrindo a escadinha das colunas
			local skirt = segment("PitWall", chunkLength + 2.2, depth, 1.1,
				plot.x + mx, -depth / 2, plot.z + mz, yaw, tile)
			skirt.Material = Enum.Material.Marble
			skirt.CanCollide = false
			-- entrada na frente: sem borda no meio, para entrar andando
			if mz * plot.front > half - 3 and math.abs(mx) < ENTRANCE / 2 then
				continue
			end
			local rim = segment("Rim", chunkLength + 1.3, RIM, 1.3,
				plot.x + mx + nx * 0.45, RIM / 2, plot.z + mz + nz * 0.45, yaw, Color3.fromRGB(240, 242, 246))
			rim.Material = Enum.Material.Marble
			local trim = segment("RimTrim", chunkLength + 1.35, 0.25, 1.35,
				plot.x + mx + nx * 0.45, RIM - 0.4, plot.z + mz + nz * 0.45, yaw, wall)
			trim.CanCollide = false
		end
	end

	-- avental de grama entre a borda atual e o buraco do gramado (cortado no tamanho máximo):
	-- sem ele, uma piscina menor deixaria um anel de poço aberto em volta dela
	local holeHalf = MAX_HALF + 1
	if half < MAX_HALF then
		local inset = holeHalf - half
		local function apron(apronSize: Vector3, x: number, z: number)
			local slab = part(pit, "PitApron", apronSize, Vector3.new(plot.x + x, -0.55, plot.z + z), grass)
			slab.Material = Enum.Material.Grass
		end
		apron(Vector3.new(holeHalf * 2, 1, inset), 0, -(half + inset / 2))
		apron(Vector3.new(holeHalf * 2, 1, inset), 0, half + inset / 2)
		apron(Vector3.new(inset, 1, half * 2), -(half + inset / 2), 0)
		apron(Vector3.new(inset, 1, half * 2), half + inset / 2, 0)
	end
end

-- Reconstrói o buraco do terreno para o formato e a profundidade da fase atual.
function PlotService.SetPool(index: number, shape: string, gridSize: number, depth: number)
	if pitModels[index] then
		buildPit(index, shape, gridSize, depth)
	end
end

local function buildPlot(folder: Folder, index: number)
	local plot = Layout.plot(Game, index)
	local half = MAX_HALF
	local wall = Color3.fromRGB(40, 120, 220)

	local model = Instance.new("Model")
	model.Name = "Plot" .. index
	model.Parent = folder

	-- o buraco em si é refeito por fase (ver buildPit); aqui fica o que não muda de fase
	local pit = Instance.new("Model")
	pit.Name = "Pit"
	pit.Parent = model
	pitModels[index] = pit
	buildPit(index, "Quadrada", MAX_CELLS, PoolShapes.depthForPhase(1))

	local padSize = Game.World.SellPadSize
	local pad = part(model, "SellPad", Vector3.new(padSize, 0.4, padSize),
		Vector3.new(plot.sellX, 0.2, plot.sellZ), Color3.fromRGB(70, 190, 95))
	pad.CanCollide = false
	-- só o contorno brilha: a área inteira em Neon ofuscava
	for _, dir in { -1, 1 } do
		for _, edge in {
			{ size = Vector3.new(0.4, 0.45, padSize), at = Vector3.new(plot.sellX + dir * padSize / 2, 0.22, plot.sellZ) },
			{ size = Vector3.new(padSize, 0.45, 0.4), at = Vector3.new(plot.sellX, 0.22, plot.sellZ + dir * padSize / 2) },
		} do
			local line = part(model, "SellEdge", edge.size, edge.at, Color3.fromRGB(110, 255, 140))
			line.Material = Enum.Material.Neon
			line.CanCollide = false
		end
	end
	label(pad, "VENDER", 13, 8)

	Scenery.deck(model, plot.x, plot.z, plot.front, half, ENTRANCE, plot.sellZ)
	Scenery.stall(model, plot.sellX, plot.sellZ, padSize)
	Scenery.plot(model, index, plot.x, plot.z, plot.front, half)

	-- Não-neutro de propósito: só os nascimentos da praça são neutros. Assim, quem entra
	-- sem RespawnLocation definido (o personagem pode nascer antes de o servidor atender
	-- o PlayerAdded) cai na praça, nunca em cima da piscina de outro jogador.
	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "Spawn"
	spawn.Anchored = true
	spawn.Neutral = false
	spawn.Duration = 0
	spawn.Size = Vector3.new(6, 0.4, 6)
	spawn.Position = Vector3.new(plot.sellX + 12, 0.2, plot.sellZ)
	spawn.Color = Color3.fromRGB(255, 255, 255)
	spawn.Parent = model
	spawns[index] = spawn

	-- Placa sobre o CENTRO da própria piscina, baixa (8 studs) e pequena (14 de largura),
	-- visível só até 90 studs: o vizinho mais próximo está a 160, do outro lado do
	-- corredor a 280 — a placa "Piscina livre" não invade mais a vista de ninguém.
	-- Quem está longe vê o estado dos lotes no menu de escolha, não na placa.
	local post = part(model, "SignAnchor", Vector3.new(1, 1, 1), Vector3.new(plot.x, 8, plot.z), wall)
	post.Transparency = 1
	post.CanCollide = false
	signs[index] = label(post, "Piscina livre", 0, 14, 90)
end

function PlotService.IndexOf(player: Player): number?
	return Plots.indexOf(alloc, player)
end

-- Gramado em pedaços, deixando um buraco onde fica cada piscina.
local function buildGround(folder: Folder)
	-- o recorte vai até o lado de fora das paredes (1 stud): no mesmo plano, a grama atravessava o azul
	local half = Game.Pool.Cells * Game.Pool.CellSize / 2 + 1
	local perRow = math.ceil(Game.Server.Plots / 2)
	local function slab(x0: number, x1: number, z0: number, z1: number)
		if x1 - x0 > 0.01 and z1 - z0 > 0.01 then
			local p = part(folder, "Ground", Vector3.new(x1 - x0, 4, z1 - z0),
				Vector3.new((x0 + x1) / 2, -2, (z0 + z1) / 2), Color3.fromRGB(100, 180, 75))
			p.Material = Enum.Material.Grass
		end
	end
	local rowZ = Game.World.RowDistance
	slab(-GROUND.x, GROUND.x, -GROUND.z, -rowZ - half)
	slab(-GROUND.x, GROUND.x, -rowZ + half, rowZ - half)
	slab(-GROUND.x, GROUND.x, rowZ + half, GROUND.z)
	for row = 0, 1 do
		local first = row * perRow + 1
		local z = Layout.plot(Game, first).z
		local from = -GROUND.x
		for index = first, first + perRow - 1 do
			local x = Layout.plot(Game, index).x
			slab(from, x - half, z - half, z + half)
			from = x + half
		end
		slab(from, GROUND.x, z - half, z + half)
	end
end

function PlotService.SetSign(index: number, text: string)
	signs[index].Text = text
end

-- Leva o personagem de volta ao ponto de nascimento do próprio terreno.
function PlotService.TeleportHome(player: Player)
	local index = Plots.indexOf(alloc, player)
	local character = player.Character
	if index and character then
		character:PivotTo(spawns[index].CFrame + Vector3.new(0, 4, 0))
	end
end

-- Lotes ocupados no momento, para o menu de escolha: { { index = i, userId = id } }.
function PlotService.PlotStates(): { { index: number, userId: number } }
	local out = {}
	for _, entry in Plots.list(alloc) do
		local owner = entry.owner :: Player
		table.insert(out, { index = entry.index, userId = owner.UserId })
	end
	return out
end

-- Avisa todos os clientes que a lista de lotes mudou (um menu aberto atualiza na hora).
local function broadcastPlots()
	Net.FireAll("PlotList", PlotService.PlotStates())
end

-- Reivindica um lote específico para o jogador (escolha no menu ou lote salvo).
-- Falso se o índice for inválido, se outro jogador já tiver o lote, ou se o jogador
-- já tiver um lote (a troca nunca é permitida, ver D-050). No sucesso, o nascimento
-- passa a ser o lote, a placa ganha o nome do dono e o personagem vai para lá.
function PlotService.TryClaim(player: Player, index: number): boolean
	if Plots.indexOf(alloc, player) then
		return false
	end
	local claimed = Plots.claim(alloc, player, index, function(owner: Player)
		return not owner.Parent
	end)
	if not claimed then
		return false
	end
	player.RespawnLocation = spawns[claimed]
	signs[claimed].Text = player.DisplayName
	local character = player.Character
	if character then
		character:PivotTo(spawns[claimed].CFrame + Vector3.new(0, 4, 0))
	end
	broadcastPlots()
	return true
end

-- Leva o personagem para a praça central, sem perder o lote (o nascimento continua
-- sendo o lote; a praça é só uma visita). O ponto é sorteado entre os 4 da praça.
function PlotService.TeleportPlaza(player: Player)
	local character = player.Character
	if character and #plazaSpawns > 0 then
		local pad = plazaSpawns[math.random(1, #plazaSpawns)]
		character:PivotTo(pad.CFrame + Vector3.new(0, 4, 0))
	end
end

-- Praça central: o piso de pedra com o chafariz (ver Scenery.plaza) e 4 pontos de
-- nascimento em volta dele. São os únicos SpawnLocations neutros do mapa.
local function buildPlaza(folder: Folder)
	Scenery.plaza(folder, Layout.plaza(Game).radius)
	for i = 1, Layout.PLAZA_SPAWNS do
		local spot = Layout.plazaSpawn(Game, i)
		local spawn = Instance.new("SpawnLocation")
		spawn.Name = "PlazaSpawn" .. i
		spawn.Anchored = true
		spawn.Neutral = true
		spawn.Duration = 0
		spawn.Size = Vector3.new(6, 0.4, 6)
		spawn.Position = Vector3.new(spot.x, 0.2, spot.z)
		spawn.Color = Color3.fromRGB(255, 255, 255)
		spawn.Parent = folder
		plazaSpawns[i] = spawn
	end
end

-- Entrada sem lote: o jogador nasce na praça e escolhe a piscina no menu. O
-- RespawnLocation é a praça até ele reivindicar um lote (ou voltar com o lote salvo).
local function spawnAtPlaza(player: Player)
	player.RespawnLocation = plazaSpawns[math.random(1, #plazaSpawns)]
	-- o personagem pode ter nascido antes de definirmos o RespawnLocation
	if player.Character then
		PlotService.TeleportPlaza(player)
	end
end

local function release(player: Player)
	local index = Plots.indexOf(alloc, player)
	Plots.release(alloc, player)
	-- se o terreno já foi reaproveitado por outro jogador, a placa fica com o nome dele
	if index and alloc.owners[index] == nil then
		signs[index].Text = "Piscina livre"
		broadcastPlots()
	end
end

function PlotService.Init()
	local folder = Instance.new("Folder")
	folder.Name = "World"
	folder.Parent = workspace

	Scenery.lighting()
	buildGround(folder)
	local plots = {}
	for index = 1, Game.Server.Plots do
		local p = Layout.plot(Game, index)
		-- rx/rz: retângulo reservado do lote (piscina + deck + jardim + folga), para o
		-- cenário não plantar árvore em cima dele (ver Scenery.park)
		plots[index] = {
			x = p.x, z = p.z, front = p.front, sellX = p.sellX, sellZ = p.sellZ,
			rx = MAX_HALF + 40,
			rz = MAX_HALF + Game.Statues.Gap + Game.Statues.Depth + 8,
		}
	end
	Scenery.park(folder, PLAY.x, PLAY.z, Game.World.Slide, Game.World.HallX, plots)
	buildPlaza(folder)
	for index = 1, Game.Server.Plots do
		buildPlot(folder, index)
	end

	Players.PlayerAdded:Connect(spawnAtPlaza)
	Players.PlayerRemoving:Connect(function(player: Player)
		-- adiado: os outros serviços ainda consultam o terreno ao salvar
		task.defer(release, player)
	end)
	for _, player in Players:GetPlayers() do
		spawnAtPlaza(player)
	end
end

return PlotService
