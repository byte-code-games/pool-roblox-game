--!strict
-- Modelos dos pets (usados no mundo e nas telas). `key` é "Id:grau": 0 normal, 1 dourado, 2 arco-íris.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = require(ReplicatedStorage.Shared.Config.Game)
local Rules = require(ReplicatedStorage.Shared.Logic.Rules)
local Shapes = require(script.Parent.Shapes)

local UI = require(script.Parent.UI)

local PetModels = {}

local SIZES: { [string]: number } = { Comum = 1.4, Raro = 1.7, ["Épico"] = 2, ["Lendário"] = 2.4 }
local GOLD = UI.Colors.gold -- dourado único (antes 255,195,35)

-- v0.17.2: raridade única — esta tabela é UI.Rarity (a cópia divergente foi apagada).
PetModels.RarityColors = UI.Rarity

local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.fromRGB(28, 24, 38)
local BLUSH = Color3.fromRGB(255, 120, 150)
local ORANGE = Color3.fromRGB(255, 140, 25)

-- Cada bicho é montado em volta de `body`, perto da origem, olhando para -Z. `s` é o tamanho.
type Build = (model: Model, s: number, color: Color3) -> BasePart

-- Peça de uma elipse: centro e tamanho, tudo em múltiplos de `s`.
local function blob(model: Model, s: number, center: Vector3, size: Vector3, color: Color3, turn: CFrame?): Part
	return Shapes.oval(model, size * s, CFrame.new(center * s) * (turn or CFrame.identity), color)
end

-- Ponto e direção "para fora" na superfície de uma elipse, olhando do centro na direção `dir`.
local function surface(center: Vector3, size: Vector3, dir: Vector3): (Vector3, Vector3)
	local r = size / 2
	local t = 1 / math.sqrt((dir.X / r.X) ^ 2 + (dir.Y / r.Y) ^ 2 + (dir.Z / r.Z) ^ 2)
	local point = dir * t
	local normal = Vector3.new(point.X / r.X ^ 2, point.Y / r.Y ^ 2, point.Z / r.Z ^ 2).Unit
	return center + point, normal
end

-- Mancha achatada colada na superfície (olho, bochecha, barriga...). Retorna o referencial dela:
-- o -Z aponta para fora.
local function mark(model: Model, s: number, center: Vector3, size: Vector3, dir: Vector3, width: number, height: number, color: Color3, name: string?, relief: number?): CFrame
	local point, normal = surface(center, size, dir)
	local frame = CFrame.lookAt(point * s, (point + normal) * s)
	local piece = Shapes.oval(model, Vector3.new(width, height, math.min(width, height) * (relief or 0.45)) * s, frame, color)
	if name then
		piece.Name = name
	end
	return frame
end

-- Olhos grandes e brilhantes, com dois reflexos, e bochechas.
local function face(model: Model, s: number, center: Vector3, size: Vector3, x: number, y: number, eye: number, blush: boolean?)
	for _, side in { -1, 1 } do
		local frame = mark(model, s, center, size, Vector3.new(side * x, y, -1), eye, eye * 1.28, BLACK, "Face")
		local out = -eye * 0.27 * s
		local big = Shapes.ball(model, eye * 0.42 * s, frame * CFrame.new(-eye * 0.14 * s, eye * 0.25 * s, out), WHITE)
		big.Name = "Face"
		local small = Shapes.ball(model, eye * 0.2 * s, frame * CFrame.new(eye * 0.2 * s, -eye * 0.28 * s, out), WHITE)
		small.Name = "Face"
		if blush ~= false then
			mark(model, s, center, size, Vector3.new(side * (x + 0.26), y - 0.27, -1), eye * 0.95, eye * 0.52, BLUSH, "Face")
		end
	end
end

-- Sorriso feito de três pontinhos alongados.
local function smile(model: Model, s: number, center: Vector3, size: Vector3, y: number, width: number)
	mark(model, s, center, size, Vector3.new(0, y, -1), width, width * 0.34, BLACK, "Face")
	for _, side in { -1, 1 } do
		mark(model, s, center, size, Vector3.new(side * width * 1.05, y + width * 0.4, -1), width * 0.42, width * 0.42, BLACK, "Face")
	end
end

-- Corrente de bolinhas que vão afinando (tentáculos, rabos, chifres).
local function chain(model: Model, s: number, from: Vector3, step: Vector3, bend: Vector3, count: number, first: number, last: number, color: Color3): Vector3
	local at = from
	local move = step
	for i = 0, count - 1 do
		local d = first + (last - first) * (i / math.max(1, count - 1))
		Shapes.ball(model, d * s, CFrame.new(at * s), color)
		at += move
		move += bend
	end
	return at
end

local builders: { [string]: Build } = {
	Patinho = function(model, s, color)
		local light = color:Lerp(WHITE, 0.45)
		local bodyAt, bodySize = Vector3.new(0, -0.3, 0.1), Vector3.new(0.92, 0.72, 1.02)
		local headAt, headSize = Vector3.new(0, 0.3, -0.08), Vector3.new(1, 0.94, 0.96)
		local body = blob(model, s, bodyAt, bodySize, color)
		blob(model, s, headAt, headSize, color)
		mark(model, s, bodyAt, bodySize, Vector3.new(0, -0.1, -1), 0.5, 0.36, light, nil, 0.12)
		face(model, s, headAt, headSize, 0.42, 0.16, 0.17)
		blob(model, s, Vector3.new(0, 0.18, -0.56), Vector3.new(0.4, 0.15, 0.28), ORANGE)
		blob(model, s, Vector3.new(0, 0.09, -0.52), Vector3.new(0.3, 0.1, 0.2), ORANGE:Lerp(BLACK, 0.18))
		for i, tilt in { -0.5, 0, 0.5 } do
			blob(model, s, Vector3.new((i - 2) * 0.09, 0.83 - math.abs(i - 2) * 0.04, -0.06), Vector3.new(0.09, 0.26, 0.09), color, CFrame.Angles(0, 0, -tilt))
		end
		for _, side in { -1, 1 } do
			blob(model, s, Vector3.new(side * 0.47, -0.26, 0.14), Vector3.new(0.18, 0.4, 0.58), color:Lerp(ORANGE, 0.25), CFrame.Angles(0.35, side * 0.12, side * 0.2))
			blob(model, s, Vector3.new(side * 0.22, -0.68, -0.2), Vector3.new(0.28, 0.12, 0.38), ORANGE)
		end
		blob(model, s, Vector3.new(0, -0.1, 0.62), Vector3.new(0.34, 0.2, 0.42), color, CFrame.Angles(-0.7, 0, 0))
		return body
	end,

	Peixinho = function(model, s, color)
		local at, size = Vector3.zero, Vector3.new(0.94, 0.98, 1.1)
		local body = blob(model, s, at, size, color)
		blob(model, s, Vector3.new(0, 0, 0.13), Vector3.new(0.955, 0.995, 0.34), WHITE)
		blob(model, s, Vector3.new(0, 0, 0.42), Vector3.new(0.69, 0.725, 0.22), WHITE)
		face(model, s, at, size, 0.5, 0.12, 0.2)
		smile(model, s, at, size, -0.24, 0.1)
		for _, side in { -1, 1 } do
			-- rabo em leque
			blob(model, s, Vector3.new(0, side * 0.2, 0.74), Vector3.new(0.11, 0.32, 0.55), color, CFrame.Angles(-side * 0.6, 0, 0))
			blob(model, s, Vector3.new(0, side * 0.33, 0.93), Vector3.new(0.13, 0.16, 0.24), WHITE, CFrame.Angles(-side * 0.6, 0, 0))
			blob(model, s, Vector3.new(side * 0.52, -0.22, 0.02), Vector3.new(0.1, 0.3, 0.46), color:Lerp(ORANGE, 0.4), CFrame.Angles(-0.3, side * 0.5, 0))
		end
		blob(model, s, Vector3.new(0, 0.52, 0.05), Vector3.new(0.12, 0.36, 0.58), color:Lerp(WHITE, 0.2), CFrame.Angles(0.35, 0, 0))
		return body
	end,

	Caranguejo = function(model, s, color)
		local at, size = Vector3.zero, Vector3.new(1.22, 0.86, 1)
		local light = color:Lerp(WHITE, 0.3)
		local body = blob(model, s, at, size, color)
		face(model, s, at, size, 0.4, 0.3, 0.19)
		smile(model, s, at, size, -0.14, 0.11)
		for _, side in { -1, 1 } do
			-- anteninhas
			blob(model, s, Vector3.new(side * 0.2, 0.52, -0.1), Vector3.new(0.07, 0.3, 0.07), color, CFrame.Angles(0, 0, -side * 0.3))
			Shapes.ball(model, 0.15 * s, CFrame.new(Vector3.new(side * 0.26, 0.68, -0.1) * s), light)
			-- braço e garra aberta
			blob(model, s, Vector3.new(side * 0.66, -0.02, -0.2), Vector3.new(0.42, 0.18, 0.2), color, CFrame.Angles(0, side * 0.5, side * 0.35))
			blob(model, s, Vector3.new(side * 0.84, 0.16, -0.34), Vector3.new(0.38, 0.34, 0.34), color)
			blob(model, s, Vector3.new(side * 0.76, 0.42, -0.36), Vector3.new(0.17, 0.36, 0.22), color, CFrame.Angles(0, 0, -side * 0.15))
			blob(model, s, Vector3.new(side * 1, 0.38, -0.36), Vector3.new(0.14, 0.32, 0.2), light, CFrame.Angles(0, 0, -side * 0.55))
			for i = 0, 2 do
				local z = -0.12 + i * 0.22
				blob(model, s, Vector3.new(side * 0.62, -0.28, z), Vector3.new(0.36, 0.13, 0.13), color, CFrame.Angles(0, 0, -side * 0.35))
				blob(model, s, Vector3.new(side * 0.78, -0.45, z), Vector3.new(0.11, 0.28, 0.11), color:Lerp(BLACK, 0.15), CFrame.Angles(0, 0, side * 0.25))
			end
		end
		return body
	end,

	Polvo = function(model, s, color)
		local at, size = Vector3.new(0, 0.18, 0), Vector3.new(1.1, 1.08, 1.04)
		local light = color:Lerp(WHITE, 0.4)
		local body = blob(model, s, at, size, color)
		face(model, s, at, size, 0.36, -0.06, 0.21)
		mark(model, s, at, size, Vector3.new(0, -0.38, -1), 0.14, 0.15, color:Lerp(BLACK, 0.55), "Face")
		for _, spot in { Vector3.new(-0.4, 0.9, -0.5), Vector3.new(0.15, 1, -0.2), Vector3.new(0.55, 0.65, -0.6) } do
			mark(model, s, at, size, spot, 0.17, 0.14, light, nil, 0.2)
		end
		for i = 0, 7 do
			local angle = i * math.pi / 4 + math.pi / 8
			local out = Vector3.new(math.sin(angle), 0, math.cos(angle))
			local tip = chain(model, s, Vector3.new(0, -0.22, 0) + out * 0.34, out * 0.11 + Vector3.new(0, -0.15, 0), Vector3.new(0, 0.05, 0), 5, 0.3, 0.14, color)
			Shapes.ball(model, 0.13 * s, CFrame.new((tip - Vector3.new(0, 0.02, 0)) * s), light)
		end
		return body
	end,

	Tartaruga = function(model, s, color)
		local skin = Color3.fromRGB(170, 228, 115)
		local shellAt, shellSize = Vector3.new(0, 0.02, 0.2), Vector3.new(1.12, 0.86, 1.12)
		local headAt, headSize = Vector3.new(0, 0.12, -0.52), Vector3.new(0.78, 0.74, 0.72)
		local body = blob(model, s, shellAt, shellSize, color)
		blob(model, s, Vector3.new(0, -0.16, 0.2), Vector3.new(1.24, 0.3, 1.24), Color3.fromRGB(245, 220, 140))
		for _, dir in { Vector3.new(0, 1, 0), Vector3.new(0.75, 0.7, 0.1), Vector3.new(-0.75, 0.7, 0.1), Vector3.new(0.4, 0.65, 0.75), Vector3.new(-0.4, 0.65, 0.75), Vector3.new(0, 0.2, 1) } do
			mark(model, s, shellAt, shellSize, dir, 0.36, 0.36, color:Lerp(BLACK, 0.28), nil, 0.16)
			mark(model, s, shellAt, shellSize + Vector3.one * 0.035, dir, 0.2, 0.2, color:Lerp(WHITE, 0.2), nil, 0.2)
		end
		blob(model, s, headAt, headSize, skin)
		face(model, s, headAt, headSize, 0.4, 0.14, 0.15)
		smile(model, s, headAt, headSize, -0.24, 0.09)
		for _, sx in { -1, 1 } do
			blob(model, s, Vector3.new(sx * 0.46, -0.38, -0.12), Vector3.new(0.32, 0.34, 0.42), skin, CFrame.Angles(0, sx * 0.5, 0))
			blob(model, s, Vector3.new(sx * 0.4, -0.38, 0.62), Vector3.new(0.28, 0.3, 0.34), skin)
		end
		blob(model, s, Vector3.new(0, -0.14, 0.84), Vector3.new(0.14, 0.14, 0.26), skin)
		return body
	end,

	Foca = function(model, s, color)
		local light = color:Lerp(WHITE, 0.7)
		local bodyAt, bodySize = Vector3.new(0, -0.22, 0.22), Vector3.new(0.88, 0.72, 1.16)
		local headAt, headSize = Vector3.new(0, 0.2, -0.22), Vector3.new(1, 0.94, 0.94)
		local body = blob(model, s, bodyAt, bodySize, color)
		blob(model, s, headAt, headSize, color)
		mark(model, s, bodyAt, bodySize, Vector3.new(0, -0.15, -1), 0.6, 0.38, light, nil, 0.12)
		face(model, s, headAt, headSize, 0.44, 0.16, 0.19)
		for _, side in { -1, 1 } do
			blob(model, s, Vector3.new(side * 0.12, 0.04, -0.66), Vector3.new(0.27, 0.23, 0.18), light)
			for i, tilt in { 0.22, -0.08 } do
				Shapes.block(model, Vector3.new(0.2, 0.016, 0.016) * s, CFrame.new(Vector3.new(side * 0.31, 0.08 - i * 0.045, -0.68) * s) * CFrame.Angles(0, side * 0.35, side * tilt), BLACK).Name = "Face"
			end
			blob(model, s, Vector3.new(side * 0.47, -0.4, -0.06), Vector3.new(0.5, 0.12, 0.3), color:Lerp(BLACK, 0.1), CFrame.Angles(0, side * 0.4, -side * 0.35))
			blob(model, s, Vector3.new(side * 0.2, -0.26, 0.88), Vector3.new(0.22, 0.1, 0.46), color:Lerp(BLACK, 0.1), CFrame.Angles(0.15, side * 0.55, 0))
		end
		blob(model, s, Vector3.new(0, 0.14, -0.74), Vector3.new(0.15, 0.1, 0.1), BLACK).Name = "Face"
		return body
	end,

	["Tubarão"] = function(model, s, color)
		local dark = color:Lerp(BLACK, 0.18)
		local at, size = Vector3.zero, Vector3.new(0.94, 0.92, 1.36)
		local body = blob(model, s, at, size, color)
		blob(model, s, Vector3.new(0, -0.13, -0.03), Vector3.new(0.9, 0.7, 1.33), Color3.fromRGB(240, 248, 255))
		face(model, s, at, size, 0.5, 0.2, 0.17, false)
		for _, side in { -1, 1 } do
			local point, normal = surface(at, size, Vector3.new(side * 0.46, 0.5, -1))
			local brow = CFrame.lookAt(point * s, (point + normal) * s) * CFrame.Angles(0, 0, side * 0.4)
			Shapes.oval(model, Vector3.new(0.24, 0.065, 0.08) * s, brow, dark).Name = "Face"
		end
		-- boca com dentes, na parte branca
		local mouth = Vector3.new(0, -0.13, -0.03)
		local mouthSize = Vector3.new(0.9, 0.7, 1.33)
		local frame = mark(model, s, mouth, mouthSize, Vector3.new(0, -0.12, -1), 0.42, 0.17, Color3.fromRGB(120, 35, 60), "Face")
		for i = -2, 2 do
			Shapes.peak(model, 0.06 * s, 0.07 * s, 0.04 * s, frame * CFrame.new(i * 0.07 * s, (0.07 - math.abs(i) * 0.012) * s, -0.045 * s) * CFrame.Angles(0, math.rad(90), math.pi), WHITE)
		end
		-- barbatanas arredondadas
		blob(model, s, Vector3.new(0, 0.5, 0.12), Vector3.new(0.13, 0.6, 0.34), color, CFrame.Angles(0.55, 0, 0))
		blob(model, s, Vector3.new(0, 0.1, 0.76), Vector3.new(0.3, 0.3, 0.46), color)
		blob(model, s, Vector3.new(0, 0.4, 0.98), Vector3.new(0.11, 0.66, 0.26), color, CFrame.Angles(0.6, 0, 0))
		blob(model, s, Vector3.new(0, -0.08, 0.96), Vector3.new(0.11, 0.4, 0.22), color, CFrame.Angles(-0.7, 0, 0))
		for _, side in { -1, 1 } do
			blob(model, s, Vector3.new(side * 0.53, -0.22, 0.08), Vector3.new(0.56, 0.11, 0.32), color, CFrame.Angles(0, -side * 0.45, -side * 0.45))
			for i = 0, 2 do
				mark(model, s, at, size, Vector3.new(side, 0.08, -0.12 + i * 0.16), 0.035, 0.22, dark, "Face")
			end
		end
		return body
	end,

	Baleia = function(model, s, color)
		local pale = Color3.fromRGB(215, 235, 255)
		local at, size = Vector3.zero, Vector3.new(1.24, 1.08, 1.36)
		local bellyAt, bellySize = Vector3.new(0, -0.17, -0.02), Vector3.new(1.2, 0.8, 1.33)
		local body = blob(model, s, at, size, color)
		blob(model, s, bellyAt, bellySize, pale)
		face(model, s, at, size, 0.52, 0.14, 0.18)
		smile(model, s, bellyAt, bellySize, 0.05, 0.13)
		-- rabo ligado ao corpo, subindo até as duas pontas
		chain(model, s, Vector3.new(0, 0.02, 0.58), Vector3.new(0, 0.05, 0.13), Vector3.new(0, 0.035, -0.012), 4, 0.5, 0.2, color)
		for _, side in { -1, 1 } do
			blob(model, s, Vector3.new(side * 0.24, 0.46, 1.02), Vector3.new(0.52, 0.13, 0.3), color, CFrame.Angles(0, -side * 0.45, side * 0.3))
			blob(model, s, Vector3.new(side * 0.66, -0.3, 0.02), Vector3.new(0.48, 0.12, 0.3), color, CFrame.Angles(0, side * 0.35, -side * 0.55))
		end
		-- jato de água
		local water = Color3.fromRGB(165, 232, 255)
		blob(model, s, Vector3.new(0, 0.62, -0.1), Vector3.new(0.12, 0.3, 0.12), water)
		for _, side in { -1, 1 } do
			chain(model, s, Vector3.new(side * 0.05, 0.76, -0.1), Vector3.new(side * 0.11, 0.07, 0), Vector3.new(0, -0.055, 0), 4, 0.17, 0.09, water)
		end
		return body
	end,

	["Dragão"] = function(model, s, color)
		local gold = Color3.fromRGB(255, 205, 75)
		local dark = color:Lerp(BLACK, 0.28)
		local bodyAt, bodySize = Vector3.new(0, -0.34, 0.08), Vector3.new(0.72, 0.74, 0.7)
		local headAt, headSize = Vector3.new(0, 0.3, -0.1), Vector3.new(1.02, 0.9, 0.92)
		local body = blob(model, s, bodyAt, bodySize, color)
		mark(model, s, bodyAt, bodySize, Vector3.new(0, -0.05, -1), 0.46, 0.5, gold, nil, 0.14)
		for i = -1, 1 do
			mark(model, s, bodyAt, bodySize + Vector3.one * 0.04, Vector3.new(0, i * 0.28 - 0.05, -1), 0.34, 0.025, ORANGE)
		end
		blob(model, s, headAt, headSize, color)
		face(model, s, headAt, headSize, 0.44, 0.24, 0.19, false)
		local snoutAt, snoutSize = Vector3.new(0, 0.1, -0.48), Vector3.new(0.54, 0.34, 0.36)
		blob(model, s, snoutAt, snoutSize, color:Lerp(WHITE, 0.12))
		for _, side in { -1, 1 } do
			mark(model, s, snoutAt, snoutSize, Vector3.new(side * 0.4, 0.25, -1), 0.055, 0.07, BLACK, "Face")
			-- chifres curvos, asas e patas
			chain(model, s, Vector3.new(side * 0.27, 0.66, -0.08), Vector3.new(side * 0.032, 0.062, 0.012), Vector3.new(0, 0, 0.012), 6, 0.2, 0.08, gold)
			blob(model, s, Vector3.new(side * 0.55, 0.34, 0), Vector3.new(0.13, 0.28, 0.2), dark, CFrame.Angles(0, 0, -side * 0.8))
			local root = Vector3.new(side * 0.3, -0.1, 0.36)
			for i, tilt in { 0.35, 0.95, 1.55 } do
				local length = 0.98 - i * 0.13
				local direction = Vector3.new(side * math.sin(tilt), math.cos(tilt), 0.12)
				blob(model, s, root + direction * (length / 2), Vector3.new(0.1, length, 0.1), dark, CFrame.Angles(0, 0, -side * tilt))
				blob(model, s, root + direction * (length * 0.52) + Vector3.new(0, -0.07, 0.03), Vector3.new(0.34, length * 0.86, 0.05), gold:Lerp(color, 0.45), CFrame.Angles(0, 0, -side * tilt))
			end
			blob(model, s, Vector3.new(side * 0.34, -0.3, -0.22), Vector3.new(0.18, 0.3, 0.2), color, CFrame.Angles(0.8, 0, side * 0.25))
			blob(model, s, Vector3.new(side * 0.24, -0.68, -0.08), Vector3.new(0.3, 0.2, 0.42), color)
		end
		for i, spot in { Vector3.new(0, 0.77, -0.1), Vector3.new(0, 0.72, 0.14), Vector3.new(0, 0.55, 0.32) } do
			Shapes.oval(model, Vector3.new(0.11, 0.24 - i * 0.025, 0.14) * s, CFrame.new(spot * s) * CFrame.Angles(i * 0.3, 0, 0), gold)
		end
		local tip = chain(model, s, Vector3.new(0, -0.5, 0.42), Vector3.new(0, -0.04, 0.15), Vector3.new(0, 0.065, -0.004), 5, 0.3, 0.12, color)
		Shapes.peak(model, 0.1 * s, 0.26 * s, 0.3 * s, CFrame.new((tip + Vector3.new(0, -0.06, -0.03)) * s) * CFrame.Angles(0.5, 0, 0), gold)
		return body
	end,
}

-- Nome para mostrar: "Polvo Dourado".
function PetModels.title(key: string): string
	local id, tier = Rules.Pets.parse(key)
	local name = Game.Pets.Tiers[tier + 1].Name
	return if name == "" then id else id .. " " .. name
end

-- Olhos, bochechas e boca não mudam de cor nas versões dourada e arco-íris.
local function isFace(piece: Instance): boolean
	return piece.Name == "Face"
end

-- Pinta o arco-íris no instante `time` (chamar a cada quadro nos modelos de grau 2).
function PetModels.rainbow(model: Model, time: number)
	local i = 0
	for _, piece in model:GetChildren() do
		if piece:IsA("BasePart") and not isFace(piece) then
			i += 1
			piece.Color = Color3.fromHSV((time * 0.25 + i * 0.07) % 1, 0.75, 1)
		end
	end
end

function PetModels.create(key: string, parent: Instance): Model?
	local id, tier = Rules.Pets.parse(key)
	local definition = Rules.Pets.definition(id)
	local builder = builders[id]
	if not definition or not builder then
		return nil
	end
	local size = SIZES[definition.Rarity] or 1.5
	local color = Color3.fromRGB(definition.Color[1], definition.Color[2], definition.Color[3])
	local model = Instance.new("Model")
	model.Name = key
	model.PrimaryPart = builder(model, size, color)
	for _, piece in model:GetChildren() do
		if piece:IsA("BasePart") then
			piece.CastShadow = true
			if tier == 1 and not isFace(piece) then
				piece.Color = GOLD:Lerp(piece.Color, 0.18)
				piece.Material = Enum.Material.Metal
			end
		end
	end
	if tier == 2 then
		PetModels.rainbow(model, 0)
	end
	local body = model.PrimaryPart
	if tier > 0 and body then
		local sparkle = Instance.new("Sparkles")
		sparkle.SparkleColor = if tier == 1 then GOLD else Color3.fromRGB(190, 230, 255)
		sparkle.Parent = body
	end
	model.Parent = parent
	return model
end

-- Mostra um modelo qualquer dentro da interface. Retorna o ViewportFrame (vazio) e a função de trocar.
function PetModels.viewport(parent: Instance, size: UDim2, position: UDim2): (ViewportFrame, (Model?) -> ())
	local view = Instance.new("ViewportFrame")
	view.Size = size
	view.Position = position
	view.BackgroundTransparency = 1
	view.Ambient = Color3.fromRGB(190, 190, 205)
	view.LightColor = Color3.fromRGB(255, 250, 240)
	view.LightDirection = Vector3.new(-0.5, -1, 0.6)
	view.Parent = parent
	local camera = Instance.new("Camera")
	camera.FieldOfView = 30
	camera.Parent = view
	view.CurrentCamera = camera

	local current: Model? = nil
	return view, function(model: Model?)
		if current then
			current:Destroy()
		end
		current = model
		if model then
			model.Parent = view
			local cf, extent = model:GetBoundingBox()
			local radius = math.max(extent.X, extent.Y, extent.Z)
			local distance = radius / math.tan(math.rad(15)) * 0.62
			camera.CFrame = CFrame.lookAt(cf.Position + Vector3.new(-0.55, 0.35, -1).Unit * distance, cf.Position)
		end
	end
end

-- Cada ovo tem o enfeite do lugar dele: estrela-do-mar na Praia, coral no Recife, brilhos no Abismo.
function PetModels.egg(egg: any): Model
	local model = Instance.new("Model")
	local base = Color3.fromRGB(egg.Color[1], egg.Color[2], egg.Color[3])
	local at, size = Vector3.zero, Vector3.new(1.6, 2.05, 1.6)
	model.PrimaryPart = blob(model, 1, at, size, base)

	-- faixa ondulada em volta
	local band = if egg.Id == "Abismo" then Color3.fromRGB(255, 205, 70) elseif egg.Id == "Recife" then Color3.fromRGB(255, 255, 255) else Color3.fromRGB(70, 180, 240)
	for i = 0, 27 do
		local angle = i / 28 * math.pi * 2
		mark(model, 1, at, size, Vector3.new(math.sin(angle), -0.22 + math.sin(angle * 7) * 0.13, math.cos(angle)), 0.24, 0.2, band, nil, 0.5)
	end

	if egg.Id == "Praia" then
		local star = mark(model, 1, at, size, Vector3.new(-0.3, 0.45, -1), 0.26, 0.26, ORANGE, nil, 0.6)
		for i = 0, 4 do
			Shapes.oval(model, Vector3.new(0.17, 0.46, 0.1), star * CFrame.Angles(0, 0, i * math.rad(72)) * CFrame.new(0, 0.2, 0), ORANGE)
		end
		for _, spot in { Vector3.new(0.6, 0.55, -0.8), Vector3.new(0.75, -0.75, -0.5), Vector3.new(-0.5, -0.8, -0.7) } do
			mark(model, 1, at, size, spot, 0.2, 0.2, WHITE, nil, 0.4)
		end
	elseif egg.Id == "Recife" then
		local coral = Color3.fromRGB(255, 110, 140)
		for _, dir in { Vector3.new(-0.35, 0.35, -1), Vector3.new(0.5, 0.2, -0.85) } do
			local stem = mark(model, 1, at, size, dir, 0.16, 0.55, coral, nil, 0.8)
			for _, side in { -1, 1 } do
				Shapes.oval(model, Vector3.new(0.11, 0.36, 0.11), stem * CFrame.new(side * 0.13, 0.08 * side, -0.03) * CFrame.Angles(0, 0, -side * 0.8), coral)
			end
		end
		for _, spot in { Vector3.new(0.1, 0.8, -0.7), Vector3.new(-0.7, 0.55, -0.5), Vector3.new(0.35, -0.65, -0.8) } do
			mark(model, 1, at, size, spot, 0.2, 0.2, Color3.fromRGB(235, 255, 255), nil, 0.7)
		end
	else
		for i, spot in { Vector3.new(-0.35, 0.4, -1), Vector3.new(0.5, 0.7, -0.7), Vector3.new(0.65, 0.05, -0.75), Vector3.new(-0.2, -0.75, -0.8), Vector3.new(-0.9, 0.15, -0.3) } do
			local width = if i == 1 then 0.34 else 0.2
			local frame = mark(model, 1, at, size, spot, width * 0.4, width * 0.4, Color3.fromRGB(130, 240, 255), nil, 0.6)
			for _, turn in { 0, math.rad(90) } do
				local ray = Shapes.oval(model, Vector3.new(width * 0.22, width * 1.5, 0.07), frame * CFrame.Angles(0, 0, turn), Color3.fromRGB(190, 250, 255))
				ray.Material = Enum.Material.Neon
			end
		end
		for i = -2, 2 do
			local top = Vector3.new(i * 0.16, 1.02 - i * i * 0.025, -0.1)
			Shapes.oval(model, Vector3.new(0.13, 0.36 - math.abs(i) * 0.07, 0.13), CFrame.new(top) * CFrame.Angles(0, 0, -i * 0.28), Color3.fromRGB(255, 205, 70))
			Shapes.ball(model, 0.11, CFrame.new(top + Vector3.new(i * 0.04, 0.17 - math.abs(i) * 0.035, 0)), Color3.fromRGB(130, 240, 255), Enum.Material.Neon)
		end
	end

	-- ninho
	for i = 0, 15 do
		local angle = i / 16 * math.pi * 2
		Shapes.oval(model, Vector3.new(0.62, 0.3, 0.4), CFrame.new(math.sin(angle) * 0.72, -0.9 + (i % 2) * 0.07, math.cos(angle) * 0.72) * CFrame.Angles(0, angle, 0), if i % 2 == 0 then Color3.fromRGB(190, 135, 70) else Color3.fromRGB(215, 165, 90))
	end
	return model
end

return PetModels
