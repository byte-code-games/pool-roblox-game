--!strict
-- O que fica sempre na tela: moedas e gemas, impulsos ativos, fase com progresso e mochila, atalhos
-- (subir / voltar) e avisos. Só mostra o que o servidor mandou e envia intenções.
--
-- v0.17.0: carteira virou um cartão único com duas fileiras (valor grande + rótulo MOEDAS/GEMAS);
-- o painel da fase cresceu e ganhou hierarquia (título com emblema, barra da piscina, barra da
-- mochila e, só quando cheia, uma faixa de alerta própria — o texto "MOCHILA CHEIA! Vá vender"
-- não vive mais espremido dentro da barra); o toast mede o texto antes de dimensionar.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = require(ReplicatedStorage.Shared.Config.Game)
local Layout = require(ReplicatedStorage.Shared.Logic.Layout)
local Rules = require(ReplicatedStorage.Shared.Logic.Rules)
local Net = require(ReplicatedStorage.Shared.Net)
local Format = require(ReplicatedStorage.Shared.Util.NumberFormat)
local UI = require(script.Parent.Parent.Lib.UI)

local HudController = {}

local C = UI.Colors

-- Ícone desenhado de cada impulso (o Config guarda emoji em `Icon`; o desenho é o
-- mesmo, sem tocar no Game.luau).
local BOOST_ICONS: { [string]: string } = { Coins = "coin", Turbo = "swirl", Bag = "bag", Luck = "clover" }
local BOOST_TINTS: { [string]: Color3 } = { Coins = C.gold, Turbo = C.aqua, Bag = C.orange, Luck = C.green }

-- Fileira da carteira: emblema redondo com o ícone, valor grande e o rótulo embaixo.
-- O valor encolhe (fitText) quando o número cresce ("10.000.000" de gemas continua cabendo).
local function walletRow(card: Frame, y: number, kind: string, color: Color3, caption: string): TextLabel
	UI.badge(card, 32, UDim2.fromOffset(10, y + 4), color, kind)
	local value = UI.label(card, UDim2.new(1, -64, 0, 24), UDim2.fromOffset(54, y), UI.Type.subtitle, C.ink, UI.Title)
	value.TextXAlignment = Enum.TextXAlignment.Left
	UI.fitText(value, 11)
	local tag = UI.label(card, UDim2.new(1, -64, 0, 14), UDim2.fromOffset(54, y + 24), UI.Type.caption, C.textSecondary)
	tag.TextXAlignment = Enum.TextXAlignment.Left
	tag.Text = caption
	return value
end

function HudController.Start()
	local gui = UI.screen("Hud")

	-- moedas e gemas: um cartão só, com divisória entre as fileiras
	-- zona superior-esquerda: carteira + chips de impulso
	local wallet = UI.group(gui, UDim2.fromOffset(340, 140), UDim2.fromOffset(12, 56))
	UI.fit(wallet)
	if UI.isShort() then
		wallet.Position = UDim2.fromOffset(12, 6) -- libera espaço para o menu
	end
	local walletCard = UI.panel(wallet, UDim2.fromOffset(208, 100), UDim2.new())
	local coins = walletRow(walletCard, 8, "coin", C.gold, "MOEDAS")
	local divider = UI.frame(walletCard, UDim2.new(1, -24, 0, 2), UDim2.fromOffset(12, 49), C.line, 1)
	divider.BorderSizePixel = 0
	local gems = walletRow(walletCard, 54, "gem", C.aqua, "GEMAS")
	local lastCoins = -1
	local lastGems = -1

	-- impulsos ativos, com o tempo que falta
	local chips: { [string]: { frame: Frame, label: TextLabel } } = {}
	local holder = UI.group(wallet, UDim2.fromOffset(124, 100), UDim2.fromOffset(216, 6))
	local list = Instance.new("UIListLayout")
	list.Padding = UDim.new(0, 5)
	list.Parent = holder
	for _, boost in Game.Boosts do
		local chip = UI.frame(holder, UDim2.fromOffset(124, 28), UDim2.new(), BOOST_TINTS[boost.Id] or C.purple, 14)
		UI.stroke(chip, C.ink, 2)
		chip.Visible = false
		UI.icon(chip, BOOST_ICONS[boost.Id] or UI.iconForEmoji(boost.Icon), 18, C.white, BOOST_TINTS[boost.Id] or C.purple, UDim2.new(0, 6, 0.5, 0)).AnchorPoint =
			Vector2.new(0, 0.5)
		local label = UI.outlined(chip, UDim2.new(1, -30, 1, 0), UDim2.fromOffset(28, 0), 14)
		label.TextXAlignment = Enum.TextXAlignment.Left
		UI.fitText(label, 11)
		chips[boost.Id] = { frame = chip, label = label }
	end
	local boosts: { [string]: number } = {}
	local received = 0
	local function renderBoosts()
		for _, boost in Game.Boosts do
			local left = (boosts[boost.Id] or 0) - (os.clock() - received)
			local chip = chips[boost.Id]
			chip.frame.Visible = left > 0
			if left > 0 then
				chip.label.Text = string.format("%d:%02d", left // 60, math.floor(left % 60))
			end
		end
	end

	-- zona superior-central: fase, piscina e mochila. O painel cresce com o conteúdo
	-- (a faixa de alerta só existe quando a mochila está cheia; escondida, o layout
	-- a ignora e o painel encolhe). A escala é a da zona: altura da tela, limitada
	-- pela largura livre entre a zona da carteira (esquerda) e a da competição
	-- (direita) — sem número mágico por resolução.
	local top = UI.card(gui, UDim2.fromOffset(420, 0), UDim2.new(0.5, 0, 0, 12))
	top.AnchorPoint = Vector2.new(0.5, 0)
	top.AutomaticSize = Enum.AutomaticSize.Y
	local topScale = Instance.new("UIScale")
	topScale.Parent = top
	local function fitZone()
		local camera = workspace.CurrentCamera
		if not camera then
			return
		end
		local size = camera.ViewportSize
		local s = math.clamp(size.Y / 760, 0.55, 1.2)
		local side = 250 * s -- zona da carteira, à esquerda
		if size.Y >= 500 then
			side += 260 * s -- zona da competição, à direita
		end
		local w = math.clamp((size.X - side - 24) / (420 * s), 0.45, 1)
		topScale.Scale = s * w
	end
	fitZone()
	local topCamera = workspace.CurrentCamera
	if topCamera then
		topCamera:GetPropertyChangedSignal("ViewportSize"):Connect(fitZone)
	end
	local topPad = Instance.new("UIPadding")
	topPad.PaddingTop = UDim.new(0, 12)
	topPad.PaddingBottom = UDim.new(0, 12)
	topPad.PaddingLeft = UDim.new(0, 12)
	topPad.PaddingRight = UDim.new(0, 12)
	topPad.Parent = top
	local topList = Instance.new("UIListLayout")
	topList.SortOrder = Enum.SortOrder.LayoutOrder
	topList.Padding = UDim.new(0, 8)
	topList.Parent = top

	local titleRow = UI.group(top, UDim2.new(1, 0, 0, 34), UDim2.new())
	titleRow.LayoutOrder = 1
	UI.badge(titleRow, 34, UDim2.new(), C.aqua, "droplet")
	local title = UI.label(titleRow, UDim2.new(1, -44, 1, 0), UDim2.fromOffset(44, 0), 18, C.ink, UI.Title)
	title.TextXAlignment = Enum.TextXAlignment.Left
	UI.fitText(title, 11)

	local poolWrap = UI.group(top, UDim2.new(1, 0, 0, 30), UDim2.new())
	poolWrap.LayoutOrder = 2

	local setPool = UI.bar(poolWrap, UDim2.new(1, 0, 1, 0), UDim2.new(), C.aqua, "droplet")
	local bagWrap = UI.group(top, UDim2.new(1, 0, 0, 30), UDim2.new())
	bagWrap.LayoutOrder = 3
	local setBag = UI.bar(bagWrap, UDim2.new(1, 0, 1, 0), UDim2.new(), C.orange, "bag")

	-- faixa de alerta da mochila cheia: fora da barra, com espaço próprio e ícone
	local alert = UI.frame(top, UDim2.new(1, 0, 0, 32), UDim2.new(), C.orange, 10)
	alert.LayoutOrder = 4
	UI.stroke(alert, C.ink, 2)
	alert.Visible = false
	UI.icon(alert, "bag", 22, C.white, C.orange, UDim2.new(0, 10, 0.5, 0)).AnchorPoint = Vector2.new(0, 0.5)
	local alertText = UI.outlined(alert, UDim2.new(1, -44, 1, 0), UDim2.fromOffset(38, 0), UI.Type.body)
	alertText.Text = "Mochila cheia! Vá vender"
	UI.fitText(alertText, 11)

	-- zona inferior-central: atalhos Subir / Voltar
	local up = UI.primaryButton(gui, UDim2.fromOffset(170, 48), UDim2.new(0.5, 0, 1, -150), C.green, function()
		Net.FireServer("GoUp")
	end)
	up.AnchorPoint = Vector2.new(0.5, 1)
	up.Text = "▲  Subir"
	up.TextSize = 22
	UI.fitText(up, 11)
	up.Visible = false
	-- só aparece longe do próprio terreno: perto dele, andar (e o Tênis) é que conta
	local home = UI.primaryButton(gui, UDim2.fromOffset(280, 48), UDim2.new(0.5, 0, 1, -150), C.aqua, function()
		Net.FireServer("GoHome")
	end)
	home.AnchorPoint = Vector2.new(0.5, 1)
	UI.attachIcon(home, "home", 24, C.white, C.aqua)
	home.Text = "Voltar à minha piscina"
	home.TextSize = 18
	UI.fitText(home, 11)
	home.Visible = false

	local plotIndex: number? = nil
	Net.OnClientEvent("PoolFull", function(data: any)
		plotIndex = data.plot
	end)
	task.spawn(function()
		while true do
			local character = Players.LocalPlayer.Character
			if plotIndex and character then
				local position = character:GetPivot().Position
				home.Visible = Layout.isAway(Game, plotIndex, position.X, position.Z)
				up.Visible = position.Y < -3 and not home.Visible
			end
			renderBoosts()
			task.wait(0.5)
		end
	end)

	-- no canto de baixo: se o progresso está sendo salvo, numa pílula escura
	-- própria (antes era texto branco solto sobre a grama, ilegível e cortado
	-- pelo botão Piscinas que vazava do menu)
	local statusPill = UI.frame(gui, UDim2.fromOffset(316, 30), UDim2.new(0, 12, 1, -42), C.ink, 15)
	statusPill.BackgroundTransparency = 0.35
	local statusDot = UI.frame(statusPill, UDim2.fromOffset(12, 12), UDim2.new(0, 12, 0.5, -6), C.green, 6)
	local status = UI.outlined(statusPill, UDim2.new(1, -40, 1, 0), UDim2.fromOffset(32, 0), 14)
	status.Font = UI.Body
	status.TextXAlignment = Enum.TextXAlignment.Left
	UI.fitText(status, 11)

	-- avisos: ícone por tipo de aviso, entrada deslizando de cima. A largura é medida
	-- pelo texto (o mais longo é "Gemas insuficientes — pegue itens raros e faça missões"),
	-- então nenhum aviso estoura o cartão.
	local TOAST_ICONS = { -- [tipo do aviso] = { ícone desenhado, cor } (sem anotação: tupla não aceita `{ string, Color3 }` aqui)
		Sold = { "coin", C.gold },
		Cleared = { "droplet", C.aqua },
		Rebirth = { "sparkle", C.purple },
		StatueDrop = { "statue", C.gold },
		StatueFused = { "statue", C.gold },
		StatuePlaced = { "statue", C.gold },
		StatueTaken = { "statue", C.gray },
		Cosmetic = { "star", C.pink },
		Team = { "paw", C.pink },
		Boost = { "bolt", C.purple },
		Daily = { "gem", C.aqua },
		Mission = { "gem", C.aqua },
		MissionDone = { "check", C.green },
		PetLevel = { "star", C.pink },
		ProductBought = { "gift", C.green },
		PassBought = { "crown", C.gold },
		NoCoins = { "coin", C.red },
		NoGems = { "gem", C.red },
	}
	local toast = UI.card(gui, UDim2.fromOffset(400, 46), UDim2.new(0.5, 0, 0, 200))
	toast.AnchorPoint = Vector2.new(0.5, 0)
	toast.Visible = false
	UI.fit(toast)
	local toastIcon = UI.frame(toast, UDim2.fromOffset(32, 32), UDim2.fromOffset(7, 7), C.aqua, 15)
	UI.stroke(toastIcon, C.ink, 2)
	local toastIconKind = "" -- vazio: o primeiro aviso sempre desenha o ícone
	local notice = UI.label(toast, UDim2.new(1, -52, 1, 0), UDim2.fromOffset(44, 0), 16, C.ink, UI.Title)
	notice.TextXAlignment = Enum.TextXAlignment.Left
	UI.fitText(notice, 11)
	local noticeId = 0
	local function say(message: string, kind: string?)
		noticeId += 1
		local id = noticeId
		local icon = TOAST_ICONS[kind or ""] or { "star", C.aqua }
		if icon[1] ~= toastIconKind then
			toastIconKind = icon[1]
			for _, child in toastIcon:GetChildren() do
				if child:IsA("Frame") then
					child:Destroy()
				end
			end
			UI.icon(toastIcon, icon[1], 22, C.white, icon[2], UDim2.fromScale(0.5, 0.5)).AnchorPoint = Vector2.new(0.5, 0.5)
		end
		toastIcon.BackgroundColor3 = icon[2]
		notice.Text = message
		-- largura pelo texto medido (ícone + padding + margem), dentro de 300..600px
		-- e de 86% da largura da tela
		local camera = workspace.CurrentCamera
		local maxWidth = 600
		if camera then
			maxWidth = math.min(600, camera.ViewportSize.X * 0.86)
		end
		local width = math.clamp(UI.measure(message, UI.Title, 16) + 64, 300, maxWidth)
		toast.Size = UDim2.fromOffset(width, 46)
		toast.Visible = true
		toast.Position = UDim2.new(0.5, 0, 0, 184)
		UI.tween(toast, 0.25, { Position = UDim2.new(0.5, 0, 0, 200) }, Enum.EasingStyle.Back)
		UI.pulse(toast)
		task.delay(3.5, function()
			if id == noticeId then
				toast.Visible = false
			end
		end)
	end

	local wasFull = false
	Net.OnClientEvent("State", function(s: any)
		Players.LocalPlayer:SetAttribute("Ready", true) -- a tela de carregamento espera por isto
		local theme = Rules.theme(s.phase)
		title.Text = string.format("Fase %d · %s", s.phase, theme.Name)
		setPool(1 - s.remaining / s.total, string.format("Faltam %s %s", Format.full(s.remaining), theme.Item))
		coins.Text = Format.compact(s.coins)
		gems.Text = Format.full(s.gems)
		if s.coins > lastCoins then
			UI.pulse(walletCard)
		end
		if s.gems > lastGems then
			UI.pulse(walletCard)
		end
		lastCoins, lastGems = s.coins, s.gems
		local capacity = s.stats.Backpack
		local full = s.carried >= capacity
		setBag(s.carried / capacity, string.format("%s / %s", Format.full(s.carried), Format.full(capacity)))
		if full and not wasFull then
			UI.pulse(alert)
		end
		alert.Visible = full
		wasFull = full
		local saving = s.saving
		status.Text = if s.test then "TESTE ∞ · " .. (if saving then "Salvando seu progresso" else "SEM SALVAR (jogo não publicado)")
			else (if saving then "Salvando seu progresso" else "SEM SALVAR (jogo não publicado)")
		status.TextColor3 = if saving then C.white else C.warning
		statusDot.BackgroundColor3 = if saving then C.green else C.warning
		if saving then
			UI.tween(statusDot, 0.6, { BackgroundTransparency = 0.4 })
			task.delay(0.6, function()
				if statusDot.Parent then
					UI.tween(statusDot, 0.6, { BackgroundTransparency = 0 })
				end
			end)
		end
		boosts, received = s.boosts, os.clock()
		renderBoosts()
	end)

	local texts: { [string]: (any) -> string } = {
		Sold = function(v)
			return "Vendido! +$ " .. Format.compact(v or 0)
		end,
		Cleared = function(v)
			return "Piscina limpa! Bônus de $ " .. Format.compact(v or 0)
		end,
		Rebirth = function(v)
			return "Rebirth " .. tostring(v) .. "!"
		end,
		StatueDrop = function(v)
			return string.format("Nova estátua: %s (%s)!", v.id, v.rarity)
		end,
		StatueFused = function(v)
			return string.format("Fusão! %s %s", v.id, v.rarity)
		end,
		StatuePlaced = function()
			return "Estátua colocada no pedestal!"
		end,
		StatueTaken = function()
			return "Estátua guardada no inventário"
		end,
		Cosmetic = function()
			return "Visual trocado!"
		end,
		Team = function()
			return "Time de pets atualizado!"
		end,
		Boost = function(v)
			return v .. " ativado!"
		end,
		Daily = function(v)
			return "Prêmio do dia: +" .. v .. " gemas"
		end,
		Mission = function(v)
			return "Missão paga: +" .. v .. " gemas"
		end,
		MissionDone = function()
			return "Missão concluída! Abra Missões"
		end,
		PetLevel = function()
			return "Seu pet subiu de nível!"
		end,
		ProductBought = function(v)
			return v .. " entregue! Obrigado"
		end,
		NeedVip = function()
			return "Visual exclusivo do passe VIP"
		end,
		PassBought = function()
			return "Passe ativado! Obrigado"
		end,
		PassPending = function()
			return "Compra não confirmada. Saia e entre de novo"
		end,
		NoCoins = function()
			return "Moedas insuficientes"
		end,
		NoGems = function()
			return "Gemas insuficientes — pegue itens raros e faça missões"
		end,
	}
	Net.OnClientEvent("Notice", function(kind: string, value: any)
		local text = texts[kind]
		if text then
			say(text(value), kind)
		end
	end)
end

return HudController
