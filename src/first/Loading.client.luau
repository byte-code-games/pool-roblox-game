--!strict
-- Tela de carregamento animada. Roda antes de tudo (ReplicatedFirst), por isso não depende de nenhum
-- v0.17.2: mesmo sistema visual claro do jogo (#FAFCFF, dourado único 255,200,40, texto
-- escuro) — antes era a única tela escura (gradiente azul-marinho, título dourado sobre
-- escuro). Os valores abaixo espelham UI.Colors/UI.Type; este script não pode exigir
-- UI.luau porque roda antes da replicação.
-- outro módulo — nem de Config/Game.luau: o ReplicatedStorage pode ainda não ter replicado quando
-- este script roda, então o título é um texto fixo igual a Meta.Name (manter os dois sincronizados).
-- Some quando o jogo carregou e o primeiro estado chegou do servidor.
--
-- Progresso honesto: a barra não mede bytes nem etapas reais — ela só mostra o tempo mínimo de
-- exibição (anda até 85%) e depois avança devagar até 92% enquanto espera o perfil carregar.
-- O texto de status diz em que etapa está ("Carregando o jogo..." / "Carregando seu progresso...")
-- e, se passar do timeout, avisa que a conexão está lenta antes de entrar assim mesmo.

local Players = game:GetService("Players")
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local MINIMUM = 3.5 -- segundos na tela, para não piscar
local TIMEOUT = 25

local player = Players.LocalPlayer
local WHITE = Color3.new(1, 1, 1)
local PANEL = Color3.fromRGB(250, 252, 255) -- UI.Colors.panel
local CARD = Color3.fromRGB(228, 238, 255) -- UI.Colors.card
local INK = Color3.fromRGB(35, 42, 74) -- UI.Colors.ink
local GOLD = Color3.fromRGB(255, 200, 40) -- UI.Colors.gold (dourado único)
local TEXT_SECONDARY = Color3.fromRGB(84, 98, 140) -- UI.Colors.textSecondary
local LINE = Color3.fromRGB(205, 216, 240) -- UI.Colors.line
local BALLS = {
	Color3.fromRGB(255, 80, 80),
	Color3.fromRGB(255, 200, 40),
	Color3.fromRGB(70, 205, 95),
	Color3.fromRGB(60, 150, 255),
	Color3.fromRGB(180, 90, 255),
}
local TIPS = {
	"Ande na piscina: o sugador puxa sozinho",
	"Mochila cheia? Venda na barraca",
	"Limpe a piscina inteira para passar de fase",
	"Procure as gemas para abrir ovos de pets",
	"Suba a escada do toboágua e escorregue",
	"Limpe a piscina e ganhe uma estátua para o jardim",
	"3 estátuas iguais se fundem numa Dourada",
	"Rebirth reseta a fase, mas as estátuas ficam",
	"Quanto mais perto das bolinhas, mais forte o sugador",
	"Pets ajudam a coletar mesmo quando você está parado",
}

local gui = Instance.new("ScreenGui")
gui.Name = "Loading"
gui.IgnoreGuiInset = true
gui.ResetOnSpawn = false
gui.DisplayOrder = 100

local root = Instance.new("CanvasGroup")
root.Size = UDim2.fromScale(1, 1)
root.BackgroundColor3 = PANEL
root.BorderSizePixel = 0
root.Parent = gui

local gradient = Instance.new("UIGradient")
gradient.Rotation = 90
gradient.Color = ColorSequence.new(PANEL, CARD)
gradient.Parent = root

local function round(target: GuiObject)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = target
end

local function circle(parent: Instance, size: number, color: Color3, transparency: number): Frame
	local f = Instance.new("Frame")
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.Size = UDim2.fromOffset(size, size)
	f.BackgroundColor3 = color
	f.BackgroundTransparency = transparency
	f.BorderSizePixel = 0
	f.Parent = parent
	round(f)
	return f
end

-- bolinhas da piscina subindo ao fundo, com bolhas de água por cima
type Floating = { frame: Frame, x: number, speed: number, phase: number }
local rng = Random.new()
local floating: { Floating } = {}
for i = 1, 36 do
	local size = rng:NextInteger(26, 90)
	local ball = circle(root, size, BALLS[(i - 1) % #BALLS + 1], 0.15)
	local shine = circle(ball, math.floor(size * 0.24), WHITE, 0.3)
	shine.Position = UDim2.fromScale(0.34, 0.3)
	table.insert(floating, { frame = ball, x = rng:NextNumber(), speed = rng:NextNumber(0.05, 0.14), phase = rng:NextNumber() })
end
local bubbles: { Floating } = {}
for _ = 1, 12 do
	local size = rng:NextInteger(8, 26)
	local bubble = circle(root, size, WHITE, 0.55)
	local shine = circle(bubble, math.floor(size * 0.3), WHITE, 0.15)
	shine.Position = UDim2.fromScale(0.34, 0.3)
	table.insert(bubbles, { frame = bubble, x = rng:NextNumber(), speed = rng:NextNumber(0.15, 0.35), phase = rng:NextNumber() })
end

local function label(text: string, y: number, height: number, textSize: number, color: Color3, scaled: boolean?): TextLabel
	local t = Instance.new("TextLabel")
	t.AnchorPoint = Vector2.new(0.5, 0.5)
	t.Position = UDim2.fromScale(0.5, y)
	t.Size = UDim2.new(0.9, 0, 0, height)
	t.BackgroundTransparency = 1
	t.Font = Enum.Font.FredokaOne
	t.TextSize = textSize
	t.TextColor3 = color
	t.Text = text
	t.TextScaled = scaled == true
	t.Parent = root
	local stroke = Instance.new("UIStroke")
	stroke.Color = INK
	stroke.Thickness = 2
	stroke.Parent = t
	return t
end

local title = label("POOL CLEANING", 0.36, 130, 100, GOLD, true)
local pulse = Instance.new("UIScale")
pulse.Parent = title
label("TYCOON", 0.47, 70, 56, INK, true)

local track = Instance.new("Frame")
track.AnchorPoint = Vector2.new(0.5, 0.5)
track.Position = UDim2.fromScale(0.5, 0.68)
track.Size = UDim2.new(0.4, 0, 0, 18)
track.BackgroundColor3 = LINE
track.BorderSizePixel = 0
track.Parent = root
round(track)
local fill = Instance.new("Frame")
fill.Size = UDim2.fromScale(0.04, 1)
fill.BackgroundColor3 = GOLD
fill.BorderSizePixel = 0
fill.Parent = track
round(fill)

local status = label("Carregando o jogo...", 0.74, 28, 22, INK)
local hint = label("", 0.79, 24, 16, TEXT_SECONDARY)
local tip = label(TIPS[1], 0.9, 28, 18, TEXT_SECONDARY)
tip.TextWrapped = true

gui.Parent = player:WaitForChild("PlayerGui")
ReplicatedFirst:RemoveDefaultLoadingScreen()

local started = os.clock()
local animation = RunService.RenderStepped:Connect(function()
	local t = os.clock() - started
	for _, ball in floating do
		local rise = (ball.phase + t * ball.speed) % 1
		ball.frame.Position = UDim2.fromScale(ball.x + math.sin(t * 1.4 + ball.phase * 6) * 0.02, 1.1 - rise * 1.2)
	end
	for _, bubble in bubbles do
		local rise = (bubble.phase + t * bubble.speed) % 1
		bubble.frame.Position = UDim2.fromScale(bubble.x + math.sin(t * 2.2 + bubble.phase * 6) * 0.015, 1.1 - rise * 1.2)
	end
	pulse.Scale = 1 + math.sin(t * 3) * 0.04
	title.Rotation = math.sin(t * 2) * 2
	tip.Text = TIPS[math.floor(t / 2.2) % #TIPS + 1]
end)

local function ready(): boolean
	return game:IsLoaded() and player:GetAttribute("Ready") == true
end

local timedOut = false
while os.clock() - started < MINIMUM or (not ready() and os.clock() - started < TIMEOUT) do
	local elapsed = os.clock() - started
	if not game:IsLoaded() then
		status.Text = "Carregando o jogo..."
	elseif not ready() then
		status.Text = "Carregando seu progresso..."
	end
	-- até o tempo mínimo a barra anda até 85%; depois avança devagar até 92% enquanto espera
	-- o perfil — nunca finge 100% antes de estar pronto de verdade
	local progress
	if elapsed < MINIMUM then
		progress = elapsed / MINIMUM * 0.85
	else
		progress = 0.85 + math.min(0.07, (elapsed - MINIMUM) * 0.01)
	end
	fill.Size = UDim2.fromScale(math.max(0.04, progress), 1)
	task.wait(0.1)
end
timedOut = not ready()

if timedOut then
	status.Text = "Conexão lenta — entrando assim mesmo..."
	hint.Text = "Se o seu progresso não aparecer, saia e entre de novo no jogo."
else
	status.Text = "Pronto!"
end
TweenService:Create(fill, TweenInfo.new(0.4), { Size = UDim2.fromScale(1, 1) }):Play()
task.wait(0.5)
local fade = TweenService:Create(root, TweenInfo.new(0.6), { GroupTransparency = 1 })
fade:Play()
fade.Completed:Wait()
animation:Disconnect()
gui:Destroy()
