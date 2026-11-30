# Reporte del Equipo 3 — Programación Genética para regresión simbólica

**Implementaciones:** A — Leandro (Chapel, convencional de alto nivel) ·
B — Miguel (C++, convencional de bajo nivel) · C — George (Chapel, no convencional)

Todas las cifras de este reporte salen de corridas hechas el 30 de noviembre de 2026
en **una sola máquina** y en **un solo hilo** (`CHPL_RT_NUM_THREADS_PER_LOCALE=1`
para Chapel; B no usa hilos). Las tres implementaciones se corrieron una tras otra,
nunca en paralelo, con el script `resultados_equipo/correr_benchmarks.sh`. Los
CSV y logs crudos están en `resultados_equipo/`.

| Máquina | Intel Core i7-8650U (1.9 GHz, portátil), 16 GB, WSL2 (Linux 6.18) |
|---|---|
| Compiladores | Chapel 2.10.0 (LLVM 18) con `--fast` / `mason build --release`; clang++ 18.1.3 con `-O3 -march=native -ffp-contract=off` |
| Dataset | `docs/dataset3a.csv` (961 filas, 2 variables) |

## 1. Las tres implementaciones

Las tres siguen las mismas convenciones: operadores `+ - * / sqrt`, constantes en
[-1, 1], división protegida `a / (|b| < 1e-12 ? 1e-12 : b)`, raíz `sqrt(max(x, 0))`
con `max(NaN, 0) = 0`, raíz del árbol a profundidad 0, MSE NaN = +∞, y el mismo
formato de expresión totalmente parentizado.

El GP también es el mismo en las tres:

* población inicial 100% *full*;
* torneo binario;
* cruza o mutación 50/50, ambas con profundidad protegida;
* reemplazo *steady-state* con el mejor 50% de la población y el mejor 50% de los hijos.

### A — Chapel, orientada a objetos

* **Representación.** Jerarquía de clases `Node` → `NodeInternal`, `NodeVariable`,
  `NodeConstant`, con métodos virtuales. Cada nodo es dueño exclusivo de sus hijos
  (`owned`), así que no puede haber subárboles compartidos ni fugas.
* **Cruza.** Se clonan los padres y se intercambian las dos ranuras `owned` en O(1).
  El segundo punto de corte se elige uniformemente entre los nodos compatibles con
  el límite de profundidad, de modo que nunca hace falta reintentar.
* **Evaluación del MSE.** Es vectorizada: cada nodo procesa todas las filas en un
  ciclo contiguo.
* **Población.** Se mantiene ordenada con un merge sort estable de índices. Así el
  torneo cuesta O(1) y el reemplazo es una mezcla O(N).
* **Validación.** 33 pruebas con `mason test`.

### B — C++, bajo nivel

* **Representación.** Un único `struct Node` etiquetado de 24 bytes, sin despacho
  virtual. El valor de las hojas comparte memoria con los punteros a los hijos.
* **Memoria.** Los nodos vienen de un pool propio (arena + lista libre), sin un
  `malloc` por nodo.
* **Cruza.** Cada nodo guarda el tamaño y la altura de su subárbol. El punto de cruza
  se encuentra bajando por el árbol en O(profundidad), y el hijo se construye en una
  sola pasada (`clone_at`), sin clonar la parte que se descarta.
* **Evaluación del MSE.** Cada árbol se compila a un programa postfijo con las
  constantes plegadas y las hojas fusionadas con el operador que las usa. El
  programa se ejecuta por bloques de 128 filas.
* **Optimizaciones exactas** (no cambian el resultado del GP, y las pruebas lo
  comprueban):
  * un corte por cota: se abandona la evaluación de un hijo que ya no puede quedar
    en el mejor 50%;
  * una caché de fitness indexada por un hash estructural de 128 bits, que trata
    `a+b` y `b+a` como iguales.
* **Validación.** 56,617 comprobaciones, 0 fallos.

### C — Chapel, representación no convencional

* **Representación.** Cada árbol son dos arreglos planos en orden prefijo:
  `code[i]` indica el tipo de token y `cst[i]` guarda el valor de las constantes.
  Un subárbol es un tramo contiguo del arreglo.
* **Clonar, cruzar y mutar** son copias de tramos (prefijo + subárbol + sufijo), sin
  punteros y con memoria contigua.
* **Profundidad protegida.** La profundidad y la altura de cada nodo se calculan en
  una pasada, así que decidir si un corte es válido cuesta una suma.
* **Evaluación.** Se recorre el arreglo de derecha a izquierda con una pila de
  columnas, sin recursión.
* **Reproducibilidad.** Cada tarea deriva su semilla, así que el resultado no
  depende del número de hilos. En los benchmarks se usó un solo hilo.
* **Validación.** 5 suites con 117 comprobaciones, 0 fallos.

## 2. Validación y verificación cruzada

**Pruebas propias.** Cada implementación pasa su suite completa en esta máquina:

| | Pruebas | Resultado |
|---|---|---|
| A | 33 pruebas (`mason test`) | todas pasan; rerun de sus benchmarks reproduce exactamente sus mejores MSE anteriores |
| B | 56,617 comprobaciones (`tests.cpp`) | 0 fallos |
| C | 117 comprobaciones en 5 suites | 0 fallos |

Las suites cubren la validación básica que pide la competencia: expresión,
evaluación, operadores genéticos y restricción de profundidad.

**Verificación cruzada.** Cada implementación exportó 500 árboles aleatorios de
`dataset3a` en el CSV común `id,depth,size,mse,expression`. Los árboles son mitad
*full* y mitad *grow*, con profundidades de 1 a 6. Hubo dos tipos de comprobación:

1. Un oráculo independiente en Python (`A_Leandro/scripts/verify_dump.py`) volvió a
   leer cada expresión y recalculó su profundidad, su tamaño y su MSE.
2. Los modos `--mode=eval` de A y de C evaluaron los árboles exportados por las
   **otras** implementaciones.

| Quién evalúa → árboles de | Árboles | Profundidad y tamaño | MSE idénticos | Dentro de tolerancia | Con diferencias |
|---|---|---|---|---|---|
| Oráculo Python → A | 500 | todos iguales | 316 | 184 (máx. rel. 3.9e-16) | **0** |
| Oráculo Python → B | 500 | todos iguales | 500 | 0 | **0** |
| Oráculo Python → C | 500 | todos iguales | 378 | 122 (máx. rel. 3.8e-16) | **0** |
| C → A | 500 | todos iguales | 500 | 0 | **0** |
| C → B | 500 | todos iguales | 345 | 155 (máx. rel. 4.2e-16) | **0** |
| A → B | 500 | todos iguales | — | 500 (máx. rel. 4.7e-6)\* | **0** |
| A → C | 500 | todos iguales | — | 500 (máx. rel. 4.8e-6)\* | **0** |
| Oráculo → mejores del GP de A / C | 9 / 9 | todos iguales | 6 / 6 | 3 / 3 | **0** |

\* El modo `eval` de A imprime el MSE con unas 6 cifras significativas, así que
contra A se usó una tolerancia relativa de 1e-5. En los demás casos la tolerancia
fue 1e-9.

Las diferencias del orden de 1e-16 vienen del orden de las sumas, porque cada
implementación evalúa por bloques o por columnas de forma distinta. Ninguna
expresión, profundidad ni tamaño difiere. Los archivos están en `verificacion/`.

Para que B pudiera participar se le agregó un modo `dump`. Su `expression()`
imprime las constantes con `%.6g`, que no se puede releer exacto, así que el modo
`dump` usa un impresor con el mínimo de dígitos que se relee exactamente.

## 3. Benchmark 1 — cruza con 10,000 árboles *full*

Se generaron 10,000 árboles *full* por profundidad. La generación no se cronometra.
Cada implementación usa su propio arnés de medición:

* **A:** 5 repeticiones de 5,000 cruzas entre pares disjuntos (cada árbol participa
  una vez). Se reporta la media y la desviación estándar entre repeticiones.
* **B y C:** 10,000 cruzas entre pares consecutivos por repetición, 5 repeticiones
  con semillas de 42 a 46. Se reporta la media y la desviación estándar entre
  repeticiones.

El tiempo incluye clonar o armar los dos hijos (y, en B y C, liberarlos). Las tres
series se midieron una tras otra en la misma sesión (`resultados_equipo/cruza_reps/`).
Las cifras están en microsegundos por cruza, media ± desviación estándar.

| Profundidad | Nodos por árbol (media) | A (µs) | B (µs) | C (µs) | A / B | A / C | B / C |
|---|---|---|---|---|---|---|---|
| 7 | 136 | 7.80 ± 0.20 | **3.63** ± 0.79 | 4.19 ± 0.31 | 2.1× | 1.9× | 0.9× |
| 9 | 444 | 25.21 ± 0.81 | 11.87 ± 2.31 | **6.06** ± 0.87 | 2.1× | 4.2× | 2.0× |
| 10 | 797 | 49.13 ± 3.54 | 22.51 ± 6.40 | **7.24** ± 1.09 | 2.2× | 6.8× | 3.1× |
| 12 | 2,596 | 177.05 ± 23.53 | 111.48 ± 43.29 | **15.96** ± 1.26 | 1.6× | 11.1× | 7.0× |
| 15 | 15,100 | 1,083.35 ± 130.09 | 888.36 ± 228.54 | **91.30** ± 7.69 | 1.2× | 11.9× | 9.7× |

Una primera corrida de una sola repetición (`resultados_equipo/B_cruza.log`,
`C_cruza.csv` y `A_results/bench_crossover.csv`) salió entre 1.2 y 3.1 veces más
lenta en las tres implementaciones. En esa corrida la portátil estaba en un estado de
menor rendimiento (temperatura o modo de energía). Por eso se repitió la medición con
5 repeticiones para las tres, en condiciones iguales; el orden relativo de las tres
implementaciones no cambió.

## 4. Benchmark 2 — GP completo

Configuración: N = 5000, inicialización 100% *full*, cruza/mutación 50/50,
50 generaciones, dataset3a, semillas 42, 43 y 44 en las tres implementaciones.
El tiempo es el del GP completo: inicialización, evaluación y 50 generaciones.

| Prof. máx. | A tiempo (s)<br>s42 / s43 / s44 | B tiempo (s) | C tiempo (s) | Mediana A / B / C |
|---|---|---|---|---|
| 7 | 12.8 / 26.5 / 24.7 | 11.4 / 7.3 / 8.5 | 10.5 / 9.5 / 9.8 | 24.7 / **8.5** / 9.8 |
| 9 | 27.6 / 68.5 / 73.4 | 57.6 / 30.3 / 45.5 | 30.2 / 50.8 / 32.5 | 68.5 / 45.5 / **32.5** |
| 12 | 501.2 / 334.7 / 549.5 | 128.6 / 149.3 / 278.3 | 193.2 / 329.0 / 112.8 | 501.2 / **149.3** / 193.2 |
| **Suma (9 corridas)** | **1,618.9** | **716.8** | **778.3** | |

| Prof. máx. | A mejor MSE<br>s42 / s43 / s44 | B mejor MSE | C mejor MSE | Mínimo A / B / C |
|---|---|---|---|---|
| 7 | 0.1413 / 0.3301 / 0.3635 | 0.2404 / 0.2513 / 0.2870 | 0.2695 / 0.2498 / 0.2874 | **0.1413** / 0.2404 / 0.2498 |
| 9 | 0.3361 / 0.4097 / 0.3920 | 0.4339 / 0.3132 / 0.2935 | 0.3162 / 0.3310 / 0.2301 | 0.3361 / 0.2935 / **0.2301** |
| 12 | 0.4661 / 0.2808 / 0.4766 | 0.2994 / 0.4971 / 0.4503 | 0.3562 / 0.4622 / 0.3053 | **0.2808** / 0.2994 / 0.3053 |

**Cómo leer esta tabla.** Con la misma semilla, las tres implementaciones **no**
siguen la misma evolución, porque tienen generadores aleatorios distintos y
consumen los números aleatorios en distinto orden. El tiempo del GP depende mucho
del tamaño que alcanzan los árboles (*bloat*): por ejemplo, el mejor individuo de A
con s44 y profundidad 12 tiene 3,217 nodos, y el de A con s43 solo 102. Por eso una
misma implementación varía hasta 2× entre semillas, y ninguna implementación es
mejor que las otras en calidad del MSE. Con 3 semillas, la suma de las 9 corridas
es la comparación más estable.

## 5. Conclusiones: efecto del lenguaje y de la representación

1. **La representación pesa más que el lenguaje.** A y C están escritas en el mismo
   lenguaje y con el mismo compilador. Aun así, C cruza entre 1.9× (profundidad 7) y
   12× (profundidad 15) más rápido que A, y la ventaja crece con el tamaño de los
   árboles. Copiar un tramo contiguo de un arreglo es un `memcpy` amigable con la
   caché. Clonar un árbol de objetos implica una asignación y una persecución de
   puntero por nodo.
2. **El bajo nivel ayuda, pero no supera a una mejor representación.** B, con un pool
   y nodos de 24 bytes, cruza 2.1–2.2× más rápido que A hasta profundidad 10, y
   1.2–1.6× en las profundidades grandes. Eso muestra la ganancia de C++ con control
   de memoria frente a objetos de Chapel. Pero desde profundidad 9 B es entre 2× y
   10× más lento que C: sigue recorriendo nodos enlazados, aunque evite el `malloc`.
   Solo en árboles pequeños (profundidad 7) B empata o supera ligeramente a C, porque
   ahí pesa más el costo fijo de cada cruza que la copia de nodos. B es también la más
   variable entre repeticiones (hasta ±39% en profundidad 12).
3. **En el GP completo domina la evaluación del MSE, no la cruza.** B y C quedan
   parejos en la suma de corridas (717 s y 778 s), y ambos tardan menos de la mitad
   que A (1,619 s). B compensa su cruza más lenta con un evaluador más elaborado:
   programas compilados, corte por cota y caché. La diferencia entre corridas de B y
   C es menor que la variación entre semillas.
4. **La corrección es idéntica en las tres.** Ninguna de las 2,000 evaluaciones
   cruzadas, ni de las 1,518 del oráculo, mostró diferencias en expresión,
   profundidad o tamaño. El MSE coincide hasta el redondeo (≤ 4.2e-16 relativo).
   Las tres implementaciones calculan lo mismo con representaciones muy distintas.

**Limitaciones.**

* La máquina es una portátil bajo WSL2 cuyo rendimiento varía con su estado. Las 27
  corridas del GP se hicieron en la misma sesión que la primera corrida de cruza, la
  más lenta. Por eso sus tiempos absolutos están inflados: A tardó 1.6–2× más que en
  `A_Leandro/results/`, con los mismos mejores MSE. Las tres implementaciones se
  corrieron en esa misma ventana, y A al final.
* En el GP solo hay 3 semillas por profundidad.
* B no exporta la expresión de su mejor individuo del GP, así que esos tres MSE no
  se verificaron externamente.
