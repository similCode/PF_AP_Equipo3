#!/usr/bin/env bash
# 5 repeticiones (semillas 42-46) del benchmark de cruza de B y C, un solo hilo.
# Uso: resultados_equipo/cruza_reps/correr.sh BIN_B BIN_C
set -euo pipefail
cd "$(dirname "$0")"; export CHPL_RT_NUM_THREADS_PER_LOCALE=1
for s in 42 43 44 45 46; do "$1" bench-cross --all --trees 10000 --seed $s > B_s$s.log; done
for s in 42 43 44 45 46; do "$2" --mode=bench_crossover --seed=$s --outFile=C_s$s.csv > C_s$s.log; done
