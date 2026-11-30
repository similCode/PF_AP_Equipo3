# Guía para la defensa oral — Parte C

El manual evalúa dos preguntas: **(1) ¿cómo funciona tu implementación?** y **(2) ¿cómo sabes que funciona bien?**
Esta guía te prepara para ambas. Léela con el código abierto (`gptree.chpl`, `gp.chpl`).

## La idea en 30 segundos

> "Mi árbol no es un conjunto de objetos con punteros: es un **arreglo plano** con los nodos en orden prefijo.
> Un subárbol es un tramo seguido del arreglo, así que cruzar o mutar es recortar y pegar tramos. Para evaluar
> recorro el arreglo de derecha a izquierda con una pila. Todo lo demás —MSE, torneo, reemplazo 50/50— sigue el
> manual; solo cambia cómo se guarda el árbol."

## Lo más importante: ¿en qué es distinta tu versión y por qué da lo mismo que A?

Esta es la esencia de la parte C. Si dominas esta sección, dominas lo que te van a evaluar.

> **Guion de 2 minutos.** "En la versión convencional cada nodo del árbol es un objeto con punteros a sus hijos. En la
> mía el árbol es una lista de números en orden prefijo, guardada en dos arreglos. Como cada operador tiene un número
> fijo de hijos, esa lista se puede volver a leer de una sola manera, así que representa exactamente el mismo árbol.
> Cambié cómo se guarda y cómo se recorre, no qué calcula. Para demostrar que da lo mismo, el equipo acordó un formato
> común y unas reglas de cálculo comunes, y yo puedo leer la expresión de otra implementación, evaluarla en la mía y
> comparar el MSE. También lo verifico con un programa independiente en Python."

### Qué cambia, lado a lado

| Aspecto | Versión A (convencional) | Tu versión C |
|---|---|---|
| Árbol | Objetos nodo con hijos enlazados | Dos arreglos planos en orden prefijo |
| Subárbol | Un nodo y todo lo que cuelga | Un tramo contiguo del arreglo |
| `eval` | Recursivo | Ciclo de derecha a izquierda con pila |
| Clonar | Duplicar cada nodo | Copiar dos arreglos |
| Cruce | Clonar e intercambiar referencias | Armar dos arreglos nuevos con tramos de los padres |
| Mutación | Clonar y reemplazar un subárbol | Igual, con un subárbol aleatorio |
| Profundidad protegida | Medir recorriendo | Profundidad y altura precalculadas; decidir es una suma |
| MSE rápido | Una evaluación por fila | Todas las filas de golpe por nodo |

### El argumento de fondo (por qué el arreglo es "el mismo árbol")

Cada operador tiene aridad fija: `+ − * /` tienen 2 hijos, `sqrt` tiene 1 y las hojas tienen 0. Con aridades fijas,
la lista en orden prefijo identifica un único árbol y viceversa. Es como una receta que dice cuántos ingredientes
lleva cada paso: no hace falta separar nada, se lee en orden. Por eso cualquier cosa que hagas con el árbol (evaluar,
cruzar, mutar) tiene su equivalente exacto sobre la lista.

La comprobación de que una lista es un árbol válido es el contador: empiezas en 1, cada token suma `aridad − 1`, y
debes terminar en 0 sin llegar antes.

### Qué debe coincidir y qué evidencia tienes

| Debe coincidir | Evidencia |
|---|---|
| El texto de la expresión | Ejemplos del documento de Leandro; 2,000 árboles se imprimen y se releen idénticos |
| El valor y el MSE | Mismas reglas (división y raíz protegidas, NaN → +∞); `fitnessFast` = versión lenta en 4,500 árboles; verificador en Python con 0 diferencias |
| Profundidad y tamaño | Raíz = 0 y tamaño = nodos; el ejemplo de 14 nodos y profundidad 3 coincide |
| Los hijos del cruce y la mutación | Con los mismos cortes dan los hijos del manual; padres intactos; tamaño conservado; profundidad nunca excedida |
| Las reglas de generación | Constantes en [−1, 1]; solo `+ − * / sqrt`; `grow_full` exacto, `grow_random` hasta el máximo |

### Lo que NO coincide, y no es un error

- **Con la misma semilla, A y C no generan los mismos árboles**, porque los generadores aleatorios son distintos. Lo que debe
  coincidir es la evaluación de un árbol dado, no el camino de la evolución.
- **El MSE puede diferir del orden de 1e-16** por el orden de las sumas. El equipo usa tolerancia relativa de 1e-9.
- **Los tiempos son distintos**, y eso es precisamente lo que compite.

### Una limitación que debes conocer y decir con honestidad

La equivalencia está demostrada contra el **contrato común** (formato y reglas) y contra el verificador independiente.
La comparación directa con los archivos de A y B se hace cruzando los CSV de intercambio. Si te preguntan, ofrece
hacerlo en vivo: `--mode=eval` con una expresión de Leandro.

## Un dibujo para tener en la cabeza

```
x1 + (x2 * 0.5)                  posición:   0    1    2    3    4
                                 code:       +    x1   *    x2   const
        +                        cst:        -    -    -    -    0.5
       / \
     x1   *                      El subárbol de "*" son las posiciones 2 a 4.
         / \                     Cambiarlo = reemplazar ese tramo por otro tramo.
       x2  0.5
```

## Preguntas probables y cómo responderlas

**1. ¿Por qué un arreglo plano y no objetos?**
Un árbol ocupa memoria contigua (sin un objeto por nodo), clonar es copiar dos arreglos, y evaluar no necesita
recursión. El costo: no se pueden insertar nodos "en el lugar"; cada cambio reescribe el arreglo.

**2. ¿Cómo sabes dónde termina un subárbol?** (`subtreeEnd`)
Con un contador: empiezo en 1 ("falta un subárbol"). Cada token suma `aridad − 1`: una hoja resta 1, un operador
binario suma 1, `sqrt` suma 0. Cuando el contador llega a 0, el subárbol terminó.

**3. ¿Cómo evalúas un árbol?** (`evalRow`)
De derecha a izquierda con una pila. Hoja → se apila su valor. Operador → se sacan sus operandos, se calcula y se
apila el resultado. En ese orden, el tope de la pila es el hijo **izquierdo** (por eso `a − b` usa el tope como `a`).
Al final queda un solo valor: el resultado.

**4. ¿Cómo funciona el cruce?** (`crossover`, `splice`)
Elijo un nodo al azar en cada padre, encuentro dónde termina su subárbol y armo dos arreglos nuevos:
`inicio del padre A + subárbol de B + resto del padre A` (y al revés). Como construyo arreglos nuevos, los padres
quedan intactos: es lo mismo que "clonar y luego intercambiar" del manual.

**5. ¿Qué es la protección de profundidad y cómo la hiciste rápida?**
Los hijos no deben pasar de `max_depth`. Calculo en una pasada la **profundidad** de cada nodo (distancia a la raíz)
y su **altura** (niveles del subárbol que cuelga de él). Si cambio un subárbol de A en profundidad `p` por uno de B de
altura `h`, queda a profundidad `p + h`. Si eso (y lo simétrico del otro hijo) ≤ `max_depth`, el corte vale. Se decide
con una suma, sin construir nada. Cambiar las raíces siempre es válido, y es el respaldo.

**6. ¿Cómo evitas que la mutación se pase de profundidad?**
Calculo el "presupuesto": `max_depth − profundidad del nodo`. El subárbol nuevo se genera con a lo sumo esos niveles
(y nunca más de `MUT_DEPTH = 3`). Si el nodo está en el límite, el presupuesto es 0 y solo puede entrar una hoja.

**7. ¿Qué diferencia hay entre `grow_full` y `grow_random`?**
`grow_full`: todas las hojas a la profundidad pedida. `grow_random`: puede parar antes (30% de probabilidad en cada
nodo que no es la raíz), así que los árboles salen irregulares.

**8. ¿Cómo manejas la división entre cero y la raíz de negativos?**
Protegidas, como pide el manual: `a/b` usa `1e-12` si `|b| < 1e-12`; `sqrt(x)` es `sqrt(max(x,0))`. En Chapel
`max(NaN,0)` da NaN, así que escribí `v > 0 ? sqrt(v) : 0`, que da 0 también para NaN (igual que `fmax` de C).

**9. ¿Por qué `fitnessFast` es más rápido?**
Procesa **todas las filas por cada nodo** en un ciclo corto y simple (que el compilador puede vectorizar), en lugar de
recorrer el árbol una vez por fila. Y el paralelismo va **entre árboles**: un hilo evalúa un árbol entero, sin
coordinación entre hilos.

**10. ¿Cómo sabes que `fitnessFast` da lo mismo que la versión lenta?**
Lo probé en 4,500 árboles de los 3 datasets: la diferencia relativa máxima fue 1.3e-14 (solo ruido de redondeo).

**11. ¿Por qué la misma semilla da siempre el mismo resultado con cualquier número de hilos?**
Cada tarea (un individuo, un par de hijos) crea su propio generador con una semilla derivada de
`(semilla, generación, índice)`. Nada depende de qué hilo ejecuta qué. Lo comprobé con 1, 4 y 24 hilos.

**12. Explica un ciclo del GP.**
(a) Torneos binarios: dos individuos al azar, gana el de menor MSE → reserva de padres. (b) Saco padres al azar de la
reserva y aplico cruce o mutación 50/50 → N hijos. (c) Evalúo los hijos. (d) Población nueva = mejor 50% de la
actual + mejor 50% de los hijos.

**13. ¿Por qué el mejor MSE nunca empeora?**
Porque el mejor individuo está en el mejor 50% de la población actual, y ese 50% siempre se conserva.

**14. ¿Cómo sabes que tu GP realmente aprende?**
(i) El MSE baja generación tras generación. (ii) Con datos sintéticos de `y = x1·x1 + 0.5·x2`, el MSE bajó de 1.38 a
0.007 en 200 generaciones. (iii) En `dataset3a` el MSE es alto (≈0.3) porque la superficie es oscilante y no hay
funciones periódicas ni optimización de constantes: es una limitación del conjunto de operadores, no un error.

**15. ¿Cómo validaste que tu implementación coincide con las de Leandro y Miguel?**
Con el formato común (mismo texto de expresión) y un verificador **independiente en Python** que lee el CSV
`id,depth,size,mse,expression`, vuelve a calcular profundidad, tamaño y MSE, y reporta diferencias. En mis 500 árboles
aleatorios y los mejores del GP hubo 0 diferencias. También puedo evaluar con `--mode=eval` una expresión que me pasen.

**16. ¿Qué problemas encontraste?** (buena pregunta para mostrar criterio)
(i) Chapel imprime reales con 6 cifras: escribí un formateador para que las constantes se releyan exactas.
(ii) `max(NaN,0)` distinto de C: una prueba lo detectó. (iii) Un registro con arreglo de tamaño fijo no se podía
reasignar con otro tamaño: hice del dominio un campo del registro. Los tres los encontró una prueba o el modo de
depuración, no la suerte.

**17. ¿Qué mejorarías con más tiempo?**
Evitar copiar las hojas al apilar columnas, fusionar operaciones sobre hojas, `int(32)` para `code` (12 en vez de 16
bytes por nodo), y reemplazar por intercambio en vez de copia al actualizar la población.

**18. ¿Qué cambia respecto a la implementación de Leandro (A)?**
Cómo se guarda y se recorre el árbol, no qué calcula. Él usa objetos nodo con punteros y recursión; yo uso dos arreglos
planos en orden prefijo, una pila para evaluar y recorte y pegado de tramos para cruzar y mutar. El algoritmo, las reglas
de cálculo y el formato de texto son los mismos.

**19. ¿Cómo sabes que un arreglo plano representa exactamente un árbol?**
Porque cada operador tiene un número fijo de hijos. Con eso, la lista en orden prefijo se puede leer de una única manera
y cada árbol da una única lista: es una correspondencia uno a uno. Para comprobar que una lista es válida uso el
contador: empieza en 1, cada token suma `aridad − 1` y debe acabar en 0.

**20. Si cambia la representación, ¿por qué debería dar el mismo MSE?**
Porque el MSE solo depende del valor que el árbol calcula para cada fila, y ese valor depende del árbol (que es el mismo)
y de las reglas de los operadores (que son las mismas: división y raíz protegidas, NaN → +∞). La representación solo
cambia el camino para llegar al valor. Lo comprobé evaluando con dos métodos distintos (por filas y por columnas) y con un
programa independiente en Python.

**21. En punteros, intercambiar subárboles es barato. ¿Tu versión no es peor?**
En el cruce, el manual exige clonar los padres, y eso cuesta tiempo proporcional al tamaño en cualquier representación.
En la mía copio tramos de memoria contigua, que es muy rápido: entre 3 y 56 microsegundos por cruce según la profundidad.
Lo que sí pierdo es poder insertar un nodo "en el lugar", pero el GP no lo necesita.

**22. ¿Por qué con la misma semilla tu versión no genera los mismos árboles que A?**
Porque los generadores de números aleatorios son distintos, y no hace falta que coincidan. Lo que el equipo compara es la
evaluación: dado un mismo árbol, el mismo MSE. Para comparar evoluciones habría que portar el mismo generador y el mismo
orden de sorteos, y el propio documento del equipo dice que no es el objetivo.

**23. Demuéstrame ahora mismo que tu versión es equivalente.**
Tomo una expresión de otra implementación, por ejemplo `((sqrt(x2) + (x2 + x2)) / ((x1 - x1) + (x2 / x2)))`, y la evalúo
con mi modo `eval`: tamaño 14, profundidad 3 y su MSE, que coincide con el de Python. Después corro la suite de pruebas
del formato común, que tiene los ejemplos del documento del equipo.

## Demostración rápida (si te piden "muéstralo")

```powershell
.\ejecutar_pruebas.ps1 tests_parte3       # ver las pruebas pasar
```

Dentro de WSL (carpeta `/root/gp`, ya compilado):

```bash
./main_c --mode=eval --expr="(x1 + (x2 * 0.5))" --data=dataset3a.csv     # evalúa una expresión ajena
./main_c --mode=gp --data=dataset3a.csv --depth=7 --popSize=1000 --generations=20   # ver evolucionar el GP
```

## Antes de la defensa

- [ ] Aprende el **guion de 2 minutos** de la sección "Lo más importante" y dilo sin leerlo. Es lo primero que te van a preguntar.
- [ ] Haz correr `.\ejecutar_pruebas.ps1` una vez y confirma que todo pasa.
- [ ] Abre `gptree.chpl` y ubica: `Tree`, `subtreeEnd`, `evalRow`, `splice`, `depth_protected_crossover`, `fitnessFast`.
- [ ] Explícale en voz alta a alguien el dibujo de arriba y las preguntas 2, 3, 4 y 5. Si puedes, ya dominas el 80%.
- [ ] Pídele a Leandro que te haga 3 preguntas al azar.
