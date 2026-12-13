--!strict
-- Janela do Jardim das Estátuas: inventário, pedestais e fusão. Uma janela por vez, no padrão
-- de PetController/ShopController. Só a estátua no pedestal dá buff (o servidor decide tudo).
--
-- v0.17.0: cartões com título em 2 linhas (nomes como "Velocidade Lendário Arco-íris" cabem);
-- texto de chance do jardim com altura para 3 linhas; botão "Ir ao jardim" mais largo para
-- não encostar no ícone; fileiras de pedestal/fusão com fitText.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = require(ReplicatedStorage.Shared.Config.Game)
local Net = require(ReplicatedStorage.Shared.Net)
local Rules = require(ReplicatedStorage.Shared.Logic.Rules)
local StatueModels = require(script.Parent.Parent.Lib.StatueModels)
local UI = require(script.Parent.Parent.Lib.UI)

local StatueController = {}

local C = UI.Colors

local RARITY_MULT: { [string]: number } = {}
for _, rarity in Game.Statues.Rarities do
	RARITY_MULT[rarity.Name] = rarity.Mult
end
local GRADE_MULT: { [number]: number } = {}
for i, grade in Game.Statues.Grades do
	GRADE_MULT[i - 1] = grade.Mult
end

-- Valor do buff de uma estátua, já com raridade e grau.
local function buffValue(key: string): number
	local id, rarity, grade = Rules.Statues.parse(key)
	local definition = Rules.Statues.definition(id)
	return definition.Base * (RARITY_MULT[rarity] or 1) * (GRADE_MULT[grade] or 1)
end

local function buffText(key: string): string
	local id = Rules.Statues.parse(key)
	local definition = Rules.Statues.definition(id)
	local value = buffValue(key)
	if definition.Buff == "Range" then
		return string.format("• Alcance +%.1f studs", value)
	end
	local names = {
		Collector = "Coleta",
		Sell = "Vendas",
		Backpack = "Mochila",
		Luck = "Sorte",
		Speed = "Velocidade",
		Clear = "Bônus ao limpar",
		Pet = "Pets",
	}
	return string.format("• %s +%d%%", names[definition.Buff] or definition.Buff, math.floor(value * 100 + 0.5))
end

-- Quadro de comemoração ao ganhar ou fundir uma estátua.
local function reveal(): (string, string) -> ()
	local gui = UI.screen("StatueReveal", 8)
	local card = UI.card(gui, UDim2.fromOffset(300, 300), UDim2.fromScale(0.5, 0.5))
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Visible = false
	local scale = Instance.new("UIScale")
	scale.Parent = card
	local heading = UI.outlined(card, UDim2.new(1, 0, 0, 40), UDim2.fromOffset(0, -22), 30)
	UI.fitText(heading, 11)
	local _, show = StatueModels.viewport(card, UDim2.new(1, -30, 0, 200), UDim2.fromOffset(15, 20))
	local name = UI.label(card, UDim2.new(1, -20, 0, 30), UDim2.fromOffset(10, 222), 24, C.ink, UI.Title)
	UI.fitText(name, 11)
	local rarity = UI.label(card, UDim2.new(1, -20, 0, 24), UDim2.fromOffset(10, 256), 16, C.muted)
	UI.fitText(rarity, 11)
	local shown = 0
	return function(title: string, key: string)
		local _, rarityName = Rules.Statues.parse(key)
		shown += 1
		local id = shown
		heading.Text = title
		local holder = Instance.new("Model")
		show(StatueModels.create(key, holder))
		name.Text = StatueModels.title(key)
		rarity.Text = rarityName
		rarity.TextColor3 = UI.Rarity[rarityName] or C.muted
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

local function inventoryPage(page: Frame): (any) -> ()
	local grid = UI.scroll(page, UDim2.new(1, -226, 1, -50), UDim2.new(), UDim2.fromOffset(104, 132))
	local empty = UI.label(page, UDim2.new(1, -240, 0, 60), UDim2.fromOffset(6, 60), 18, C.muted)
	empty.TextWrapped = true
	empty.Text = "Você ainda não tem estátuas. Limpe a piscina para ganhar uma!"

	local info = UI.label(page, UDim2.fromOffset(130, 40), UDim2.new(0, 4, 1, -42), 18, C.ink, UI.Title)
	info.TextXAlignment = Enum.TextXAlignment.Left
	UI.fitText(info, 11)

	local side = UI.frame(page, UDim2.new(0, 216, 1, 0), UDim2.new(1, -216, 0, 0), C.card, 16)
	local _, show = StatueModels.viewport(side, UDim2.new(1, -20, 0, 100), UDim2.fromOffset(10, 4))
	local name = UI.label(side, UDim2.new(1, -12, 0, 22), UDim2.fromOffset(6, 106), 18, C.ink, UI.Title)
	UI.fitText(name, 11)
	local rarity = UI.label(side, UDim2.new(1, -12, 0, 16), UDim2.fromOffset(6, 128), 13, C.muted)
	UI.fitText(rarity, 11)
	local bonus = UI.label(side, UDim2.new(1, -16, 0, 40), UDim2.fromOffset(8, 146), 13, C.ink)
	bonus.TextWrapped = true
	UI.fitText(bonus, 11)
	local count = UI.label(side, UDim2.new(1, -16, 0, 20), UDim2.fromOffset(8, 186), 13, C.muted)
	UI.fitText(count, 11)

	local state: any = nil
	local selected: string? = nil
	local shownKey: string? = nil

	local place: TextButton
	place = UI.smallButton(side, UDim2.new(1, -20, 0, 36), UDim2.new(0, 10, 1, -84), C.green, function()
		if not selected then
			return
		end
		UI.flash(place)
		for slot = 1, state.statueSlots do
			if (state.pedestals[slot] or "") == "" then
				Net.FireServer("PlaceStatue", selected, slot)
				return
			end
		end
	end)
	place.Text = "Colocar no pedestal"
	place.TextSize = 16
	UI.fitText(place, 11)
	local fuse: TextButton
	fuse = UI.smallButton(side, UDim2.new(1, -20, 0, 36), UDim2.new(0, 10, 1, -42), C.gold, function()
		if selected then
			UI.flash(fuse)
			Net.FireServer("FuseStatue", selected)
		end
	end)
	fuse.TextSize = 16
	UI.fitText(fuse, 11)

	local function renderSide()
		local n = selected and state.statues[selected] or 0
		side.Visible = n > 0
		if not selected or n <= 0 then
			return
		end
		local key: string = selected
		local _, rarityName, grade = Rules.Statues.parse(key)
		if shownKey ~= key then
			shownKey = key
			local holder = Instance.new("Model")
			show(StatueModels.create(key, holder))
		end
		name.Text = StatueModels.title(key)
		rarity.Text = rarityName
		rarity.TextColor3 = UI.Rarity[rarityName] or C.muted
		bonus.Text = buffText(key) .. "\n(só vale no pedestal)"
		count.Text = string.format("Você tem x%d", n)

		local free = false
		for slot = 1, state.statueSlots do
			if (state.pedestals[slot] or "") == "" then
				free = true
			end
		end
		UI.setAfford(place, free, C.green)
		local nextGrade = Game.Statues.Grades[grade + 2]
		fuse.Visible = nextGrade ~= nil
		if nextGrade then
			fuse.Text = string.format("Fundir %d/%d → %s", math.min(n, Game.Statues.FuseCount), Game.Statues.FuseCount, nextGrade.Name)
			UI.setAfford(fuse, n >= Game.Statues.FuseCount, C.gold)
		end
	end

	local signature = ""
	local cards: { Instance } = {}
	local function renderGrid()
		local keys: { string } = {}
		for key in state.statues do
			table.insert(keys, key)
		end
		table.sort(keys, function(a, b)
			local va, vb = buffValue(a), buffValue(b)
			if va == vb then
				return a < b
			end
			return va > vb
		end)
		local parts: { string } = { tostring(selected) }
		for _, key in keys do
			table.insert(parts, string.format("%s,%d", key, state.statues[key]))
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
			local n = state.statues[key]
			local _, rarityName = Rules.Statues.parse(key)
			-- cartão em camadas explícitas: fundo, modelo, nome, raridade e
			-- quantidade, com o clique por cima de tudo (antes o conteúdo
			-- sumia e o cartão aparecia em branco)
			local card = UI.frame(grid, UDim2.new(), UDim2.new(), C.card, 14)
			card.LayoutOrder = i
			local stroke = UI.stroke(card, if key == selected then C.gold else C.line, if key == selected then 5 else 1.5)
			stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
			local view, showCard = StatueModels.viewport(card, UDim2.new(1, -8, 0, 72), UDim2.fromOffset(4, 4))
			view.ZIndex = 2
			local holder = Instance.new("Model")
			showCard(StatueModels.create(key, holder))
			local title = UI.label(card, UDim2.new(1, -6, 0, 28), UDim2.fromOffset(3, 78), 12, C.ink, UI.Title)
			title.ZIndex = 3
			title.TextWrapped = true
			UI.fitText(title, 11)
			title.Text = StatueModels.title(key)
			local rarity = UI.label(card, UDim2.new(1, -6, 0, 16), UDim2.fromOffset(3, 106), 12,
				UI.Rarity[rarityName] or C.muted, UI.Title)
			rarity.ZIndex = 3
			rarity.Text = rarityName .. "  ·  x" .. n
			local click = UI.button(card, UDim2.fromScale(1, 1), UDim2.new(), C.card, function()
				selected = key
				renderGrid()
				renderSide()
			end)
			click.BackgroundTransparency = 1
			click.Text = ""
			click.ZIndex = 4
			local clickStroke = click:FindFirstChildOfClass("UIStroke")
			if clickStroke then
				clickStroke:Destroy()
			end
			table.insert(cards, card)
		end
	end

	return function(s: any)
		state = s
		if not selected or not s.statues[selected] then
			selected = next(s.statues)
		end
		empty.Visible = next(s.statues) == nil
		local used = 0
		for _, key in s.pedestals do
			if key ~= "" then
				used += 1
			end
		end
		info.Text = string.format("Pedestais: %d/%d", used, s.statueSlots)
		renderGrid()
		renderSide()
	end
end

local function pedestalsPage(page: Frame): (any) -> ()
	local list = UI.scroll(page, UDim2.new(1, 0, 1, 0), UDim2.new())
	local rows: { { frame: Instance, view: (Model?) -> (), name: TextLabel, effect: TextLabel, take: TextButton } } = {}
	for slot = 1, Game.Statues.MaxSlots do
		local row = UI.frame(list, UDim2.new(1, 0, 0, 96), UDim2.new(), C.card, 14)
		row.LayoutOrder = slot
		UI.label(row, UDim2.fromOffset(30, 30), UDim2.fromOffset(10, 33), 20, C.muted, UI.Title).Text = tostring(slot)
		local _, show = StatueModels.viewport(row, UDim2.fromOffset(90, 88), UDim2.fromOffset(44, 4))
		local name = UI.label(row, UDim2.new(1, -260, 0, 24), UDim2.fromOffset(142, 14), 18, C.ink, UI.Title)
		name.TextXAlignment = Enum.TextXAlignment.Left
		UI.fitText(name, 11)
		local effect = UI.label(row, UDim2.new(1, -260, 0, 40), UDim2.fromOffset(142, 42), 13, C.muted)
		effect.TextXAlignment = Enum.TextXAlignment.Left
		effect.TextWrapped = true
		UI.fitText(effect, 11)
		local take = UI.button(row, UDim2.fromOffset(96, 46), UDim2.new(1, -106, 0, 25), C.red, function()
			Net.FireServer("TakeStatue", slot)
		end)
		take.Text = "Tirar"
		take.TextSize = 16
		UI.fitText(take, 11)
		table.insert(rows, { frame = row, view = show, name = name, effect = effect, take = take })
	end
	local shown: { string? } = {}
	return function(s: any)
		for slot, row in rows do
			local key = s.pedestals[slot] or ""
			local locked = slot > s.statueSlots
			if shown[slot] ~= key then
				shown[slot] = key
				local holder = Instance.new("Model")
				row.view(if key ~= "" then StatueModels.create(key, holder) else nil)
			end
			row.name.Text = if locked then "Trancado" elseif key == "" then "Pedestal vazio" else StatueModels.title(key)
			row.effect.Text = if locked
				then "Passe Colecionador: +1 pedestal"
				elseif key == "" then "Coloque uma estátua do inventário"
				else buffText(key)
			row.take.Visible = key ~= "" and not locked
		end
	end
end

local function fusePage(page: Frame): (any) -> ()
	local info = UI.label(page, UDim2.new(1, 0, 0, 60), UDim2.new(), 14, C.muted)
	info.TextWrapped = true
	info.Text = "3 estátuas iguais viram 1 do grau acima: Normal → Dourada (x2,2) → Arco-íris (x5). "
		.. "O grau multiplica o buff junto com a raridade."
	local list = UI.scroll(page, UDim2.new(1, 0, 1, -66), UDim2.fromOffset(0, 66))
	local rows: { [string]: { frame: Instance, label: TextLabel, button: TextButton } } = {}
	return function(s: any)
		local keys: { string } = {}
		for key, n in s.statues do
			local _, _, grade = Rules.Statues.parse(key)
			if n >= Game.Statues.FuseCount and Game.Statues.Grades[grade + 2] then
				table.insert(keys, key)
			end
		end
		table.sort(keys)
		for key, row in rows do
			if not table.find(keys, key) then
				row.frame:Destroy()
				rows[key] = nil
			end
		end
		for i, key in keys do
			local row = rows[key]
			if not row then
				local frame = UI.frame(list, UDim2.new(1, 0, 0, 56), UDim2.new(), C.card, 14)
				frame.LayoutOrder = i
				local label = UI.label(frame, UDim2.new(1, -180, 0, 24), UDim2.fromOffset(12, 16), 16, C.ink, UI.Title)
				label.TextXAlignment = Enum.TextXAlignment.Left
				UI.fitText(label, 11)
				local button: TextButton
				button = UI.button(frame, UDim2.fromOffset(150, 40), UDim2.new(1, -162, 0, 8), C.gold, function()
					UI.flash(button)
					Net.FireServer("FuseStatue", key)
				end)
				button.Text = "Fundir"
				button.TextSize = 16
				UI.fitText(button, 11)
				row = { frame = frame, label = label, button = button }
				rows[key] = row
			end
			local _, _, grade = Rules.Statues.parse(key)
			row.label.Text = string.format("%s  x%d  →  %s", StatueModels.title(key), s.statues[key],
				Game.Statues.Grades[grade + 2].Name)
		end
		if #keys == 0 then
			info.Text = "Nenhuma fusão possível agora. Junte 3 estátuas iguais (Normal ou Dourada)."
		else
			info.Text = "3 estátuas iguais viram 1 do grau acima: Normal → Dourada (x2,2) → Arco-íris (x5). "
				.. "O grau multiplica o buff junto com a raridade."
		end
	end
end

local function statueWindow()
	local window = UI.modal("Estátuas", "Estátuas", 640, 480, UI.Accent.Statues, "statue")
	local notify = UI.menuButton(4, "statue", "Jardim", C.gold, window.toggle)
	local body = window.body

	local go = UI.button(body, UDim2.fromOffset(176, 40), UDim2.fromOffset(2, 2), C.green, function()
		window.close()
		Net.FireServer("GoGarden")
	end)
	UI.attachIcon(go, "statue", 20, C.white, C.green)
	go.Text = "Ir ao jardim"
	go.TextSize = 16
	UI.fitText(go, 11)

	local chance = UI.label(body, UDim2.new(1, -186, 0, 44), UDim2.fromOffset(186, 2), 13, C.muted)
	chance.TextWrapped = true
	chance.TextXAlignment = Enum.TextXAlignment.Left

	local pages = UI.tabs(UI.group(body, UDim2.new(1, 0, 1, -50), UDim2.fromOffset(0, 50)),
		{ "Inventário", "Pedestais", "Fundir" }, C.gold)
	local renderInventory = inventoryPage(pages[1])
	local renderPedestals = pedestalsPage(pages[2])
	local renderFuse = fusePage(pages[3])
	local show = reveal()

	local latest: any = nil
	Net.OnClientEvent("State", function(s: any)
		latest = s
		local drop = math.floor(Rules.Statues.dropChance(s.phase, s.passes.Collector == true) * 100 + 0.5)
		chance.Text = string.format("Ao limpar a piscina: %d%% de chance de ganhar uma estátua. "
			.. "Raridades: Comum 55%% · Raro 27%% · Épico 13%% · Lendário 5%% (melhoram com a fase).", drop)
		notify(next(s.statues) ~= nil)
		if window.isOpen() then
			renderInventory(s)
			renderPedestals(s)
			renderFuse(s)
		end
	end)
	-- fechada, as páginas não são desenhadas; desenha ao abrir
	task.spawn(function()
		local open = false
		while true do
			if window.isOpen() ~= open then
				open = window.isOpen()
				if open and latest then
					renderInventory(latest)
					renderPedestals(latest)
					renderFuse(latest)
				end
			end
			task.wait(0.1)
		end
	end)

	Net.OnClientEvent("Notice", function(kind: string, data: any)
		if kind == "StatueDrop" then
			show("NOVA ESTÁTUA!", Rules.Statues.key(data.id, data.rarity, data.grade or 0))
		elseif kind == "StatueFused" then
			show("FUSÃO!", Rules.Statues.key(data.id, data.rarity, data.grade or 0))
		end
	end)
end

function StatueController.Start()
	statueWindow()
end

return StatueController
