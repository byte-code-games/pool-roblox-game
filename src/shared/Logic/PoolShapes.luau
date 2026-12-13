--!strict
-- Formatos da piscina. Puro (sem tipos do Roblox): roda igual no servidor, no cliente e nos testes.
--
-- A piscina é uma grade size x size de células; a máscara diz quais células guardam itens.
-- O formato de uma fase é determinístico a partir de (phase, rebirths), então servidor e cliente
-- concordam sem transmitir nada além desses dois números.
--
-- Máscara: mask[linha][coluna], linhas e colunas 1..size; linha 1 é a borda -Z, coluna 1 é a borda -X.
-- Coordenadas de célula em unidades de célula, centradas: x = coluna - (size + 1) / 2 (idem z).
--
-- Célula de borda garantida: a célula do meio da borda esquerda (linha floor(size/2)+1, coluna 1)
-- é ativa nos 6 formatos. É onde o PlotService ancora as escadas: nenhum formato a deixa
-- debaixo de uma coluna sólida. (Testes: tests/suites/Pool.luau.)

local PoolShapes = {}

local SHAPES = { "Quadrada", "Redonda", "Retangular", "Cruz", "Losango", "L" }

-- Os 6 formatos, nesta ordem. Devolve uma cópia: quem recebe não altera a lista canônica.
function PoolShapes.list(): { string }
	return table.clone(SHAPES)
end

local function checkShape(shape: string): string
	for _, name in SHAPES do
		if name == shape then
			return shape
		end
	end
	-- formato desconhecido (save ou dado de rede estranho): cai no quadrado, nunca quebra
	return "Quadrada"
end

-- Grade size x size de células ativas do formato. `size` é o lado da grade (28/32/36).
function PoolShapes.mask(shape: string, size: number): { { boolean } }
	shape = checkShape(shape)
	size = math.max(1, math.floor(size))
	local half = size / 2
	local mask: { { boolean } } = {}
	for row = 1, size do
		local z = row - (size + 1) / 2
		local line: { boolean } = {}
		for col = 1, size do
			local x = col - (size + 1) / 2
			local active: boolean
			if shape == "Quadrada" then
				active = true
			elseif shape == "Redonda" then
				-- dentro do círculo inscrito na grade
				active = x * x + z * z <= half * half
			elseif shape == "Retangular" then
				-- faixa central mais larga que alta: todas as colunas, 60% das linhas do meio
				active = math.abs(z) <= size * 0.3
			elseif shape == "Cruz" then
				-- faixa vertical + faixa horizontal, cada uma com ~30% do lado
				local arm = math.max(2, math.floor(size * 0.15))
				active = math.abs(x) <= arm or math.abs(z) <= arm
			elseif shape == "Losango" then
				-- |x| + |z| limitado: o losango inscrito na grade
				active = math.abs(x) + math.abs(z) <= half
			else -- "L"
				-- dois braços: coluna(s) da esquerda em todas as linhas + linhas de baixo em todas as colunas
				local arm = math.max(3, math.floor(size * 0.25))
				active = col <= arm or row > size - arm
			end
			line[col] = active
		end
		mask[row] = line
	end
	return mask
end

-- Formato da fase, determinístico: seed = phase + rebirths * 1000. O hash é a multiplicação de
-- Knuth (2654435761) seguida do resto pela quantidade de formatos; para os valores realistas do
-- jogo (phase e rebirths na casa das centenas) o produto cabe no inteiro exato do double (2^53),
-- então servidor e cliente calculam exatamente o mesmo índice. 2654435761 ≡ 1 (mod 6), então o
-- índice é (seed mod 6) + 1 e o sorteio repete a cada 6 fases; cada rebirth desloca o sorteio
-- em 4 casas (1000 ≡ 4 mod 6). Fases 1 e 2 são sempre Quadrada (a primeira piscina é um quadrado
-- aberto, sem ilha no meio). A partir da fase 3, nesta ordem: Cruz, Losango, L, Quadrada,
-- Redonda, Retangular; fase 9 volta a Cruz.
function PoolShapes.shapeForPhase(phase: number, rebirths: number): string
	if phase <= 2 then
		return "Quadrada"
	end
	local seed = phase + rebirths * 1000
	local index = (seed * 2654435761 % #SHAPES) + 1
	return SHAPES[index]
end

-- Contorno LISO do formato, em studs locais (centro em 0,0), pontos em ordem ao redor
-- da piscina. É a linha do desenho — círculo de verdade, diagonal reta — enquanto a
-- máscara é a grade de células que guarda os itens. O PlotService desenha a borda de
-- mármore e a parede interna seguindo este contorno, cobrindo a escadinha das células
-- (sem ele, Losango e Redonda pareciam pixel art, com pontas quadradas). Formatos de
-- desenho livre (um tubarão, por exemplo) entram aqui como uma lista de pontos: a
-- máscara continua sendo a grade, o contorno é que manda no visual da borda.
function PoolShapes.outline(shape: string, size: number, cellSize: number): { { x: number, z: number } }
	shape = checkShape(shape)
	size = math.max(1, math.floor(size))
	local half = size * cellSize / 2
	if shape == "Redonda" then
		local points: { { x: number, z: number } } = {}
		for i = 0, 35 do
			local angle = -math.pi / 2 + i * math.pi / 18
			table.insert(points, { x = math.cos(angle) * half, z = math.sin(angle) * half })
		end
		return points
	elseif shape == "Losango" then
		return { { x = 0, z = -half }, { x = half, z = 0 }, { x = 0, z = half }, { x = -half, z = 0 } }
	elseif shape == "Retangular" then
		-- borda da última fileira ativa da máscara (|z| <= size*0.3 em células)
		local edge = (math.floor(size * 0.3 - 0.5) + 1) * cellSize
		return { { x = -half, z = -edge }, { x = half, z = -edge }, { x = half, z = edge }, { x = -half, z = edge } }
	elseif shape == "Cruz" then
		local arm = math.max(2, math.floor(size * 0.15)) * cellSize
		return {
			{ x = -arm, z = -half }, { x = arm, z = -half }, { x = arm, z = -arm }, { x = half, z = -arm },
			{ x = half, z = arm }, { x = arm, z = arm }, { x = arm, z = half }, { x = -arm, z = half },
			{ x = -arm, z = arm }, { x = -half, z = arm }, { x = -half, z = -arm }, { x = -arm, z = -arm },
		}
	elseif shape == "L" then
		local arm = math.max(3, math.floor(size * 0.25)) * cellSize
		return {
			{ x = -half, z = -half }, { x = -half + arm, z = -half }, { x = -half + arm, z = half - arm },
			{ x = half, z = half - arm }, { x = half, z = half }, { x = -half, z = half },
		}
	end
	-- Quadrada
	return { { x = -half, z = -half }, { x = half, z = -half }, { x = half, z = half }, { x = -half, z = half } }
end

-- Lado da grade por fase: piscinas maiores nas fases mais altas.
function PoolShapes.gridSizeForPhase(phase: number): number
	if phase <= 3 then
		return 28
	elseif phase <= 6 then
		return 32
	end
	return 36
end

-- Quantas células da máscara guardam itens.
function PoolShapes.activeCount(mask: { { boolean } }): number
	local count = 0
	for _, line in mask do
		for _, active in line do
			if active then
				count += 1
			end
		end
	end
	return count
end

-- A célula (coluna `x`, linha `z`, 1-based) é ativa? Fora da grade, não.
function PoolShapes.contains(mask: { { boolean } }, x: number, z: number): boolean
	local line = mask[z]
	return line ~= nil and line[x] == true
end

-- Profundidade VISUAL do poço por tier, em studs. É um teto, não uma promessa: a profundidade
-- real do fundo é a altura da pilha desenhada (ver GameRules.phaseDepth), que nunca passa daqui.
--
-- Honestidade sobre escala: desenhar 1 milhão de Parts é impossível no Roblox. O cliente só
-- desenha as camadas do topo de cada coluna (DRAWN_LAYERS em PoolController) e um enchimento
-- sólido abaixo delas; o fundo do poço fica no máximo a esta profundidade, e o nível visual
-- (onde o jogador anda) desce proporcionalmente a remaining/total. O HUD e a economia usam
-- sempre a contagem REAL de itens, nunca a quantidade desenhada.
function PoolShapes.depthForPhase(phase: number): number
	-- o fundo é que cresce com a fase; a superfície nunca passa do nível da
	-- borda (v0.17.5: a pilha virava uma torre acima da piscina)
	if phase <= 3 then
		return 36
	elseif phase <= 6 then
		return 64
	end
	return 96
end

return PoolShapes
