--!strict
-- Pets seguindo cada jogador (a partir do atributo "Pets"), mergulhando na piscina quando coletam,
-- e a janela de pets: coleção, equipar, fundir e ovos.
--
-- v0.17.0: cartões da coleção com título em 2 linhas (nomes como "Caranguejo Arco-íris" cabem);
-- painel lateral com bônus em várias linhas e botões com fitText; ovos com nomes e chances
-- que encolhem em vez de sair do cartão.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Game = require(ReplicatedStorage.Shared.Config.Game)
local Layout = require(ReplicatedStorage.Shared.Logic.Layout)
local PoolRules = require(ReplicatedStorage.Shared.Logic.PoolRules)
local Rules = require(ReplicatedStorage.Shared.Logic.Rules)
local Net = require(ReplicatedStorage.Shared.Net)
local PetModels = require(script.Parent.Parent.Lib.PetModels)
local UI = require(script.Parent.Parent.Lib.UI)
local Pool = require(script.Parent.PoolController)

local PetController = {}

local C = UI.Colors
local SLOTS = {
	Vector3.new(-3.5, 1, 3),
	Vector3.new(3.5, 1, 3),
	Vector3.new(0, 3.5, 4),
	Vector3.new(-6, 2, 5),
	Vector3.new(6, 2, 5),
}
local DIVE_SECONDS = 1.1

type Dive = { target: Vector3, age: number }
type Follower = { list: string, models: { Model }, dives: { [number]: Dive } }

local followers: { [Player]: Follower } = {}

local function followPets()
	local folder = Instance.new("Folder")
	folder.Name = "Pets"
	folder.Parent = workspace

	local function clear(player: Player)
		local follower = followers[player]
		if follower then
			for _, model in follower.models do
				model:Destroy()
			end
			followers[player] = nil
		end
	end
	Players.PlayerRemoving:Connect(clear)

	RunService.Heartbeat:Connect(function(dt: number)
		local now = os.clock()
		for _, player in Players:GetPlayers() do
			local list = (player:GetAttribute("Pets") :: string?) or ""
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
			local current = followers[player]
			if not current or current.list ~= list then
				clear(player)
				local created: Follower = { list = list, models = {}, dives = {} }
				if root then
					for _, key in string.split(list, ",") do
						local model = PetModels.create(key, folder)
						if model then
							model:PivotTo(root.CFrame)
							table.insert(created.models, model)
						end
					end
				end
				-- sem personagem ainda: tenta de novo no próximo quadro
				if root or list == "" then
					followers[player] = created
				end
			end
			local follower = followers[player]
			if root and follower then
				local alpha = math.min(1, dt * 6)
				for i, model in follower.models do
					if select(2, Rules.Pets.parse(model.Name)) == 2 then
						PetModels.rainbow(model, now)
					end
					local bob = Vector3.new(0, math.sin(now * 4 + i) * 0.3, 0)
					local goal = root.CFrame * CFrame.new((SLOTS[i] or SLOTS[1]) + bob)
					local dive = follower.dives[i]
					if dive then
						dive.age += dt
						if dive.age >= DIVE_SECONDS then
							follower.dives[i] = nil
						elseif dive.age < DIVE_SECONDS * 0.55 then
							-- vai até o ponto coletado, de cabeça para baixo no final
							goal = CFrame.lookAt(dive.target + Vector3.new(0, 1, 0), dive.target + Vector3.new(0, 0, -2))
								* CFrame.Angles(-math.rad(35), dive.age * 8, 0)
							alpha = math.min(1, dt * 9)
						end
					end
					model:PivotTo(model:GetPivot():Lerp(goal, alpha))
				end
			end
		end
	end)
end

-- Quando os pets coletam, um deles mergulha no ponto de onde saiu o item.
local function diving()
	-- grade só para converter célula em posição; acompanha a fase atual (tamanho e formato)
	local grid = PoolRules.new(Game.Pool.Cells, Game.Pool.CellSize, 0)
	local plotIndex: number? = nil
	local next = 0
	Net.OnClientEvent("PoolFull", function(data: any)
		plotIndex = data.plot
		grid = PoolRules.new(data.gridSize or Game.Pool.Cells, Game.Pool.CellSize, 0, data.shape or "Quadrada")
	end)
	Net.OnClientEvent("PoolDelta", function(delta: { number }, fromPets: boolean)
		local follower = followers[Players.LocalPlayer]
		if not fromPets or not plotIndex or not follower or #follower.models == 0 then
			return
		end
		next = next % #follower.models + 1
		if follower.dives[next] then
			return
		end
		local plot = Layout.plot(Game, plotIndex)
		local cell = delta[1]
		local x, z = PoolRules.cellCenter(grid, cell)
		follower.dives[next] = { target = Vector3.new(plot.x + x, Pool.SurfaceY(cell), plot.z + z), age = 0 }
	end)
end

local function bonusText(key: string, power: number): string
	local definition = Rules.Pets.definition((Rules.Pets.parse(key)))
	local lines = {}
	local function add(value: number, format: string)
		if value > 0 then
			table.insert(lines, string.format(format, math.floor(value * power + 0.5)))
		end
	end
	add(definition.Helper * 100, "• Coleta sozinho +%d%%")
	add(definition.Value * 100, "• Vendas +%d%%")
	if definition.Range > 0 then
		table.insert(lines, string.format("• Alcance +%.1f", definition.Range * power))
	end
	add(definition.Luck * 100, "• Sorte +%d%%")
	return table.concat(lines, "\n")
end

-- Quadro de comemoração ao chocar ou fundir.
local function reveal(): (string, string) -> ()
	local gui = UI.screen("PetReveal", 8)
	local card = UI.card(gui, UDim2.fromOffset(300, 300), UDim2.fromScale(0.5, 0.5))
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Visible = false
	local scale = Instance.new("UIScale")
	scale.Parent = card
	local heading = UI.outlined(card, UDim2.new(1, 0, 0, 40), UDim2.fromOffset(0, -22), 30)
	UI.fitText(heading, 11)
	local _, show = PetModels.viewport(card, UDim2.new(1, -30, 0, 200), UDim2.fromOffset(15, 20))
	local name = UI.label(card, UDim2.new(1, -20, 0, 30), UDim2.fromOffset(10, 222), 24, C.ink, UI.Title)
	UI.fitText(name, 11)
	local rarity = UI.label(card, UDim2.new(1, -20, 0, 24), UDim2.fromOffset(10, 256), 16, C.muted)
	UI.fitText(rarity, 11)
	local shown = 0
	return function(title: string, key: string)
		local definition = Rules.Pets.definition((Rules.Pets.parse(key)))
		shown += 1
		local id = shown
		heading.Text = title
		local holder = Instance.new("Model")
		show(PetModels.create(key, holder))
		name.Text = PetModels.title(key)
		rarity.Text = definition.Rarity
		rarity.TextColor3 = UI.Rarity[definition.Rarity] or C.muted
		scale.Scale = 0.3
		card.Visible = true
		UI.tween(scale, 0.4, { Scale = 1 }, Enum.EasingStyle.Back)
		task.delay(2.6, function()
			if id == shown then
				card.Visible = false
			end
		end)
	end
end

local function collectionPage(page: Frame): (any) -> ()
	local grid = UI.scroll(page, UDim2.new(1, -226, 1, -50), UDim2.new(), UDim2.fromOffset(104, 132))
	local empty = UI.label(page, UDim2.new(1, -240, 0, 60), UDim2.fromOffset(6, 60), 18, C.muted)
	empty.TextWrapped = true
	empty.Text = "Você ainda não tem pets. Abra um ovo na aba Ovos!"

	local info = UI.label(page, UDim2.fromOffset(130, 40), UDim2.new(0, 4, 1, -42), 18, C.ink, UI.Title)
	info.TextXAlignment = Enum.TextXAlignment.Left
	UI.fitText(info, 11)
	local best = UI.button(page, UDim2.fromOffset(190, 40), UDim2.new(1, -420, 1, -42), C.blue, function()
		Net.FireServer("EquipBest")
	end)
	best.Text = "Equipar melhores"
	best.TextSize = 16
	UI.fitText(best, 11)

	local side = UI.frame(page, UDim2.new(0, 216, 1, 0), UDim2.new(1, -216, 0, 0), C.card, 16)
	local _, show = PetModels.viewport(side, UDim2.new(1, -20, 0, 100), UDim2.fromOffset(10, 4))
	local name = UI.label(side, UDim2.new(1, -12, 0, 22), UDim2.fromOffset(6, 106), 18, C.ink, UI.Title)
	UI.fitText(name, 11)
	local rarity = UI.label(side, UDim2.new(1, -12, 0, 16), UDim2.fromOffset(6, 128), 13, C.muted)
	UI.fitText(rarity, 11)
	local bonus = UI.label(side, UDim2.new(1, -16, 0, 66), UDim2.fromOffset(8, 146), 13, C.ink)
	bonus.TextWrapped = true
	UI.fitText(bonus, 11)
	local xp = UI.bar(side, UDim2.new(1, -20, 0, 20), UDim2.fromOffset(10, 216), C.purple)

	local state: any = nil
	local selected: string? = nil
	local shownKey: string? = nil

	local function usedCount(key: string): number
		local count = 0
		for _, other in state.equipped do
			if other == key then
				count += 1
			end
		end
		return count
	end

	local equip = UI.smallButton(side, UDim2.new(1, -20, 0, 36), UDim2.new(0, 10, 1, -84), C.green)
	equip.TextSize = 16
	UI.fitText(equip, 11)
	local takeOff = UI.button(side, UDim2.fromOffset(44, 36), UDim2.new(1, -54, 1, -84), C.red, function()
		if selected then
			Net.FireServer("EquipPet", selected, false)
		end
	end)
	takeOff.Text = "−"
	takeOff.TextSize = 18
	equip.Activated:Connect(function()
		if selected then
			UI.flash(equip)
			Net.FireServer("EquipPet", selected, true)
		end
	end)
	local fuse: TextButton
	fuse = UI.smallButton(side, UDim2.new(1, -20, 0, 36), UDim2.new(0, 10, 1, -42), C.gold, function()
		if selected then
			UI.flash(fuse)
			Net.FireServer("FusePet", selected)
		end
	end)
	fuse.TextSize = 16
	UI.fitText(fuse, 11)

	local function renderSide()
		local entry = selected and state.pets[selected]
		side.Visible = entry ~= nil
		if not selected or not entry then
			return
		end
		local key: string = selected
		local id, tier = Rules.Pets.parse(key)
		local definition = Rules.Pets.definition(id)
		if shownKey ~= key then
			shownKey = key
			local holder = Instance.new("Model")
			show(PetModels.create(key, holder))
		end
		name.Text = PetModels.title(key)
		rarity.Text = definition.Rarity
		rarity.TextColor3 = UI.Rarity[definition.Rarity] or C.muted
		bonus.Text = bonusText(key, Rules.Pets.power(key, entry.xp))
		local level, have, need = Rules.Pets.level(entry.xp)
		if level >= Game.Pets.MaxLevel then
			xp(1, "Nível máximo")
		else
			xp(have / need, "Nível " .. level)
		end

		local wearing = usedCount(key)
		takeOff.Visible = wearing > 0
		equip.Size = if wearing > 0 then UDim2.new(1, -72, 0, 36) else UDim2.new(1, -20, 0, 36)
		local can = wearing < entry.n and #state.equipped < state.slots
		equip.Text = if can then "Equipar" elseif wearing >= entry.n then "Equipado" else "Sem vaga"
		UI.setAfford(equip, can, C.green)

		local nextTier = Game.Pets.Tiers[tier + 2]
		fuse.Visible = nextTier ~= nil
		if nextTier then
			fuse.Text = string.format("Fundir %d/%d → %s", math.min(entry.n, Game.Pets.FuseCount), Game.Pets.FuseCount, nextTier.Name)
			UI.setAfford(fuse, entry.n >= Game.Pets.FuseCount, C.gold)
		end
	end

	-- os cartões só são refeitos quando a coleção muda
	local signature = ""
	local cards: { Instance } = {}
	local function renderGrid()
		local keys: { string } = {}
		for key in state.pets do
			table.insert(keys, key)
		end
		table.sort(keys, function(a, b)
			local pa = Rules.Pets.power(a, state.pets[a].xp)
			local pb = Rules.Pets.power(b, state.pets[b].xp)
			local da = Rules.Pets.definition((Rules.Pets.parse(a)))
			local db = Rules.Pets.definition((Rules.Pets.parse(b)))
			local sa = (da.Helper + da.Value) * pa
			local sb = (db.Helper + db.Value) * pb
			if sa == sb then
				return a < b
			end
			return sa > sb
		end)
		local parts: { string } = { tostring(selected) }
		for _, key in keys do
			local entry = state.pets[key]
			table.insert(parts, string.format("%s,%d,%d,%d", key, entry.n, (Rules.Pets.level(entry.xp)), usedCount(key)))
		end
		local now = table.concat(parts, ";")
		if now == signature then
			return
		end
		signature = now
		for _, card in cards do
			card:Destroy()
		end
		table.clear(cards)
		for i, key in keys do
			local entry = state.pets[key]
			local definition = Rules.Pets.definition((Rules.Pets.parse(key)))
			local wearing = usedCount(key)
			local card = UI.button(grid, UDim2.new(), UDim2.new(), if wearing > 0 then Color3.fromRGB(200, 245, 190) else C.card, function()
				selected = key
				renderGrid()
				renderSide()
			end)
			card.LayoutOrder = i
			if key == selected then
				local stroke = card:FindFirstChildOfClass("UIStroke")
				if stroke then
					stroke.Color = C.gold
					stroke.Thickness = 5
				end
			end
			local _, showCard = PetModels.viewport(card, UDim2.new(1, 0, 0, 80), UDim2.fromOffset(0, 4))
			local holder = Instance.new("Model")
			showCard(PetModels.create(key, holder))
			local title = UI.label(card, UDim2.new(1, -6, 0, 28), UDim2.fromOffset(3, 84), 12,
				PetModels.RarityColors[definition.Rarity] or C.ink, UI.Title)
			title.TextWrapped = true
			UI.fitText(title, 11)
			title.Text = PetModels.title(key)
			UI.label(card, UDim2.new(1, -6, 0, 16), UDim2.fromOffset(3, 114), 13, C.muted).Text =
				string.format("Nv %d · x%d", (Rules.Pets.level(entry.xp)), entry.n)
			if wearing > 0 then
				UI.outlined(card, UDim2.fromOffset(30, 20), UDim2.fromOffset(4, 4), 16).Text = "✓" .. (if wearing > 1 then wearing else "")
			end
			table.insert(cards, card)
		end
	end

	return function(s: any)
		state = s
		if not selected or not s.pets[selected] then
			selected = s.equipped[1] or next(s.pets)
		end
		empty.Visible = next(s.pets) == nil
		info.Text = string.format("Em uso: %d/%d", #s.equipped, s.slots)
		renderGrid()
		renderSide()
	end
end

local function eggsPage(page: Frame): (any) -> ()
	local buttons: { [string]: TextButton } = {}
	local count = #Game.Pets.Eggs
	for i, egg in Game.Pets.Eggs do
		local card = UI.frame(page, UDim2.new(1 / count, -10, 1, -4), UDim2.new((i - 1) / count, 5, 0, 2), C.card, 16)
		UI.stroke(card, C.line, 1.5)
		local eggTitle = UI.outlined(card, UDim2.new(1, 0, 0, 26), UDim2.fromOffset(0, 6), 20)
		eggTitle.Text = "Ovo " .. egg.Id
		UI.fitText(eggTitle, 11)
		local _, show = PetModels.viewport(card, UDim2.new(1, 0, 0, 120), UDim2.fromOffset(0, 32))
		show(PetModels.egg(egg))
		for n, option in egg.Pets do
			local definition = Rules.Pets.definition(option.Id)
			local color = UI.Rarity[definition.Rarity] or C.ink
			local line = UI.label(card, UDim2.new(1, -62, 0, 20), UDim2.fromOffset(14, 134 + n * 21), 14, color, UI.Title)
			line.TextXAlignment = Enum.TextXAlignment.Left
			line.Text = option.Id
			UI.fitText(line, 11)
			local chance = UI.label(card, UDim2.fromOffset(44, 20), UDim2.new(1, -52, 0, 134 + n * 21), 14, C.muted)
			chance.TextXAlignment = Enum.TextXAlignment.Right
			chance.Text = option.Chance .. "%"
			UI.fitText(chance, 11)
		end
		local buy: TextButton
		buy = UI.primaryButton(card, UDim2.new(1, -20, 0, 46), UDim2.new(0, 10, 1, -56), C.green, function()
			UI.pulse(card)
			UI.flash(buy)
			Net.FireServer("HatchEgg", egg.Id)
		end)
		UI.attachIcon(buy, "gem", 20, C.white, C.green)
		buy.Text = "Abrir  " .. egg.Gems
		buy.TextSize = 18
		UI.fitText(buy, 11)
		buttons[egg.Id] = buy
	end
	return function(s: any)
		for _, egg in Game.Pets.Eggs do
			UI.setAfford(buttons[egg.Id], s.gems >= egg.Gems, C.green)
		end
	end
end

local function petWindow()
	local window = UI.modal("Pets", "Pets", 640, 480, UI.Accent.Pets, "paw")
	local notify = UI.menuButton(2, "paw", "Pets", C.purple, window.toggle)
	local pages = UI.tabs(window.body, { "Meus pets", "Ovos" }, C.purple)
	local renderCollection = collectionPage(pages[1])
	local renderEggs = eggsPage(pages[2])
	local show = reveal()

	local latest: any = nil
	Net.OnClientEvent("State", function(s: any)
		latest = s
		notify(s.gems >= Game.Pets.Eggs[1].Gems)
		renderEggs(s)
		if window.isOpen() then
			renderCollection(s)
		end
	end)
	-- fechada, a coleção não é desenhada; desenha ao abrir
	task.spawn(function()
		local open = false
		while true do
			if window.isOpen() ~= open then
				open = window.isOpen()
				if open and latest then
					renderCollection(latest)
				end
			end
			task.wait(0.1)
		end
	end)

	Net.OnClientEvent("Notice", function(kind: string, data: any)
		if kind == "Hatched" then
			show("NOVO PET!", Rules.Pets.key(data.id, 0))
		elseif kind == "Fused" then
			show("FUSÃO!", Rules.Pets.key(data.id, data.tier))
		end
	end)
end

function PetController.Start()
	followPets()
	diving()
	petWindow()
end

return PetController
