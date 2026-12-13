--!strict
-- Loja: impulsos (gemas), visuais do sugador e rastros (moedas ou gemas), passes e produtos (Robux). Só envia
-- o pedido; quem cobra e libera é o servidor.
--
-- v0.17.0: cartões de impulso/visuais com nome e descrição com fitText e altura para 2 linhas;
-- fileiras de passes/produtos com descrição em 2 linhas e botão de preço que encolhe;
-- abas no novo visual (ativa na cor da loja).

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = require(ReplicatedStorage.Shared.Config.Game)
local Net = require(ReplicatedStorage.Shared.Net)
local Format = require(ReplicatedStorage.Shared.Util.NumberFormat)
local Rules = require(ReplicatedStorage.Shared.Logic.Rules)
local UI = require(script.Parent.Parent.Lib.UI)

local ShopController = {}

local C = UI.Colors
-- Ícones desenhados (UI.icon) no lugar dos emojis antigos.
local PASS_ICONS: { [string]: string } = { Backpack = "bag", Sell = "coin", PetSlot = "paw", Turbo = "swirl", Vip = "crown", Collector = "statue" }
local PRODUCT_ICONS: { [string]: string } = { CoinsSmall = "coin", CoinsBig = "chest", CoinsHuge = "chest", Party = "gift", PetWhale = "droplet", PetDragon = "star", StatueLegendaryCollector = "statue" }
local BOOST_TINTS: { [string]: Color3 } = { Coins = C.gold, Turbo = C.aqua, Bag = C.orange, Luck = C.green }

local function rgb(c: { number }): Color3
	return Color3.fromRGB(c[1], c[2], c[3])
end

local function boostsPage(page: Frame)
	local grid = UI.scroll(page, UDim2.fromScale(1, 1), UDim2.new(), UDim2.fromOffset(262, 148))
	local timers: { [string]: TextLabel } = {}
	local buttons: { [string]: TextButton } = {}
	for i, boost in Game.Boosts do
		local card = UI.frame(grid, UDim2.new(), UDim2.new(), C.card, 16)
		card.LayoutOrder = i
		UI.stroke(card, C.line, 1.5)
		local badge = UI.frame(card, UDim2.fromOffset(60, 60), UDim2.fromOffset(10, 10), BOOST_TINTS[boost.Id], 16)
		UI.stroke(badge, C.ink, 2)
		UI.icon(badge, UI.iconForEmoji(boost.Icon), 44, C.white, BOOST_TINTS[boost.Id], UDim2.fromScale(0.5, 0.5)).AnchorPoint =
			Vector2.new(0.5, 0.5)
		local name = UI.label(card, UDim2.new(1, -84, 0, 22), UDim2.fromOffset(78, 12), 18, C.ink, UI.Title)
		name.TextXAlignment = Enum.TextXAlignment.Left
		name.Text = boost.Name
		UI.fitText(name, 11)
		local description = UI.label(card, UDim2.new(1, -84, 0, 32), UDim2.fromOffset(78, 36), 13, C.muted)
		description.TextXAlignment = Enum.TextXAlignment.Left
		description.TextWrapped = true
		description.Text = string.format("%s por %d min", boost.Description, boost.Seconds // 60)
		timers[boost.Id] = UI.label(card, UDim2.new(1, -20, 0, 20), UDim2.fromOffset(10, 76), 14, C.purple, UI.Title)
		local buy: TextButton
		buy = UI.smallButton(card, UDim2.new(1, -20, 0, 40), UDim2.new(0, 10, 1, -48), C.green, function()
			UI.pulse(card)
			UI.flash(buy)
			Net.FireServer("BuyBoost", boost.Id)
		end)
		UI.attachIcon(buy, "gem", 20, C.white, C.green)
		buy.Text = tostring(boost.Gems)
		buy.TextSize = 18
		UI.fitText(buy, 11)
		buttons[boost.Id] = buy
	end
	-- o servidor só manda o estado quando algo muda: a contagem corre aqui
	local active: { [string]: number } = {}
	local received = 0
	local function countdown()
		for _, boost in Game.Boosts do
			local left = (active[boost.Id] or 0) - (os.clock() - received)
			timers[boost.Id].Text = if left > 0 then string.format("ATIVO · %d:%02d", left // 60, math.floor(left % 60)) else ""
		end
	end
	task.spawn(function()
		while true do
			countdown()
			task.wait(0.5)
		end
	end)
	Net.OnClientEvent("State", function(s: any)
		active, received = s.boosts, os.clock()
		countdown()
		for _, boost in Game.Boosts do
			UI.setAfford(buttons[boost.Id], s.gems >= boost.Gems, C.green)
		end
	end)
end

-- Seção de visuais de um tipo ("Skin" ou "Trail") dentro da página de Visuais.
local function cosmeticsSection(list: Instance, slot: string, title: string, buttons: { [string]: TextButton }, icons: { [string]: { crown: Frame, gem: Frame } })
	local header = UI.subhead(list, UDim2.new(1, 0, 0, 24), UDim2.new(), title)
	header.TextXAlignment = Enum.TextXAlignment.Left
	local count = 0
	for _, item in Game.Cosmetics do
		if item.Slot == slot then
			count += 1
		end
	end
	local rows = math.ceil(count / 3)
	local grid = UI.group(list, UDim2.new(1, 0, 0, rows * 144 + (rows - 1) * 10), UDim2.new())
	local layout = Instance.new("UIGridLayout")
	layout.CellSize = UDim2.fromOffset(172, 144)
	layout.CellPadding = UDim2.fromOffset(10, 10)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = grid
	local order = 0
	for _, item in Game.Cosmetics do
		if item.Slot ~= slot then
			continue
		end
		order += 1
		local card = UI.frame(grid, UDim2.new(), UDim2.new(), C.card, 16)
		card.LayoutOrder = order
		UI.stroke(card, C.line, 1.5)
		local swatch = UI.frame(card, UDim2.new(1, -20, 0, 54), UDim2.fromOffset(10, 10), Color3.new(1, 1, 1), 12)
		UI.stroke(swatch, C.ink, 2)
		local gradient = Instance.new("UIGradient")
		gradient.Rotation = 20
		gradient.Color = ColorSequence.new(rgb(item.Body), rgb(item.Hose))
		gradient.Parent = swatch
		local itemName = UI.outlined(card, UDim2.new(1, -10, 0, 22), UDim2.fromOffset(5, 68), 16)
		itemName.Text = item.Name
		UI.fitText(itemName, 11)
		local button = UI.smallButton(card, UDim2.new(1, -20, 0, 36), UDim2.new(0, 10, 1, -44), C.gray, function()
			Net.FireServer("UseCosmetic", item.Id)
		end)
		button.TextSize = 16
		UI.fitText(button, 11)
		buttons[item.Id] = button
		local crown = UI.attachIcon(button, "crown", 20, C.white, C.gold)
		crown.Visible = false
		local gem = UI.attachIcon(button, "gem", 20, C.white, C.green)
		gem.Visible = false
		icons[item.Id] = { crown = crown, gem = gem }
	end
end

-- Página de visuais: sugador e rastros na mesma aba.
local function visualsPage(page: Frame)
	local list = UI.scroll(page, UDim2.fromScale(1, 1), UDim2.new())
	local buttons: { [string]: TextButton } = {}
	local icons: { [string]: { crown: Frame, gem: Frame } } = {}
	cosmeticsSection(list, "Skin", "Sugador", buttons, icons)
	cosmeticsSection(list, "Trail", "Rastros", buttons, icons)
	Net.OnClientEvent("State", function(s: any)
		for _, item in Game.Cosmetics do
			local button = buttons[item.Id]
			if not button then
				continue
			end
			local pair = icons[item.Id]
			local free = item.Coins == 0 and item.Gems == 0
			if item.Pass and not s.passes[item.Pass] then
				button.Text = "VIP"
				pair.crown.Visible = true
				pair.gem.Visible = false
				UI.setStateColor(button, C.gold)
			elseif s.skin == item.Id or s.trail == item.Id then
				button.Text = "✓ Em uso"
				pair.crown.Visible = false
				pair.gem.Visible = false
				UI.setStateColor(button, C.aqua)
			elseif free or s.owned[item.Id] then
				button.Text = "Usar"
				pair.crown.Visible = false
				pair.gem.Visible = false
				UI.setStateColor(button, C.blue)
			elseif item.Gems > 0 then
				button.Text = tostring(item.Gems)
				pair.crown.Visible = false
				pair.gem.Visible = true
				UI.setAfford(button, s.gems >= item.Gems, C.green)
			else
				button.Text = "$ " .. Format.compact(item.Coins)
				pair.crown.Visible = false
				pair.gem.Visible = false
				UI.setAfford(button, s.coins >= item.Coins, C.green)
			end
		end
	end)
end

-- Linha de item pago com Robux. Retorna o botão e a descrição. A descrição tem altura
-- para 2 linhas (a mais longa é a do passe Colecionador, com 72 caracteres).
local function robuxRow(list: Instance, order: number, icon: string, tint: Color3, title: string, text: string, onClick: () -> ()): (TextButton, TextLabel)
	local row = UI.frame(list, UDim2.new(1, 0, 0, UI.RowHeight), UDim2.new(), C.card, 14)
	row.LayoutOrder = order
	UI.stroke(row, C.line, 1.5)
	local badge = UI.frame(row, UDim2.fromOffset(58, 58), UDim2.fromOffset(10, 7), tint, 14)
	UI.stroke(badge, C.ink, 2)
	UI.icon(badge, icon, 42, C.white, tint, UDim2.fromScale(0.5, 0.5)).AnchorPoint = Vector2.new(0.5, 0.5)
	local name = UI.label(row, UDim2.new(1, -212, 0, 24), UDim2.fromOffset(80, 10), 18, C.ink, UI.Title)
	name.TextXAlignment = Enum.TextXAlignment.Left
	name.Text = title
	UI.fitText(name, 11)
	local description = UI.label(row, UDim2.new(1, -212, 0, 36), UDim2.fromOffset(80, 36), 13, C.muted)
	description.TextXAlignment = Enum.TextXAlignment.Left
	description.TextWrapped = true
	description.Text = text
	local button = UI.primaryButton(row, UDim2.fromOffset(120, 48), UDim2.new(1, -130, 0, 16), C.gray, onClick)
	button.TextSize = 18
	UI.fitText(button, 11)
	return button, description
end

-- Mostra o preço que está no Roblox assim que ele responder.
local function fetchPrice(id: number, kind: Enum.InfoType, done: (number) -> ())
	task.spawn(function()
		local ok, info = pcall(function()
			return MarketplaceService:GetProductInfo(id, kind)
		end)
		if ok and type(info) == "table" and type(info.PriceInRobux) == "number" then
			done(info.PriceInRobux)
		end
	end)
end

local function passesPage(page: Frame)
	local player = Players.LocalPlayer
	local list = UI.scroll(page, UDim2.new(1, 0, 1, -24), UDim2.new())
	local note = UI.label(page, UDim2.new(1, 0, 0, 20), UDim2.new(0, 0, 1, -20), 13, C.muted)
	note.Text = "Quem usa passe não entra no ranking de tempo."
	UI.fitText(note, 11)

	local owned: { [string]: boolean } = {}
	local buttons: { [string]: TextButton } = {}
	local prices: { [string]: number } = {}

	local function render()
		for _, pass in Game.Shop.Passes do
			local b = buttons[pass.Id]
			local price = prices[pass.Id]
			if owned[pass.Id] then
				b.Text = "✓ Seu"
				UI.setStateColor(b, C.aqua)
			elseif pass.GamePassId <= 0 then
				b.Text = "Em breve"
				UI.setAfford(b, false, C.green)
			else
				b.Text = if price then string.format("%d R$", price) else "Comprar"
				UI.setAfford(b, true, C.green)
			end
		end
	end

	for i, pass in Game.Shop.Passes do
		buttons[pass.Id] = robuxRow(list, i, PASS_ICONS[pass.Id] or "star", C.gold, pass.Name, pass.Description, function()
			if pass.GamePassId > 0 and not owned[pass.Id] then
				MarketplaceService:PromptGamePassPurchase(player, pass.GamePassId)
			end
		end)
		if pass.GamePassId > 0 then
			fetchPrice(pass.GamePassId, Enum.InfoType.GamePass, function(price: number)
				prices[pass.Id] = price
				render()
			end)
		end
	end
	render()

	Net.OnClientEvent("State", function(s: any)
		owned = s.passes
		render()
	end)
end

local function productsPage(page: Frame)
	local player = Players.LocalPlayer
	local list = UI.scroll(page, UDim2.new(1, 0, 1, -24), UDim2.new())
	local note = UI.label(page, UDim2.new(1, 0, 0, 20), UDim2.new(0, 0, 1, -20), 13, C.muted)
	note.Text = "Rebirth zera as moedas. Quem compra não entra no ranking de tempo."
	UI.fitText(note, 11)

	local coins: { [string]: TextLabel } = {}
	for i, product in Game.Shop.Products do
		local item = product :: any
		local button, description = robuxRow(list, i, PRODUCT_ICONS[item.Id] or "star", C.green, item.Name, item.Description, function()
			if item.ProductId > 0 then
				MarketplaceService:PromptProductPurchase(player, item.ProductId)
			end
		end)
		if item.Pools then
			coins[item.Id] = description
		end
		if item.ProductId > 0 then
			button.Text = "Comprar"
			UI.setAfford(button, true, C.green)
			fetchPrice(item.ProductId, Enum.InfoType.Product, function(price: number)
				button.Text = string.format("%d R$", price)
			end)
		else
			button.Text = "Em breve"
			UI.setAfford(button, false, C.green)
		end
	end
	-- mostra a quantia exata antes da compra
	Net.OnClientEvent("State", function(s: any)
		for _, product in Game.Shop.Products do
			local label = coins[product.Id]
			if label then
				local amount = Rules.productCoins(s, product)
				label.Text = string.format("+%s moedas agora (%s)", Format.compact(amount), string.lower(product.Description))
			end
		end
	end)
end

function ShopController.Start()
	local window = UI.modal("Shop", "Loja", 560, 440, UI.Accent.Shop, "cart")
	UI.menuButton(3, "cart", "Loja", C.orange, window.toggle)
	local pages = UI.tabs(window.body, { "Passes", "Produtos", "Impulsos", "Visuais" }, C.orange)
	passesPage(pages[1])
	productsPage(pages[2])
	boostsPage(pages[3])
	visualsPage(pages[4])
end

return ShopController
