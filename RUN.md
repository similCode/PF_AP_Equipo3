# Demo de la comparación A / B / C (≈ 5 minutos)

Esta guía muestra en vivo que las tres implementaciones del Equipo 3:

1. calculan **lo mismo**: cada una evalúa los árboles de las otras y el resultado coincide;
2. se midieron **en igualdad de condiciones**: la misma máquina, un solo hilo y los mismos parámetros;
3. dan los **números del reporte** (`REPORTE_EQUIPO.md`), que se pueden reproducir.

Todos los comandos se corren desde la raíz del repositorio y en un solo hilo:

```bash
cd PF_AP_Equipo3
export CHPL_RT_NUM_THREADS_PER_LOCALE=1
```

---

## 0. Preparación (antes de la demo; tarda unos minutos)

```bash
git submodule update --init                       # trae A_Leandro
(cd A_Leandro && mason build --release)           # A  -> A_Leandro/target/release/PF_AP
mkdir -p build
clang++ -std=c++17 -O3 -march=native -ffp-contract=off B_Miguel/main.cpp -o build/gp_B      # B
(cd C_George/parteC && chpl --fast --main-module MainC main_c.chpl gptree.chpl gp.chpl \
     -o ../../build/main_c)                       # C (tarda 2-3 min)

A=A_Leandro/target/release/PF_AP;  B=build/gp_B;  C=build/main_c
D=docs/dataset3a.csv
```

(`g++` también sirve en lugar de `clang++`.)

---

## 1. Las tres calculan lo mismo: verificación cruzada (≈ 30 s)

Cada implementación exportó 500 árboles aleatorios en el formato común
`id,depth,size,mse,expression` (están en `verificacion/`).

**a) Un oráculo independiente en Python** relee cada expresión y recalcula su profundidad, su tamaño y su MSE:

```bash
python3 A_Leandro/scripts/verify_dump.py verificacion/dump_A.csv $D
python3 A_Leandro/scripts/verify_dump.py verificacion/dump_B.csv $D
python3 A_Leandro/scripts/verify_dump.py verificacion/dump_C.csv $D
```
Salida esperada: `500 árboles verificados: ... 0 con diferencias`.

**b) Cada implementación evalúa los árboles de otra** (con el modo `--mode=eval`). El último número es la cantidad de árboles revisados; con 50 tarda unos segundos:

```bash
BIN_C=$C python3 verificacion/cross_eval.py C verificacion/dump_B.csv $D 50   # C evalúa los de B
BIN_C=$C python3 verificacion/cross_eval.py C verificacion/dump_A.csv $D 50   # C evalúa los de A
BIN_A=$A python3 verificacion/cross_eval.py A verificacion/dump_C.csv $D 50   # A evalúa los de C
```
Salida esperada: `... 0 con diferencias`. Las diferencias de ~1e-16 vienen del orden de las sumas.
Contra A se usa una tolerancia de 1e-5 porque `eval` de A imprime unas 6 cifras.

> Para qué sirve: se comparan tiempos de programas que hacen **exactamente** el mismo cálculo.

---

## 2. Benchmark de cruza en vivo, profundidad 7 (≈ 10 s)

10,000 árboles *full*. El tiempo es solo el de las cruzas; la generación de los árboles no se cronometra.

```bash
$A --mode=bench-crossover --depths=7 --numTrees=10000 --reps=1 --outFile=/tmp/a_cruza.csv
$B bench-cross --depth 7 --trees 10000 --seed 42
$C --mode=bench_crossover --seed=42 --outFile=/tmp/c_cruza.csv     # C corre las 5 profundidades
```

Qué se ve (µs por cruza, profundidad 7): A ≈ 8, B ≈ 3–4, C ≈ 3.5–4, el mismo orden que la tabla del §3 del reporte.
En la salida de C, la columna "paralelo" es igual a la secuencial porque corre con 1 hilo.

---

## 3. GP completo en vivo: profundidad 7, semilla 42 (≈ 20 s en total)

La misma configuración del benchmark: N = 5000, inicialización *full*, 50 generaciones y dataset3a.

```bash
$A --mode=gp --data=$D --popSize=5000 --maxDepth=7 --generations=50 --initMethod=full --seed=42 --logEvery=0 | grep -E "MSE|Tiempo"
$B run $D --pop 5000 --depth 7 --gens 50 --seed 42 --quiet | grep "Mejor MSE"
$C --mode=gp --data=$D --depth=7 --popSize=5000 --generations=50 --seed=42 | grep -E "tiempo|fitness"
```

Mejor MSE esperado, **idéntico** al del reporte (§4, fila de profundidad 7, semilla 42):

| | A | B | C |
|---|---|---|---|
| Mejor MSE | 0.14129 | 0.240403 | 0.269468 |
| Tiempo (esta máquina) | ≈ 5.6 s | ≈ 6.0 s | ≈ 4.9 s |

> Con la misma semilla, las tres **no** siguen la misma evolución, porque cada una tiene su propio
> generador aleatorio. Por eso el MSE difiere entre implementaciones, pero cada una se reproduce
> exactamente a sí misma.

---

## 4. Evidencia guardada de las corridas completas (mostrar los archivos)

| Archivo | Qué demuestra |
|---|---|
| `resultados_equipo/maquina.txt` | la misma CPU para las tres implementaciones, con la hora de inicio y fin de la sesión |
| `resultados_equipo/*.time` | la salida de `/usr/bin/time -v` de cada corrida: `Percent of CPU` entre 99% y 101%, es decir, **un solo hilo** (con varios hilos pasaría de 200%) |
| `resultados_equipo/cruza_reps/` | la cruza con 5 repeticiones de A, B y C (la tabla del §3) |
| `resultados_equipo/*_gp_s4{2,3,4}.*`, `A_results/` | el GP completo con 3 semillas (la tabla del §4) |
| `resultados_equipo/correr_benchmarks.sh`, `correr_gp.sh` | los scripts que corren A, B y C con los mismos parámetros |
| `verificacion/` | los dumps y el script de la verificación cruzada (la tabla del §2) |

```bash
cat resultados_equipo/maquina.txt
grep -h "Percent of CPU" resultados_equipo/*.time | sort | uniq -c
```

Para repetir **todo** el GP completo (≈ 1 hora; el orden de A, B y C rota con cada semilla):

```bash
resultados_equipo/correr_gp.sh          # deja los resultados en resultados_equipo/gp_<fecha>/
```

---

## Guion corto

1. "Antes de comparar tiempos, comprobamos que las tres implementaciones calculan lo mismo." → paso 1
2. "La cruza la medimos en igualdad de condiciones: la misma máquina, un hilo y 10,000 árboles." → paso 2
3. "Los números del reporte salen de corridas reales y se pueden reproducir." → paso 3 (el MSE coincide con el reporte)
4. "Aquí están los logs crudos y los scripts de todas las corridas." → paso 4
