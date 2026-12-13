--!strict
-- Dono do estado de cada jogador. A cada tick: coleta (se estiver na própria piscina), venda
-- (se estiver na área de venda), troca de fase. A posição vem do personagem no servidor.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = require(ReplicatedStorage.Shared.Config.Game)
local Layout = require(ReplicatedStorage.Shared.Logic.Layout)
local Rules = require(ReplicatedStorage.Shared.Logic.Rules)
local GameRules = require(ReplicatedStorage.Shared.Logic.GameRules)
local PoolRules = require(ReplicatedStorage.Shared.Logic.PoolRules)
local Tutorial = require(ReplicatedStorage.Shared.Logic.Tutorial)
local Net = require(ReplicatedStorage.Shared.Net)
local NumberFormat = require(ReplicatedStorage.Shared.Util.NumberFormat)
local Validate = require(ReplicatedStorage.Shared.Util.Validate)
local PlotService = require(script.Parent.PlotService)
local CompetitionService = require(script.Parent.CompetitionService)
local StatueService = require(script.Parent.StatueService)
local TrailModel = require(script.Parent.Parent.Lib.TrailModel)
local TestMode = require(script.Parent.Parent.Lib.TestMode)
local Backpack = require(script.Parent.Parent.Lib.BackpackModel)

local GameService = {}

local states: { [Player]: GameRules.State } = {}
local rareTimers: { [Player]: number } = {}
local passes: { [Player]: { [string]: boolean } } = {} -- pode chegar antes do perfil
local saving: { [Player]: boolean } = {} -- perfil ligado ao banco de dados
local milestones: { [Player]: { missions: number, levels: number, team: string } } = {}
local rng = Random.new()

local function random(): number
	return rng:NextNumber()
end

local upgradeIds: { string } = {}
for _, def in Game.Upgrades do
	table.insert(upgradeIds, def.Id)
end

local function sendState(player: Player, state: GameRules.State)
	TestMode.topUp(state)
	Net.FireClient("State", player, {
		test = TestMode.Enabled,
		saving = saving[player] == true,
		coins = state.coins,
		carried = state.carried,
		phase = state.phase,
		rebirths = state.rebirths,
		upgrades = state.upgrades,
		remaining = state.pool.remaining,
		total = state.pool.total,
		tutorial = state.tutorial,
		phaseTime = state.phaseTime,
		gems = state.gems,
		pets = state.pets,
		equipped = state.equipped,
		slots = Rules.petSlots(state),
		boosts = state.boosts,
		owned = state.owned,
		skin = state.skin,
		trail = state.trail,
		statues = state.statues,
		pedestals = state.pedestals,
		statueSlots = Rules.statueSlots(state),
		dailyReady = (Rules.Meta.daily(state, os.time())),
		dailyDay = select(2, Rules.Meta.daily(state, os.time())),
		missions = state.missions,
		stats = {
			Collector = Rules.stat(state, "Collector"),
			Backpack = math.floor(Rules.stat(state, "Backpack")),
			Range = Rules.stat(state, "Range"),
			Speed = Rules.stat(state, "Speed"),
		},
		rares = state.rares,
		passes = state.passes,
		music = state.music,
		sfx = state.sfx,
	})
end

local function sendPool(player: Player, state: GameRules.State)
	local index = PlotService.IndexOf(player)
	if index then
		PlotService.SetPool(index, state.pool.shape, state.pool.cells, Rules.phaseDepth(state.phase, state.rebirths))
	end
	Net.FireClient("PoolFull", player, {
		plot = index,
		phase = state.phase,
		rebirths = state.rebirths,
		shape = state.pool.shape,
		gridSize = state.pool.cells,
		total = state.pool.total,
		counts = state.pool.counts,
	})
end

local function leaderstat(folder: Instance, className: string, name: string): any
	local existing = folder:FindFirstChild(name)
	if existing then
		return existing
	end
	local value = Instance.new(className) :: Instance
	value.Name = name
	value.Parent = folder
	return value
end

local function statsFolder(player: Player): Instance
	local existing = player:FindFirstChild("leaderstats")
	if existing then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = "leaderstats"
	folder.Parent = player
	return folder
end

-- Placar nativo do Roblox (canto da tela): é a competição visível entre os jogadores.
local function updateLeaderstats(player: Player, state: GameRules.State)
	local folder = statsFolder(player)
	leaderstat(folder, "IntValue", "Rebirths").Value = state.rebirths
	leaderstat(folder, "IntValue", "Fase").Value = state.phase
	leaderstat(folder, "StringValue", "Coletado").Value = NumberFormat.compact(state.totalCollected)
end

local function applySpeed(player: Player)
	local state = states[player]
	local character = player.Character
	if not state or not character then
		return
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.WalkSpeed = Rules.stat(state, "Speed")
	end
end

local function updateBag(player: Player, state: GameRules.State)
	if player.Character then
		local rgb = Rules.theme(state.phase).Colors[1]
		Backpack.update(player.Character, state.carried / math.floor(Rules.stat(state, "Backpack")),
			Color3.fromRGB(rgb[1], rgb[2], rgb[3]))
	end
end

-- Avisa quando uma missão fica pronta ou um pet em uso sobe de nível.
local function announce(player: Player, state: GameRules.State)
	local missions = 0
	for _, mission in state.missions do
		if mission.progress >= mission.goal then
			missions += 1
		end
	end
	local levels = 0
	for _, key in state.equipped do
		local entry = state.pets[key]
		if entry then
			levels += (Rules.Pets.level(entry.xp))
		end
	end
	local team = table.concat(state.equipped, ",")
	local before = milestones[player]
	milestones[player] = { missions = missions, levels = levels, team = team }
	if not before then
		return
	end
	if missions > before.missions then
		Net.FireClient("Notice", player, "MissionDone")
	end
	if team == before.team and levels > before.levels then
		Net.FireClient("Notice", player, "PetLevel")
	end
end

-- Os clientes desenham pets e sugador de todos a partir destes atributos.
local function updateLook(player: Player, state: GameRules.State)
	player:SetAttribute("Pets", table.concat(state.equipped, ","))
	player:SetAttribute("VacuumLevel", state.upgrades.Collector or 0)
	player:SetAttribute("VacuumSkin", state.skin)
	if player.Character then
		TrailModel.apply(player.Character, state.trail)
	end
end

local function refresh(player: Player, state: GameRules.State)
	Rules.fillRares(state, random)
	updateLook(player, state)
	updateBag(player, state)
	sendState(player, state)
	updateLeaderstats(player, state)
	local index = PlotService.IndexOf(player)
	if index then
		StatueService.Update(index, player, state)
	end
	-- Aplica o WalkSpeed de novo: o buff de Velocidade de estátua no pedestal muda
	-- em qualquer ação de estado (colocar/tirar/fundir), não só em BuyUpgrade e
	-- Rebirth, e o refresh é o ponto único por onde todas as ações passam.
	applySpeed(player)
	announce(player, state)
end

function GameService.Get(player: Player): GameRules.State?
	return states[player]
end

function GameService.All(): { [Player]: GameRules.State }
	return states
end

local function passesOf(player: Player): { [string]: boolean }
	local existing = passes[player]
	if existing then
		return existing
	end
	local created = {}
	passes[player] = created
	return created
end

-- Chamado pelo MonetizationService, que já confirmou a posse com o Roblox.
function GameService.GrantPass(player: Player, id: string)
	if not player.Parent then
		return
	end
	passesOf(player)[id] = true
	local state = states[player]
	if state then
		refresh(player, state)
	end
end

-- Entrega de produto pago (chamado pelo ProcessReceipt). Falso se o jogador ainda não carregou.
function GameService.GrantProduct(player: Player, id: string, receipt: string): boolean
	local state = states[player]
	if not state then
		return false
	end
	if Rules.grantProduct(state, id, receipt) then
		refresh(player, state)
		Net.FireClient("Notice", player, "ProductBought", Rules.product(id).Name)
	end
	return true
end

function GameService.Attach(player: Player, state: GameRules.State, saves: boolean?)
	saving[player] = saves == true
	states[player] = state
	state.passes = passesOf(player)
	player.CharacterAdded:Connect(function(character: Model)
		character:WaitForChild("Humanoid")
		task.wait() -- deixa os scripts padrão do personagem rodarem antes
		applySpeed(player)
		local current = states[player]
		if current then
			updateBag(player, current)
			updateLook(player, current)
		end
	end)
	applySpeed(player)
	sendPool(player, state)
	refresh(player, state)
end

function GameService.Detach(player: Player)
	states[player] = nil
	rareTimers[player] = nil
	passes[player] = nil
	milestones[player] = nil
	saving[player] = nil
end

local function step(player: Player, state: GameRules.State, dt: number)
	state.phaseTime += dt
	local boostEnded = Rules.Meta.tickBoosts(state, dt)
	local index = PlotService.IndexOf(player)
	local character = player.Character
	if not index or not character then
		return
	end
	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not root or not humanoid or humanoid.Health <= 0 then
		return
	end

	local position = root.Position
	local plot = Layout.plot(Game, index)
	local changedState = boostEnded

	rareTimers[player] = (rareTimers[player] or 0) + dt * Rules.luck(state)
	if rareTimers[player] >= Game.Rares.RespawnSeconds then
		rareTimers[player] = 0
		changedState = Rules.spawnRare(state, random) or changedState
	end

	local function sendDelta(changed: { number }, fromPets: boolean)
		local delta: { number } = {} -- pares (índice, contagem)
		for _, cell in changed do
			table.insert(delta, cell)
			table.insert(delta, state.pool.counts[cell])
		end
		Net.FireClient("PoolDelta", player, delta, fromPets)
	end

	local helped, helpedCells = Rules.helperCollect(state, dt, random)
	if helped > 0 then
		changedState = true
		sendDelta(helpedCells, true)
	end

	local sucking = false
	-- Proximidade das bolinhas (0..1): liga o som do aspirador quando o jogador CHEGA
	-- PERTO, antes de sugar a primeira. 1 em cima das bolinhas, 0 na borda do alcance de
	-- coleta + 6 studs de margem. Só dentro da própria piscina (Y < 20 e dentro da grade);
	-- fora dela, 0. Com a mochila cheia é 0 mesmo em cima das bolinhas (ver
	-- PoolRules.vacuumNear): a coleta já parava, mas o som continuava — agora o cliente
	-- recebe 0 e faz o mesmo fade-out de quando o jogador sai da piscina. O atributo
	-- "VacuumNear" vai junto com o "Sucking" abaixo.
	local vacuumNear = 0
	if position.Y < 20 then
		local lx, lz = position.X - plot.x, position.Z - plot.z
		local half = state.pool.cells * Game.Pool.CellSize / 2
		if math.abs(lx) <= half and math.abs(lz) <= half then
			vacuumNear = PoolRules.vacuumNear(state.pool, lx, lz, Rules.stat(state, "Range") + 6, Rules.freeSpace(state))
		end
		local boost = CompetitionService.CollectMultiplier()
		local taken, changed = Rules.collect(state, position.X - plot.x, position.Z - plot.z, dt * boost)
		sucking = taken > 0
		if taken > 0 then
			CompetitionService.AddCollected(player, taken, Rules.rate(state))
			changedState = true
			state.tutorial = Tutorial.advance(state.tutorial, "collected")
			if Rules.freeSpace(state) == 0 then
				state.tutorial = Tutorial.advance(state.tutorial, "full")
			end
			sendDelta(changed, false)
		end

		for _, got in Rules.grabRares(state, position.X - plot.x, position.Z - plot.z) do
			changedState = true
			Net.FireClient("Notice", player, "Rare", got)
		end

		if Layout.onSellPad(Game, index, position.X, position.Z) then
			local gained = Rules.sell(state)
			if gained > 0 then
				local extra = math.floor(gained * (CompetitionService.SellMultiplier() - 1))
				state.coins += extra
				gained += extra
				changedState = true
				state.tutorial = Tutorial.advance(state.tutorial, "sold")
				Net.FireClient("Notice", player, "Sold", gained)
			end
		end
	end

	player:SetAttribute("Sucking", sucking) -- os clientes ligam o redemoinho do sugador
	player:SetAttribute("VacuumNear", vacuumNear) -- 0..1: o som do aspirador liga por perto

	-- Física de amontoar (v0.17.5): ângulo de repouso de UMA camada desenhada
	-- entre colunas vizinhas — mais que isso, o topo rola para a vizinha mais
	-- baixa, como bolinha de verdade. Antes o Step do tema (até 4 camadas)
	-- deixava a pilha virar uma torre cônica acima da borda da piscina.
	-- O orçamento de movimentos é alto para o monte desmoronar no mesmo tick
	-- em que o buraco abre, não ao longo de minutos.
	local flow = Rules.theme(state.phase).Flow
	local unit = Rules.renderUnit(state.phase, state.rebirths)
	local moves = PoolRules.settle(state.pool, unit, flow.Moves * 16, unit)
	if #moves > 0 then
		Net.FireClient("PoolFlow", player, moves)
	end

	local clear = Rules.tryAdvance(state, random)
	if clear then
		changedState = true
		-- tira o jogador do fundo antes de a piscina encher de novo
		PlotService.TeleportHome(player)
		sendPool(player, state)
		Net.FireClient("Notice", player, "Cleared", clear.bonus + clear.medalBonus)
		if clear.statue then
			-- o Hud mostra o aviso, o AudioController toca "StatueDrop" e o
			-- EffectsController faz o burst com a cor da raridade
			Net.FireClient("Notice", player, "StatueDrop", clear.statue)
		end
		CompetitionService.ReportClear(player, clear)
	end

	if changedState then
		refresh(player, state)
	end
end

local function summary(): { any }
	local list = {}
	for player, state in states do
		local index = PlotService.IndexOf(player)
		if index then
			local fraction = state.pool.remaining / state.pool.total
			table.insert(list, { plot = index, userId = player.UserId, phase = state.phase, rebirths = state.rebirths, fraction = fraction })
			local cleared = math.floor((1 - fraction) * 100)
			PlotService.SetSign(index, string.format("%s\nFase %d · %d%% limpa", player.DisplayName, state.phase, cleared))
		end
	end
	return list
end

-- Prêmio da corrida: vale o que o próprio jogador coletaria numa corrida perfeita, vezes a fração.
local function payRace(player: Player, place: number, fraction: number)
	local state = states[player]
	if not state then
		return
	end
	local perfect = Rules.rate(state) * Game.Competition.DurationSeconds
	local prize = math.floor(perfect * Rules.itemValue(state.phase, state.rebirths) * fraction)
	state.coins += prize
	refresh(player, state)
	Net.FireClient("Notice", player, "RacePrize", { place = place, coins = prize })
end

function GameService.Init()
	CompetitionService.SetRacePayer(payRace)
	Net.OnServerEvent("RequestState", function(player: Player)
		local state = states[player]
		if state then
			sendPool(player, state)
			refresh(player, state)
		end
	end)

	Net.OnServerEvent("BuyUpgrade", function(player: Player, rawId: any)
		local state = states[player]
		local id = Validate.oneOf(rawId, upgradeIds)
		if not state or not id then
			return
		end
		local ok, reason = Rules.buyUpgrade(state, id)
		if ok then
			applySpeed(player)
			state.tutorial = Tutorial.advance(state.tutorial, "bought")
			refresh(player, state)
			Net.FireClient("Notice", player, "Bought")
		else
			Net.FireClient("Notice", player, reason)
		end
	end)

	Net.OnServerEvent("Rebirth", function(player: Player)
		local state = states[player]
		if state and Rules.rebirth(state) then
			applySpeed(player)
			PlotService.TeleportHome(player)
			sendPool(player, state)
			refresh(player, state)
			Net.FireClient("Notice", player, "Rebirth", state.rebirths)
		end
	end)

	Net.OnServerEvent("GoHome", function(player: Player)
		local index = PlotService.IndexOf(player)
		local character = player.Character
		if states[player] and index and character then
			local position = character:GetPivot().Position
			if Layout.isAway(Game, index, position.X, position.Z) then
				PlotService.TeleportHome(player)
			end
		end
	end)

	-- Escolha de lote (menu da praça): reivindica o lote e manda o jogador para lá.
	-- O claim é atômico no servidor (ver Plots.claim): se outro jogador pegou o lote
	-- antes, este recebe "taken" e volta à escolha, sem travar e sem duplicar lote.
	-- Depois do claim, o lote é gravado na hora para o save já guardar o lote novo.
	Net.OnServerEvent("ClaimPlot", function(player: Player, rawIndex: any)
		local state = states[player]
		local index = Validate.integer(rawIndex, 1, Game.Server.Plots)
		if not state or not index then
			return
		end
		if PlotService.IndexOf(player) then
			Net.FireClient("PlotClaimed", player, { ok = false, reason = "owned" })
			return
		end
		if PlotService.TryClaim(player, index) then
			sendPool(player, state)
			refresh(player, state)
			-- require tardio: DataService requer GameService; no topo seria ciclo
			local DataService = require(script.Parent.DataService)
			DataService.SaveNow(player)
			Net.FireClient("PlotClaimed", player, { ok = true, plot = index })
		else
			Net.FireClient("PlotClaimed", player, { ok = false, reason = "taken" })
		end
	end)

	-- Volta à praça central, sem perder o lote (o nascimento continua sendo o lote).
	Net.OnServerEvent("GoPlaza", function(player: Player)
		if states[player] and player.Character then
			PlotService.TeleportPlaza(player)
		end
	end)

	-- sai do fundo do próprio poço para a entrada da piscina
	Net.OnServerEvent("GoUp", function(player: Player)
		local index = PlotService.IndexOf(player)
		local character = player.Character
		if states[player] and index and character then
			local position = character:GetPivot().Position
			local plot = Layout.plot(Game, index)
			local half = Game.Pool.Cells * Game.Pool.CellSize / 2
			if position.Y < -3 and math.abs(position.X - plot.x) <= half and math.abs(position.Z - plot.z) <= half then
				character:PivotTo(CFrame.new(plot.x, 5, plot.z + plot.front * (half + 3)))
			end
		end
	end)

	-- Ação do menu: roda, e se mudou algo manda o estado novo e o aviso.
	local function action(name: string, run: (Player, GameRules.State, any, any) -> (string?, any))
		Net.OnServerEvent(name, function(player: Player, first: any, second: any)
			local state = states[player]
			if not state then
				return
			end
			local notice, detail = run(player, state, first, second)
			if notice then
				refresh(player, state)
				Net.FireClient("Notice", player, notice, detail)
			end
		end)
	end

	local function petKey(value: any): string?
		return if type(value) == "string" and Rules.Pets.valid(value) then value else nil
	end

	action("HatchEgg", function(_player, state, eggId: any)
		local egg = if type(eggId) == "string" then Rules.Pets.egg(eggId) else nil
		if not egg then
			return nil
		end
		local key = Rules.hatch(state, egg.Id, random())
		if not key then
			return "NoGems"
		end
		local id = Rules.Pets.parse(key)
		return "Hatched", { id = id, rarity = Rules.Pets.definition(id).Rarity }
	end)

	action("EquipPet", function(_player, state, rawKey: any, wear: any)
		local key = petKey(rawKey)
		if not key then
			return nil
		end
		local ok = if wear == true
			then Rules.Pets.equip(state.pets, state.equipped, key, Rules.petSlots(state))
			else Rules.Pets.unequip(state.equipped, key)
		return if ok then "Team" else nil
	end)

	action("EquipBest", function(_player, state)
		Rules.Pets.equipBest(state.pets, state.equipped, Rules.petSlots(state))
		return "Team"
	end)

	action("FusePet", function(_player, state, rawKey: any)
		local key = petKey(rawKey)
		local result = if key then Rules.Pets.fuse(state.pets, state.equipped, key, Rules.petSlots(state)) else nil
		if not result then
			return nil
		end
		local id, tier = Rules.Pets.parse(result)
		return "Fused", { id = id, tier = tier }
	end)

	action("BuyBoost", function(_player, state, id: any)
		local def = if type(id) == "string" then Rules.Meta.boostDef(id) else nil
		if not def then
			return nil
		end
		if not Rules.Meta.buyBoost(state, def.Id) then
			return "NoGems"
		end
		return "Boost", def.Name
	end)

	action("UseCosmetic", function(_player, state, id: any)
		if type(id) ~= "string" then
			return nil
		end
		local ok, reason = Rules.Meta.useCosmetic(state, id)
		return if ok then "Cosmetic" else reason
	end)

	local function statueKey(value: any): string?
		return if type(value) == "string" and Rules.Statues.valid(value) then value else nil
	end

	action("PlaceStatue", function(_player, state, rawKey: any, rawSlot: any)
		local key = statueKey(rawKey)
		local slot = Validate.integer(rawSlot, 1, Rules.statueSlots(state))
		if not key or not slot then
			return nil
		end
		if Rules.placeStatue(state, key, slot) then
			return "StatuePlaced", key
		end
		return nil
	end)

	action("TakeStatue", function(_player, state, rawSlot: any)
		local slot = Validate.integer(rawSlot, 1, Rules.statueSlots(state))
		if not slot then
			return nil
		end
		local key = state.pedestals[slot]
		if Rules.takeStatue(state, slot) then
			return "StatueTaken", key
		end
		return nil
	end)

	action("FuseStatue", function(_player, state, rawKey: any)
		local key = statueKey(rawKey)
		local result = if key then Rules.fuseStatue(state, key) else nil
		if not result then
			return nil
		end
		local id, rarity, grade = Rules.Statues.parse(result)
		return "StatueFused", { id = id, rarity = rarity, grade = grade }
	end)

	action("ClaimDaily", function(_player, state)
		local gems = Rules.Meta.claimDaily(state, os.time())
		return if gems > 0 then "Daily" else nil, gems
	end)

	action("ClaimMission", function(_player, state, raw: any)
		local index = Validate.integer(raw, 1, Game.Missions.Active)
		local gems = if index then Rules.Meta.claimMission(state, index) else 0
		return if gems > 0 then "Mission" else nil, gems
	end)

	Net.OnServerEvent("GoGarden", function(player: Player)
		local index = PlotService.IndexOf(player)
		local character = player.Character
		if states[player] and index and character then
			local x, z = Layout.gardenSpot(Game, index, 0, 6)
			character:PivotTo(CFrame.new(x, 5, z))
		end
	end)

	Net.OnServerEvent("SetSettings", function(player: Player, rawMusic: any, rawSfx: any)
		local state = states[player]
		local music = Validate.integer(rawMusic, 0, 10)
		local sfx = Validate.integer(rawSfx, 0, 10)
		if state and music and sfx then
			state.music, state.sfx = music, sfx
		end
	end)

	Net.OnServerEvent("SkipTutorial", function(player: Player)
		local state = states[player]
		if state then
			state.tutorial = Tutorial.DONE
			sendState(player, state)
		end
	end)
end

function GameService.Start()
	local sinceSummary = 0
	while true do
		local dt = math.min(task.wait(Game.Server.TickSeconds), 0.5)
		for player, state in states do
			step(player, state, dt)
		end
		sinceSummary += dt
		if sinceSummary >= Game.Server.SummarySeconds then
			sinceSummary = 0
			Net.FireAll("Pools", summary())
		end
	end
end

return GameService
