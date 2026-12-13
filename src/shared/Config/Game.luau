--!strict
-- Todos os números de design ficam aqui. Módulo puro (sem tipos do Roblox) para rodar nos testes.
-- Depois de mexer na economia, rode: C:\Tools\luau\luau.exe tests/sim_economy.luau

-- Como o item escorre: Step = degrau que ele aguenta antes de cair (menor = mais líquido);
-- Moves = quantos caem por passo; Seconds = duração da queda; Hop = altura do pulo; Roll = quanto gira;
-- Push = quanto é empurrado por quem passa no meio.
export type Flow = { Step: number, Moves: number, Seconds: number, Hop: number, Roll: number, Push: number }

export type Theme = {
	Name: string,
	Item: string, -- nome no plural; também escolhe os modelos em client/Lib/Items
	Colors: { { number } }, -- RGB 0-255
	Flow: Flow,
}

export type Upgrade = {
	Id: string,
	Name: string,
	Description: string,
	Base: number, -- valor no nível 0
	Growth: number, -- multiplicador por nível (modo "mult")
	Step: number, -- soma por nível (modo "add")
	Mode: "mult" | "add" | "mixed",
	Cost: number,
	CostGrowth: number,
	MaxLevel: number,
}

export type Product = {
	Id: string,
	Name: string,
	Description: string,
	Price: number,
	ProductId: number,
	Pools: number?,
	Boosts: { string }?,
	Seconds: number?,
	Pet: string?,
	Statue: { Id: string, Rarity: string, Grade: number }?,
}

export type Cosmetic = {
	Id: string,
	Slot: string,
	Name: string,
	Pass: string?,
	Coins: number,
	Gems: number,
	Body: { number },
	Hose: { number },
}

local themes: { Theme } = {
	{ Name = "Piscina de Bolinhas", Item = "bolinhas", Flow = { Step = 1, Moves = 60, Seconds = 0.35, Hop = 0.6, Roll = 1, Push = 1 },
		Colors = { { 255, 75, 75 }, { 255, 200, 40 }, { 70, 200, 90 }, { 60, 150, 255 }, { 180, 90, 255 } } },
	{ Name = "Piscina de Doces", Item = "doces", Flow = { Step = 2, Moves = 35, Seconds = 0.35, Hop = 0.3, Roll = 0.6, Push = 0.6 },
		Colors = { { 255, 120, 190 }, { 255, 240, 250 }, { 120, 230, 220 }, { 255, 90, 120 } } },
	{ Name = "Piscina de Frutas", Item = "frutas", Flow = { Step = 1, Moves = 35, Seconds = 0.45, Hop = 0.4, Roll = 0.8, Push = 0.7 },
		Colors = { { 230, 40, 40 }, { 255, 150, 20 }, { 250, 225, 60 }, { 110, 180, 50 }, { 120, 40, 130 } } },
	{ Name = "Piscina de Gelo", Item = "cubos de gelo", Flow = { Step = 3, Moves = 25, Seconds = 0.25, Hop = 0.1, Roll = 0.15, Push = 0.35 },
		Colors = { { 200, 240, 255 }, { 150, 210, 255 }, { 235, 250, 255 } } },
	{ Name = "Piscina de Ouro", Item = "pepitas", Flow = { Step = 2, Moves = 30, Seconds = 0.22, Hop = 0.15, Roll = 0.5, Push = 0.2 },
		Colors = { { 255, 205, 40 }, { 235, 170, 20 }, { 255, 230, 120 } } },
	{ Name = "Piscina de Cristais", Item = "cristais", Flow = { Step = 4, Moves = 15, Seconds = 0.3, Hop = 0.9, Roll = 0.35, Push = 0.15 },
		Colors = { { 90, 255, 230 }, { 190, 100, 255 }, { 255, 90, 200 } } },
	{ Name = "Piscina de Planetas", Item = "planetas", Flow = { Step = 1, Moves = 45, Seconds = 0.8, Hop = 2.2, Roll = 0.5, Push = 1.4 },
		Colors = { { 200, 110, 60 }, { 70, 120, 220 }, { 210, 180, 130 }, { 120, 200, 190 } } },
}

local upgrades: { Upgrade } = {
	{ Id = "Collector", Name = "Coletor", Description = "por vez",
		Base = 6, Growth = 1.07, Step = 1, Mode = "mixed", Cost = 40, CostGrowth = 1.42, MaxLevel = 49 },
	{ Id = "Backpack", Name = "Mochila", Description = "capacidade",
		Base = 150, Growth = 1.35, Step = 0, Mode = "mult", Cost = 30, CostGrowth = 1.4, MaxLevel = 45 },
	{ Id = "Range", Name = "Alcance", Description = "raio de coleta",
		Base = 3, Growth = 1, Step = 0.3, Mode = "add", Cost = 150, CostGrowth = 1.8, MaxLevel = 20 },
	{ Id = "Speed", Name = "Tênis", Description = "velocidade",
		Base = 18, Growth = 1, Step = 1.5, Mode = "add", Cost = 100, CostGrowth = 1.7, MaxLevel = 20 },
}

local products: { Product } = {
	{ Id = "CoinsSmall", Name = "Saco de moedas", Description = "Valor de 3 piscinas inteiras", Pools = 3, Price = 29, ProductId = 0 },
	{ Id = "CoinsBig", Name = "Baú de moedas", Description = "Valor de 15 piscinas inteiras", Pools = 15, Price = 99, ProductId = 0 },
	{ Id = "CoinsHuge", Name = "Cofre gigante", Description = "Valor de 45 piscinas inteiras", Pools = 45, Price = 229, ProductId = 0 },
	{ Id = "Party", Name = "Festa de impulsos", Description = "Moedas x2, Turbo e Mochila por 30 min", Boosts = { "Coins", "Turbo", "Bag" }, Seconds = 1800, Price = 49, ProductId = 0 },
	{ Id = "PetWhale", Name = "Baleia", Description = "Pet Épico garantido", Pet = "Baleia", Price = 199, ProductId = 0 },
	{ Id = "PetDragon", Name = "Dragão", Description = "Pet Lendário garantido", Pet = "Dragão", Price = 399, ProductId = 0 },
	{ Id = "StatueLegendaryCollector", Name = "Estátua Lendária do Coletor", Description = "Estátua Lendária do Coletor garantida (não é sorteio)", Price = 299, ProductId = 0, Statue = { Id = "Coletor", Rarity = "Lendário", Grade = 0 } },
}

local cosmetics: { Cosmetic } = {
	{ Id = "SkinClassic", Slot = "Skin", Name = "Clássico", Coins = 0, Gems = 0, Body = { 190, 195, 205 }, Hose = { 45, 50, 65 } },
	{ Id = "SkinCandy", Slot = "Skin", Name = "Chiclete", Coins = 2000, Gems = 0, Body = { 255, 130, 190 }, Hose = { 255, 240, 250 } },
	{ Id = "SkinOcean", Slot = "Skin", Name = "Oceano", Coins = 10000, Gems = 0, Body = { 40, 190, 230 }, Hose = { 25, 70, 160 } },
	{ Id = "SkinGold", Slot = "Skin", Name = "Ouro", Coins = 0, Gems = 60, Body = { 255, 200, 40 }, Hose = { 160, 110, 20 } },
	{ Id = "SkinDiamond", Slot = "Skin", Name = "Diamante", Pass = "Vip", Coins = 0, Gems = 0, Body = { 185, 245, 255 }, Hose = { 70, 170, 230 } },
	{ Id = "SkinGalaxy", Slot = "Skin", Name = "Galáxia", Coins = 0, Gems = 120, Body = { 140, 80, 255 }, Hose = { 30, 20, 70 } },
	{ Id = "TrailNone", Slot = "Trail", Name = "Sem rastro", Coins = 0, Gems = 0, Body = { 200, 200, 200 }, Hose = { 200, 200, 200 } },
	{ Id = "TrailBubble", Slot = "Trail", Name = "Água", Coins = 5000, Gems = 0, Body = { 120, 220, 255 }, Hose = { 255, 255, 255 } },
	{ Id = "TrailFire", Slot = "Trail", Name = "Fogo", Coins = 0, Gems = 50, Body = { 255, 80, 30 }, Hose = { 255, 220, 60 } },
	{ Id = "TrailDiamond", Slot = "Trail", Name = "Diamante", Pass = "Vip", Coins = 0, Gems = 0, Body = { 200, 250, 255 }, Hose = { 90, 190, 255 } },
	{ Id = "TrailRainbow", Slot = "Trail", Name = "Arco-íris", Coins = 0, Gems = 100, Body = { 255, 60, 120 }, Hose = { 60, 220, 255 } },
}

return {
	Meta = { Name = "Pool Cleaning Tycoon", Version = "0.17.10" },

	Pool = {
		-- cada item é contado de verdade, 1 por 1: a soma das colunas é o total da fase, sem multiplicador.
		-- Cells é a largura MÁXIMA da grade (fases 7+); o tamanho real de cada fase vem de
		-- PoolShapes.gridSizeForPhase (28 nas fases 1-3, 32 nas 4-6, 36 nas 7+). O terreno, o buraco
		-- no chão, a venda e a base usam este máximo para não se moverem quando a fase muda.
		Cells = 36,
		CellSize = 1.6, -- studs (piscina de até 57.6 x 57.6 nas fases 7+)
		LayerHeight = 1.35, -- altura de cada camada de bolinhas
		-- itens por fase: as primeiras da lista; depois segue 1-2-5 (2M, 5M, 10M, 20M...)
		-- Calibrado na v0.15.0 para manter o ritmo da simulação (fase 1 ~2,4 min, 1º rebirth ~10,7 min):
		-- o poço é fundo (8000 itens numa grade 28 = ~11 camadas), então o Coletor base é 6x maior
		-- (1 -> 6) e a Mochila base 6x maior (25 -> 150) que na v0.14.0 para compensar o volume.
		Sizes = { 8000, 20000, 30000, 50000, 120000, 250000, 500000, 1000000, 2000000 },
		-- sem MaxBalls: o limite de bolinhas desenhadas não existe mais na lógica. O cliente desenha
		-- só as camadas do topo de cada coluna (DRAWN_LAYERS em PoolController) e quantiza cada
		-- bolinha desenhada para caber no teto de profundidade do tier — só visual, nunca economia.
		GrabSeconds = 0.25, -- intervalo entre uma pegada e outra
		MagnetFraction = 0.02, -- com menos que isto restando, o coletor puxa da piscina inteira
	},

	Economy = {
		BaseValue = 1, -- moedas por item na fase 1
		ValueGrowth = 1.05, -- por fase (pouco: as piscinas já crescem muito)
		ClearBonusFraction = 0.25, -- bônus ao limpar = fração do valor total da piscina
	},

	Rebirth = {
		BasePhase = 5, -- fase necessária para o 1º rebirth
		PhaseStep = 2, -- quanto a exigência sobe por rebirth
		ValueBonus = 0.5, -- +50% de moedas por rebirth
		SpeedBonus = 0.25, -- +25% de coleta por rebirth
	},

	Competition = {
		-- tempo para limpar a piscina; Bonus = quanto do bônus de limpeza é somado
		Medals = {
			{ Name = "Ouro", Seconds = 180, Bonus = 1 },
			{ Name = "Prata", Seconds = 270, Bonus = 0.5 },
			{ Name = "Bronze", Seconds = 420, Bonus = 0.25 },
		},
		FirstEventSeconds = 120, -- primeiro evento depois que o servidor abre
		GapSeconds = 240, -- intervalo entre o fim de um evento e o próximo
		DurationSeconds = 90,
		-- acontecem nesta ordem, em ciclo
		Events = {
			{ Id = "Race", Name = "Corrida de Coleta", Description = "Colete sem parar! Os 3 melhores ganham", Collect = 1, Sell = 1 },
			{ Id = "Gold", Name = "Hora do Ouro", Description = "Vendas valem o dobro", Collect = 1, Sell = 2 },
			{ Id = "Turbo", Name = "Super Coletor", Description = "Coleta em dobro", Collect = 2, Sell = 1 },
		},
		RacePrizes = { 1, 0.6, 0.4 }, -- fração do valor de uma corrida perfeita
		RaceMinScore = 0.1, -- aproveitamento mínimo para ganhar prêmio
		BoardRefreshSeconds = 60,
		BoardSize = 8,
	},

	Pets = {
		MaxEquipped = 3, -- vagas iniciais (passe e Cantinho Pet dão mais)
		MaxLevel = 20,
		XpBase = 150, -- itens coletados para o nível 2
		XpGrowth = 1.3,
		LevelBonus = 0.05, -- +5% de força por nível
		FuseCount = 3, -- iguais que viram um de grau acima
		Tiers = {
			{ Name = "", Power = 1 },
			{ Name = "Dourado", Power = 2.2 },
			{ Name = "Arco-íris", Power = 5 },
		},
		-- Helper = fração do seu coletor que ele coleta sozinho; Value = bônus nas vendas;
		-- Range = studs a mais no alcance; Luck = raros aparecem mais rápido
		List = {
			{ Id = "Patinho", Rarity = "Comum", Helper = 0.06, Value = 0, Range = 0, Luck = 0, Color = { 255, 215, 50 } },
			{ Id = "Peixinho", Rarity = "Comum", Helper = 0, Value = 0.1, Range = 0, Luck = 0, Color = { 255, 130, 50 } },
			{ Id = "Caranguejo", Rarity = "Comum", Helper = 0.02, Value = 0, Range = 0.6, Luck = 0, Color = { 235, 80, 60 } },
			{ Id = "Polvo", Rarity = "Raro", Helper = 0.14, Value = 0.05, Range = 0, Luck = 0, Color = { 190, 90, 255 } },
			{ Id = "Tartaruga", Rarity = "Raro", Helper = 0, Value = 0.12, Range = 0, Luck = 0.2, Color = { 80, 180, 90 } },
			{ Id = "Foca", Rarity = "Raro", Helper = 0.1, Value = 0.05, Range = 0.8, Luck = 0, Color = { 170, 185, 205 } },
			{ Id = "Tubarão", Rarity = "Épico", Helper = 0.25, Value = 0.2, Range = 0, Luck = 0, Color = { 90, 150, 210 } },
			{ Id = "Baleia", Rarity = "Épico", Helper = 0.1, Value = 0.4, Range = 1.2, Luck = 0.1, Color = { 60, 110, 230 } },
			{ Id = "Dragão", Rarity = "Lendário", Helper = 0.4, Value = 0.6, Range = 1, Luck = 0.4, Color = { 255, 50, 70 } },
		},
		-- ovos só custam gemas, que só se ganham jogando; Chance em % (somam 100)
		Eggs = {
			{ Id = "Praia", Gems = 10, Color = { 255, 230, 160 }, Pets = {
				{ Id = "Patinho", Chance = 50 }, { Id = "Peixinho", Chance = 30 }, { Id = "Caranguejo", Chance = 18 }, { Id = "Polvo", Chance = 2 },
			} },
			{ Id = "Recife", Gems = 40, Color = { 120, 220, 230 }, Pets = {
				{ Id = "Polvo", Chance = 40 }, { Id = "Tartaruga", Chance = 32 }, { Id = "Foca", Chance = 24 }, { Id = "Tubarão", Chance = 4 },
			} },
			{ Id = "Abismo", Gems = 150, Color = { 140, 90, 230 }, Pets = {
				{ Id = "Foca", Chance = 38 }, { Id = "Tubarão", Chance = 38 }, { Id = "Baleia", Chance = 20 }, { Id = "Dragão", Chance = 4 },
			} },
		},
	},

	-- Impulsos da loja (gemas). O tempo só corre enquanto se joga; comprar de novo soma.
	Boosts = {
		{ Id = "Coins", Name = "Moedas x2", Icon = "💰", Description = "Vendas valem o dobro", Gems = 15, Seconds = 300 },
		{ Id = "Turbo", Name = "Turbo Coletor", Icon = "🌀", Description = "Suga o dobro por vez", Gems = 15, Seconds = 300 },
		{ Id = "Bag", Name = "Mochila Elástica", Icon = "🎒", Description = "Mochila com o dobro", Gems = 10, Seconds = 300 },
		{ Id = "Luck", Name = "Trevo da Sorte", Icon = "🍀", Description = "Raros 3x mais rápido", Gems = 8, Seconds = 300 },
	},

	-- Visuais: Slot "Skin" (sugador) ou "Trail" (rastro). Preço 0/0 = grátis.
	Cosmetics = cosmetics,

	-- Jardim das Estátuas, atrás de cada piscina. Estátuas caem ao limpar a piscina e ficam para
	-- sempre (rebirth não apaga); só a estátua no pedestal dá buff. Pedestais: 6 iniciais, +1 com
	-- o passe Colecionador (o passe é da Frente D; aqui só se lê `passes.Collector`).
	Statues = {
		BaseSlots = 6,
		PassSlots = 1,
		MaxSlots = 8,
		DropChance = 0.55, -- chance de ganhar uma estátua ao limpar a piscina
		PassDropBonus = 0.10, -- a mais com o passe Colecionador
		Width = 56,
		Depth = 50,
		Gap = 6, -- distância entre a borda da piscina e o começo do jardim
		-- posição {u, v} de cada pedestal (u = de lado, v = para o fundo, a partir do começo)
		Spots = {
			{ -21, 12 }, { -7, 12 }, { 7, 12 }, { 21, 12 },
			{ -21, 28 }, { -7, 28 }, { 7, 28 }, { 21, 28 },
		},
		-- Raridade: Mult = multiplicador do buff; Weight = peso no sorteio (fase 1).
		-- A cada fase, Lendário ganha +0.3pp e Épico +0.2pp (tirados do Comum), até os tetos.
		Rarities = {
			{ Name = "Comum", Mult = 1, Weight = 55 },
			{ Name = "Raro", Mult = 1.8, Weight = 27 },
			{ Name = "Épico", Mult = 3, Weight = 13 },
			{ Name = "Lendário", Mult = 5, Weight = 5 },
		},
		LegendaryPerPhase = 0.3,
		LegendaryCap = 12,
		EpicPerPhase = 0.2,
		EpicCap = 20,
		-- Grau: 0 Normal, 1 Dourada, 2 Arco-íris. FuseCount iguais viram uma do grau acima.
		Grades = {
			{ Name = "", Mult = 1 },
			{ Name = "Dourada", Mult = 2.2 },
			{ Name = "Arco-íris", Mult = 5 },
		},
		FuseCount = 3,
		Cap = 2, -- teto do buff por tipo: +200%
		RangeCap = 6, -- teto do Alcance, em studs
		-- Buff = fração por estátua Comum Normal (Alcance em studs). O buff final é
		-- Base * multiplicador da raridade * multiplicador do grau.
		Types = {
			{ Id = "Coletor", Buff = "Collector", Base = 0.08, Icon = "🌀", Color = { 90, 200, 255 } },
			{ Id = "Moeda", Buff = "Sell", Base = 0.08, Icon = "💰", Color = { 255, 205, 40 } },
			{ Id = "Mochila", Buff = "Backpack", Base = 0.10, Icon = "🎒", Color = { 255, 140, 60 } },
			{ Id = "Alcance", Buff = "Range", Base = 0.5, Icon = "🎯", Color = { 120, 220, 90 } },
			{ Id = "Sorte", Buff = "Luck", Base = 0.10, Icon = "🍀", Color = { 80, 220, 130 } },
			{ Id = "Velocidade", Buff = "Speed", Base = 0.05, Icon = "⚡", Color = { 255, 220, 80 } },
			{ Id = "Tesouro", Buff = "Clear", Base = 0.10, Icon = "💎", Color = { 140, 200, 255 } },
			{ Id = "Pet", Buff = "Pet", Base = 0.08, Icon = "🐾", Color = { 255, 130, 190 } },
		},
	},

	-- gemas por dia seguido (depois do 7º, recomeça o ciclo)
	Daily = { 5, 8, 10, 12, 15, 20, 40 },

	Missions = {
		Active = 3,
		Growth = 0.6, -- a meta cresce a cada volta pelos tipos
		List = {
			{ Id = "Collect", Name = "Colete %s itens", Goal = 1000, Gems = 4 },
			{ Id = "Sell", Name = "Venda %s vezes", Goal = 10, Gems = 4 },
			{ Id = "Rare", Name = "Pegue %s itens raros", Goal = 5, Gems = 5 },
			{ Id = "Egg", Name = "Abra %s ovo(s)", Goal = 1, Gems = 5 },
			{ Id = "Upgrade", Name = "Compre %s melhorias", Goal = 10, Gems = 4 },
		},
	},

	Rares = {
		MaxPerPool = 3, -- aparecem juntos numa piscina nova
		RespawnSeconds = 45, -- depois volta um de cada vez
		-- Weight = peso no sorteio; Bags = moedas equivalentes a tantas mochilas cheias
		Kinds = {
			{ Id = "Gem", Name = "Gema", Weight = 80, Gems = 1, Bags = 0, Color = { 60, 255, 200 } },
			{ Id = "Diamond", Name = "Diamante", Weight = 15, Gems = 5, Bags = 0, Color = { 120, 200, 255 } },
			{ Id = "Chest", Name = "Baú", Weight = 5, Gems = 0, Bags = 4, Color = { 255, 190, 40 } },
		},
	},

	-- Itens pagos com Robux. Crie cada um no Creator Dashboard (veja docs/PUBLICAR.md) e cole o número
	-- em GamePassId ou ProductId; com 0 o botão mostra "Em breve". Price é só a sugestão: o preço que
	-- vale é o do Dashboard. Nada aqui é sorteio nem vende gemas (gemas abrem ovos, que são sorteio).
	-- Quem comprou não entra no ranking de tempo.
	Shop = {
		BackpackMultiplier = 2,
		SellMultiplier = 2,
		TurboMultiplier = 2,
		VipSellBonus = 0.25,
		ExtraPetSlots = 1,
		-- Efeitos do passe Colecionador. A posse chega ao estado como `passes.Collector`
		-- (ver GameRules.hasPass); a lógica de pedestal e de chance de estátua é da Frente A.
		CollectorExtraPedestals = 1,
		CollectorStatueBonus = 0.1, -- +10% de chance de estátua ao limpar a piscina
		-- compra única
		Passes = {
			{ Id = "Backpack", Name = "Mochilona", Description = "Mochila com o dobro do espaço", Price = 99, GamePassId = 0 },
			{ Id = "Sell", Name = "Venda em dobro", Description = "Cada venda paga o dobro", Price = 149, GamePassId = 0 },
			{ Id = "PetSlot", Name = "Pet extra", Description = "Mais 1 pet equipado", Price = 129, GamePassId = 0 },
			{ Id = "Turbo", Name = "Turbo para sempre", Description = "Suga o dobro por vez", Price = 199, GamePassId = 0 },
			{ Id = "Vip", Name = "VIP", Description = "Vendas +25%, sugador e rastro Diamante", Price = 249, GamePassId = 0 },
			{ Id = "Collector", Name = "Colecionador", Description = "Mais 1 pedestal de estátua e +10% de chance de estátua ao limpar a piscina", Price = 179, GamePassId = 0 },
		},
		-- pode comprar várias vezes. Pools = moedas equivalentes a tantas piscinas inteiras da sua fase
		Products = products,
	},

	Visual = {
		SinkDepth = 2.4, -- quanto o jogador afunda nas bolinhas
	},

	Themes = themes,
	Upgrades = upgrades,

	Server = {
		TickSeconds = 0.2,
		SummarySeconds = 0.25,
		Plots = 8, -- configure o tamanho máximo do servidor para 8 no Studio
	},

	World = {
		-- v0.17.0: mapa bem maior e lotes dispersos (ver D-049). Espaçamento 160 (era 80):
		-- a folga de deck a deck entre vizinhos vai de 10,4 para 90,4 studs. Distância à
		-- fileira 140 (era 56): o vão entre as bordas das piscinas no corredor vai de 54,4
		-- para 222,4 studs, e no meio dele fica a praça central (raio 48, ver Layout).
		-- A área cercada cresce de 452x296 para 680x520 studs (2,6x); o gramado, de
		-- 700x580 para 800x640. Caminhar da praça ao lote leva ~8 s (Velocidade 18);
		-- quem já tem lote volta a ele com "Voltar à minha piscina".
		PlotSpacingX = 160, -- terreno maior: com 72 o deck vizinho ficava a 2,4 studs; com 80 fica 10,4
		RowDistance = 140, -- distância do centro de cada piscina ao corredor central
		SellPadSize = 10,
		SellPadGap = 8, -- da borda da piscina ao centro da área de venda
		-- toboágua: centro da torre, raio da espiral, altura de saída e de chegada, giro total (radianos)
		Slide = { X = 178, Z = 0, Radius = 13, Height = 34.3, Bottom = 2.2, Sweep = math.pi * 3.5 },
		HallX = -186, -- praça dos placares, na ponta oeste da rua
	},

	-- Para testar no Studio. Nunca vale no jogo publicado. Troque para true para ter dinheiro infinito.
	-- Com isto ligado, o salvamento vai para um banco separado e o ranking mundial não é gravado.
	Test = { InfiniteMoney = false, Coins = 999e12, Gems = 999999 },

	Data = {
		StoreName = "PoolTycoon_v2",
		AutosaveSeconds = 90,
		LockTimeoutSeconds = 240,
		ErrorRetries = 3,
		ErrorDelaySeconds = 1,
		LockRetries = 4,
		LockDelaySeconds = 6,
		ShutdownWaitSeconds = 25,
		StudioFallback = true,
	},
}
