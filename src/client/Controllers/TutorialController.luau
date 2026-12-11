--!strict
-- Faixa de instruções do tutorial e uma seta (feixe) no chão apontando o próximo destino.
-- A seta para a área de venda continua aparecendo depois do tutorial sempre que a mochila enche.
--
-- v0.17.0: o texto do passo quebra em 2 linhas em tela estreita (antes só encolhia).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Game = require(ReplicatedStorage.Shared.Config.Game)
local Layout = require(ReplicatedStorage.Shared.Logic.Layout)
local Tutorial = require(ReplicatedStorage.Shared.Logic.Tutorial)
local Net = require(ReplicatedStorage.Shared.Net)
local UI = require(script.Parent.Parent.Lib.UI)

local TutorialController = {}

local localPlayer = Players.LocalPlayer

function TutorialController.Start()
	local gui = UI.screen("Tutorial", 2)

	local banner = UI.card(gui, UDim2.new(0.6, 0, 0, 52), UDim2.new(0.5, 0, 1, -90))
	banner.AnchorPoint = Vector2.new(0.5, 1)
	banner.Visible = false
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(560, 52)
	limit.Parent = banner
	banner.BackgroundColor3 = Color3.fromRGB(255, 244, 190)

	local label = UI.label(banner, UDim2.new(1, -146, 1, -12), UDim2.fromOffset(52, 6), 18, UI.Colors.ink, UI.Title)
	label.TextScaled = true
	label.TextWrapped = true -- em tela estreita o passo quebra em 2 linhas em vez de sumir
	local textLimit = Instance.new("UITextSizeConstraint")
	textLimit.MaxTextSize = UI.Type.subtitle
	textLimit.Parent = label

	-- número do passo, para o jogador saber onde está no tutorial
	local stepBadge = UI.frame(banner, UDim2.fromOffset(30, 30), UDim2.fromOffset(8, 11), UI.Colors.aqua, 15)
	UI.stroke(stepBadge, UI.Colors.ink, 2)
	local stepNumber = UI.outlined(stepBadge, UDim2.fromScale(1, 1), UDim2.new(), 18)

	local skip = UI.button(banner, UDim2.fromOffset(76, 34), UDim2.new(1, -8, 0.5, 0), UI.Colors.gray, function()
		Net.FireServer("SkipTutorial")
	end)
	skip.AnchorPoint = Vector2.new(1, 0.5)
	skip.TextSize = 16
	skip.Text = "Pular"

	local anchor = Instance.new("Part")
	anchor.Name = "GuideTarget"
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.Transparency = 1
	anchor.Size = Vector3.one
	anchor.Parent = workspace
	local finish = Instance.new("Attachment")
	finish.Parent = anchor
	local start = Instance.new("Attachment")

	local beam = Instance.new("Beam")
	beam.Attachment0 = start
	beam.Attachment1 = finish
	beam.Width0 = 0.4
	beam.Width1 = 1.2
	beam.FaceCamera = true
	beam.Color = ColorSequence.new(UI.Colors.gold)
	beam.Transparency = NumberSequence.new(0.4)
	beam.Enabled = false
	beam.Parent = anchor

	local plotIndex: number? = nil
	local step = Tutorial.DONE
	local full = false
	local lastStep = -1

	Net.OnClientEvent("PoolFull", function(data: any)
		plotIndex = data.plot
	end)

	Net.OnClientEvent("State", function(s: any)
		full = s.carried >= s.stats.Backpack
		local finished = step < Tutorial.DONE and s.tutorial >= Tutorial.DONE
		local bought = finished and step == #Tutorial.Texts and next(s.upgrades) ~= nil
		step = s.tutorial
		if step < Tutorial.DONE then
			banner.Visible = true
			skip.Visible = true
			label.Text = Tutorial.Texts[step]
			stepNumber.Text = tostring(step)
			if step ~= lastStep then
				lastStep = step
				-- entra deslizando de baixo, para o olho notar que o passo mudou
				banner.Position = UDim2.new(0.5, 0, 1, -40)
				UI.tween(banner, 0.3, { Position = UDim2.new(0.5, 0, 1, -90) }, Enum.EasingStyle.Back)
			end
		elseif bought then
			skip.Visible = false
			label.Text = "Muito bem! Limpe a piscina inteira para passar de fase"
			stepNumber.Text = "✓"
			task.delay(6, function()
				banner.Visible = false
			end)
		elseif finished then
			banner.Visible = false
		end
	end)

	RunService.Heartbeat:Connect(function()
		local character = localPlayer.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not root or not plotIndex then
			beam.Enabled = false
			return
		end
		if start.Parent ~= root then
			start.Position = Vector3.new(0, 2.5, 0) -- acima das bolinhas
			start.Parent = root
		end

		local plot = Layout.plot(Game, plotIndex)
		local x, z = root.Position.X, root.Position.Z
		local half = Game.Pool.Cells * Game.Pool.CellSize / 2
		local inPool = math.abs(x - plot.x) <= half and math.abs(z - plot.z) <= half
		local target: Vector3? = nil
		if full or step == 3 then
			if not Layout.onSellPad(Game, plotIndex, x, z) then
				target = Vector3.new(plot.sellX, 5, plot.sellZ)
			end
		elseif step <= 2 and not inPool then
			target = Vector3.new(plot.x, 6, plot.z)
		end

		beam.Enabled = target ~= nil
		if target then
			anchor.Position = target
		end
	end)
end

return TutorialController
