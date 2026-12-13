--!strict
-- Fase 4: tutorial, desenho das peças, botão de voltar e sons.
local Audio = require("../../src/shared/Config/Audio")
local Config = require("../../src/shared/Config/Game")
local GameRules = require("../../src/shared/Logic/GameRules")
local Layout = require("../../src/shared/Logic/Layout")
local PoolRules = require("../../src/shared/Logic/PoolRules")
local PetRules = require("../../src/shared/Logic/PetRules")
local MetaRules = require("../../src/shared/Logic/MetaRules")
local StatueRules = require("../../src/shared/Logic/StatueRules")
local Tutorial = require("../../src/shared/Logic/Tutorial")

local R = GameRules.new(Config, PoolRules, PetRules, MetaRules, StatueRules)

return function(test: (string, () -> ()) -> ())
	test("tutorial segue coletar, encher, vender, comprar", function()
		local step = 1
		for _, event in { "collected", "full", "sold", "bought" } do
			local nextStep = Tutorial.advance(step, event)
			assert(nextStep == step + 1, event)
			step = nextStep
		end
		assert(step == Tutorial.DONE)
		assert(Tutorial.advance(Tutorial.DONE, "collected") == Tutorial.DONE)
		assert(Tutorial.advance(2, "sold") == 4, "vender antes de encher também vale")
		assert(Tutorial.advance(1, "bought") == 1)
		assert(#Tutorial.Texts == Tutorial.DONE - 1)
	end)

	test("tutorial é salvo e veterano não o vê", function()
		local s = R.newState()
		s.tutorial = 3
		assert(R.deserialize(R.serialize(s)).tutorial == 3)
		assert(R.deserialize({ totalCollected = 50 }).tutorial == Tutorial.DONE)
		assert(R.deserialize({}).tutorial == 1)
	end)

	test("começa com 8 mil bolinhas pegando 6 por vez", function()
		local s = R.newState()
		assert(s.pool.total == 8000 and s.pool.remaining == 8000)
		assert(R.stat(s, "Collector") == 6)
		-- a fase 1 é Quadrada cheia: o centro (0,0) é ativo
		local x, z = PoolRules.cellCenter(s.pool, s.pool.active[1])
		local grabs = {}
		for _ = 1, 20 do -- 4 segundos em ticks de 0,2 s
			local taken = R.collect(s, x, z, 0.2)
			table.insert(grabs, taken)
			assert(taken <= 6, "pegou mais que o Coletor de uma vez")
		end
		-- 4 s a 24 bolinhas/s dariam 96, mas as colunas ao alcance esvaziam (82) e o teste
		-- não escorre: no jogo o escorrimento repõe as colunas ao redor
		assert(s.carried == 82 and s.pool.remaining == R.phaseItems(1) - 82)
		s.upgrades.Collector = 4
		-- célula nova no meio, com as colunas cheias
		local cell = s.pool.active[math.floor(#s.pool.active / 2)]
		local x2, z2 = PoolRules.cellCenter(s.pool, cell)
		assert(R.collect(s, x2, z2, 0.25) == R.statAt("Collector", 4))
	end)

	test("a piscina inicial tem ~15 studs e as seguintes afundam, até o teto do tier", function()
		-- fase 1: 8000 itens / 784 células Quadrada 28 = 11 camadas x 1,35 = 14,85 studs
		assert(R.phaseDepth(1) > 10 and R.phaseDepth(1) < 20, "fase 1: " .. R.phaseDepth(1))
		assert(R.phaseDepth(4) > 40, "fase 4: " .. R.phaseDepth(4))
		assert(R.phaseDepth(9) <= 96, "fase 9: " .. R.phaseDepth(9))
		assert(R.phaseDepth(24) <= 96, "fase 24: " .. R.phaseDepth(24))
	end)

	test("voltar só teleporta quem está longe", function()
		for i = 1, Config.Server.Plots do
			local p = Layout.plot(Config, i)
			assert(not Layout.isAway(Config, i, p.x, p.z))
			assert(not Layout.isAway(Config, i, p.x + 23, p.z - 23))
			assert(not Layout.isAway(Config, i, p.sellX, p.sellZ))
			assert(Layout.isAway(Config, i, p.x + 72, p.z))
			assert(Layout.isAway(Config, i, p.x, p.z + p.front * 60))
		end
	end)

	test("temas e sons estão completos", function()
		for _, theme in Config.Themes do
			assert(#theme.Colors > 0 and theme.Item ~= "", theme.Name)
		end
		for _, name in { "Collect", "Full", "Sold", "Bought", "NoCoins", "Cleared", "Rebirth" } do
			local cue = Audio.Cues[name]
			assert(cue and #cue.Notes > 0, name)
		end
	end)
end
