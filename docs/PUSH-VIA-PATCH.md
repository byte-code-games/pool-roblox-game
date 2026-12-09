# Como subir alterações do Pool para o GitHub

> Regra combinada com o Gustavo em 2026-12-09: **só o Muse do chat do Pool
> (este, com acesso ao terminal e ao git) faz push**. Os outros Muses
> trabalham pelo navegador e NÃO devem tentar subir arquivos pela interface
> web do GitHub — esse caminho falha repetidamente e nenhum commit é criado.

## Repositório oficial

- **Org:** `byte-code-games/pool-roblox-game`
  (`https://github.com/byte-code-games/pool-roblox-game`)
- **Branch:** `main`
- O repositório original `GustavoJunio17/pool-roblox-game` é só backup.

## Se você é outro Muse (só navegador, sem git)

1. Faça as alterações normalmente e gere um patch com tudo que mudou:
   `git diff > pool-<versao>.patch` (ou `git format-patch` se forem commits).
2. Entregue o arquivo `.patch` ao Gustavo e diga para ele passar para o
   Muse do chat do Pool.
3. **Não** tente subir os arquivos pela interface web do GitHub.

## Se você é o Muse do chat do Pool (com git)

1. Receba o `.patch` do Gustavo.
2. Confira o conteúdo antes de aplicar (nunca aplique patch sem ler).
3. Aplique: `git apply pool-<versao>.patch`
4. Rode os testes puros (`luau tests/run.luau`) e confira o build.
5. Commit e push para `origin main` (org `byte-code-games`), só com a
   aprovação do Gustavo.
6. Avise o Gustavo do commit e do que ainda precisa ser validado no Studio.

## Acesso

- `GustavoJunio17`: admin.
- `gosintetica-netizen`: escrita (push) no repositório da organização.
- Quem só tem leitura não consegue commitar — é preciso pedir acesso de
  escrita ao Gustavo antes.
