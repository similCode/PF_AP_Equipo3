#!/usr/bin/env bash
# Benchmark del GP completo (manual, Parte 4-C) para A, B y C en igualdad de condiciones.
#
#   N = 5000, inicialización 100% full, cruza/mutación 50/50, profundidades 7, 9 y 12,
#   dataset3a, 50 generaciones, semillas 42, 43 y 44. Todo en un solo hilo y secuencial.
#
# Para que ninguna implementación quede siempre al final (cuando la máquina ya está
# caliente), el orden rota con cada semilla:  42: A B C   43: B C A   44: C A B
#
# Uso (desde cualquier carpeta):
#   resultados_equipo/correr_gp.sh
#   GENS=50 SEEDS="42 43 44" POP=5000 resultados_equipo/correr_gp.sh
#
# Resultados: resultados_equipo/gp_<fecha>/ con un CSV/log por corrida y resumen.csv.
# Tarda alrededor de una hora en una portátil. Conviene dejar la máquina conectada
# a la corriente, en modo de alto rendimiento y sin otros programas pesados.
set -euo pipefail

GENS=${GENS:-50}
SEEDS=${SEEDS:-"42 43 44"}
POP=${POP:-5000}

ROOT=$(cd "$(dirname "$0")/.." && pwd)
DATA=$ROOT/docs/dataset3a.csv
OUT=$ROOT/resultados_equipo/gp_$(date +%Y%m%d_%H%M)
BUILD=$ROOT/build                     # ignorado por .gitignore
export CHPL_RT_NUM_THREADS_PER_LOCALE=1
mkdir -p "$OUT" "$BUILD"

[ -f "$DATA" ] || { echo "No existe $DATA"; exit 1; }
[ -f "$ROOT/A_Leandro/Mason.toml" ] || { echo "A_Leandro vacío: git submodule update --init"; exit 1; }

# ---- compilar ---------------------------------------------------------------
CXX=${CXX:-$(command -v clang++ || command -v g++)}
echo "== Compilando A (mason build --release)"
(cd "$ROOT/A_Leandro" && mason build --release) > "$OUT/build_A.log" 2>&1
echo "== Compilando B ($CXX)"
"$CXX" -std=c++17 -O3 -march=native -ffp-contract=off "$ROOT/B_Miguel/main.cpp" -o "$BUILD/gp_B"
echo "== Compilando C (chpl --fast; tarda unos minutos)"
(cd "$ROOT/C_George/parteC" && chpl --fast --main-module MainC main_c.chpl gptree.chpl gp.chpl -o "$BUILD/main_c")

BIN_A=$ROOT/A_Leandro/target/release/PF_AP
BIN_B=$BUILD/gp_B
BIN_C=$BUILD/main_c

{
  echo "inicio: $(date -Is)"
  lscpu | grep "Model name"
  echo "GENS=$GENS SEEDS=$SEEDS POP=$POP CHPL_RT_NUM_THREADS_PER_LOCALE=$CHPL_RT_NUM_THREADS_PER_LOCALE"
  echo "CXX: $("$CXX" --version | head -1)"
  echo "chpl: $(chpl --version | head -1)"
} > "$OUT/maquina.txt"

# ---- una corrida = las profundidades 7, 9 y 12 con una semilla ---------------
T() { /usr/bin/time -v -o "$OUT/$1.time" "${@:2}"; }   # T nombre comando...
run_A() { T "A_s$1" "$BIN_A" --mode=bench-gp --data="$DATA" --popSize="$POP" --generations="$GENS" \
            --depths=7,9,12 --reps=1 --seed="$1" --logEvery=10 --outFile="$OUT/A_s$1.csv" > "$OUT/A_s$1.log"; }
run_B() { T "B_s$1" "$BIN_B" bench-gp "$DATA" --pop "$POP" --gens "$GENS" --seed "$1" > "$OUT/B_s$1.log"; }
run_C() { T "C_s$1" "$BIN_C" --mode=bench_gp --data="$DATA" --popSize="$POP" --generations="$GENS" \
            --seed="$1" --outFile="$OUT/C_s$1.csv" > "$OUT/C_s$1.log"; }

ORDERS=("A B C" "B C A" "C A B")
i=0
for s in $SEEDS; do
  for impl in ${ORDERS[$((i % 3))]}; do
    echo "== $(date +%H:%M:%S)  $impl  semilla $s"
    "run_$impl" "$s"
  done
  i=$((i + 1))
done
echo "fin: $(date -Is)" >> "$OUT/maquina.txt"

# ---- resumen ------------------------------------------------------------------
python3 - "$OUT" "$SEEDS" <<'EOF'
import csv, re, sys, statistics as st
out, seeds = sys.argv[1], [int(s) for s in sys.argv[2].split()]
rows = []
for s in seeds:
    for r in csv.DictReader(open(f"{out}/A_s{s}.csv")):
        rows.append(("A", int(r["max_depth"]), s, float(r["runtime_s"]), float(r["best_fitness"])))
    for line in open(f"{out}/B_s{s}.log"):
        m = re.match(r"(\d+)\s+([\d.]+)\s+(\S+)\s*$", line)
        if m: rows.append(("B", int(m[1]), s, float(m[2]), float(m[3])))
    for r in csv.DictReader(open(f"{out}/C_s{s}.csv")):
        rows.append(("C", int(r["depth"]), s, float(r["runtime_seconds"]), float(r["best_fitness"])))
with open(f"{out}/resumen.csv", "w") as f:
    f.write("impl,max_depth,seed,runtime_s,best_mse\n")
    for r in sorted(rows): f.write("%s,%d,%d,%.3f,%.12g\n" % r)
print("\nprof | impl | tiempo por semilla (s)        | mediana | mejor MSE (mín)")
for d in (7, 9, 12):
    for k in "ABC":
        v = [r for r in rows if r[0] == k and r[1] == d]
        t = [r[3] for r in v]
        print(f"{d:4} | {k}    | {' / '.join(f'{x:.1f}' for x in t):29} | {st.median(t):7.1f} | {min(r[4] for r in v):.4f}")
for k in "ABC":
    print(f"suma {k}: {sum(r[3] for r in rows if r[0] == k):.1f} s")
EOF
echo "Resultados en $OUT"
