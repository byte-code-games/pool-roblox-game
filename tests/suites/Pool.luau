--!strict
local PoolRules = require("../../src/shared/Logic/PoolRules")
local PoolShapes = require("../../src/shared/Logic/PoolShapes")

local function sum(list: { number }): number
	local s = 0
	for _, v in list do
		s += v
	end
	return s
end

return function(test: (string, () -> ()) -> ())
	test("piscina nova distribui exatamente o total", function()
		local pool = PoolRules.new(16, 3, 1000003)
		assert(#pool.counts == 256)
		assert(sum(pool.counts) == 1000003 and pool.remaining == 1000003)
	end)

	test("coleta respeita a quantidade e mantém a soma", function()
		local pool = PoolRules.new(16, 3, 1000000)
		local taken, changed = PoolRules.collect(pool, 0, 0, 4, 5000, false)
		assert(taken == 5000 and #changed > 0)
		assert(sum(pool.counts) == 995000 and pool.remaining == 995000)
	end)

	test("sem ímã, só coleta ao alcance", function()
		local pool = PoolRules.new(16, 3, 256000)
		local taken, changed = PoolRules.collect(pool, -22, -22, 4, 1000000, false)
		assert(taken < 20000, "pegou demais: " .. taken)
		for _, i in changed do
			local x, z = PoolRules.cellCenter(pool, i)
			assert((x + 22) ^ 2 + (z + 22) ^ 2 <= 5.5 ^ 2)
		end
		local again = PoolRules.collect(pool, -22, -22, 4, 1000000, false)
		assert(again == 0, "área já limpa não deve render")
	end)

	test("com ímã, coleta a piscina inteira", function()
		local pool = PoolRules.new(16, 3, 5000)
		local taken = PoolRules.collect(pool, 0, 0, 4, 999999, true)
		assert(taken == 5000 and pool.remaining == 0)
	end)

	test("nearestDistance: perto, longe, sem bolinhas e borda do raio", function()
		local pool = PoolRules.new(8, 1, 64) -- Quadrada 8x8, 1 item por célula
		local x, z = PoolRules.cellCenter(pool, 1) -- centro da célula 1: distância 0
		assert(PoolRules.nearestDistance(pool, x, z, 5) == 0)
		-- no meio de 4 células: a mais próxima está a sqrt(0.5) studs
		local near = PoolRules.nearestDistance(pool, 0, 0, 5)
		assert(near ~= nil and math.abs(near - math.sqrt(0.5)) < 0.001, "perto: " .. tostring(near))
		-- fora do raio: nada dentro de 10 studs de (100, 100)
		assert(PoolRules.nearestDistance(pool, 100, 100, 10) == nil)
		-- piscina vazia: nunca há bolinha perto
		local empty = PoolRules.new(8, 1, 0)
		assert(PoolRules.nearestDistance(empty, 0, 0, 100) == nil)
	end)

	test("nearestDistance ignora célula inativa, mesmo com itens nela", function()
		local pool = PoolRules.new(8, 1, 0, "Cruz")
		pool.counts[1] = 100 -- canto: inativo na Cruz, dado estranho
		pool.counts[28] = 10 -- célula ativa perto do centro
		pool.remaining, pool.total = 110, 110
		local cx, cz = PoolRules.cellCenter(pool, 1)
		-- se contasse a inativa, a distância seria 0; a ativa mais próxima está a sqrt(18)
		local near = PoolRules.nearestDistance(pool, cx, cz, 20)
		assert(near ~= nil and math.abs(near - math.sqrt(18)) < 0.001, "inativa: " .. tostring(near))
		-- borda do raio: 4.24... não cabe em 4, cabe em 5
		assert(PoolRules.nearestDistance(pool, cx, cz, 4) == nil)
		assert(PoolRules.nearestDistance(pool, cx, cz, 5) ~= nil)
	end)

	test("vacuumNear: 0 com mochila cheia, mesmo em cima das bolinhas", function()
		local pool = PoolRules.new(8, 1, 64) -- Quadrada 8x8, 1 item por célula
		local x, z = PoolRules.cellCenter(pool, 1)
		assert(PoolRules.vacuumNear(pool, x, z, 5, 0) == 0, "cheia tem que silenciar")
		assert(PoolRules.vacuumNear(pool, x, z, 5, -3) == 0, "espaço negativo também")
		-- com espaço, em cima das bolinhas é 1: o som por proximidade continua
		assert(PoolRules.vacuumNear(pool, x, z, 5, 1) == 1)
	end)

	test("vacuumNear: cai com a distância e some fora do alcance ou sem bolinhas", function()
		local pool = PoolRules.new(8, 1, 64)
		local near = PoolRules.vacuumNear(pool, 0, 0, 5, 10)
		assert(near > 0 and near < 1, "meio do caminho: " .. near)
		assert(PoolRules.vacuumNear(pool, 100, 100, 10, 10) == 0)
		local empty = PoolRules.new(8, 1, 0)
		assert(PoolRules.vacuumNear(empty, 0, 0, 100, 10) == 0)
	end)

	test("células da borda estão dentro da piscina", function()
		local pool = PoolRules.new(16, 3, 256)
		for i = 1, 256 do
			local x, z = PoolRules.cellCenter(pool, i)
			assert(PoolRules.contains(pool, x, z))
		end
		assert(not PoolRules.contains(pool, 25, 0))
	end)

	test("o monte escorre até ficar estável, sem criar nem sumir item", function()
		for _, step in { 1, 2, 4 } do
			local pool = PoolRules.new(8, 1, 0)
			pool.counts[28] = 200
			pool.remaining, pool.total = 200, 200
			local rounds = 0
			while #PoolRules.settle(pool, step, 10) > 0 do
				rounds += 1
				assert(rounds < 1000, "não estabilizou")
			end
			assert(sum(pool.counts) == 200)
			for i = 1, 64 do
				if (i - 1) % 8 < 7 then
					assert(math.abs(pool.counts[i] - pool.counts[i + 1]) <= step)
				end
				if i <= 56 then
					assert(math.abs(pool.counts[i] - pool.counts[i + 8]) <= step)
				end
			end
		end
	end)

	test("cada passo escorre no máximo o limite, e os movimentos batem com as colunas", function()
		local pool = PoolRules.new(8, 1, 0)
		pool.counts[1] = 50
		pool.remaining, pool.total = 50, 50
		local before = table.clone(pool.counts)
		local moves = PoolRules.settle(pool, 1, 7)
		assert(#moves == 21) -- trios (origem, destino, quantidade)
		for i = 1, #moves, 3 do
			before[moves[i]] -= moves[i + 2]
			before[moves[i + 1]] += moves[i + 2]
		end
		for i = 1, 64 do
			assert(before[i] == pool.counts[i])
		end
	end)

	test("escorrimento em blocos: uma camada desenhada rola de uma vez, sem criar item", function()
		-- piscina grande: coluna com 4600 itens ao lado de uma vazia, chunk de 12
		-- (uma camada desenhada da fase 6) tem que mover blocos, não 1 item por vez
		local pool = PoolRules.new(8, 1, 0)
		pool.counts[28] = 4600
		pool.remaining, pool.total = 4600, 4600
		local moves = PoolRules.settle(pool, 48, 15, 12)
		assert(#moves == 45, "15 movimentos em trios: " .. #moves)
		local moved = 0
		for i = 1, #moves, 3 do
			assert(moves[i + 2] >= 1 and moves[i + 2] <= 12, "bloco fora do tamanho: " .. moves[i + 2])
			moved += moves[i + 2]
		end
		assert(moved > 15, "em blocos tem que escorrer bem mais que 1 item por movimento")
		assert(sum(pool.counts) == 4600 and pool.remaining == 4600)
		-- e estabiliza sem oscilar: repetir até parar mantém a soma e o degrau
		local rounds = 0
		while #PoolRules.settle(pool, 48, 100, 12) > 0 do
			rounds += 1
			assert(rounds < 1000, "não estabilizou")
		end
		assert(sum(pool.counts) == 4600)
	end)

	test("piscina nova não escorre", function()
		local pool = PoolRules.new(20, 1.6, 10000)
		assert(#PoolRules.settle(pool, 1, 100) == 0)
	end)

	test("o sugador abre uma cratera: o centro desce mais que a borda", function()
		local pool = PoolRules.new(9, 1, 810)
		local x, z = PoolRules.cellCenter(pool, 41)
		PoolRules.collect(pool, x, z, 3, 20, false)
		assert(pool.counts[41] < pool.counts[42] and pool.counts[42] <= pool.counts[43])
	end)

	test("restaurar dados inválidos devolve piscina cheia", function()
		for _, bad in { nil :: any, "x", { 1, 2 }, table.create(256, -1), table.create(256, 0), table.create(256, 0 / 0) } do
			local pool = PoolRules.restore(16, 3, 1000, bad)
			assert(pool.remaining == 1000)
		end
	end)

	test("os formatos são 6, nesta ordem", function()
		local list = PoolShapes.list()
		assert(#list == 6)
		assert(list[1] == "Quadrada" and list[2] == "Redonda" and list[3] == "Retangular" and list[4] == "Cruz"
			and list[5] == "Losango" and list[6] == "L")
	end)

	test("cada formato tem a quantidade esperada de células ativas", function()
		local expected = { Quadrada = 784, Redonda = 616, Retangular = 448, Cruz = 384, Losango = 420, L = 343 }
		for name, count in expected do
			local mask = PoolShapes.mask(name, 28)
			assert(PoolShapes.activeCount(mask) == count, name .. ": " .. PoolShapes.activeCount(mask))
		end
	end)

	test("formatos simétricos giram 180 graus; o L espelha na diagonal", function()
		for _, name in { "Quadrada", "Redonda", "Retangular", "Cruz", "Losango" } do
			local mask = PoolShapes.mask(name, 20)
			for r = 1, 20 do
				for c = 1, 20 do
					assert(mask[r][c] == mask[21 - r][21 - c], name)
				end
			end
		end
		local l = PoolShapes.mask("L", 20)
		for r = 1, 20 do
			for c = 1, 20 do
				assert(l[r][c] == l[21 - c][21 - r], "L")
			end
		end
	end)

	test("o meio da borda esquerda é ativo em todos os formatos (ancora da escada)", function()
		for _, size in { 28, 32, 36 } do
			local mid = math.floor(size / 2) + 1
			for _, name in PoolShapes.list() do
				assert(PoolShapes.contains(PoolShapes.mask(name, size), 1, mid), name .. " " .. size)
			end
		end
	end)

	test("o formato da fase é determinístico e varia entre fases", function()
		for phase = 1, 30 do
			for rebirths = 0, 3 do
				assert(PoolShapes.shapeForPhase(phase, rebirths) == PoolShapes.shapeForPhase(phase, rebirths))
			end
		end
		assert(PoolShapes.shapeForPhase(1, 0) == "Quadrada" and PoolShapes.shapeForPhase(2, 3) == "Quadrada",
			"fases 1 e 2 são sempre Quadrada")
		local seen: { [string]: boolean } = {}
		for phase = 3, 8 do
			seen[PoolShapes.shapeForPhase(phase, 0)] = true
		end
		local count = 0
		for _ in seen do
			count += 1
		end
		assert(count == 6, "fases 3-8 deviam cobrir os 6 formatos")
		assert(PoolShapes.shapeForPhase(3, 1) ~= PoolShapes.shapeForPhase(3, 0), "rebirth muda o formato")
	end)

	test("o tamanho da grade e a profundidade visual seguem os tiers", function()
		assert(PoolShapes.gridSizeForPhase(1) == 28 and PoolShapes.gridSizeForPhase(3) == 28)
		assert(PoolShapes.gridSizeForPhase(4) == 32 and PoolShapes.gridSizeForPhase(6) == 32)
		assert(PoolShapes.gridSizeForPhase(7) == 36 and PoolShapes.gridSizeForPhase(99) == 36)
		assert(PoolShapes.depthForPhase(1) == 30 and PoolShapes.depthForPhase(3) == 30)
		assert(PoolShapes.depthForPhase(4) == 55 and PoolShapes.depthForPhase(6) == 55)
		assert(PoolShapes.depthForPhase(7) == 80 and PoolShapes.depthForPhase(99) == 80)
	end)

	test("contorno liso segue o desenho, não a escadinha das células", function()
		-- Losango: 4 pontas nos meios das bordas, diagonais retas entre elas
		local diamond = PoolShapes.outline("Losango", 32, 1.6)
		assert(#diamond == 4)
		assert(math.abs(diamond[1].x) < 0.001 and math.abs(diamond[1].z + 25.6) < 0.001)
		assert(math.abs(diamond[2].x - 25.6) < 0.001 and math.abs(diamond[2].z) < 0.001)
		-- Redonda: muitos pontos, todos sobre o círculo inscrito
		local circle = PoolShapes.outline("Redonda", 36, 1.6)
		assert(#circle == 36)
		for _, p in circle do
			assert(math.abs(math.sqrt(p.x * p.x + p.z * p.z) - 28.8) < 0.001)
		end
		-- Cruz tem 12 cantos, L tem 6, e nenhum ponto sai da grade
		assert(#PoolShapes.outline("Cruz", 36, 1.6) == 12)
		assert(#PoolShapes.outline("L", 36, 1.6) == 6)
		for _, name in PoolShapes.list() do
			for _, p in PoolShapes.outline(name, 32, 1.6) do
				assert(math.abs(p.x) <= 25.6 + 0.001 and math.abs(p.z) <= 25.6 + 0.001, name)
			end
		end
		-- formato desconhecido cai no quadrado, igual à máscara
		assert(#PoolShapes.outline("Tubarao", 32, 1.6) == 4)
	end)

	test("contains da máscara só aceita célula ativa dentro da grade", function()
		local mask = PoolShapes.mask("Redonda", 20)
		assert(PoolShapes.contains(mask, 10, 10) and PoolShapes.contains(mask, 1, 11))
		assert(not PoolShapes.contains(mask, 1, 1) and not PoolShapes.contains(mask, 0, 10))
		assert(not PoolShapes.contains(mask, 21, 10) and not PoolShapes.contains(mask, 10, 0))
	end)

	test("a soma das colunas é o total real em todos os formatos, sem multiplicador", function()
		for _, name in PoolShapes.list() do
			local pool = PoolRules.new(20, 1.6, 10000, name)
			assert(pool.unit == nil, name .. " não pode ter unit")
			assert(sum(pool.counts) == 10000 and pool.remaining == 10000)
			for i, count in pool.counts do
				if not PoolRules.isActive(pool, i) then
					assert(count == 0, name .. " célula inativa com itens")
				end
			end
		end
	end)

	test("fora da máscara não contém, não coleta e não escorre", function()
		local pool = PoolRules.new(20, 1.6, 10000, "Cruz")
		local cornerX, cornerZ = PoolRules.cellCenter(pool, 1) -- canto: inativo na Cruz
		assert(not PoolRules.contains(pool, cornerX, cornerZ))
		assert(PoolRules.collect(pool, cornerX, cornerZ, 0, 100, false) == 0)
		-- dado estranho numa célula inativa: nem coleta com ímã nem escorre para as ativas
		pool.counts[1] = 500
		pool.remaining += 500
		pool.total += 500
		assert(PoolRules.collect(pool, 0, 0, 0, pool.remaining, true) == 10000)
		assert(pool.counts[1] == 500 and pool.remaining == 500)
		PoolRules.settle(pool, 1, 100)
		assert(pool.counts[1] == 500, "inativa não pode escorrer")
		assert(sum(pool.counts) == 500)
	end)

	test("save antigo com unit é ignorado sem quebrar", function()
		local saved = table.create(400, 2)
		saved.unit = 50 -- campo antigo: cada bolinha desenhada valia 50 itens
		local pool = PoolRules.restore(20, 1.6, 1000, saved)
		assert(pool.remaining == 800 and pool.unit == nil)
		local wrapped = { counts = table.create(400, 2), unit = 50 }
		local pool2 = PoolRules.restore(20, 1.6, 1000, wrapped)
		assert(pool2.remaining == 800 and pool2.unit == nil)
	end)

	test("restaurar redistribui itens de células hoje inativas sem mudar o restante", function()
		local square = PoolRules.new(20, 1.6, 1000, "Quadrada")
		local diamond = PoolRules.restore(20, 1.6, 1000, square.counts, "Losango")
		assert(diamond.remaining == 1000 and sum(diamond.counts) == 1000)
		for i, count in diamond.counts do
			if not PoolRules.isActive(diamond, i) then
				assert(count == 0, "inativa com itens depois de restaurar")
			end
		end
	end)
end
