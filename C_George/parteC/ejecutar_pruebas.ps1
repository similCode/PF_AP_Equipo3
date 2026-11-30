# Compila y corre las pruebas de la Parte C (Chapel dentro de WSL).
# Uso (desde PowerShell):  .\ejecutar_pruebas.ps1                   -> todas las partes
#                          .\ejecutar_pruebas.ps1 tests_parte2      -> solo una
param([string[]]$Pruebas = @('tests_parte1', 'tests_parte2', 'tests_parte3', 'tests_formato', 'tests_parte4'))
$aqui = (Resolve-Path $PSScriptRoot).Path
$src = (wsl wslpath -a ($aqui -replace '\\', '/')).Trim()
foreach ($t in $Pruebas) {
  Write-Host "######## $t ########"
  wsl -e bash -c "mkdir -p /root/gp && cd /root/gp && cp '$src'/*.chpl . && cp '$src'/../datos/*.csv . && chpl --fast --main-module $t $t.chpl gptree.chpl gp.chpl -o $t && ./$t"
}
