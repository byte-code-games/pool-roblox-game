--!strict
-- Modelos das estátuas (usados no mundo do jardim e nas telas). `key` é "Id:Raridade:Grau":
-- 0 normal, 1 dourada, 2 arco-íris. A cor da base é a da raridade; a forma é a do tipo.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Rules = require(ReplicatedStorage.Shared.Logic.Rules)
local Shapes = require(script.Parent.Shapes)
local PetModels = require(script.Parent.PetModels)

local UI = require(script.Parent.UI)

local StatueModels = {}

local GOLD = UI.Colors.gold -- dourado único (antes 255,195,35)

-- v0.17.2: raridade única — esta tabela é UI.Rarity (a cópia divergente foi apagada).
StatueModels.RarityColors = UI.Rarity

local WHITE = Color3.new(1, 1, 1)
local DARK = Color3.fromRGB(55, 60, 80)
local WOOD = Color3.fromRGB(170, 115, 68)

-- Cada estátua é montada em volta da origem, olhando para -Z. `s` é o tamanho.
type Build = (model: Model, s: number, color: Color3) -> BasePart

local function blob(model: Model, s: number, center: Vector3, size: Vector3, color: Color3, turn: CFrame?): Part
	return Shapes.oval(model, size * s, CFrame.new(center * s) * (turn or CFrame.identity), color)
end

local builders: { [string]: Build } = {
	Coletor = function(model, s, color)
		local body = Shapes.disc(model, 1.6 * s, 1.4 * s, CFrame.new(0, 0.7 * s, 0), color, Enum.Material.Metal)
		Shapes.peak(model, 1.8 * s, 1 * s, 1.8 * s, CFrame.new(0, 1.4 * s, 0), color)
		blob(model, s, Vector3.new(0, 2.9, 0), Vector3.one * 0.7, WHITE)
		return body
	end,

	Moeda = function(model, s, color)
		local top: BasePart? = nil
		for i = 0, 2 do
			top = Shapes.disc(model, 2 * s, 0.35 * s, CFrame.new(0, (0.18 + i * 0.38) * s, 0), GOLD, Enum.Material.Metal)
		end
		Shapes.disc(model, 1.2 * s, 0.3 * s, CFrame.new(0, 1.25 * s, 0), Color3.fromRGB(255, 240, 160), Enum.Material.Metal)
		return top :: BasePart
	end,

	Mochila = function(model, s, color)
		local body = blob(model, s, Vector3.new(0, 1.2, 0), Vector3.new(1.8, 2.2, 1.2), color)
		Shapes.block(model, Vector3.new(1.9, 0.9, 0.4) * s, CFrame.new(0, 1.9 * s, -0.6 * s), color:Lerp(DARK, 0.3))
		Shapes.block(model, Vector3.new(0.5, 1.4, 0.3) * s, CFrame.new(0, 1.2 * s, 0.7 * s), DARK)
		return body
	end,

	Alcance = function(model, s, color)
		local base = Shapes.disc(model, 2.4 * s, 0.3 * s, CFrame.new(0, 0.15 * s, 0), WHITE)
		Shapes.disc(model, 1.7 * s, 0.34 * s, CFrame.new(0, 0.17 * s, 0), Color3.fromRGB(230, 75, 70))
		Shapes.disc(model, 1 * s, 0.38 * s, CFrame.new(0, 0.19 * s, 0), WHITE)
		Shapes.disc(model, 0.45 * s, 0.42 * s, CFrame.new(0, 0.21 * s, 0), Color3.fromRGB(230, 75, 70))
		Shapes.peak(model, 0.5 * s, 1.2 * s, 0.5 * s, CFrame.new(0, 0.4 * s, 0), color)
		return base
	end,

	Sorte = function(model, s, color)
		local stem = Shapes.disc(model, 0.25 * s, 1.6 * s, CFrame.new(0, 0.8 * s, 0), Color3.fromRGB(65, 160, 70))
		for i = 0, 3 do
			local angle = i * math.rad(90)
			blob(model, s, Vector3.new(math.sin(angle) * 0.75, 1.9, math.cos(angle) * 0.75), Vector3.new(1.1, 1.3, 0.35), color)
		end
		Shapes.oval(model, Vector3.one * (0.9 * s), CFrame.new(0, 2 * s, 0), GOLD, Enum.Material.Metal)
		return stem
	end,

	Velocidade = function(model, s, color)
		Shapes.peak(model, 1 * s, 1.6 * s, 0.5 * s, CFrame.new(0.3 * s, 1.6 * s, 0), color, Enum.Material.Neon)
		Shapes.peak(model, 1 * s, 1.4 * s, 0.5 * s, CFrame.new(-0.3 * s, 0.7 * s, 0) * CFrame.Angles(0, 0, math.pi), color, Enum.Material.Neon)
		return Shapes.oval(model, Vector3.one * (0.6 * s), CFrame.new(0, 2.6 * s, 0), WHITE, Enum.Material.Neon)
	end,

	Tesouro = function(model, s, color)
		local body = Shapes.block(model, Vector3.new(2, 1.2, 1.4) * s, CFrame.new(0, 0.6 * s, 0), WOOD, Enum.Material.WoodPlanks)
		blob(model, s, Vector3.new(0, 1.4, 0), Vector3.new(2, 1, 1.4), WOOD:Lerp(WHITE, 0.2), Enum.Material.WoodPlanks)
		Shapes.block(model, Vector3.new(2.1, 0.25, 1.5) * s, CFrame.new(0, 1.15 * s, 0), GOLD, Enum.Material.Metal)
		Shapes.block(model, Vector3.new(0.4, 0.6, 0.2) * s, CFrame.new(0, 1 * s, -0.75 * s), GOLD, Enum.Material.Metal)
		return body
	end,

	Pet = function(model, s, color)
		local body = blob(model, s, Vector3.new(0, 0.9, 0), Vector3.new(1.6, 1.3, 0.6), color)
		for i = -1, 1 do
			blob(model, s, Vector3.new(i * 0.6, 1.85, 0), Vector3.new(0.55, 0.7, 0.5), color)
		end
		blob(model, s, Vector3.new(-0.9, 1.7, 0), Vector3.one * 0.5, color)
		return body
	end,
}

-- Nome para mostrar: "Coletor Lendário Dourado".
function StatueModels.title(key: string): string
	return Rules.Statues.title(key)
end

-- Pinta o arco-íris no instante `time` (chamar a cada quadro nos modelos de grau 2).
function StatueModels.rainbow(model: Model, time: number)
	local i = 0
	for _, piece in model:GetChildren() do
		if piece:IsA("BasePart") and piece.Name ~= "Ring" then
			i += 1
			piece.Color = Color3.fromHSV((time * 0.25 + i * 0.07) % 1, 0.75, 1)
		end
	end
end

-- `key` é "Id:Raridade:Grau". O anel da base leva a cor da raridade.
function StatueModels.create(key: string, parent: Instance): Model?
	local id, rarity, grade = Rules.Statues.parse(key)
	local definition = Rules.Statues.definition(id)
	local builder = builders[id]
	if not definition or not builder then
		return nil
	end
	local color = Color3.fromRGB(definition.Color[1], definition.Color[2], definition.Color[3])
	local model = Instance.new("Model")
	model.Name = key
	local ring = Shapes.disc(model, 2.6, 0.18, CFrame.new(0, 0.09, 0),
		StatueModels.RarityColors[rarity] or StatueModels.RarityColors["Comum"],
		if rarity == "Lendário" or rarity == "Épico" then Enum.Material.Neon else nil)
	ring.Name = "Ring"
	model.PrimaryPart = builder(model, 1, color)
	for _, piece in model:GetChildren() do
		if piece:IsA("BasePart") then
			piece.CastShadow = true
			if grade == 1 and piece ~= ring then
				piece.Color = GOLD:Lerp(piece.Color, 0.18)
				piece.Material = Enum.Material.Metal
			end
		end
	end
	if grade == 2 then
		StatueModels.rainbow(model, 0)
	end
	if grade > 0 and model.PrimaryPart then
		local sparkle = Instance.new("Sparkles")
		sparkle.SparkleColor = if grade == 1 then GOLD else Color3.fromRGB(190, 230, 255)
		sparkle.Parent = model.PrimaryPart
	end
	model.Parent = parent
	return model
end

-- Mostra um modelo qualquer dentro da interface (mesmo enquadramento de PetModels.viewport).
function StatueModels.viewport(parent: Instance, size: UDim2, position: UDim2): (ViewportFrame, (Model?) -> ())
	return PetModels.viewport(parent, size, position)
end

return StatueModels
