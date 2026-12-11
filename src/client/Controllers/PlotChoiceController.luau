--!strict
-- Menu de escolha de piscina (v0.17.0, ver D-049): o jogador nasce na praça central
-- sem lote e escolhe aqui qual piscina quer. O menu mostra os 8 lotes com livre/ocupado
-- e dono; ao escolher um livre, o servidor reivindica (claim atômico) e teleporta o
-- jogador. Se outro pegar o lote antes, o menu avisa e volta à escolha, sem travar.
-- Trocar de lote nunca é permitido (ver D-050): quem já tem lote só vê o menu e usa
-- os botões de teleporte ("Voltar ao centro" / "Voltar à minha piscina"). O menu pode
-- ser reaberto a qualquer momento pelo botão "Piscinas" do menu lateral.
-- Só usa as funções existentes de UI.luau, sem mudar nenhuma assinatura.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = require(ReplicatedStorage.Shared.Config.Game)
local Net = require(ReplicatedStorage.Shared.Net)
local UI = require(script.Parent.Parent.Lib.UI)

local PlotChoiceController = {}

local C = UI.Colors
local me = Players.LocalPlayer

local window = UI.modal("PlotChoice", "Escolha sua piscina", 640, 480, UI.Accent.Plots, "home")
local body = window.body

local status = UI.label(body, UDim2.new(1, 0, 0, 30), UDim2.new(), 16, C.ink, UI.Body)
status.Text = "Escolha uma piscina livre para começar."

local grid = UI.scroll(body, UDim2.new(1, 0, 0, 310), UDim2.fromOffset(0, 38), UDim2.fromOffset(272, 118))

local homeButton = UI.button(body, UDim2.new(0.5, -8, 0, 44), UDim2.new(0, 0, 1, -48), C.aqua, function()
	Net.FireServer("GoHome")
	window.close()
end)
homeButton.Text = "Voltar à minha piscina"
homeButton.TextSize = 18
UI.attachIcon(homeButton, "home", 22, C.white, C.aqua)

local plazaButton = UI.button(body, UDim2.new(0.5, -8, 0, 44), UDim2.new(0.5, 8, 1, -48), C.blue, function()
	Net.FireServer("GoPlaza")
	window.close()
end)
plazaButton.Text = "Voltar ao centro"
plazaButton.TextSize = 18
UI.attachIcon(plazaButton, "star", 22, C.white, C.blue)

-- Estado: lotes ocupados ({ [i] = userId }), progresso ({ [i] = { phase, fraction } }),
-- o lote do jogador (nil até ele ter um) e se há um pedido de claim no ar.
local plots: { [number]: number } = {}
local info: { [number]: { phase: number, fraction: number } } = {}
local myPlot: number? = nil
local pending = false

type Card = {
	frame: Frame,
	icon: Frame,
	title: TextLabel,
	state: TextLabel,
	owner: TextLabel,
	button: TextButton,
}

local cards: { Card } = {}

local function say(text: string, isError: boolean?)
	status.Text = text
	status.TextColor3 = if isError then C.red else C.ink
end

local function ownerName(userId: number): string
	local player = Players:GetPlayerByUserId(userId)
	return if player then player.DisplayName else "Jogador"
end

local function render()
	for i = 1, Game.Server.Plots do
		local card = cards[i]
		if not card then
			continue
		end
		local userId = plots[i]
		local mine = myPlot == i
		local occupied = userId ~= nil
		if mine then
			card.title.Text = string.format("PISCINA %d", i)
			card.state.Text = "Sua piscina"
			card.state.TextColor3 = C.green
			card.owner.Text = "Você mora aqui"
			card.button.Text = "SUA PISCINA"
			UI.setAfford(card.button, false, C.green)
			card.button.Active = false
		elseif occupied then
			local detail = info[i]
			card.title.Text = string.format("PISCINA %d", i)
			card.state.Text = "Ocupada"
			card.state.TextColor3 = C.red
			card.owner.Text = if detail
				then string.format("%s · Fase %d · %d%% limpa", ownerName(userId), detail.phase, math.floor((1 - detail.fraction) * 100))
				else ownerName(userId)
			card.button.Text = "OCUPADA"
			UI.setAfford(card.button, false, C.gray)
			card.button.Active = false
		else
			card.title.Text = string.format("PISCINA %d", i)
			card.state.Text = "Livre"
			card.state.TextColor3 = C.green
			card.owner.Text = if myPlot then "Você já tem uma piscina" else "Ninguém mora aqui ainda"
			if myPlot or pending then
				card.button.Text = "ESCOLHER"
				UI.setAfford(card.button, false, C.gray)
				card.button.Active = false
			else
				card.button.Text = "ESCOLHER"
				UI.setAfford(card.button, true, C.blue)
				card.button.Active = true
			end
		end
	end
	UI.setAfford(homeButton, myPlot ~= nil, C.aqua)
	homeButton.Active = myPlot ~= nil
	if myPlot then
		say(string.format("Sua piscina é a Nº %d. Visite a praça quando quiser e volte com o botão abaixo.", myPlot))
	elseif pending then
		say("Reservando sua piscina...")
	else
		say("Escolha uma piscina livre para começar.")
	end
end

for i = 1, Game.Server.Plots do
	local card = UI.frame(grid, UDim2.new(), UDim2.new(), C.card, 16)
	card.LayoutOrder = i
	local icon = UI.icon(card, "home", 40, C.blue, C.white, UDim2.fromOffset(10, 10))
	local title = UI.label(card, UDim2.new(1, -60, 0, 26), UDim2.fromOffset(58, 10), 20, C.ink, UI.Title)
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.Text = string.format("PISCINA %d", i)
	local state = UI.label(card, UDim2.new(1, -60, 0, 22), UDim2.fromOffset(58, 36), 15, C.muted, UI.Body)
	state.TextXAlignment = Enum.TextXAlignment.Left
	local owner = UI.label(card, UDim2.new(1, -20, 0, 20), UDim2.fromOffset(10, 62), 15, C.muted, UI.Body)
	owner.TextXAlignment = Enum.TextXAlignment.Left
	local button = UI.smallButton(card, UDim2.new(1, -20, 0, 34), UDim2.new(0, 10, 1, -44), C.blue, function()
		if pending or myPlot then
			return
		end
		pending = true
		UI.flash(button)
		Net.FireServer("ClaimPlot", i)
		render()
	end)
	button.Text = "ESCOLHER"
	button.TextSize = 16
	cards[i] = { frame = card, icon = icon, title = title, state = state, owner = owner, button = button }
end

local function parseList(list: any): { [number]: number }
	local out: { [number]: number } = {}
	if type(list) ~= "table" then
		return out
	end
	for _, entry in list do
		if type(entry) == "table" and type(entry.index) == "number" and type(entry.userId) == "number" then
			local index = math.floor(entry.index)
			if index >= 1 and index <= Game.Server.Plots then
				out[index] = entry.userId
			end
		end
	end
	return out
end

-- Servidor manda abrir (entrada sem lote salvo) ou atualiza a lista (claim/saída).
Net.OnClientEvent("OpenPlotChoice", function(list: any)
	plots = parseList(list)
	window.open()
	render()
end)

Net.OnClientEvent("PlotList", function(list: any)
	plots = parseList(list)
	if window.isOpen() then
		render()
	end
end)

-- Resumo ao vivo (fase e % limpa de cada piscina ocupada), o mesmo do placar.
Net.OnClientEvent("Pools", function(list: any)
	if type(list) ~= "table" then
		return
	end
	for _, entry in list do
		if type(entry) == "table" and type(entry.plot) == "number" then
			info[entry.plot] = { phase = entry.phase or 1, fraction = entry.fraction or 1 }
		end
	end
	if window.isOpen() then
		render()
	end
end)

Net.OnClientEvent("PoolFull", function(data: any)
	myPlot = if type(data) == "table" then data.plot else nil
	if window.isOpen() then
		render()
	end
end)

-- Resposta do claim: ok fecha o menu (o servidor já teleportou); "taken" volta à
-- escolha com o aviso; "owned" é só proteção (o botão já estava desabilitado).
Net.OnClientEvent("PlotClaimed", function(result: any)
	pending = false
	if type(result) == "table" and result.ok == true then
		myPlot = result.plot
		render()
		say(string.format("Piscina Nº %d é sua! Indo até ela...", result.plot))
		task.delay(0.8, function()
			window.close()
		end)
	elseif type(result) == "table" and result.reason == "taken" then
		say("Alguém escolheu essa piscina um segundo antes de você. Escolha outra.", true)
		render()
	else
		say("Você já tem uma piscina.", true)
		render()
	end
end)

-- Reabre o menu a qualquer momento (só para ver os lotes e teleportar, se já tem um).
UI.menuButton(7, "home", "Piscinas", C.blue, function()
	window.open()
	render()
end)

render()

return PlotChoiceController
