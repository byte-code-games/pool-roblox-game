--!strict
-- Alocação de terrenos para 8 jogadores e espaçamento das 8 piscinas. Puro, sem Studio.
local Config = require("../../src/shared/Config/Game")
local Layout = require("../../src/shared/Logic/Layout")
local Plots = require("../../src/shared/Logic/Plots")

local function fake(id: number)
	return { id = id, left = false }
end

local function gone(owner: any): boolean
	return owner.left
end

return function(test: (string, () -> ()) -> ())
	test("8 terrenos: 8 alocações distintas, o 9º fica sem terreno", function()
		local a = Plots.new(Config.Server.Plots)
		assert(Config.Server.Plots == 8)
		local seen: { [number]: boolean } = {}
		for i = 1, 8 do
			local index = Plots.assign(a, fake(i), gone)
			assert(index ~= nil and not seen[index], "terreno repetido: " .. tostring(index))
			seen[index] = true
		end
		assert(Plots.assign(a, fake(9), gone) == nil)
	end)

	test("liberar e realocar devolve o mesmo terreno", function()
		local a = Plots.new(8)
		local first, second = fake(1), fake(2)
		assert(Plots.assign(a, first, gone) == 1)
		assert(Plots.assign(a, second, gone) == 2)
		Plots.release(a, first)
		assert(Plots.indexOf(a, first) == nil)
		assert(Plots.assign(a, fake(3), gone) == 1)
		assert(Plots.assign(a, second, gone) == 2)
	end)

	test("alocar duas vezes o mesmo jogador devolve o mesmo terreno", function()
		local a = Plots.new(8)
		local player = fake(1)
		assert(Plots.assign(a, player, gone) == 1)
		assert(Plots.assign(a, player, gone) == 1)
	end)

	test("terreno de quem saiu é reaproveitado antes da liberação adiada", function()
		-- Saiu e entrou rápido: a liberação do servidor é adiada para o salvamento, mas o
		-- terreno não pode ficar preso — senão o jogador seria expulso de um servidor cheio.
		local a = Plots.new(8)
		local players = {}
		for i = 1, 8 do
			players[i] = fake(i)
			Plots.assign(a, players[i], gone)
		end
		players[3].left = true -- saiu; release ainda não rodou
		local back = fake(9)
		assert(Plots.assign(a, back, gone) == 3)
		assert(Plots.indexOf(a, players[3]) == nil)
	end)

	test("liberação adiada de quem saiu não rouba o terreno do novo dono", function()
		local a = Plots.new(8)
		local old = fake(1)
		assert(Plots.assign(a, old, gone) == 1)
		old.left = true
		local new = fake(2)
		assert(Plots.assign(a, new, gone) == 1)
		Plots.release(a, old) -- a liberação adiada chega depois do reaproveitamento
		assert(Plots.indexOf(a, new) == 1)
		assert(Plots.assign(a, fake(3), gone) == 2)
	end)

	test("8 piscinas cabem no espaçamento: sem sobreposição e dentro do mapa", function()
		local half = Config.Pool.Cells * Config.Pool.CellSize / 2
		local g = Layout.groundHalf(Config)
		local plots = {}
		for i = 1, Config.Server.Plots do
			local p = Layout.plot(Config, i)
			assert(math.abs(p.x) + half <= g.x and math.abs(p.z) + half <= g.z, "piscina fora do gramado")
			assert(math.abs(p.sellX) <= g.x and math.abs(p.sellZ) <= g.z, "área de venda fora do gramado")
			-- o jardim atrás da piscina também cabe no gramado
			assert(math.abs(p.z) + half + Config.Statues.Gap + Config.Statues.Depth <= g.z, "jardim fora do gramado")
			table.insert(plots, p)
		end
		for i = 1, #plots do
			for j = i + 1, #plots do
				local dx = plots[i].x - plots[j].x
				local dz = plots[i].z - plots[j].z
				-- centros a pelo menos uma piscina + 20 studs de folga
				assert(math.sqrt(dx * dx + dz * dz) >= half * 2 + 20, "piscinas perto demais")
			end
		end
	end)

	test("dispersão v0.17.0: deck a deck com folga e corredor largo no meio", function()
		-- antes: espaçamento 80 e fileiras a 56 — deck vizinho a 10,4 studs e vão de 54,4
		-- no corredor. Agora: 160 e 140.
		assert(Config.World.PlotSpacingX >= 160, "espaçamento não dobrou")
		assert(Config.World.RowDistance >= 140, "fileiras continuam perto")
		local half = Config.Pool.Cells * Config.Pool.CellSize / 2
		local deck = half + 1 + 5 -- borda da piscina + deck em volta
		local p1, p2 = Layout.plot(Config, 1), Layout.plot(Config, 2)
		assert(p2.x - p1.x - deck * 2 >= 80, "lotes vizinhos grudados")
		local top, bottom = Layout.plot(Config, 1), Layout.plot(Config, 5)
		assert((bottom.z - top.z) - half * 2 >= 200, "corredor estreito demais")
	end)

	test("praça: 4 nascimentos distintos dentro da praça e longe do chafariz", function()
		local plaza = Layout.plaza(Config)
		assert(plaza.x == 0 and plaza.z == 0 and plaza.radius == 48)
		assert(Layout.PLAZA_SPAWNS == 4)
		local seen: { [string]: boolean } = {}
		for i = 1, Layout.PLAZA_SPAWNS do
			local s = Layout.plazaSpawn(Config, i)
			local d = math.sqrt(s.x * s.x + s.z * s.z)
			assert(math.abs(d - Layout.PLAZA_SPAWN_RADIUS) < 0.01, "nascimento fora do círculo")
			assert(d > 12, "nascimento em cima do chafariz")
			assert(d < plaza.radius, "nascimento fora da praça")
			local key = string.format("%d,%d", math.floor(s.x), math.floor(s.z))
			assert(not seen[key], "nascimento repetido")
			seen[key] = true
		end
	end)

	test("caminhos: cada lote tem caminho da rua até a área de venda", function()
		for i = 1, Config.Server.Plots do
			local path = Layout.pathToPlot(Config, i)
			local p = Layout.plot(Config, i)
			assert(path.x == p.x and path.z2 == p.sellZ, "caminho não chega na venda")
			assert(math.abs(path.z1) == 12, "caminho não começa na beira da rua")
			assert(math.abs(path.z2 - path.z1) > 50, "caminho curto demais")
		end
	end)

	test("claim: dois jogadores disputam o mesmo lote, só o primeiro fica", function()
		local a = Plots.new(8)
		local first, second = fake(1), fake(2)
		assert(Plots.claim(a, first, 3, gone) == 3)
		assert(Plots.claim(a, second, 3, gone) == nil, "segundo pegou o lote do primeiro")
		assert(Plots.indexOf(a, second) == nil)
		assert(Plots.claim(a, second, 4, gone) == 4, "segundo não conseguiu outro lote")
		-- idempotente: pedir de novo o próprio lote devolve o mesmo
		assert(Plots.claim(a, first, 3, gone) == 3)
		-- já tem lote: não troca, mesmo pedindo outro livre (ver D-050)
		assert(Plots.claim(a, first, 5, gone) == 3)
		assert(Plots.ownerOf(a, 5) == nil)
	end)

	test("claim: lote de quem saiu é reaproveitado e o mapa antigo é limpo", function()
		local a = Plots.new(8)
		local old, new = fake(1), fake(2)
		assert(Plots.claim(a, old, 2, gone) == 2)
		old.left = true -- saiu; release ainda não rodou
		assert(Plots.claim(a, new, 2, gone) == 2)
		assert(Plots.indexOf(a, old) == nil)
		Plots.release(a, old) -- a liberação adiada chega depois
		assert(Plots.indexOf(a, new) == 2)
	end)

	test("claim: índice fora do alcance não atribui nada", function()
		local a = Plots.new(8)
		local player = fake(1)
		assert(Plots.claim(a, player, 0, gone) == nil)
		assert(Plots.claim(a, player, 9, gone) == nil)
		assert(Plots.claim(a, player, 2.5, gone) == nil)
		assert(Plots.indexOf(a, player) == nil)
		assert(#Plots.list(a) == 0)
	end)

	test("lote liberado ao sair fica livre para o próximo jogador", function()
		local a = Plots.new(8)
		local first, second = fake(1), fake(2)
		assert(Plots.claim(a, first, 6, gone) == 6)
		Plots.release(a, first)
		assert(Plots.ownerOf(a, 6) == nil)
		assert(Plots.claim(a, second, 6, gone) == 6)
		local states = Plots.list(a)
		assert(#states == 1 and states[1].index == 6 and states[1].owner == second)
	end)

end
