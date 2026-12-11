--!strict
-- Itens raros brilhando acima da própria piscina. Quem decide se foi pego é o servidor.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Game = require(ReplicatedStorage.Shared.Config.Game)
local Layout = require(ReplicatedStorage.Shared.Logic.Layout)
local PoolRules = require(ReplicatedStorage.Shared.Logic.PoolRules)
local Rules = require(ReplicatedStorage.Shared.Logic.Rules)
local Net = require(ReplicatedStorage.Shared.Net)
local Shapes = require(script.Parent.Parent.Lib.Shapes)
local Pool = require(script.Parent.PoolController)

local RareController = {}

local HOVER = 1.8

function RareController.Start()
	local folder = Instance.new("Folder")
	folder.Name = "Rares"
	folder.Parent = workspace

	-- grade só para converter célula em posição; acompanha a fase atual (tamanho e formato)
	local grid = PoolRules.new(Game.Pool.Cells, Game.Pool.CellSize, 0)
	local plotIndex: number? = nil
	local rares: { any } = {}
	local parts: { [string]: BasePart } = {} -- chave = célula:tipo

	local function chest(position: Vector3, gold: Color3): Part
		local wood = Color3.fromRGB(140, 85, 40)
		local at = CFrame.new(position)
		local body = Shapes.block(folder, Vector3.new(2, 1, 1.3), at, wood, Enum.Material.Wood)
		-- tampa arredondada (cilindro deitado ao longo de X)
		Shapes.disc(body, 1.3, 2, at * CFrame.new(0, 0.5, 0) * CFrame.Angles(0, 0, math.rad(90)), wood, Enum.Material.Wood)
		for _, x in { -0.7, 0.7 } do
			Shapes.block(body, Vector3.new(0.22, 1.04, 1.36), at * CFrame.new(x, 0, 0), gold, Enum.Material.Metal)
			Shapes.disc(body, 1.37, 0.22, at * CFrame.new(x, 0.5, 0) * CFrame.Angles(0, 0, math.rad(90)), gold, Enum.Material.Metal)
		end
		Shapes.block(body, Vector3.new(2.04, 0.14, 1.34), at * CFrame.new(0, 0.5, 0), gold, Enum.Material.Metal)
		Shapes.block(body, Vector3.new(0.36, 0.42, 0.1), at * CFrame.new(0, 0.34, -0.68), gold, Enum.Material.Metal)
		Shapes.ball(body, 0.12, at * CFrame.new(0, 0.36, -0.74), Color3.fromRGB(30, 20, 10))
		return body
	end

	local function create(kindId: string, position: Vector3): BasePart
		local kind = Rules.rareKind(kindId)
		local color = Color3.fromRGB(kind.Color[1], kind.Color[2], kind.Color[3])
		-- a peça principal é o centro de giro; os detalhes são filhos dela
		local part: Part
		if kindId == "Chest" then
			part = chest(position, color)
		else
			local width = if kindId == "Diamond" then 1.9 else 1.35
			part = Shapes.ball(folder, 0.3, CFrame.new(position), color)
			part.Transparency = 1
			Shapes.gem(part, width, CFrame.new(position), color, Enum.Material.Glass)
			-- sem Neon grande nem luz própria: o brilho do Roblox virava um clarão que escondia a piscina
			Shapes.ball(part, width * 0.22, CFrame.new(position), color:Lerp(Color3.new(1, 1, 1), 0.5), Enum.Material.Neon)
		end

		local sparkles = Instance.new("Sparkles")
		sparkles.SparkleColor = color
		sparkles.Parent = part

		local gui = Instance.new("BillboardGui")
		gui.Size = UDim2.fromOffset(80, 18)
		gui.StudsOffsetWorldSpace = Vector3.new(0, 2.2, 0)
		gui.AlwaysOnTop = true
		gui.MaxDistance = 45 -- o nome só aparece de perto
		gui.Parent = part
		local label = Instance.new("TextLabel")
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundTransparency = 1
		label.Font = Enum.Font.FredokaOne
		label.TextScaled = true
		label.TextColor3 = color
		label.TextStrokeTransparency = 1 -- v0.17.2: sem contorno preto
		label.Text = kind.Name
		label.Parent = gui

		part.Parent = folder
		return part
	end

	local function sync()
		if not plotIndex then
			return
		end
		local plot = Layout.plot(Game, plotIndex)
		local wanted: { [string]: boolean } = {}
		for _, rare in rares do
			local key = rare.cell .. ":" .. rare.kind
			wanted[key] = true
			if not parts[key] then
				local x, z = PoolRules.cellCenter(grid, rare.cell)
				parts[key] = create(rare.kind, Vector3.new(plot.x + x, Pool.SurfaceY(rare.cell) + HOVER, plot.z + z))
			end
		end
		for key, part in parts do
			if not wanted[key] then
				part:Destroy()
				parts[key] = nil
			end
		end
	end

	Net.OnClientEvent("PoolFull", function(data: any)
		plotIndex = data.plot
		grid = PoolRules.new(data.gridSize or Game.Pool.Cells, Game.Pool.CellSize, 0, data.shape or "Quadrada")
		sync()
	end)
	Net.OnClientEvent("State", function(s: any)
		rares = s.rares
		sync()
	end)

	RunService.Heartbeat:Connect(function()
		local turn = CFrame.Angles(0, os.clock() * 1.6, 0)
		for key, part in parts do
			-- o raro fica pousado em cima da coluna, descendo junto com o poço
			local cell = tonumber(string.match(key, "^%d+")) or 1
			local y = Pool.SurfaceY(cell) + HOVER
			local position = part.Position
			local height = position.Y + (y - position.Y) * 0.1
			part:PivotTo(CFrame.new(position.X, height, position.Z) * turn) -- leva os filhos junto
		end
	end)
end

return RareController
