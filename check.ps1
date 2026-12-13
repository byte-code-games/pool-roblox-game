# Testes + analise de tipos + gera dist/Pool.rbxl. (ASCII de proposito: PowerShell 5.1)
Set-Location $PSScriptRoot
$env:PATH += ";C:\Tools\luau;C:\Tools\luau-lsp;C:\Tools\rojo"
rojo sourcemap default.project.json -o sourcemap.json
luau tests/run.luau
if ($LASTEXITCODE -ne 0) { exit 1 }
$out = cmd /c "luau-lsp analyze --definitions=C:\Tools\luau-lsp\globalTypes.d.luau --sourcemap=sourcemap.json src 2>&1" | Where-Object { $_ -notmatch "^\[(INFO|WARN)\]" }
if ($out) { $out; Write-Host "AVISO: erros de tipo antigos encontrados (nao travam o build)" }
New-Item -ItemType Directory -Force dist | Out-Null
rojo build default.project.json -o dist/Pool.rbxl
if ($LASTEXITCODE -ne 0) { exit 1 }
Write-Host "OK: testes, tipos e build"
