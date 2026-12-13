# Decisões

- **D-001** Uma piscina por jogador (escolha do dono), não compartilhada.
- **D-002** Bolinhas são dados, não Parts, no servidor. (A premissa de 1 milhão foi trocada pela D-015.)
- **D-003** Coleta automática ao andar na piscina; funciona igual no PC e no celular.
- **D-004** Abaixo de 2% restante o coletor puxa a piscina inteira, para não caçar as últimas bolinhas.
- **D-005** A mochila guarda o valor do que foi coletado, então trocar de fase não muda o preço dela.
- **D-006** 8 terrenos por servidor.
- **D-007** (substituída pela D-015) Peças somem em curva (`DrainCurve`) e afundam ao alcance do coletor: com 1 milhão, a proporção
  exata mal mudava a tela.
- **D-008** Sem teleporte para vender; só "voltar à minha piscina" quando longe. Assim o Tênis tem utilidade.
- **D-009** Sons usam os arquivos que vêm com o Roblox; trocáveis em `Config/Audio`.
- **D-010** A corrida mede o aproveitamento do próprio coletor, para iniciante ativo poder ganhar de veterano.
- **D-011** Sem DataStore, os placares mostram o ranking só do servidor.
- **D-012** Gemas só se ganham jogando; as chances dos ovos ficam visíveis.
- **D-013** Os 3 melhores pets são equipados sozinhos, sem tela de inventário.
- **D-014** A coleta dos pets não conta na corrida.
- **D-015** (pedido do dono) Quantidade real: 10.000 bolinhas num poço fundo, 1 por vez no início, e cada uma
  retirada baixa o nível. Save novo (`PoolTycoon_v2`), pois o antigo não é compatível.
- **D-016** Só passes de compra única; nada de sorteio pago.
- **D-017** Quem tem passe fica fora do ranking de tempo, para o placar continuar justo.
- **D-018** O aviso de compra concluída não libera nada sozinho; o servidor confirma a posse antes.
- **D-019** Modelos feitos por código com peças do Roblox, sem arquivos enviados; detalhes só no topo e
  desligados no celular, por desempenho.
- **D-020** (pedido do dono) Poço mais estreito e bem mais fundo, com os mesmos 10.000 itens.
- **D-021** Fluidez por regra de monte (degrau máximo por tema), não por física: milhares de peças com física
  travariam o jogo.
- **D-022** Botão Subir no fundo do poço; ele deixa na entrada da piscina, não na venda (mantém a D-008).
- **D-023** (pedido do dono) Iluminação `Future` com sombras mais fortes; o Roblox reduz sozinho em aparelhos fracos.
- **D-024** Música só de áudio público e gratuito publicado pela APM no Roblox.
- **D-025** O escorregar é conduzido no cliente (dono do personagem); não dá vantagem no jogo.

- **D-026** Ovos e impulsos custam só gemas ganhas jogando: não há sorteio pago com Robux.
- **D-027** Impulso comprado com gemas conta para o ranking de tempo (qualquer um consegue); passe pago não.
- **D-028** Construções da base são permanentes; o cofre da usina zera no rebirth.
- **D-029** Interface clara com contorno grosso; só moedas, gemas, fase e menu ficam sempre na tela.
- **D-030** Hall da Fama foi para a ponta oeste da rua, para dar lugar às bases.

- **D-031** Base inteira leva cerca de 1h20 de jogo ativo (simulação); raros por piscina nova caíram de 5 para 3
  e as missões ficaram maiores, para gema não sobrar.

- **D-032** Modo de teste (dinheiro infinito) só no Studio, com banco de dados separado (`_teste`) e sem
  gravar no ranking mundial.
- **D-033** Parede invisível na cerca; piscina dos outros jogadores é sólida por cima.

- **D-034** Pets no estilo "chibi" (cabeça grande, olhos pretos brilhantes, bochechas); dourado e arco-íris
  não repintam o rosto.
- **D-035** A cor escolhida da base pinta caminhos, praça e lotes; o gramado continua verde.
- **D-036** Enfeites do quintal em 3, 6, 10, 14 e 18 níveis somados: só visual, sem bônus, para não mexer no
  equilíbrio.
- **D-037** Itens pagos nunca são sorteio e não vendem gemas (gemas abrem ovos).
- **D-038** Produto pago só é confirmado ao Roblox depois de o progresso ser gravado; o número da compra fica
  no perfil para não entregar duas vezes.
- **D-039** Quem comprou qualquer coisa não entra no ranking de tempo.
- **D-040** (pedido do dono) Piscinas de 1 mil a 1 milhão e além (substitui D-015 e D-020). No máximo 20 mil
  bolinhas desenhadas; nas maiores cada uma vale várias.
- **D-041** Coletor cresce em ritmo composto (até milhares por vez), mochila até milhões, valor do item só +5%
  por fase e construções mais caras. Na simulação: 1ª piscina ~2 min, 8ª ~10 min, base completa ~1h20.

- **D-042** (pedido do dono) A Base foi removida e substituída pelo Jardim das Estátuas: sem construções,
  sem cofre e sem ganho offline. Estátuas dão buff só no pedestal, não zeram no rebirth, e saves antigos
  com a base são lidos sem quebrar (campos ignorados).
- **D-043** (pedido do dono) Contagem real de bolinhas: 1 item é 1 item na mochila e na venda, sem
  multiplicador na economia. O que é quantizado é só o desenho: nas fases grandes cada bolinha na tela
  vale vários itens, e a profundidade visual tem teto por tier (30/55/80 studs).
- **D-044** (pedido do dono) Piscinas com 7 formatos sorteados de forma determinística (fase + rebirths),
  grade 20/24/28 por tier. A fase 1 é um Anel pelo hash — o centro é uma ilha de grama e o jogador coleta
  a partir da borda; se isso frustrar no teste, forçar a fase 1 como Quadrada é uma decisão de produto.
- **D-045** 8 terrenos por servidor com alocador puro (`Logic/Plots`): primeiro livre, idempotente, e a
  liberação adiada na saída não rouba o terreno de quem entrou depois.
- **D-046** Loja com passe Colecionador (179 Robux: +1 pedestal, +10% de drop de estátua) e produto
  Estátua Lendária do Coletor (299 Robux: 1 estátua garantida, não é sorteio). Sons novos reutilizam IDs
  de áudio já usados no projeto; Suction e StatueDrop têm TODO para trocar pelo ID público definitivo.
- **D-047** (v0.15.1) Fim do Anel: 6 formatos (Quadrada, Redonda, Retangular, Cruz, Losango, L); fases 1-2
  sempre Quadrada (a primeira piscina é um quadrado aberto, sem ilha no meio; o centro (0,0) é ativo) e
  a partir da fase 3 o hash Knuth sorteia sobre 6 (3..8 = Cruz, Losango, L, Quadrada, Redonda,
  Retangular, repetindo; cada rebirth desloca 4 casas). Save antigo com Anel cai em Quadrada. Grade
  28 (fases 1-3) / 32 (4-6) / 36 (7+); Cells máximo 36 (57,6 studs). Tamanhos novos (atualiza D-040):
  8 mil, 20 mil, 30 mil, 50 mil, 120 mil, 250 mil, 500 mil, 1 milhão, 2 milhões, segue 1-2-5.
  Coletor base 6 (era 1; Growth 1.07, Step 1) e Mochila base 150 (era 25; Growth 1.35) para compensar
  o poço fundo. Bolinhas menores no desenho (DIAMETER 1.2 -> 1.1, shift do slot 0.25 -> 0.12, jitter
  ±0.08, filler Lerp 0.35 -> 0.2). Espaçamento entre terrenos 80 (era 72) e distância à fileira 56
  (era 52). Ritmo medido, igual ao da v0.15.0: fase 1 em 2,4 min, fases 2-4 em 2,4 / 2,5 / 3,3 min,
  rebirth 1 aos ~10 min (10,7 na sim de economia, 9,0 na de progresso); em 180 min: 5 rebirths, 539
  gemas, 53 ovos, 22 estátuas. Profundidade da fase 1: 8000 itens / 784 células = 11 camadas = 14,85 studs.

- **D-048** (v0.16.0) Novo nome: **Pool Cleaning Tycoon** (antes só "Pool"). "Pool" sozinho é
  genérico e some na busca da loja; o nome novo junta os três termos que o jogador procura —
  "Pool" + "Cleaning" (o verbo do jogo: limpar a piscina com o sugador) + "Tycoon" (o gênero:
  upgrades, fases, rebirth). "Crystal Pool" e "Splash Pool" descrevem cenário, não o jogo, e
  "Aqua Clean" perde o termo "Pool" na busca. Aplicado em `Meta.Name`, na tela de carregamento,
  na placa do portão, em `default.project.json`, no README e nos docs. NÃO muda: o DataStore
  (`StoreName = "PoolTycoon_v2"`, mudar quebra saves), os leaderboards `PoolTop_*_v1`, os
  identificadores de código (`PoolRules`, `PoolController` etc.) nem o arquivo `dist/Pool.rbxl`.
  O nome público da experiência só muda no Creator Dashboard (Basic Info > Name) — o código não
  muda o nome da loja. Tela de carregamento refeita junto: título em duas linhas ("POOL
  CLEANING" / "TYCOON"), bolhas de água sobre as bolinhas, 10 dicas (estátuas, rebirth, sugador,
  pets), progresso honesto (barra vai a 85% no tempo mínimo e rasteja até 92% esperando o perfil,
  nunca finge 100%) e status por etapa ("Carregando o jogo..." / "Carregando seu progresso..."),
  com aviso de conexão lenta e dica de reentrar se passar dos 25 s de timeout.

- **D-049** (v0.17.0, pedido do dono) Mapa bem maior, lotes dispersos e escolha de piscina.
  Espaçamento entre lotes 80 -> 160 (2x) e distância à fileira 56 -> 140 (2,5x): a folga de
  deck a deck entre vizinhos vai de 10,4 para 90,4 studs e o vão entre as bordas das piscinas
  no corredor, de 54,4 para 222,4 studs. A área cercada cresce de 452x296 para 680x520 studs
  (2,6x) e o gramado, de 700x580 para 800x640 (os tamanhos agora são derivados dos lotes em
  `Layout.groundHalf`/`playHalf`, não fixos). No meio do corredor fica a praça central (piso
  de pedra de raio 48 ao redor do chafariz, postes e bancos) com 4 pontos de nascimento em
  volta do chafariz, e um caminho de pedra liga a rua à área de venda de cada lote. A rua
  central vai de cerca a cerca e os portões foram para as pontas; bancos e vasos saíram de
  cima dos caminhos dos lotes; nenhuma árvore nasce dentro do retângulo de um lote. A placa
  de cada piscina foi para o centro da própria piscina, menor (14 studs, era 28) e visível
  só até 90 studs (era 300) — o "Piscina livre" do vizinho não invade mais a vista de
  ninguém; quem está longe vê o estado dos lotes no menu, não na placa.
  Fluxo novo: ninguém nasce mais com lote. O jogador entra na praça (os nascimentos dos
  lotes deixaram de ser neutros, então ninguém cai na piscina de outro) e o menu de escolha
  abre com os 8 lotes (livre/ocupado, dono, fase e % limpa). O claim é atômico no servidor
  (`Plots.claim`: teste e atribuição na mesma chamada) — o primeiro fica, o segundo recebe
  "taken", volta à escolha e escolhe outro, sem travar e sem duplicar lote. Depois do claim
  o servidor teleporta o jogador ao lote, envia a piscina da fase dele e grava o lote no
  save na hora. Quem tem lote salvo (campo novo `plot` no save v2) volta direto para o
  lote dele, se ainda estiver livre neste servidor; se estiver ocupado, escolhe outro no
  menu. Saves antigos sem o campo abrem o menu normalmente. Com os 8 lotes ocupados, quem
  entra espera na praça e o menu atualiza ao vivo quando um lote libera (não há mais o
  kick de "Servidor cheio" — o limite de 8 jogadores continua sendo o do Studio). Custo de
  FPS do mapa maior é desprezível: chão e cerca são as mesmas poucas lajes, só maiores; a
  praça soma ~90 parts fixas e os caminhos 8; sem luzes, partículas ou scripts novos.

- **D-050** (v0.17.0) Troca de lote: nunca. Nem com a piscina intacta, nem sem progresso.
  A piscina (contagens, fase), o jardim de estátuas e o progresso são todos endereçados
  pelo índice do lote, e o lote fica guardado no save; trocar exigiria migrar poço e jardim
  no meio da sessão e reescrever o save, com risco de duplicar ou perder a piscina de
  alguém numa corrida de claim. O menu de escolha continua reabrível (botão "Piscinas"), mas
  para quem já tem lote ele só mostra os lotes e os teleportes ("Voltar ao centro" /
  "Voltar à minha piscina"). Se um dia houver troca, ela precisa de migração de poço e
  jardim e de uma decisão nova — não é só liberar o botão.

- **D-051** (v0.17.1, decisão do dono sobre o item B3 da auditoria) Tamanho das fases a partir
  da fase 10 segue o ciclo 1-2-5 do texto, não o 2-5-10 que o código calculava: fase 10 = 5M,
  11 = 10M, 12 = 20M, 13 = 50M, e assim por diante. O código (`phaseItems` em
  `src/shared/Logic/GameRules.luau`) usava o ciclo { 2, 5, 10 } sobre os 2M da fase 9, dando
  4M/40M nas fases 10/13, enquanto o comentário em `Game.luau`, o `GAME_DESIGN.md` e o
  `ARCHITECTURE.md` prometiam 1-2-5. Corrigido com o ciclo { 2.5, 5, 10 } na mesma fórmula —
  fases 1-9 não mudam, então o ritmo da simulação (fase 1 ~2,4 min, 1º rebirth ~10,7 min)
  continua igual.

- **D-052** (v0.17.1, decisão do dono sobre o item B11 da auditoria) Medalhas: Ouro 180 s,
  Prata 270 s, Bronze 420 s (antes 120/180/300). Com Ouro em 120 s a fase 1, que limpa em
  ~2,4 min (144 s) na primeira corrida — e a simulação nem conta a subida do poço — só dava
  Prata, e o `GAME_DESIGN.md` ainda dizia que o Ouro de 5 min era folgado na 1ª piscina, o
  que era o tempo do Bronze. Com 180 s o Ouro fica alcançável na primeira corrida, mas
  apertado; Prata e Bronze acompanham (4,5 min e 7 min). Os limites são inclusivos
  (`segundos <= limite`). Testes de medalha atualizados em `tests/suites/Competition.luau`,
  incluindo os limites exatos.
- **D-053** (v0.17.5, decisão do dono, revoga a parte do lote salvo da D-049) O lote
  NÃO fica guardado no save: ao sair do servidor o lote libera, e quem volta entra na
  praça e escolhe a piscina de novo no menu, como todo mundo. Dentro da sessão a
  troca continua proibida (D-050). `SpawnRules` foi removido; saves antigos com o
  campo `plot` são simplesmente ignorados na leitura.
