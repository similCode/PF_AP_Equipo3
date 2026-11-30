#!/usr/bin/env bash
# Corre los dos benchmarks del manual para A, B y C, uno tras otro, en un solo hilo.
# Uso: resultados_equipo/correr_benchmarks.sh BIN_B BIN_C DIR_COPIA_DE_A
set -euo pipefail
BIN_B=$1; BIN_C=$2; A_DIR=$3
cd "$(dirname "$0")/.."
OUT=$PWD/resultados_equipo
DATA=$PWD/docs/dataset3a.csv
export CHPL_RT_NUM_THREADS_PER_LOCALE=1
T="/usr/bin/time -v"
{ echo "inicio $(date -Is)"; lscpu | grep "Model name"; } > $OUT/maquina.txt

echo "== B cruza";  $T -o $OUT/B_cruza.time $BIN_B bench-cross --all --trees 10000 --seed 42 | tee $OUT/B_cruza.log
echo "== C cruza";  $T -o $OUT/C_cruza.time $BIN_C --mode=bench_crossover --seed=42 --outFile=$OUT/C_cruza.csv | tee $OUT/C_cruza.log
for s in 42 43 44; do
  echo "== B GP semilla $s"; $T -o $OUT/B_gp_s$s.time $BIN_B bench-gp $DATA --pop 5000 --gens 50 --seed $s | tee $OUT/B_gp_s$s.log
done
for s in 42 43 44; do
  echo "== C GP semilla $s"; $T -o $OUT/C_gp_s$s.time $BIN_C --mode=bench_gp --data=$DATA --popSize=5000 --generations=50 --seed=$s --outFile=$OUT/C_gp_s$s.csv | tee $OUT/C_gp_s$s.log
done
# A: su propio script (cruza 5 reps, GP semillas 42-44, verificación), sobre una COPIA de A_Leandro
echo "== A (scripts/run_benchmarks.sh)"
(cd $A_DIR && $T -o $OUT/A_todo.time scripts/run_benchmarks.sh | tee $OUT/A_todo.log)
mkdir -p $OUT/A_results && cp $A_DIR/results/bench_* $OUT/A_results/
echo "fin $(date -Is)" >> $OUT/maquina.txt
echo LISTO
