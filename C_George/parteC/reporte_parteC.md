# Programación Genética — Implementación C (representación no convencional)

Equipo 3 · Parte C: George · Lenguaje: Chapel 2.10.0

> **Borrador de la sección de la Parte C** para el reporte del equipo (3–5 páginas, sin contar código).
> Los apartados marcados con **[COMPLETAR]** dependen de datos de Leandro y Miguel.

## 1. Resumen

Se implementó un sistema completo de programación genética simbólica en Chapel, con una representación
radicalmente distinta a la de los árboles con nodos y punteros: cada individuo es un **arreglo plano de
tokens en orden prefijo**. La implementación cubre las cuatro partes del manual (clases y funciones
básicas, creación aleatoria y cruce, operadores avanzados, GP completo con benchmarks) y produce el mismo
comportamiento observable que las versiones A y B: misma expresión textual, mismo MSE, mismas reglas de
protección de operadores. Se validó con 5 suites de pruebas y con un verificador independiente en Python. La sección 3 explica en qué
difiere la representación de la convencional y por qué, aun así, el comportamiento es el mismo.

## 2. Representación elegida

Un árbol son dos arreglos de igual longitud: `code[i]` indica qué es el token (operador, constante o
variable) y `cst[i]` guarda el valor si es constante. La expresión `x1 + (x2 * 0.5)` se guarda como
`[+, x1, *, x2, 0.5]`.

Consecuencias de diseño:

- **Un subárbol es un tramo contiguo.** El final de un subárbol se encuentra con un contador de "subárboles
  pendientes" (`subtreeEnd`). Cruce y mutación se reducen a copiar tres tramos (`prefijo + subárbol nuevo + sufijo`).
- **Clonar es copiar dos arreglos**, sin recorrer estructura ni reservar un objeto por nodo. El cruce construye
  directamente los dos hijos, de modo que los padres nunca se modifican.
- **Evaluar no necesita recursión:** se recorre el arreglo de derecha a izquierda con una pila de valores.
- **Localidad de memoria:** un árbol ocupa memoria contigua (16 bytes por nodo), frente a un objeto con
  punteros por nodo.

Costo: no se pueden insertar nodos "en el lugar"; todo cambio estructural reescribe el arreglo (O(tamaño)).
En el cruce esto no empeora el resultado asintótico, porque el manual exige clonar de todos modos.

## 3. En qué se diferencia de la implementación convencional y por qué el resultado es el mismo

El manual pide que la Parte C use una representación radicalmente distinta, pero que siga siendo un sistema de
GP que evoluciona programas con MSE como fitness, y que se verifique un comportamiento equivalente al de las
otras versiones (`expression()`, `eval`, MSE, generación aleatoria y operadores de variación). Aquí se cambió **cómo
se guarda y se recorre el árbol**, no **qué calcula** el algoritmo.

| Aspecto | Convencional (versión A) | Implementación C |
|---|---|---|
| Árbol | Objetos nodo (interno, variable, constante) con hijos enlazados | Dos arreglos planos en orden prefijo: `code[i]` (operador, constante o variable) y `cst[i]` (valor de la constante) |
| Subárbol | Un nodo y todo lo que cuelga de él | Un tramo contiguo del arreglo; su final se halla con un contador de subárboles pendientes (`subtreeEnd`) |
| `expression()` | Recursivo sobre los hijos | Lectura recursiva del arreglo con una posición que avanza |
| `eval(vector)` | Recursivo: cada nodo evalúa a sus hijos | Un ciclo de derecha a izquierda con una pila de valores, sin recursión |
| Clonar | Duplicar cada nodo | Copiar los dos arreglos |
| Cruce | Clonar los padres e intercambiar referencias a subárboles | Armar dos arreglos nuevos: inicio de un padre + subárbol del otro + resto del primero; los padres no se tocan |
| Mutación | Clonar y reemplazar un subárbol | Igual que el cruce, con un subárbol aleatorio nuevo |
| Profundidad protegida | Medir profundidades recorriendo el árbol | Profundidad y altura de todos los nodos en una pasada; decidir si un corte cabe es una suma |
| Cálculo del MSE | Una evaluación del árbol por cada fila de datos | `fitnessFast`: cada nodo procesa todas las filas a la vez; el paralelismo es entre árboles |
| Azar | Generador de la librería o global | Generador propio (SplitMix64) por tarea; el resultado no depende del número de hilos |

### 3.1 Por qué el arreglo representa exactamente el mismo árbol

Cada operador tiene aridad fija: 2 para `+ - * /`, 1 para `sqrt` y 0 para variables y constantes. Con aridades
conocidas, el recorrido de un árbol en orden prefijo lo identifica sin ambigüedad, y cada secuencia bien formada
corresponde a un único árbol. No hacen falta paréntesis ni punteros. Por eso pasar de árbol a arreglo y de arreglo
a árbol es una correspondencia uno a uno, y toda operación sobre árboles tiene una operación equivalente sobre el
arreglo. Que una secuencia esté bien formada se verifica con el contador de subárboles pendientes (`isValid`):
empieza en 1, cada token suma `aridad - 1`, y debe terminar exactamente en 0.

### 3.2 Qué debe coincidir y cómo se garantiza

- **Mismo texto.** `expression()` produce la gramática común del equipo. Se comprobó con los ejemplos del documento
  del equipo y con 2,000 árboles aleatorios que se imprimen y se vuelven a leer idénticos.
- **Mismo valor.** `eval` y MSE usan las mismas reglas: división protegida con `eps = 1e-12`, `sqrt(max(x,0))` con
  `max(NaN,0) = 0` y MSE NaN igual a +infinito. Se comprobó que `fitnessFast` coincide con la evaluación por filas
  en 4,500 árboles (diferencia relativa máxima 1.3e-14) y que un verificador independiente en Python, recursivo,
  no encuentra diferencias en 500 árboles aleatorios ni en los mejores individuos del GP.
- **Mismas medidas.** La raíz está a profundidad 0 y el tamaño es el número de nodos. El ejemplo del documento del
  equipo da 14 nodos y profundidad 3, igual que aquí.
- **Mismas operaciones de variación.** Con los mismos puntos de corte, el cruce produce exactamente los hijos del
  manual (`(x1 + sqrt(x3))` y `((x2 * 0.4) - x4)`) y la mutación el mutante del manual. En 20,000 operaciones al
  azar los padres quedan intactos, el tamaño total se conserva y la profundidad protegida nunca se excede.
- **Mismas reglas de generación.** Constantes en [-1, 1], operadores `+ - * / sqrt`, variables que pueden repetirse
  y no todas aparecer; `grow_full` deja las hojas exactamente a la profundidad pedida y `grow_random` hasta ella.
- **Intercambio.** Un lector de expresiones, los modos `eval` y `dump` y el CSV `id,depth,size,mse,expression`
  permiten que cada implementación evalúe y verifique los árboles de las otras.

### 3.3 Qué no coincide, y es lo esperado

- Con la misma semilla las implementaciones **no generan los mismos árboles**, porque los generadores aleatorios
  son distintos. Se compara la evaluación de un árbol dado, no el camino que sigue la evolución.
- El MSE puede diferir en el orden de 1e-16 relativo por el orden de las sumas; el equipo usa una tolerancia
  relativa de 1e-9.
- Los tiempos: es justo lo que compite.

La verificación cruzada con los CSV de A y B se reporta en la sección 7.

## 4. Implementación por partes

**Parte 1 — funciones básicas.** `expression()` (texto totalmente parentizado), evaluación con pila,
MSE, operadores protegidos (`a/b` con `eps = 1e-12`, `sqrt(max(x,0))`).

**Parte 2 — creación y cruce.** `grow_full` (hojas exactamente a la profundidad pedida) y `grow_random`
(profundidad hasta la pedida), con constantes en [-1,1], variables repetibles y operadores `+ - * / sqrt`.
`clone` y `crossover` por tramos. Generador aleatorio propio (SplitMix64) con semilla.

**Parte 3 — operadores avanzados.** Mutación (reemplazo de un subárbol por uno aleatorio de hasta 3 niveles).
Cruce y mutación con profundidad protegida: en una pasada se calcula la profundidad y la altura de cada nodo;
un corte cabe si `profundidad(corte en A) + altura(subárbol de B) <= max_depth` (y simétricamente), lo que se
decide en O(1) sin construir ningún árbol. Si tras 1,000 intentos no hay corte válido se cruzan las raíces, que
siempre es válido.

**Parte 4 — GP completo.** Población inicial 100% *full*; torneo binario repetido para formar la reserva de
padres; cruce o mutación 50/50; reemplazo *steady-state* 50/50 (mejor mitad de la población + mejor mitad de
los hijos). Para la velocidad:

- `fitnessFast` evalúa **por columnas**: cada nodo procesa las n filas de datos con un ciclo simple
  vectorizable; un hilo evalúa un árbol completo y el paralelismo se reparte **entre árboles**.
- El azar de cada tarea usa una semilla derivada de (semilla, generación, índice): el resultado **no depende
  del número de hilos** (se comprobó idéntico con 1, 4 y 24 hilos).

## 5. Validación

| Qué se comprobó | Cómo |
|---|---|
| Ejemplos del manual | `eval([2,3]) = 3.5`, MSE de la tabla = 0.6875, cruce `(x1 + sqrt(x3))` / `((x2 * 0.4) - x4)` |
| Operadores protegidos | división entre ~0, `sqrt` de negativo y de NaN |
| Generación | 3,300 árboles *full* con hojas exactamente a profundidad `d`; *random* nunca excede `d`; variables repetidas/ausentes |
| Cruce y mutación | 20,000 operaciones al azar: hijos válidos, padres intactos, tamaño total conservado |
| Profundidad protegida | 20,000 cruces y 20,000 mutaciones sin ningún hijo sobre `max_depth` (el cruce sin protección se pasaba en 6,447 de 20,000 casos) |
| Fórmula de protección | la regla O(1) coincide con la profundidad real de los hijos en 20,000 cortes |
| Evaluación rápida | `fitnessFast` = `fitness` por filas en 4,500 árboles de los 3 datasets (diferencia relativa máx. 1.3e-14) |
| Formato común | ejemplos del documento del equipo; 2,000 árboles al azar se imprimen y releen idénticos |
| Independiente | `verificar_dump.py` (Python recursivo) recalcula profundidad, tamaño y MSE: 500 árboles aleatorios y los mejores individuos del GP, 0 diferencias |
| GP | el mejor MSE nunca empeora (elitismo del 50%); recupera `y = x1*x1 + 0.5*x2` bajando el MSE de 1.38 a 0.007 en 200 generaciones; misma semilla da la misma evolución |

## 6. Resultados de los benchmarks

Equipo: Intel Core Ultra 9 275HX (24 hilos), WSL2 Ubuntu 26.04, 7.5 GB de RAM asignados a WSL,
Chapel 2.10.0 (`--fast`). Dataset de la competencia: `dataset3a` (961 filas, 2 variables).

**Cruce** (10,000 árboles *full*, 10,000 cruces por profundidad; no se mide la generación de los árboles):

| Profundidad | Nodos (media) | Un hilo: µs/cruce | 24 hilos: µs/cruce |
|---|---|---|---|
| 7 | 136.7 | 3.3 | 0.73 |
| 9 | 447.4 | 4.5 | 0.81 |
| 10 | 799.8 | 6.1 | 0.86 |
| 12 | 2,597.7 | 10.9 | 2.06 |
| 15 | 15,148.8 | 56.1 | 11.2 |

El costo crece de forma aproximadamente lineal con el tamaño del árbol (copia de tramos).

**GP completo** (población 5,000; 100% *full*; cruce/mutación 50/50; **50 generaciones**; semilla 1):

| Profundidad máx. | Tiempo (s) | Mejor MSE | Profundidad / nodos del mejor |
|---|---|---|---|
| 7 | 0.96 | 0.3689 | 7 / 76 |
| 9 | 3.34 | 0.3834 | 9 / 496 |
| 12 | 4.94 | 0.2890 | 12 / 90 |

Los tiempos varían entre corridas (una repetición dio 1.28 / 3.54 / 5.28 s), por lo que conviene reportar la
mediana de varias corridas. El manual no fija el número de generaciones; el equipo acordó usar 50 en las tres
implementaciones, junto con el reemplazo 50/50 que sí indica el manual. Las profundidades (7, 9 y 12) también
vienen del manual.

El MSE final es alto porque `dataset3a` es una superficie oscilante y el conjunto de operadores no incluye
funciones periódicas ni se optimizan constantes; la calidad mejora con más generaciones, pero el objetivo de
esta etapa es el tiempo, no el ajuste.

## 7. Comparación con A y B

**[COMPLETAR]** Tabla con los tiempos de A (Chapel, convencional) y B (bajo nivel) bajo la misma carga
(mismas profundidades, población, generaciones y dataset) y verificación cruzada de las tres implementaciones con
el CSV de intercambio (`id,depth,size,mse,expression`).

## 8. Hallazgos y problemas encontrados

- **Chapel imprime los reales con 6 cifras** por defecto; fue necesario un formateador propio para que las
  constantes se releyeran exactas, como exige el formato común.
- **`max(NaN, 0)` devuelve NaN en Chapel**, distinto de `fmax` de C. Una prueba lo detectó y la raíz protegida se
  reescribió como `v > 0 ? sqrt(v) : 0`.
- **Redimensionado de árboles:** con arreglos de tamaño fijo en el registro, no se podía asignar un árbol a otro de
  distinto tamaño; el dominio del arreglo pasó a ser un campo del registro.
- **Texto no ASCII dentro de un formato de `writef`** hacía que se perdiera el salto de línea final.

## 9. Limitaciones y trabajo futuro

- No se realizó un perfilado profundo; posibles mejoras: evitar la copia de hojas al apilar columnas, fusionar
  operaciones sobre hojas, y usar `int(32)` para `code` (reduce la memoria de cada nodo de 16 a 12 bytes).
- El reemplazo copia los hijos seleccionados a la población; una versión con intercambio de punteros evitaría
  esa copia.
- El benchmark de cruce corre en un solo equipo; resultados en otro hardware pueden diferir.
