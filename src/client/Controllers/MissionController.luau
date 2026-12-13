--!strict
-- Prêmio diário e missões. Quem já passou do tutorial vê a janela ao entrar, se houver prêmio.
--
-- v0.17.0: título do diário e nomes de missão com fitText; botão de resgate com preço
-- que encolhe; caixas do diário com contorno mais forte no dia atual.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = require(ReplicatedStorage.Shared.Config.Game)
local Rules = require(ReplicatedStorage.Shared.Logic.Rules)
local Tutorial = require(ReplicatedStorage.Shared.Logic.Tutorial)
local Net = require(ReplicatedStorage.Shared.Net)
local Format = require(ReplicatedStorage.Shared.Util.NumberFormat)
local UI = require(script.Parent.Parent.Lib.UI)

local MissionController = {}

local C = UI.Colors

type Row = { name: TextLabel, bar: (number, string) -> (), claim: TextButton }

function MissionController.Start()
	local count = Game.Missions.Active
	local window = UI.modal("Missions", "Missões", 560, 76 + 178 + count * 82, UI.Accent.Missions, "gift")
	local notify = UI.menuButton(5, "gift", "Missões", C.pink, window.toggle)
	local body = window.body

	local daily = UI.frame(body, UDim2.new(1, 0, 0, 164), UDim2.new(), C.card, 16)
	UI.stroke(daily, C.line, 1.5)
	local dailyTitle = UI.label(daily, UDim2.new(1, -16, 0, 24), UDim2.fromOffset(8, 6), 18, C.ink, UI.Title)
	dailyTitle.Text = "Prêmio diário — volte todo dia para ganhar mais"
	UI.fitText(dailyTitle, 11)
	local days: { { frame: Frame, stroke: UIStroke } } = {}
	local total = #Game.Daily
	for i, gems in Game.Daily do
		local box = UI.frame(daily, UDim2.new(1 / total, -8, 0, 64), UDim2.new((i - 1) / total, 4, 0, 36), C.panel, 10)
		days[i] = { frame = box, stroke = UI.stroke(box, C.ink, 2) }
		UI.label(box, UDim2.new(1, 0, 0, 20), UDim2.fromOffset(0, 4), 13, C.muted).Text = "Dia " .. i
		UI.icon(box, "gem", 22, C.aqua, C.white, UDim2.new(0.5, 0, 0, 24)).AnchorPoint = Vector2.new(0.5, 0)
		UI.label(box, UDim2.new(1, 0, 0, 20), UDim2.fromOffset(0, 42), 16, C.ink, UI.Title).Text = tostring(gems)
	end
	local claimDaily: TextButton
	claimDaily = UI.primaryButton(daily, UDim2.new(1, -16, 0, 44), UDim2.fromOffset(8, 110), C.green, function()
		UI.pulse(daily)
		UI.flash(claimDaily)
		Net.FireServer("ClaimDaily")
	end)
	claimDaily.TextSize = 18
	UI.fitText(claimDaily, 11)
	UI.attachIcon(claimDaily, "gem", 22, C.white, C.green)

	local rows: { Row } = {}
	for i = 1, count do
		local row = UI.frame(body, UDim2.new(1, 0, 0, 74), UDim2.fromOffset(0, 178 + (i - 1) * 82), C.card, 14)
		UI.stroke(row, C.line, 1.5)
		local name = UI.label(row, UDim2.new(1, -162, 0, 24), UDim2.fromOffset(12, 10), 18, C.ink, UI.Title)
		name.TextXAlignment = Enum.TextXAlignment.Left
		UI.fitText(name, 11)
		local bar = UI.bar(row, UDim2.new(1, -168, 0, 22), UDim2.fromOffset(12, 42), C.pink, "check")
		local claim: TextButton
		claim = UI.primaryButton(row, UDim2.fromOffset(132, 48), UDim2.new(1, -142, 0, 13), C.gray, function()
			UI.pulse(row)
			UI.flash(claim)
			Net.FireServer("ClaimMission", i)
		end)
		claim.TextSize = 18
		UI.fitText(claim, 11)
		UI.attachIcon(claim, "gem", 20, C.white, C.green)
		rows[i] = { name = name, bar = bar, claim = claim }
	end

	local first = true
	local wasReady = false
	Net.OnClientEvent("State", function(s: any)
		local ready = s.dailyReady
		local day = (math.max(s.dailyDay, 1) - 1) % total + 1
		for i, box in days do
			local taken = i < day or (i == day and not ready)
			box.frame.BackgroundColor3 = if taken then Color3.fromRGB(190, 240, 180) elseif i == day then C.gold else C.panel
			box.stroke.Thickness = if i == day then UI.Stroke.modal else UI.Stroke.regular
		end
		claimDaily.Text = if ready then "Pegar prêmio de hoje" else "Volte amanhã"
		UI.setAfford(claimDaily, ready, C.green)
		if ready and not wasReady then
			UI.pulse(days[day].frame)
		end
		wasReady = ready

		local claimable = ready
		for i, row in rows do
			local mission = s.missions[i]
			if mission then
				local def = Rules.Meta.missionDef(mission.kind)
				local done = mission.progress >= mission.goal
				row.name.Text = string.format(def.Name, Format.full(mission.goal))
				row.bar(mission.progress / mission.goal, string.format("%s / %s", Format.full(mission.progress), Format.full(mission.goal)))
				row.claim.Text = (if done then "Pegar " else "") .. tostring(def.Gems)
				UI.setAfford(row.claim, done, C.green)
				claimable = claimable or done
			end
		end
		notify(claimable)

		-- só na entrada: nunca pula na frente de quem está jogando
		if first and ready and s.tutorial >= Tutorial.DONE then
			task.delay(5, window.open) -- depois da tela de carregamento
		end
		first = false
	end)
end

return MissionController
