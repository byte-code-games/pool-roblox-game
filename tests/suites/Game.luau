--!strict
local Config = require("../../src/shared/Config/Game")
local GameRules = require("../../src/shared/Logic/GameRules")
local Layout = require("../../src/shared/Logic/Layout")
local PoolRules = require("../../src/shared/Logic/PoolRules")
local PoolShapes = require("../../src/shared/Logic/PoolShapes")
local PetRules = require("../../src/shared/Logic/PetRules")
local MetaRules = require("../../src/shared/Logic/MetaRules")
local StatueRules = require("../../src/shared/Logic/StatueRules")

local R = GameRules.new(Config, PoolRules, PetRules, MetaRules, StatueRules)

return function(test: (string, () -> ()) -> ())
	test("piscinas começam em 8 mil e seguem 20k, 30k, 50k, 120k... sem parar", function()
		local expected = { 8000, 20000, 30000, 50000, 120000, 250000, 500000, 1e6, 2e6, 5e6, 1e7, 2e7, 5e7, 1e8, 2e8 }
		for phase, size in expected do
			assert(R.phaseItems(phase) == size, "fase " .. phase .. " = " .. R.phaseItems(phase))
		end
	end)

	test("piscinas gigantes não ficam mais fundas que o teto do tier e contam item por item", function()
		for phase = 1, 24 do
			local total = R.phaseItems(phase)
			local pool = PoolRules.new(PoolShapes.gridSizeForPhase(phase), Config.Pool.CellSize, total,
				PoolShapes.shapeForPhase(phase, 0), phase, 0)
			local sum = 0
			for _, count in pool.counts do
				sum += count
			end
			assert(sum == total, phase .. ": soma " .. sum .. " != " .. total)
			assert(pool.unit == nil, "a lógica não pode ter unit")
			assert(R.phaseDepth(phase, 0) <= 96, phase .. ": profundidade " .. R.phaseDepth(phase, 0))
			-- o desenho quantiza, mas só no cliente: a profundidade visual cabe no tier
			assert(R.renderUnit(phase, 0) >= 1)
		end
	end)

	test("coleta e escorrimento em piscina gigante não perdem itens", function()
		local pool = PoolRules.new(PoolShapes.gridSizeForPhase(9), Config.Pool.CellSize, 1000000,
			PoolShapes.shapeForPhase(9, 0), 9, 0)
		local taken = PoolRules.collect(pool, 0, 0, 3, 12345, false)
		assert(taken == 12345 and pool.remaining == 1000000 - 12345)
		PoolRules.settle(pool, 1, 60)
		local sum = 0
		for _, count in pool.counts do
			assert(count >= 0)
			sum += count
		end
		assert(sum == pool.remaining)
		taken = PoolRules.collect(pool, 0, 0, 0, pool.remaining, true)
		assert(pool.remaining == 0 and taken == 1000000 - 12345)
	end)

	test("os temas se repetem em ciclo", function()
		assert(R.theme(1).Name == Config.Themes[1].Name)
		assert(R.theme(#Config.Themes + 1).Name == Config.Themes[1].Name)
	end)

	test("coletar enche a mochila até o limite e vender paga", function()
		local s = R.newState()
		for i = 0, 200 do
			R.collect(s, (i % 14) * 3 - 20, 0, 0.2)
		end
		assert(s.carried == math.floor(R.stat(s, "Backpack")), "mochila: " .. s.carried)
		assert(R.sell(s) == s.coins and s.coins > 0)
		assert(s.carried == 0 and R.sell(s) == 0)
	end)

	test("fora da piscina não coleta", function()
		local s = R.newState()
		assert(R.collect(s, 100, 0, 1) == 0)
	end)

	test("upgrade cobra, melhora e recusa sem moedas", function()
		local s = R.newState()
		local ok, reason = R.buyUpgrade(s, "Backpack")
		assert(not ok and reason == "NoCoins")
		s.coins = 1000000
		local before = R.stat(s, "Backpack")
		assert(R.buyUpgrade(s, "Backpack"))
		assert(R.stat(s, "Backpack") > before and s.coins < 1000000)
		assert(not R.buyUpgrade(s, "Hack"))
	end)

	test("upgrade para no nível máximo", function()
		local s = R.newState()
		s.coins = 1e300
		local def = R.upgradeDef("Range")
		for _ = 1, def.MaxLevel do
			assert(R.buyUpgrade(s, "Range"))
		end
		local ok, reason = R.buyUpgrade(s, "Range")
		assert(not ok and reason == "MaxLevel")
	end)

	test("limpar a piscina passa de fase com bônus; fases 1-2 são quadradas e a 3 muda o formato", function()
		local s = R.newState()
		assert(R.tryAdvance(s) == nil)
		local shape = s.pool.shape
		assert(shape == "Quadrada", "a fase 1 é sempre Quadrada")
		PoolRules.collect(s.pool, 0, 0, 0, s.pool.total, true)
		local clear = R.tryAdvance(s)
		assert(clear and clear.bonus > 0 and s.phase == 2)
		assert(s.pool.remaining == R.phaseItems(2))
		assert(s.pool.shape == shape, "a fase 2 repete o formato da fase 1")
		assert(s.pool.cells == PoolShapes.gridSizeForPhase(2))
		PoolRules.collect(s.pool, 0, 0, 0, s.pool.total, true)
		assert(R.tryAdvance(s))
		assert(s.phase == 3 and s.pool.shape == "Cruz", "a fase 3 é Cruz")
		assert(s.pool.cells == PoolShapes.gridSizeForPhase(3))
	end)

	test("o ímã permite terminar a piscina parado", function()
		local s = R.newState()
		PoolRules.collect(s.pool, 0, 0, 0, s.pool.total - 20, true)
		-- a fase 1 é Quadrada cheia: o centro (0,0) é ativo, então o ímã puxa do meio
		local x, z = PoolRules.cellCenter(s.pool, s.pool.active[1])
		for _ = 1, 100 do
			R.collect(s, x, z, 0.2)
		end
		assert(s.pool.remaining == 0, "sobraram " .. s.pool.remaining)
	end)

	test("rebirth exige a fase, zera o progresso e mantém o total", function()
		local s = R.newState()
		assert(not R.rebirth(s))
		s.phase = R.rebirthPhase(0)
		s.coins = 500
		s.totalCollected = 123
		s.upgrades.Backpack = 3
		assert(R.rebirth(s))
		assert(s.rebirths == 1 and s.phase == 1 and s.coins == 0)
		assert(next(s.upgrades) == nil and s.totalCollected == 123)
		assert(R.itemValue(1, 1) > R.itemValue(1, 0))
		assert(R.rebirthPhase(1) > R.rebirthPhase(0))
	end)

	test("volumes são salvos e valores inválidos ficam dentro de 0 a 10", function()
		local s = R.newState()
		s.music, s.sfx = 0, 3
		local back = R.deserialize(R.serialize(s))
		assert(back.music == 0 and back.sfx == 3)
		local bad = R.deserialize({ music = 99, sfx = -4 })
		assert(bad.music == 10 and bad.sfx == R.newState().sfx)
	end)

	test("terrenos não se sobrepõem e a venda fica fora da piscina", function()
		local size = Config.Pool.Cells * Config.Pool.CellSize
		for i = 1, Config.Server.Plots do
			local a = Layout.plot(Config, i)
			assert(math.abs(a.sellZ - a.z) - Config.World.SellPadSize / 2 > size / 2)
			assert(Layout.onSellPad(Config, i, a.sellX, a.sellZ))
			assert(not Layout.onSellPad(Config, i, a.x, a.z))
			for j = i + 1, Config.Server.Plots do
				local b = Layout.plot(Config, j)
				assert(math.abs(a.x - b.x) > size + 2 or math.abs(a.z - b.z) > size + 2)
			end
		end
	end)
end
