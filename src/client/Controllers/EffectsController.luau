--!strict
-- Efeitos de comemoração: confete e números que sobem. Quase tudo só no próprio jogador;
-- o burst de limpar piscina aceita também outro jogador ou um ponto no mundo.

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local UI = require(script.Parent.Parent.Lib.UI)
local Game = require(ReplicatedStorage.Shared.Config.Game)
local Rules = require(ReplicatedStorage.Shared.Logic.Rules)
local Net = require(ReplicatedStorage.Shared.Net)
local Format = require(ReplicatedStorage.Shared.Util.NumberFormat)

local EffectsController = {}

-- Celular (só toque) fica com menos partículas, mesmo padrão do PoolController.
-- Efeitos longe da câmera também rodam reduzidos: nada em full detail por jogador distante.
local DETAILED = not (UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled)
local MOBILE_PARTICLE_SCALE = 0.4 -- fração de partículas mantida no celular
local FAR_DISTANCE = 80 -- além disso, efeitos de outros jogadores rodam reduzidos
local FAR_PARTICLE_SCALE = 0.4

-- Cor do brilho da estátua por raridade: v0.17.2 usa UI.Rarity, a tabela única
-- (a cópia divergente daqui foi apagada; Comum/Lendário mudam para o tom da raridade).
local RARITY_COLORS = UI.Rarity
-- Tremor leve de câmera para eventos grandes (limpar piscina, rebirth, fusão
-- lendária). Roda depois da câmera padrão (prioridade Camera + 1) e some sozinho:
-- cada quadro soma um deslocamento pequeno sobre o CFrame que o jogo já calculou.
local shakePower = 0
local shakeUntil = 0
local shakeBound = false
local function shake(power: number, seconds: number)
	shakePower = math.max(shakePower, power)
	shakeUntil = math.max(shakeUntil, os.clock() + seconds)
	if shakeBound then
		return
	end
	shakeBound = true
	RunService:BindToRenderStep("PoolShake", Enum.RenderPriority.Camera.Value + 1, function()
		local now = os.clock()
		if now >= shakeUntil then
			shakePower = 0
			RunService:UnbindFromRenderStep("PoolShake")
			shakeBound = false
			return
		end
		local camera = workspace.CurrentCamera
		if not camera then
			return
		end
		local k = shakePower * math.clamp((shakeUntil - now) / 0.4, 0, 1)
		local offset = Vector3.new(
			math.noise(now * 31, 0) * 0.5 * k,
			math.noise(0, now * 31) * 0.5 * k,
			0
		)
		camera.CFrame = camera.CFrame * CFrame.new(offset)
	end)
end

-- Clarão de tela cheia: mascara o teleporte seco de volta ao spawn (limpar piscina
-- e rebirth) e marca o momento da celebração. Some sozinho em 0,5 s.
local flashFrame: Frame? = nil
local function flash(color: Color3)
	if not flashFrame then
		local gui = Instance.new("ScreenGui")
		gui.Name = "Flash"
		gui.ResetOnSpawn = false
		gui.DisplayOrder = 9
		gui.IgnoreGuiInset = true
		gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
		flashFrame = Instance.new("Frame")
		flashFrame.Size = UDim2.fromScale(1, 1)
		flashFrame.BorderSizePixel = 0
		flashFrame.BackgroundTransparency = 1
		flashFrame.Parent = gui
	end
	local frame = flashFrame :: Frame
	frame.BackgroundColor3 = color
	frame.BackgroundTransparency = 0.55
	TweenService:Create(frame, TweenInfo.new(0.5, Enum.EasingStyle.Quad), { BackgroundTransparency = 1 }):Play()
end

local function root(): BasePart?
	local character = Players.LocalPlayer.Character
	return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

-- Âncora invisível para soltar partículas num ponto do mundo (efeito de outro jogador).
local function anchorAt(position: Vector3): BasePart
	local part = Instance.new("Part")
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = false
	part.Transparency = 1
	part.Size = Vector3.one
	part.CFrame = CFrame.new(position)
	part.Parent = workspace
	Debris:AddItem(part, 2)
	return part
end

-- Fração de partículas mantida para um efeito num ponto: celular e distância reduzem.
local function scaleFor(position: Vector3): number
	local scale = if DETAILED then 1 else MOBILE_PARTICLE_SCALE
	local camera = workspace.CurrentCamera
	if camera and (camera.CFrame.Position - position).Magnitude > FAR_DISTANCE then
		scale *= FAR_PARTICLE_SCALE
	end
	return scale
end

local function burstAt(color: Color3, amount: number, speed: number, position: Vector3?)
	local base = root()
	local anchor: Instance
	if position then
		anchor = anchorAt(position)
	else
		if not base then
			return
		end
		anchor = base
		position = base.Position
	end
	local scaled = math.max(1, math.floor(amount * scaleFor(position)))
	local emitter = Instance.new("ParticleEmitter")
	emitter.Enabled = false
	emitter.Color = ColorSequence.new(color, Color3.new(1, 1, 1))
	emitter.Size = NumberSequence.new(0.6, 0)
	emitter.Lifetime = NumberRange.new(0.6, 1.2)
	emitter.Speed = NumberRange.new(speed * 0.5, speed)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.Acceleration = Vector3.new(0, -20, 0)
	emitter.LightEmission = 0.6
	emitter.Parent = anchor
	emitter:Emit(scaled)
	Debris:AddItem(emitter, 2)
end

local function burst(color: Color3, amount: number, speed: number)
	burstAt(color, amount, speed, nil)
end

-- Posição do efeito de limpar piscina: jogador, ponto no mundo ou o próprio jogador.
local function clearPosition(playerOrPosition: Player | Vector3?): Vector3?
	if typeof(playerOrPosition) == "Vector3" then
		return playerOrPosition
	elseif typeof(playerOrPosition) == "Instance" and playerOrPosition:IsA("Player") then
		local character = playerOrPosition.Character
		local part = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		return part and part.Position
	end
	return nil
end

-- Piscina limpa: chuva de confete colorida no jogador (ou no ponto dado), clarão
-- que mascara o teleporte de volta ao spawn e tremor leve. O texto só aparece
-- para quem limpou a própria piscina.
function EffectsController.burstClear(playerOrPosition: Player | Vector3?)
	local position = clearPosition(playerOrPosition)
	for i = 0, 3 do
		task.delay(i * 0.25, burstAt, Color3.fromHSV(i / 4, 0.8, 1), 60, 35, position)
	end
	task.delay(0.9, burstAt, UI.Colors.gold, 50, 28, position)
	if playerOrPosition == nil or playerOrPosition == Players.LocalPlayer then
		flash(Color3.new(1, 1, 1))
		shake(0.5, 0.6)
		floating("FASE COMPLETA!", Color3.fromRGB(90, 220, 255))
	end
end

-- Estátua ganha: brilho na cor da raridade (Comum branco/verde, Raro azul, Épico roxo,
-- Lendário dourado) com um toque de ouro por cima. Lendário treme a câmera.
function EffectsController.burstStatue(rarity: string)
	local color = RARITY_COLORS[rarity] or RARITY_COLORS.Comum
	floating("ESTÁTUA " .. string.upper(rarity) .. "!", color)
	burst(color, 100, 32)
	burst(UI.Colors.gold, 40, 24)
	if rarity == "Lendário" then
		shake(0.6, 0.7)
	end
end

-- Fusão de pet: explosão dourada.
function EffectsController.burstFuse()
	floating("FUSÃO!", UI.Colors.gold)
	burst(UI.Colors.gold, 100, 32)
end

-- Medalha de tempo ganha: explosão dourada com tremor leve.
function EffectsController.burstMedal()
	floating("MEDALHA!", UI.Colors.gold)
	burst(UI.Colors.gold, 80, 30)
	shake(0.35, 0.5)
end

-- Item raro coletado (versão genérica, sem o tipo do raro): brilho verde-água.
function EffectsController.burstRare()
	floating("RARO!", Color3.fromRGB(60, 255, 200))
	burst(Color3.fromRGB(60, 255, 200), 40, 20)
end

local function floating(text: string, color: Color3)
	local base = root()
	if not base then
		return
	end
	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromOffset(240, 46)
	gui.StudsOffset = Vector3.new(0, 3, 0)
	gui.AlwaysOnTop = true
	gui.Adornee = base
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.FredokaOne
	label.TextScaled = true
	label.TextColor3 = color
	label.TextStrokeTransparency = 1 -- v0.17.2: sem contorno preto no texto flutuante
	label.Text = text
	label.Parent = gui
	-- o texto nasce pequeno e cresce (pop), no mesmo gesto dos modais (Back)
	local scale = Instance.new("UIScale")
	scale.Scale = 0.5
	scale.Parent = label
	TweenService:Create(scale, TweenInfo.new(0.25, Enum.EasingStyle.Back), { Scale = 1 }):Play()
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	TweenService:Create(gui, TweenInfo.new(1.2, Enum.EasingStyle.Quad), { StudsOffset = Vector3.new(0, 8, 0) }):Play()
	Debris:AddItem(gui, 1.3)
end

function EffectsController.Start()
	Net.OnClientEvent("Notice", function(kind: string, amount: any)
		local gold = UI.Colors.gold
		if kind == "Rare" then
			local rare = Rules.rareKind(amount.kind)
			local color = Color3.fromRGB(rare.Color[1], rare.Color[2], rare.Color[3])
			local prize = if amount.gems > 0 then "+" .. amount.gems .. " gema(s)" else "+$ " .. Format.compact(amount.coins)
			floating(rare.Name .. "! " .. prize, color)
			burst(color, 40, 20)
		elseif kind == "Hatched" then
			floating(string.format("%s (%s)!", amount.id, amount.rarity), Color3.fromRGB(255, 150, 220))
			burst(Color3.fromRGB(255, 150, 220), 80, 30)
		elseif kind == "StatueDrop" then
			-- o servidor manda { id, rarity, grade } ao limpar a piscina com drop
			local rarity = if type(amount) == "table" and type(amount.rarity) == "string" then amount.rarity else "Comum"
			EffectsController.burstStatue(rarity)
		elseif kind == "StatueFused" then
			EffectsController.burstFuse()
			if type(amount) == "table" and amount.rarity == "Lendário" then
				shake(0.6, 0.7)
			end
		elseif kind == "StatuePlaced" then
			-- o servidor manda a chave ("Id:Raridade:Grau") para pintar na cor certa
			local _, rarity = Rules.Statues.parse(if type(amount) == "string" then amount else "")
			local color = RARITY_COLORS[rarity] or RARITY_COLORS.Comum
			floating("ESTÁTUA NO PEDESTAL!", color)
			burst(color, 60, 24)
		elseif kind == "StatueTaken" then
			floating("ESTÁTUA GUARDADA", UI.Colors.gray)
			burst(UI.Colors.gray, 30, 16)
		elseif kind == "Fused" then
			EffectsController.burstFuse()
		elseif kind == "PetLevel" then
			floating("PET SUBIU DE NÍVEL!", Color3.fromRGB(255, 150, 220))
			burst(Color3.fromRGB(255, 150, 220), 60, 24)
		elseif kind == "MissionDone" then
			floating("MISSÃO CONCLUÍDA!", Color3.fromRGB(90, 220, 255))
			burst(Color3.fromRGB(90, 220, 255), 50, 24)
		elseif kind == "Boost" then
			floating(tostring(amount) .. " ATIVADO!", Color3.fromRGB(165, 90, 245))
			burst(Color3.fromRGB(165, 90, 245), 50, 24)
		elseif kind == "Medal" then
			-- o servidor avisa todo mundo; só quem ganhou vê o burst da medalha.
			-- Compara UserId (estável): DisplayName muda e não é igual ao Name.
			if type(amount) == "table" and amount.userId == Players.LocalPlayer.UserId then
				EffectsController.burstMedal()
			end
		elseif kind == "Daily" or kind == "Mission" then
			floating("+" .. amount .. " GEMAS", Color3.fromRGB(90, 220, 255))
			burst(Color3.fromRGB(90, 220, 255), 50, 24)
			task.delay(0.3, burst, Color3.fromRGB(90, 220, 255), 40, 20)
		elseif kind == "Sold" then
			floating("+$ " .. Format.compact(amount or 0), gold)
			burst(gold, 50, 20)
			task.delay(0.25, burst, gold, 30, 16)
		elseif kind == "Bought" then
			floating("MELHORIA COMPRADA!", Color3.fromRGB(80, 230, 120))
			burst(Color3.fromRGB(80, 230, 120), 50, 20)
		elseif kind == "Cleared" then
			EffectsController.burstClear()
		elseif kind == "Rebirth" then
			flash(Color3.fromRGB(230, 90, 255))
			shake(0.7, 0.8)
			floating("REBIRTH!", Color3.fromRGB(230, 90, 255))
			burst(Color3.fromRGB(230, 90, 255), 120, 40)
			task.delay(0.4, burst, UI.Colors.gold, 60, 30)
		end
	end)

	-- Início e fim de evento de competição: o servidor manda "Event" a cada segundo;
	-- só a virada vira comemoração, para não explodir confete sem parar.
	local wasRunning: boolean? = nil
	Net.OnClientEvent("Event", function(data: any)
		local running = data.running == true
		if wasRunning == nil then
			wasRunning = running
			return
		end
		if running == wasRunning then
			return
		end
		wasRunning = running
		if running then
			local name = "Evento"
			for _, e in Game.Competition.Events do
				if e.Id == data.id then
					name = e.Name
				end
			end
			floating("EVENTO: " .. string.upper(name) .. "!", Color3.fromRGB(255, 140, 35))
			burst(Color3.fromRGB(255, 140, 35), 70, 28)
			shake(0.3, 0.5)
		else
			floating("EVENTO TERMINOU!", UI.Colors.gray)
			burst(UI.Colors.gray, 40, 20)
		end
	end)
end

return EffectsController
