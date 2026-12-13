--!strict
-- A piscina como DADOS: uma grade de colunas; cada coluna guarda quantos ITENS empilhados tem, e a
-- soma das colunas é exatamente o que falta. Contagem real: 1 item coletado = 1 item na mochila e
-- na venda. Não existe mais `unit` (antes, cada bolinha desenhada valia vários itens nas piscinas
-- gigantes) nem `MaxBalls` na lógica: o desenho continua quantizado, mas só no cliente
-- (PoolController calcula o próprio renderUnit a partir do total; a economia nunca vê essa
-- quantização). Módulo puro.
--
-- A grade tem `cells` x `cells` células, mas só as ativas da máscara do formato (`shape`, ver
-- PoolShapes) guardam itens; as inativas ficam sempre em 0 e nunca recebem, cedem nem seguram
-- itens — nem por coleta, nem por escorrimento, nem por restauração de save.
--
-- Coordenadas locais: (0, 0) é o centro da piscina; x e z em studs.
-- Índice da célula: (linha z) * cells + (coluna x) + 1.

-- PoolShapes entra por script.Parent no Roblox e por caminho relativo nos testes (o CLI Luau
-- não tem `script`); os dois jeitos carregam o mesmo módulo.
local PoolShapes = if script ~= nil
	then require(script.Parent.PoolShapes)
	else require("./PoolShapes")

local PoolRules = {}

export type Pool = {
	cells: number,
	cellSize: number,
	total: number,
	remaining: number,
	counts: { number },
	shape: string,
	phase: number,
	rebirths: number,
	mask: { { boolean } },
	active: { number }, -- índices das células ativas, em ordem
}

function PoolRules.new(gridSize: number, cellSize: number, total: number, shape: string?, phase: number?, rebirths: number?): Pool
	shape = shape or "Quadrada"
	phase = phase or 1
	rebirths = rebirths or 0
	local mask = PoolShapes.mask(shape, gridSize)
	local active: { number } = {}
	for row = 1, gridSize do
		for col = 1, gridSize do
			if mask[row][col] then
				table.insert(active, (row - 1) * gridSize + col)
			end
		end
	end
	local n = #active
	local counts = table.create(gridSize * gridSize, 0)
	if n > 0 and total > 0 then
		-- o total se reparte só entre as ativas; a sobra fica espalhada, não só numa borda (389 é primo)
		local base = total // n
		for _, i in active do
			counts[i] = base
		end
		for j = 0, total % n - 1 do
			counts[active[(j * 389) % n + 1]] += 1
		end
	end
	return {
		cells = gridSize,
		cellSize = cellSize,
		total = total,
		remaining = total,
		counts = counts,
		shape = shape,
		phase = phase,
		rebirths = rebirths,
		mask = mask,
		active = active,
	}
end

function PoolRules.cellCenter(pool: Pool, index: number): (number, number)
	local col = (index - 1) % pool.cells
	local row = (index - 1) // pool.cells
	local half = pool.cells * pool.cellSize / 2
	return (col + 0.5) * pool.cellSize - half, (row + 0.5) * pool.cellSize - half
end

-- A célula (coluna, linha) 0-based é ativa?
local function activeAt(pool: Pool, index: number): boolean
	local col = (index - 1) % pool.cells + 1
	local row = (index - 1) // pool.cells + 1
	return PoolShapes.contains(pool.mask, col, row)
end

function PoolRules.isActive(pool: Pool, index: number): boolean
	return activeAt(pool, index)
end

-- O ponto (x, z) está dentro de uma célula ATIVA? Fora da grade ou sobre célula inativa, não.
function PoolRules.contains(pool: Pool, x: number, z: number): boolean
	local half = pool.cells * pool.cellSize / 2
	local col = math.floor((x + half) / pool.cellSize) + 1
	local row = math.floor((z + half) / pool.cellSize) + 1
	return PoolShapes.contains(pool.mask, col, row)
end

-- Distância (em studs) até a célula ATIVA mais próxima com itens, ou nil se não houver
-- nenhuma dentro de `maxRadius`. Mede até o centro da célula e ignora inativas e vazias.
-- É a base de `vacuumNear` abaixo: o servidor liga o som do sugador quando o jogador
-- CHEGA PERTO das bolinhas, antes de sugar a primeira.
function PoolRules.nearestDistance(pool: Pool, x: number, z: number, maxRadius: number): number?
	local best: number? = nil
	local limit = maxRadius * maxRadius
	for _, i in pool.active do
		if pool.counts[i] > 0 then
			local cx, cz = PoolRules.cellCenter(pool, i)
			local d2 = (cx - x) ^ 2 + (cz - z) ^ 2
			if d2 <= limit and (best == nil or d2 < best * best) then
				best = math.sqrt(d2)
			end
		end
	end
	return best
end

-- Proximidade do sugador (0..1) para o som: 1 em cima das bolinhas, 0 na borda do alcance
-- de coleta + margem. Com a mochila cheia não há o que sugar, então é 0 mesmo em cima
-- das bolinhas: sem isso o loop do aspirador ficava ligado (até 40% do volume) parado
-- sobre a piscina cheia. Quando vende e abre espaço, volta a subir sozinho no próximo
-- tick do servidor — o cliente só faz o fade para o valor que chega aqui.
function PoolRules.vacuumNear(pool: Pool, x: number, z: number, reach: number, freeSpace: number): number
	if freeSpace <= 0 then
		return 0
	end
	local nearest = PoolRules.nearestDistance(pool, x, z, reach)
	if nearest == nil then
		return 0
	end
	return math.clamp(1 - nearest / reach, 0, 1)
end

-- Quantas camadas por coluna de distância tem a cratera que o sugador abre.
local DIG_SLOPE = 3

-- Tira até `amount` itens ao alcance de (x, z), abrindo uma cratera em cone: o centro desce mais que as
-- bordas, e depois `settle` faz os vizinhos escorrerem para dentro.
-- `anywhere` ignora o raio (ímã e pets). Retorna (quantidade, colunas alteradas).
function PoolRules.collect(pool: Pool, x: number, z: number, radius: number, amount: number, anywhere: boolean): (number, { number })
	amount = math.floor(math.min(amount, pool.remaining))
	local changed: { number } = {}
	if amount <= 0 then
		return 0, changed
	end

	-- o desnível da cratera é medido em CAMADAS desenhadas, não em itens crus: a pilha
	-- desenhada tem ~40 camadas em qualquer fase, então uma camada vale average/40 itens.
	-- Antes o desnível era proporcional à coluna inteira e a coleta abria um buraco
	-- estreito e fundo, com o resto da piscina parado na altura máxima — a sensação era
	-- de que os itens não sumiam nem a pilha afundava. Agora o cone é largo: a área ao
	-- alcance desce junta, o centro só um pouco mais que a borda.
	local average = if #pool.active > 0 then pool.total / #pool.active else 0
	local layerItems = math.max(1, average / 40)
	local near: { { i: number, d: number, off: number } } = {}
	-- a meia célula extra garante que a coluna sob o jogador sempre conta
	local reach = radius + pool.cellSize / 2
	for i, count in pool.counts do
		if count > 0 and activeAt(pool, i) then
			local cx, cz = PoolRules.cellCenter(pool, i)
			local d = (cx - x) ^ 2 + (cz - z) ^ 2
			if anywhere or d <= reach * reach then
				table.insert(near, { i = i, d = d, off = DIG_SLOPE * layerItems * math.sqrt(d) / pool.cellSize })
			end
		end
	end
	table.sort(near, function(a, b)
		if a.d == b.d then
			return a.i < b.i
		end
		return a.d < b.d
	end)

	local left = amount
	-- coletas grandes saem em punhados, para o servidor não contar item por item
	local handful = math.max(1, math.ceil(amount / 160))
	local touched: { [number]: boolean } = {}
	while left > 0 do
		local best = 0
		local bestScore = -math.huge
		for _, entry in near do
			local count = pool.counts[entry.i]
			if count > 0 and count - entry.off > bestScore then
				best, bestScore = entry.i, count - entry.off
			end
		end
		if best == 0 then
			break
		end
		local grab = math.min(handful, left, pool.counts[best])
		pool.counts[best] -= grab
		left -= grab
		if not touched[best] then
			touched[best] = true
			table.insert(changed, best)
		end
	end

	local taken = amount - left
	pool.remaining -= taken
	return taken, changed
end

-- Escorrimento: enquanto uma coluna estiver mais de `maxStep` itens acima de uma vizinha ATIVA, o
-- topo rola para a vizinha mais baixa. Faz no máximo `maxMoves` por chamada, então o monte
-- desmorona aos poucos. Cada movimento leva até `chunk` itens de uma vez (padrão 1): nas
-- piscinas grandes o servidor passa chunk = renderUnit (uma camada desenhada), senão escorrer
-- 15 itens por tick numa piscina de 250 mil não fazia a pilha afundar nunca. A contagem
-- continua real — o bloco é só quantos itens rolam juntos. Retorna os movimentos em trios
-- (origem, destino, quantidade), na ordem em que aconteceram.
function PoolRules.settle(pool: Pool, maxStep: number, maxMoves: number, chunk: number?): { number }
	local block = math.max(1, math.floor(chunk or 1))
	local moves: { number } = {}
	local cells = pool.cells
	local counts = pool.counts
	local n = cells * cells
	local made = 0
	local moved = true
	local passes = 0
	while moved and made < maxMoves and passes < 60 do
		passes += 1
		moved = false
		for k = 0, n - 1 do
			-- ordem embaralhada, para não escorrer sempre para o mesmo lado
			local i = (k * 389 + pool.remaining) % n + 1
			-- inativa nunca guarda item; se algum dado estranho a encheu, ela não escorre nem recebe
			if not activeAt(pool, i) then
				continue
			end
			local height = counts[i]
			if height > maxStep then
				local col = (i - 1) % cells
				local target, low = 0, height - maxStep
				if col > 0 and activeAt(pool, i - 1) and counts[i - 1] < low then
					target, low = i - 1, counts[i - 1]
				end
				if col < cells - 1 and activeAt(pool, i + 1) and counts[i + 1] < low then
					target, low = i + 1, counts[i + 1]
				end
				if i > cells and activeAt(pool, i - cells) and counts[i - cells] < low then
					target, low = i - cells, counts[i - cells]
				end
				if i <= n - cells and activeAt(pool, i + cells) and counts[i + cells] < low then
					target, low = i + cells, counts[i + cells]
				end
				if target ~= 0 then
					-- no máximo metade do excesso: o bloco nunca passa do ponto e volta
					local amount = math.min(block, math.ceil((height - maxStep - low) / 2))
					counts[i] -= amount
					counts[target] += amount
					table.insert(moves, i)
					table.insert(moves, target)
					table.insert(moves, amount)
					made += 1
					moved = true
					if made >= maxMoves then
						break
					end
				end
			end
		end
	end
	return moves
end

-- Reconstrói uma piscina a partir das contagens salvas; dados inválidos viram piscina cheia.
-- `saved` aceita a lista de contagens ou uma tabela com o campo `counts` (e, se houver, `unit`,
-- que é ignorado: saves antigos guardavam quantos itens cada bolinha desenhada valia, e esse
-- multiplicador não existe mais). Itens salvos em células hoje inativas (o formato da fase
-- mudou) são redistribuídos entre as ativas, sem mudar o total restante.
function PoolRules.restore(gridSize: number, cellSize: number, total: number, saved: any, shape: string?, phase: number?, rebirths: number?): Pool
	local pool = PoolRules.new(gridSize, cellSize, total, shape, phase, rebirths)
	if type(saved) == "table" and type(saved.counts) == "table" then
		saved = saved.counts -- ignora saved.unit e qualquer outro campo
	end
	if type(saved) ~= "table" or #saved ~= gridSize * gridSize then
		return pool
	end
	local remaining = 0
	local counts = table.create(gridSize * gridSize, 0)
	for i = 1, gridSize * gridSize do
		local v = saved[i]
		if type(v) ~= "number" or v ~= v or v < 0 or v > total then
			return pool
		end
		counts[i] = math.floor(v)
		remaining += counts[i]
	end
	if remaining <= 0 or remaining > total then
		return pool
	end
	-- tira os itens das inativas e os espalha entre as ativas, mantendo o restante
	local stray = 0
	for i = 1, gridSize * gridSize do
		if counts[i] > 0 and not activeAt(pool, i) then
			stray += counts[i]
			counts[i] = 0
		end
	end
	if stray > 0 and #pool.active > 0 then
		local base = stray // #pool.active
		for _, i in pool.active do
			counts[i] += base
		end
		for j = 0, stray % #pool.active - 1 do
			counts[pool.active[(j * 389) % #pool.active + 1]] += 1
		end
	end
	pool.counts = counts
	pool.remaining = remaining
	return pool
end

return PoolRules
