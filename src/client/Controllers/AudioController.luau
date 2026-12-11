--!strict
-- Música de fundo, efeitos a partir do que o servidor avisa e a janela de ajustes de som.
-- Os volumes (0 a 10) vêm do perfil na entrada e são mandados de volta quando o jogador muda.

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")

local Audio = require(ReplicatedStorage.Shared.Config.Audio)
local Net = require(ReplicatedStorage.Shared.Net)
local UI = require(script.Parent.Parent.Lib.UI)

local AudioController = {}

local volumes = { music = 5, sfx = 8 }
local music = Instance.new("Sound")

-- Loop de sucção: um Sound contínuo cujo pitch/volume seguem a taxa de coleta do próprio
-- jogador. A taxa é estimada pelos PoolDelta recebidos (cada um é uma pegada do servidor) e
-- decai sozinha quando a coleta para; o som só toca enquanto o atributo "Sucking" está ligado.
local suctionSound: Sound? = nil
local suctionRate = 0 -- pegadas por segundo (suavizado)
-- Teto em regime permanente: com +1 por pegada e decaimento x0.75 a cada 0.1s, 5 pegadas/s
-- (uma por tick do servidor) estabilizam a taxa em 1.5; é esse valor que dá força máxima.
local SUCTION_MAX_RATE = 1.5
-- Fade do loop de sucção: o volume atual aproxima do alvo a cada update (10x/s) em vez de
-- ligar/cortar seco — sobe em ~0.3s e desce em ~0.5s.
local suctionVol = 0 -- fator de volume atual, 0..1 (suavizado)
local suctionFallback = false -- true quando o aspirador não carregou e o pop assumiu
local suctionCreatedAt = 0 -- os.clock() de quando o Sound atual foi criado
local SUCTION_LOAD_TIMEOUT = 5 -- segundos para o aspirador carregar antes do fallback

local function applyMusic()
	music.Volume = Audio.Music.Volume * volumes.music / 10
end

local function updateSuction()
	local cue = Audio.Cues.Suction
	if not cue then
		return
	end
	-- Proximidade (0..1) que o servidor manda em "VacuumNear": o som liga quando o jogador
	-- CHEGA PERTO das bolinhas, antes de sugar a primeira. A taxa de coleta (PoolDelta)
	-- continua valendo quando já está sugando de fato.
	local near = Players.LocalPlayer:GetAttribute("VacuumNear")
	near = if type(near) == "number" then math.clamp(near, 0, 1) else 0
	local sucking = Players.LocalPlayer:GetAttribute("Sucking") == true
	local rateStrength = math.clamp(suctionRate / SUCTION_MAX_RATE, 0, 1)
	local force = math.max(near, if sucking then rateStrength else 0)
	local active = (sucking or near > 0.05) and volumes.sfx > 0
	-- Alvo de volume: sugando, 30%..100% conforme a força; só perto, sem sugar ainda,
	-- no máximo 40% — um aspirador em marcha lenta. Pitch perto de 1 (0.9..1.15), porque
	-- o Suction agora é um loop longo de aspirador, não o pop antigo.
	local target = 0
	if active then
		target = if sucking then 0.3 + 0.7 * force else 0.4 * near
	end
	-- Fade suave em direção ao alvo (10 updates/s: sobe em ~0.3s, desce em ~0.5s).
	local step = if target > suctionVol then 0.1 / 0.3 else 0.1 / 0.5
	suctionVol = math.clamp(suctionVol + math.clamp(target - suctionVol, -step, step), 0, 1)
	if suctionVol <= 0.01 then
		if suctionSound then
			suctionSound:Stop()
		end
		return
	end
	-- Fallback: se o aspirador não carregou em ~5s de tentativa, troca pelo pop antigo
	-- (SuctionFallback) em loop. Nunca tocam dois sons ao mesmo tempo: o Sound atual é
	-- destruído antes de criar o do fallback. A checagem usa IsLoaded, como o playlist()
	-- já faz com a música.
	if suctionSound and not suctionFallback and suctionCreatedAt > 0
		and os.clock() - suctionCreatedAt > SUCTION_LOAD_TIMEOUT and not suctionSound.IsLoaded then
		suctionSound:Destroy()
		suctionSound = nil
		suctionFallback = true
	end
	if not suctionSound then
		local useCue = if suctionFallback then Audio.Cues.SuctionFallback or cue else cue
		local sound = Instance.new("Sound")
		sound.Name = "Suction"
		sound.SoundId = useCue.Id
		sound.Looped = true
		sound.Parent = SoundService
		suctionSound = sound
		suctionCreatedAt = os.clock()
	end
	local useCue = if suctionFallback then Audio.Cues.SuctionFallback or cue else cue
	suctionSound.PlaybackSpeed = 0.9 + 0.25 * force
	suctionSound.Volume = useCue.Volume * suctionVol * volumes.sfx / 8 -- 8 é o padrão
	if not suctionSound.IsPlaying then
		suctionSound:Play()
	end
end

local function play(name: string, pitch: number?)
	local cue = Audio.Cues[name]
	if volumes.sfx <= 0 or not cue or cue.Loop then -- loops são gerenciados à parte
		return
	end
	for i, note in cue.Notes do
		task.delay((i - 1) * cue.Gap, function()
			local sound = Instance.new("Sound")
			sound.SoundId = cue.Id
			sound.Volume = cue.Volume * volumes.sfx / 8 -- 8 é o padrão
			sound.PlaybackSpeed = note * (pitch or 1)
			sound.Parent = SoundService
			sound:Play()
			Debris:AddItem(sound, 4)
		end)
	end
end

-- Toca as músicas em sequência; se uma não carregar, passa para a próxima.
local function playlist()
	music.Name = "Music"
	music.Parent = SoundService
	applyMusic()
	local index = 0
	while #Audio.Music.Tracks > 0 do
		index = index % #Audio.Music.Tracks + 1
		music.SoundId = Audio.Music.Tracks[index]
		music.TimePosition = 0
		music:Play()
		local waited = 0
		while not music.IsLoaded and waited < 15 do
			waited += task.wait(0.5)
		end
		if music.IsLoaded then
			music.Ended:Wait()
		end
		task.wait(1)
	end
end

local function settingsWindow(): () -> ()
	local C = UI.Colors
	local window = UI.modal("Settings", "Som", 440, 320, UI.Accent.Audio, "gear")
	UI.menuButton(6, "gear", "Som", UI.Accent.Audio, window.toggle)

	local redraws: { () -> () } = {}
	local function render()
		for _, redraw in redraws do
			redraw()
		end
	end

	local function row(y: number, key: "music" | "sfx", iconKind: string, caption: string)
		local card = UI.frame(window.body, UDim2.new(1, 0, 0, 72), UDim2.fromOffset(0, y))
		UI.stroke(card, C.line, 1.5)
		UI.badge(card, 44, UDim2.fromOffset(12, 14), if key == "music" then C.purple else C.aqua, iconKind)
		local name = UI.label(card, UDim2.fromOffset(200, 24), UDim2.fromOffset(64, 10), 18, C.ink, UI.Title)
		name.TextXAlignment = Enum.TextXAlignment.Left
		name.Text = caption
		UI.fitText(name, 11)

		local last = if key == "music" then 5 else 8 -- volume para onde volta ao religar
		local toggle: TextButton
		local segments: { TextButton } = {}
		local function set(value: number)
			volumes[key] = value
			if value > 0 then
				last = value
			end
			applyMusic()
			render()
			Net.FireServer("SetSettings", volumes.music, volumes.sfx)
		end
		toggle = UI.button(card, UDim2.fromOffset(104, 28), UDim2.new(1, -116, 0, 8), C.green, function()
			set(if volumes[key] > 0 then 0 else last)
		end)
		toggle.TextSize = 14
		UI.fitText(toggle, 11)
		for i = 1, 10 do
			-- 10 segmentos de 33px com 4px de vão, dentro do cartão (largura útil 368px)
			local segment = UI.button(card, UDim2.fromOffset(33, 20), UDim2.fromOffset(12 + (i - 1) * 37, 42), C.gray, function()
				set(i)
			end)
			segments[i] = segment
		end
		table.insert(redraws, function()
			local value = volumes[key]
			toggle.Text = if value > 0 then "Ligado" else "Desligado"
			-- v0.17.2: estado por UI.setStateColor (antes BackgroundColor3 direto);
			-- o toggle nunca é "desabilitado", por isso não usa UI.setAfford
			UI.setStateColor(toggle, if value > 0 then C.green else C.red)
			for i, segment in segments do
				UI.setStateColor(segment, if i <= value then C.aqua else C.gray)
			end
		end)
	end

	row(0, "music", "music", "Música")
	row(80, "sfx", "sparkle", "Efeitos")
	local note = UI.label(window.body, UDim2.new(1, 0, 0, 22), UDim2.fromOffset(0, 162), 13, C.muted)
	note.Text = "Os volumes são salvos no seu perfil."
	UI.fitText(note, 11)
	render()
	return render
end

function AudioController.Start()
	local render = settingsWindow()
	task.spawn(playlist)

	local lastPop = 0
	Net.OnClientEvent("PoolDelta", function(_, fromPets: boolean)
		local now = os.clock()
		if not fromPets then
			suctionRate += 1 -- cada PoolDelta próprio é uma pegada: alimenta o loop de sucção
		end
		if not fromPets and now - lastPop >= Audio.CollectInterval then
			lastPop = now
			play("Collect", 0.9 + math.random() * 0.35)
		end
	end)

	-- Decai a taxa estimada e reavalia o loop de sucção 10x por segundo.
	task.spawn(function()
		while true do
			task.wait(0.1)
			suctionRate *= 0.75
			updateSuction()
		end
	end)
	Players.LocalPlayer:GetAttributeChangedSignal("Sucking"):Connect(updateSuction)
	Players.LocalPlayer:GetAttributeChangedSignal("VacuumNear"):Connect(updateSuction)

	local wasFull = false
	local loaded = false
	Net.OnClientEvent("State", function(s: any)
		if not loaded then -- só na entrada: depois quem manda é a janela de ajustes
			loaded = true
			volumes.music, volumes.sfx = s.music, s.sfx
			applyMusic()
			render()
		end
		local full = s.carried >= s.stats.Backpack
		if full and not wasFull then
			play("Full")
		end
		wasFull = full
	end)

	Net.OnClientEvent("Notice", function(kind: string)
		play(kind)
	end)
end

return AudioController
