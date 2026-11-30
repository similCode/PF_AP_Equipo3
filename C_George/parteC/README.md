# Parte C — Programación Genética con árboles como arreglos planos (Chapel)

Implementación **no convencional** de GP simbólica: un árbol no es un conjunto de objetos con
punteros, sino un **arreglo plano de tokens en orden prefijo**. Mismo comportamiento que las
implementaciones A y B (mismo formato de expresión, mismo MSE), representación distinta.

## Requisitos

- Chapel 2.10.0 (`chpl`). En Windows corre dentro de **WSL** (Ubuntu); los scripts `.ps1` lo manejan.
- Python 3 (solo para el verificador independiente, sin dependencias).

Instalación de Chapel en Ubuntu (el paquete oficial para tu versión de Ubuntu):

```bash
curl -sLO https://github.com/chapel-lang/chapel/releases/download/2.10.0/chapel-2.10.0-1.ubuntu26.amd64.deb
sudo apt-get install -y ./chapel-2.10.0-1.ubuntu26.amd64.deb
```

## Archivos

| Archivo | Contenido |
|---|---|
| `gptree.chpl` | Módulo `GPTree`: árbol (arreglo plano), `expression`, `eval`, MSE, lector de expresiones, `grow_full`, `grow_random`, `clone`, `crossover`, `mutation`, operadores con profundidad protegida, `fitnessFast`, carga de datasets |
| `gp.chpl` | Módulo `GP`: algoritmo `full_gp` (torneo binario, variación 50/50, reemplazo 50/50) |
| `main_c.chpl` | Programa principal con los modos `dump`, `eval`, `gp`, `bench_crossover`, `bench_gp` |
| `tests_parte1..4.chpl`, `tests_formato.chpl` | Pruebas de cada parte y del formato común del equipo |
| `verificar_dump.py` | Verificador independiente en Python (recalcula profundidad, tamaño y MSE de un CSV) |
| `ejecutar_pruebas.ps1` | Compila y corre todas las pruebas |
| `ejecutar_benchmarks.ps1` | Compila y corre los dos benchmarks de la Parte 4 |

## Cómo correr

Desde PowerShell, en esta carpeta:

```powershell
.\ejecutar_pruebas.ps1                       # todas las pruebas (deben terminar en TODAS LAS PRUEBAS PASARON)
.\ejecutar_pruebas.ps1 tests_parte3          # solo una suite
.\ejecutar_benchmarks.ps1                    # benchmarks (50 generaciones, dataset3a)
.\ejecutar_benchmarks.ps1 -Generaciones 100
```

Los resultados quedan en `..\resultados\` (`bench_crossover_C.csv`, `bench_gp_C.csv`).

Compilación y ejecución manual (dentro de WSL, con los CSV en la carpeta actual):

```bash
chpl --fast --main-module MainC main_c.chpl gptree.chpl gp.chpl -o main_c
./main_c --mode=gp --data=dataset3a.csv --depth=7 --popSize=5000 --generations=50 --seed=1
./main_c --mode=eval --expr="(x1 + (x2 * 0.5))" --data=dataset3a.csv
./main_c --mode=dump --count=500 --data=dataset3a.csv --outFile=dump_C.csv
./main_c --mode=bench_crossover
./main_c --mode=bench_gp --data=dataset3a.csv --generations=50
```

## Verificar contra otra implementación

```powershell
python -I verificar_dump.py dump_C.csv ..\datos\dataset3a.csv
python -I verificar_dump.py ..\resultados\bench_gp_C.csv ..\datos\dataset3a.csv --expr-col best_expression --mse-col best_fitness --depth-col best_depth --size-col best_size
python -I verificar_dump.py --eval "(x1 + (x2 * 0.5))" ..\datos\dataset3a.csv
```

## Representación en una página

Cada árbol tiene dos arreglos del mismo largo: `code[i]` (qué es el token) y `cst[i]` (el valor si es constante).

```
código  0:+   1:-   2:*   3:/ (protegida)   4:sqrt (protegida)   5:constante   10+k:variable x(k+1)

x1 + (x2 * 0.5)   ->   code = [ +, x1, *, x2, const ]     cst = [ -, -, -, -, 0.5 ]
```

- **Subárbol** = un tramo contiguo del arreglo. Cruce y mutación son recortar y pegar tramos
  (`splice`); los padres no se tocan.
- **Evaluación** = recorrer el arreglo de derecha a izquierda con una pila (sin recursión ni punteros).
  `fitnessFast` lo hace por columnas: cada nodo procesa las n filas de datos de una vez.
- **Profundidad protegida**: se precalcula profundidad y altura de cada nodo en una pasada; decidir
  si un corte cabe en `max_depth` cuesta una suma y una comparación.
- **Reproducibilidad**: el generador aleatorio propio (SplitMix64) deriva una semilla por tarea,
  así la misma semilla da la misma evolución con cualquier número de hilos.

## Parámetros configurables (sin recompilar)

`--P_TERMINAL` (0.3), `--P_VARIABLE` (0.5), `--MUT_DEPTH` (3), `--P_CROSSOVER` (0.5), `--MAX_INTENTOS` (1000),
`--seed`, `--popSize`, `--generations`, `--depth`.

## Convenciones compartidas con A y B (formato común del Equipo 3)

Expresión totalmente parentizada `(izq op der)`, `sqrt(h)`, `x1..xn`, constantes con los mínimos decimales
que permiten releerlas exactas (científica `%.17e` si `|c|<1e-4` o `>=1e15`); división protegida con
`eps=1e-12`; `sqrt(max(x,0))` con `max(NaN,0)=0`; profundidad de la raíz = 0; MSE NaN = +inf.
CSV de intercambio: `id,depth,size,mse,expression`.
