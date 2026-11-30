# Parte B — Programación Genética en C++ (bajo nivel)

Equipo 3 · Estudiante B (Miguel). Árboles con nodos enlazados por punteros,
alojados en un pool propio (arena + lista libre, 24 B por nodo), y evaluador
del MSE que compila cada árbol a un programa postfijo y lo ejecuta por bloques
de 128 filas. Un solo hilo.

## Compilar

Requiere un compilador C++17 (probado con clang 18.1.3; g++ también sirve).

```bash
clang++ -std=c++17 -O3 -march=native -ffp-contract=off main.cpp  -o gp
clang++ -std=c++17 -O2 -ffp-contract=off               tests.cpp -o tests
```

`-ffp-contract=off` es necesario: el evaluador rápido debe dar el mismo MSE,
bit a bit, que el evaluador de referencia (sin FMA).

## Correr

```bash
./gp run ../docs/dataset3a.csv --pop 5000 --depth 7 --gens 50 --seed 42
./gp bench-cross --all --trees 10000 --seed 42          # cruza, profundidades 7, 9, 10, 12, 15
./gp bench-gp ../docs/dataset3a.csv --pop 5000 --gens 50 --seed 42   # GP, profundidades 7, 9, 12
./gp dump ../docs/dataset3a.csv --count 500 --out dump_B.csv          # verificación cruzada
python3 ../A_Leandro/scripts/verify_dump.py dump_B.csv ../docs/dataset3a.csv
```

`dump` escribe el CSV común del equipo `id,depth,size,mse,expression`, con las
constantes impresas con el mínimo de dígitos que permite releerlas exactas.

## Pruebas

Las pruebas que usan datasets los buscan en `Datasets/` o `../Datasets/`
(si no los encuentran, se omiten). Desde una carpeta que tenga `Datasets/`
apuntando a `docs/`:

```bash
ln -s ../docs Datasets && ./tests      # termina en "N comprobaciones, 0 fallos"
```
