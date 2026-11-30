# Compila main_c.chpl con optimización y corre los dos benchmarks de la Parte 4.
# Los resultados quedan en ..\resultados\bench_crossover_C.csv y bench_gp_C.csv
# Uso:  .\ejecutar_benchmarks.ps1                       (50 generaciones, dataset3a)
#       .\ejecutar_benchmarks.ps1 -Generaciones 100
param([int]$Generaciones = 50, [string]$Dataset = "dataset3a.csv")
$aqui = (Resolve-Path $PSScriptRoot).Path
$src = (wsl wslpath -a ($aqui -replace '\\', '/')).Trim()
$res = (wsl wslpath -a ((Join-Path (Split-Path $aqui) 'resultados') -replace '\\', '/')).Trim()
wsl -e bash -c "mkdir -p /root/gp '$res' && cd /root/gp && cp '$src'/*.chpl . && cp '$src'/../datos/*.csv . && chpl --fast --main-module MainC main_c.chpl gptree.chpl gp.chpl -o main_c && ./main_c --mode=bench_crossover --outFile=bench_crossover_C.csv && ./main_c --mode=bench_gp --data=$Dataset --generations=$Generaciones --outFile=bench_gp_C.csv && cp bench_crossover_C.csv bench_gp_C.csv '$res'/"
