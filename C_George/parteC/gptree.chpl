/*
  Parte C - Implementación NO convencional de Programación Genética (Chapel)

  Idea central: un árbol NO es un conjunto de objetos con punteros.
  Es un ARREGLO PLANO de "tokens" en orden prefijo (raíz primero, luego
  hijo izquierdo completo, luego hijo derecho completo).

  Ejemplo:   x1 + (x2 * 0.5)
     posición:  0    1    2    3    4
     code:     ADD  VAR0 MUL  VAR1 CONST
     cst:       -    -    -    -    0.5

  Cada token tiene dos números:
     code[i] : qué es (operador, constante o variable)
     cst[i]  : el valor, solo si es constante

  Codificación de code[i]:
     0..4   operadores: 0:+  1:-  2:*  3:/ (protegida)  4:sqrt (protegida)
     5      constante (el valor está en cst[i])
     10+k   variable x_{k+1}   (10 -> x1, 11 -> x2, ...)
*/
module GPTree {
  use IO, List, Math;

  param OP_ADD = 0, OP_SUB = 1, OP_MUL = 2, OP_DIV = 3, OP_SQRT = 4;
  param CONST_CODE = 5;
  param VAR_BASE = 10;
  const EPS = 1e-12;   // convención del manual para operadores protegidos

  record Tree {
    var n: int;                  // número de tokens
    // El dominio es un campo (y no "0..#n" fijo) para que al ASIGNAR un árbol a otro
    // de distinto tamaño los arreglos se redimensionen (la población los reemplaza todo el tiempo).
    var dom: domain(1);
    var code: [dom] int;
    var cst: [dom] real;

    proc init(n: int = 0) {
      this.n = n;
      this.dom = {0..#n};
    }
  }

  // Construye un árbol a partir de dos listas (códigos y constantes)
  proc makeTree(codes: [] int, csts: [] real): Tree {
    var t = new Tree(codes.size);
    for i in 0..<codes.size {
      t.code[i] = codes[codes.domain.low + i];
      t.cst[i]  = csts[csts.domain.low + i];
    }
    return t;
  }

  inline proc isBinary(c: int): bool do return c >= OP_ADD && c <= OP_DIV;
  inline proc isUnary(c: int): bool do return c == OP_SQRT;

  // Aridad: cuántos hijos tiene el token
  inline proc arity(c: int): int {
    if isBinary(c) then return 2;
    if isUnary(c) then return 1;
    return 0;
  }

  // ---------- expression(): árbol -> texto ----------
  proc opSymbol(c: int): string {
    select c {
      when OP_ADD do return "+";
      when OP_SUB do return "-";
      when OP_MUL do return "*";
      when OP_DIV do return "/";
      otherwise do return "?";
    }
  }

  // Formato común del equipo (acordado con Leandro) para imprimir una constante:
  //  - si c != 0 y (|c| < 1e-4 o |c| >= 1e15) -> notación científica "%.17e"
  //  - si no -> decimal con los MÍNIMOS decimales (al menos 1, hasta 20) que
  //             permitan volver a leer exactamente el mismo número.
  // (El texto por defecto de Chapel recorta a 6 cifras y NO sirve para comparar.)
  proc fmtConst(c: real): string {
    if c != 0.0 && (abs(c) < 1e-4 || abs(c) >= 1e15) then
      return try! "%.17er".format(c);
    for p in 1..20 {
      const s = try! ("%." + p:string + "dr").format(c);
      if (try! s:real) == c then return s;
    }
    return try! "%.17er".format(c);
  }

  // Lee el subárbol que empieza en pos y avanza pos hasta justo después de él
  proc exprAt(const ref t: Tree, ref pos: int): string {
    const c = t.code[pos];
    const here = pos;
    pos += 1;
    if c >= VAR_BASE then return "x" + (c - VAR_BASE + 1):string;
    if c == CONST_CODE then return fmtConst(t.cst[here]);
    if c == OP_SQRT {
      const a = exprAt(t, pos);
      return "sqrt(" + a + ")";
    }
    const a = exprAt(t, pos);
    const b = exprAt(t, pos);
    return "(" + a + " " + opSymbol(c) + " " + b + ")";
  }

  proc expression(const ref t: Tree): string {
    var pos = 0;
    return exprAt(t, pos);
  }

  // ---------- parseExpression(): texto -> árbol (para leer árboles de Leandro y Miguel) ----------
  // Acepta la gramática común:  expr := "(" expr op expr ")" | "sqrt(" expr ")" | "x"k | número
  // Tolera espacios extra y cualquier literal numérico (.25, +0.5, 1e-3).
  param CH_SP: uint(8) = 32, CH_LP: uint(8) = 40, CH_RP: uint(8) = 41;

  proc skipSpaces(const ref s: string, ref pos: int) {
    while pos < s.size && s.byte(pos) == CH_SP do pos += 1;
  }

  proc parseNode(const ref s: string, ref pos: int,
                 ref codes: list(int), ref csts: list(real)) throws {
    skipSpaces(s, pos);
    if pos >= s.size then throw new Error("expresión incompleta");
    const ch = s.byte(pos);

    if ch == CH_LP {                              // ( izq op der )
      pos += 1;
      const idx = codes.size;                     // el operador va ANTES de sus hijos (prefijo)
      codes.pushBack(0);
      csts.pushBack(0.0);
      parseNode(s, pos, codes, csts);
      skipSpaces(s, pos);
      if pos >= s.size then throw new Error("falta el operador");
      const o = s[pos];
      pos += 1;
      if o == "+" then codes[idx] = OP_ADD;
      else if o == "-" then codes[idx] = OP_SUB;
      else if o == "*" then codes[idx] = OP_MUL;
      else if o == "/" then codes[idx] = OP_DIV;
      else throw new Error("operador desconocido: " + o);
      parseNode(s, pos, codes, csts);
      skipSpaces(s, pos);
      if pos >= s.size || s.byte(pos) != CH_RP then throw new Error("falta ')'");
      pos += 1;
    } else if s[pos] == "s" {                     // sqrt( hijo )
      if pos + 5 > s.size || s[pos..#5] != "sqrt(" then throw new Error("se esperaba sqrt(");
      pos += 5;
      codes.pushBack(OP_SQRT);
      csts.pushBack(0.0);
      parseNode(s, pos, codes, csts);
      skipSpaces(s, pos);
      if pos >= s.size || s.byte(pos) != CH_RP then throw new Error("falta ')' de sqrt");
      pos += 1;
    } else if s[pos] == "x" {                     // variable x1, x2, ...
      pos += 1;
      var k = 0;
      var ndig = 0;
      while pos < s.size && s.byte(pos) >= 48 && s.byte(pos) <= 57 {
        k = k * 10 + (s.byte(pos): int - 48);
        pos += 1;
        ndig += 1;
      }
      if ndig == 0 || k < 1 then throw new Error("variable inválida");
      codes.pushBack(VAR_BASE + k - 1);
      csts.pushBack(0.0);
    } else {                                      // constante numérica
      const start = pos;
      while pos < s.size && s.byte(pos) != CH_SP && s.byte(pos) != CH_RP do pos += 1;
      if pos == start then throw new Error("número vacío");
      codes.pushBack(CONST_CODE);
      csts.pushBack(s[start..<pos]: real);
    }
  }

  proc parseExpression(s: string): Tree throws {
    var codes: list(int);
    var csts: list(real);
    var pos = 0;
    parseNode(s, pos, codes, csts);
    skipSpaces(s, pos);
    if pos != s.size then throw new Error("texto sobrante después de la expresión");
    return makeTree(codes.toArray(), csts.toArray());
  }

  // ---------- operadores protegidos ----------
  inline proc applyBinary(c: int, a: real, b: real): real {
    select c {
      when OP_ADD do return a + b;
      when OP_SUB do return a - b;
      when OP_MUL do return a * b;
      otherwise do   // OP_DIV protegida: a / (|b| < eps ? eps : b)
        return a / (if abs(b) < EPS then EPS else b);
    }
  }

  // ---------- eval(): una fila de datos -> un valor ----------
  // Recorre el arreglo de DERECHA A IZQUIERDA con una pila de valores.
  // Así no hay recursión ni punteros: un solo ciclo sobre un arreglo.
  // La pila "stack" la pasa quien llama (para reutilizarla y no pedir memoria cada vez).
  proc evalRow(const ref t: Tree, const ref X: [] real, r: int,
               ref stack: [] real): real {
    var sp = 0;
    for i in 0..<t.n by -1 {
      const c = t.code[i];
      if c >= VAR_BASE {
        stack[sp] = X[r, c - VAR_BASE];
        sp += 1;
      } else if c == CONST_CODE {
        stack[sp] = t.cst[i];
        sp += 1;
      } else if c == OP_SQRT {
        // raíz protegida = sqrt(max(x, 0)) con max(NaN, 0) = 0 (como fmax de C).
        // Ojo: el max de Chapel devuelve NaN, por eso se compara "v > 0" (falso para NaN).
        const v = stack[sp-1];
        stack[sp-1] = if v > 0.0 then sqrt(v) else 0.0;
      } else {
        // en este recorrido, el tope es el hijo izquierdo y debajo el derecho
        const a = stack[sp-1];
        const b = stack[sp-2];
        sp -= 1;
        stack[sp-1] = applyBinary(c, a, b);
      }
    }
    return stack[0];
  }

  // Conveniencia para una sola fila (como eval(vector) del manual)
  proc evalVector(const ref t: Tree, v: [] real): real {
    var X: [0..0, 0..<v.size] real;
    for j in 0..<v.size do X[0, j] = v[v.domain.low + j];
    var stack: [0..#t.n] real;
    return evalRow(t, X, 0, stack);
  }

  // ---------- fitness: MSE ----------
  proc fitness(const ref t: Tree, const ref X: [] real, const ref y: [] real): real {
    const n = y.size;
    var err = 0.0;
    forall r in 0..<n with (+ reduce err, var stack: [0..#t.n] real) {
      const d = y[r] - evalRow(t, X, r, stack);
      err += d * d;
    }
    const mse = err / n;
    // Regla común del equipo: un MSE que no es número (NaN) cuenta como +infinito,
    // así nunca "gana" una comparación por accidente.
    return if mse != mse then inf else mse;
  }

  // =====================================================================
  //                           PARTE 2
  // =====================================================================

  // ---------- generador de números aleatorios (propio, rápido, con semilla) ----------
  // SplitMix64: con la misma semilla produce siempre la misma secuencia,
  // lo que permite repetir experimentos. Cada hilo puede tener el suyo.
  record Rng {
    var s: uint(64);
    proc init(seed: int) { this.s = seed: uint(64); }

    proc ref nextU(): uint(64) {
      s += 0x9E3779B97F4A7C15: uint(64);
      var z = s;
      z = (z ^ (z >> 30)) * (0xBF58476D1CE4E5B9: uint(64));
      z = (z ^ (z >> 27)) * (0x94D049BB133111EB: uint(64));
      return z ^ (z >> 31);
    }
    // entero en 0..k-1
    proc ref nextInt(k: int): int { return (nextU() % (k: uint(64))): int; }
    // real en [0, 1)
    proc ref nextReal(): real { return (nextU() >> 11): real * (1.0 / 9007199254740992.0); }
  }

  config const P_TERMINAL = 0.3;   // en grow_random: prob. de parar (hoja) en un nodo no raíz
  config const P_VARIABLE = 0.5;   // al crear una hoja: prob. de que sea variable (si no, constante)

  // ---------- utilidades sobre el arreglo plano ----------

  // ¿Los tokens forman exactamente UN árbol bien formado?
  proc isValid(const ref t: Tree): bool {
    var need = 1;                       // cuántos subárboles faltan por completar
    for i in 0..<t.n {
      if need <= 0 then return false;   // sobran tokens
      need += arity(t.code[i]) - 1;
    }
    return need == 0;
  }

  // Posición (exclusiva) donde termina el subárbol que empieza en pos.
  // El subárbol de pos ocupa las casillas pos .. subtreeEnd(t,pos)-1.
  proc subtreeEnd(const ref t: Tree, pos: int): int {
    var need = 1;
    var i = pos;
    while need > 0 {
      need += arity(t.code[i]) - 1;
      i += 1;
    }
    return i;
  }

  // Profundidad de CADA nodo (la raíz es 0), en una sola pasada de izquierda a derecha.
  // nodeDepths(t)[i] = cuántos pasos hay desde la raíz hasta el token i.
  proc nodeDepths(const ref t: Tree) {
    var res: [0..#t.n] int;
    var rem: [0..#t.n] int;    // pila: hijos que le faltan por empezar a cada nodo abierto
    var dp: [0..#t.n] int;     // pila: profundidad de cada nodo abierto
    var sp = 0;
    for i in 0..<t.n {
      const d = if sp == 0 then 0 else dp[sp-1] + 1;
      res[i] = d;
      if sp > 0 then rem[sp-1] -= 1;
      const a = arity(t.code[i]);
      if a > 0 {
        rem[sp] = a;
        dp[sp] = d;
        sp += 1;
      } else {
        while sp > 0 && rem[sp-1] == 0 do sp -= 1;   // cierra los nodos ya completos
      }
    }
    return res;
  }

  // ALTURA de cada nodo: cuántos niveles tiene el subárbol que cuelga de él
  // (una hoja tiene altura 0). Se calcula de derecha a izquierda con una pila.
  proc nodeHeights(const ref t: Tree) {
    var res: [0..#t.n] int;
    var st: [0..#t.n] int;
    var sp = 0;
    for i in 0..<t.n by -1 {
      const c = t.code[i];
      var h = 0;
      if isUnary(c) {
        h = st[sp-1] + 1;
        sp -= 1;
      } else if isBinary(c) {
        h = max(st[sp-1], st[sp-2]) + 1;
        sp -= 2;
      }
      res[i] = h;
      st[sp] = h;
      sp += 1;
    }
    return res;
  }

  // Profundidad de la hoja menos profunda y de la más profunda (raíz = profundidad 0)
  proc depthInfo(const ref t: Tree): (int, int) {
    const dep = nodeDepths(t);
    var minD = max(int);
    var maxD = 0;
    for i in 0..<t.n {
      if arity(t.code[i]) == 0 {
        minD = min(minD, dep[i]);
        maxD = max(maxD, dep[i]);
      }
    }
    return (minD, maxD);
  }

  proc treeDepth(const ref t: Tree): int { return depthInfo(t)(1); }

  // ---------- clone: copia profunda ----------
  // En un arreglo plano no hay punteros que duplicar: se copian los dos arreglos.
  proc clone(const ref t: Tree): Tree {
    var c = new Tree(t.n);
    c.code = t.code;
    c.cst = t.cst;
    return c;
  }

  proc sameTree(const ref a: Tree, const ref b: Tree): bool {
    if a.n != b.n then return false;
    for i in 0..<a.n do
      if a.code[i] != b.code[i] || a.cst[i] != b.cst[i] then return false;
    return true;
  }

  // ---------- creación aleatoria de árboles ----------

  // Escribe una hoja (variable o constante en [-1,1]) en la posición pos
  proc writeLeaf(ref rng: Rng, ref buf: Tree, ref pos: int, no_variables: int) {
    if rng.nextReal() < P_VARIABLE {
      buf.code[pos] = VAR_BASE + rng.nextInt(no_variables);
    } else {
      buf.code[pos] = CONST_CODE;
      buf.cst[pos] = 2.0 * rng.nextReal() - 1.0;
    }
    pos += 1;
  }

  // Genera un subárbol recursivamente, escribiéndolo en buf a partir de pos.
  //   levels : cuántos niveles más se permiten debajo de este nodo
  //   full   : true -> siempre baja hasta el final (grow_full)
  //            false -> puede parar antes con prob. P_TERMINAL (grow_random)
  proc genNode(ref rng: Rng, ref buf: Tree, ref pos: int, levels: int,
               no_variables: int, full: bool, isRoot: bool) {
    var leaf: bool;
    if levels == 0 then leaf = true;
    else if full || isRoot then leaf = false;     // la raíz nunca es hoja (si hay niveles)
    else leaf = rng.nextReal() < P_TERMINAL;

    if leaf {
      writeLeaf(rng, buf, pos, no_variables);
    } else {
      const op = rng.nextInt(5);                  // +, -, *, /, sqrt (uniforme)
      buf.code[pos] = op;
      pos += 1;
      genNode(rng, buf, pos, levels - 1, no_variables, full, false);
      if isBinary(op) then
        genNode(rng, buf, pos, levels - 1, no_variables, full, false);
    }
  }

  // Genera en un buffer del tamaño máximo posible y recorta al tamaño real
  proc growTree(depth: int, no_variables: int, ref rng: Rng, full: bool): Tree {
    const maxN = (1 << (depth + 1)) - 1;          // tamaño máximo de un árbol binario de esa profundidad
    var buf = new Tree(maxN);
    var pos = 0;
    genNode(rng, buf, pos, depth, no_variables, full, true);
    var t = new Tree(pos);
    t.code = buf.code[0..<pos];
    t.cst = buf.cst[0..<pos];
    return t;
  }

  // Profundidad hasta "depth": las ramas pueden terminar antes
  proc grow_random(depth: int, no_variables: int, ref rng: Rng): Tree {
    return growTree(depth, no_variables, rng, false);
  }

  // Todas las hojas están exactamente a profundidad "depth"
  proc grow_full(depth: int, no_variables: int, ref rng: Rng): Tree {
    return growTree(depth, no_variables, rng, true);
  }

  // ---------- crossover ----------

  // Cruce con puntos de corte ELEGIDOS (determinista; sirve para pruebas).
  // Intercambia el subárbol de a que empieza en pa con el de b que empieza en pb.
  // Construye dos arreglos NUEVOS, así que los padres quedan intactos
  // (equivale a "clonar y luego intercambiar" del manual, en un solo paso).
  proc crossoverAt(const ref a: Tree, const ref b: Tree, pa: int, pb: int): (Tree, Tree) {
    const ea = subtreeEnd(a, pa);
    const eb = subtreeEnd(b, pb);
    return (splice(a, pa, ea, b, pb, eb), splice(b, pb, eb, a, pa, ea));
  }

  // Resultado = a[0..pa) + b[pb..eb) + a[ea..fin)
  proc splice(const ref a: Tree, pa: int, ea: int,
              const ref b: Tree, pb: int, eb: int): Tree {
    const lenMid = eb - pb;
    const lenTail = a.n - ea;
    var r = new Tree(pa + lenMid + lenTail);
    r.code[0..<pa] = a.code[0..<pa];
    r.cst[0..<pa] = a.cst[0..<pa];
    r.code[pa..#lenMid] = b.code[pb..#lenMid];
    r.cst[pa..#lenMid] = b.cst[pb..#lenMid];
    r.code[(pa + lenMid)..#lenTail] = a.code[ea..#lenTail];
    r.cst[(pa + lenMid)..#lenTail] = a.cst[ea..#lenTail];
    return r;
  }

  // Cruce con puntos de corte al azar (cualquier nodo, probabilidad uniforme)
  proc crossover(const ref a: Tree, const ref b: Tree, ref rng: Rng): (Tree, Tree) {
    const pa = rng.nextInt(a.n);
    const pb = rng.nextInt(b.n);
    return crossoverAt(a, b, pa, pb);
  }

  // =====================================================================
  //                           PARTE 3
  // =====================================================================

  config const MUT_DEPTH = 3;   // profundidad máxima del subárbol nuevo que inserta una mutación

  // ---------- mutación ----------

  // Mutación con punto y subárbol ELEGIDOS (determinista; sirve para pruebas):
  // reemplaza el subárbol de t que empieza en pos por el árbol "nuevo".
  proc mutationAt(const ref t: Tree, pos: int, const ref nuevo: Tree): Tree {
    return splice(t, pos, subtreeEnd(t, pos), nuevo, 0, nuevo.n);
  }

  // Subárbol aleatorio nuevo con a lo sumo "maxLevels" niveles: primero se sortea
  // cuántos niveles (0..maxLevels, así a veces es una sola hoja) y luego grow_random.
  proc randomSubtree(maxLevels: int, no_variables: int, ref rng: Rng): Tree {
    const levels = rng.nextInt(maxLevels + 1);
    return grow_random(levels, no_variables, rng);
  }

  // Elige un nodo al azar y lo reemplaza por un subárbol nuevo. El padre no se toca.
  proc mutation(const ref t: Tree, no_variables: int, ref rng: Rng): Tree {
    const pos = rng.nextInt(t.n);
    const nuevo = randomSubtree(MUT_DEPTH, no_variables, rng);
    return mutationAt(t, pos, nuevo);
  }

  // ---------- operadores con profundidad protegida ----------

  config const MAX_INTENTOS = 1000;   // tope de reintentos antes de usar el cruce de raíces

  // Cruce que NUNCA produce hijos más profundos que max_depth (los padres deben cumplirlo).
  //
  // Idea: al cambiar el subárbol que empieza en pa (a profundidad da[pa]) por uno de
  // altura hb[pb], el hijo 1 queda con profundidad  da[pa] + hb[pb]  en esa rama.
  // El resto del hijo ya cabía (era parte de un padre válido). Lo mismo para el hijo 2.
  // Así se decide en O(1) por intento, sin construir ningún árbol hasta aceptar el corte.
  proc depth_protected_crossover(const ref a: Tree, const ref b: Tree,
                                 max_depth: int, ref rng: Rng): (Tree, Tree) {
    const da = nodeDepths(a), ha = nodeHeights(a);
    const db = nodeDepths(b), hb = nodeHeights(b);
    for intento in 1..MAX_INTENTOS {
      const pa = rng.nextInt(a.n);
      const pb = rng.nextInt(b.n);
      if da[pa] + hb[pb] <= max_depth && db[pb] + ha[pa] <= max_depth then
        return crossoverAt(a, b, pa, pb);
    }
    // Poco probable. Cambiar las raíces SIEMPRE es válido (los hijos son los padres intercambiados)
    return crossoverAt(a, b, 0, 0);
  }

  // Mutación que respeta max_depth: el subárbol nuevo solo puede usar los niveles
  // que le quedan ("presupuesto") desde el punto de mutación hasta max_depth.
  proc depth_protected_mutation(const ref t: Tree, max_depth: int,
                                no_variables: int, ref rng: Rng): Tree {
    const dep = nodeDepths(t);
    const pos = rng.nextInt(t.n);
    const presupuesto = max_depth - dep[pos];        // niveles disponibles debajo de este nodo
    const nuevo = randomSubtree(min(presupuesto, MUT_DEPTH), no_variables, rng);
    return mutationAt(t, pos, nuevo);
  }

  // =====================================================================
  //                 PARTE 4 (pieza clave): evaluación rápida
  // =====================================================================
  //
  // fitness() de la Parte 1 evalúa FILA por FILA (reparte las filas entre hilos).
  // fitnessFast() evalúa COLUMNA por columna: cada nodo del árbol procesa las n filas
  // de golpe (un ciclo corto y simple que el compilador puede vectorizar), y un solo
  // hilo se encarga de todo el árbol. El paralelismo se hace ENTRE árboles
  // (ver gp.chpl), que es de grano grueso y casi no tiene costo de coordinación.
  //
  // La pila de valores es ahora una pila de COLUMNAS, guardadas en un solo arreglo
  // "buf": la columna número s ocupa buf[s*n .. s*n+n-1].
  // Una pila nunca necesita más de (profundidad del árbol + 1) columnas.
  proc fitnessFast(const ref t: Tree, const ref XT: [] real, const ref y: [] real,
                   ref buf: [] real): real {
    const n = y.size;
    var sp = 0;
    for i in 0..<t.n by -1 {
      const c = t.code[i];
      if c >= VAR_BASE {
        const o = sp * n;
        const v = c - VAR_BASE;
        foreach r in 0..<n do buf[o + r] = XT[v, r];
        sp += 1;
      } else if c == CONST_CODE {
        const o = sp * n;
        const k = t.cst[i];
        foreach r in 0..<n do buf[o + r] = k;
        sp += 1;
      } else if c == OP_SQRT {
        const o = (sp - 1) * n;
        foreach r in 0..<n {
          const v = buf[o + r];
          buf[o + r] = if v > 0.0 then sqrt(v) else 0.0;   // raíz protegida (NaN -> 0)
        }
      } else {
        const oa = (sp - 1) * n;       // hijo izquierdo (tope de la pila)
        const ob = (sp - 2) * n;       // hijo derecho
        select c {
          when OP_ADD do foreach r in 0..<n do buf[ob + r] = buf[oa + r] + buf[ob + r];
          when OP_SUB do foreach r in 0..<n do buf[ob + r] = buf[oa + r] - buf[ob + r];
          when OP_MUL do foreach r in 0..<n do buf[ob + r] = buf[oa + r] * buf[ob + r];
          otherwise do foreach r in 0..<n {                 // división protegida
            const b = buf[ob + r];
            buf[ob + r] = buf[oa + r] / (if abs(b) < EPS then EPS else b);
          }
        }
        sp -= 1;
      }
    }
    var err = 0.0;                      // suma en el orden de las filas
    for r in 0..<n {
      const d = y[r] - buf[r];
      err += d * d;
    }
    const mse = err / n;
    return if mse != mse then inf else mse;
  }

  // ---------- datos ----------
  record Dataset {
    var n: int;    // filas
    var d: int;    // variables (sin contar y)
    var X: [0..#n, 0..#d] real;
    var y: [0..#n] real;
    var XT: [0..#d, 0..#n] real;   // X transpuesta: cada variable es una fila contigua
  }

  // CSV sin encabezado: x1,x2,...,xd,y
  proc loadDataset(path: string): Dataset throws {
    var lines: list(string);
    var f = open(path, ioMode.r);
    var rd = f.reader(locking=false);
    var line: string;
    while rd.readLine(line, stripNewline=true) {
      if line.size > 0 then lines.pushBack(line);
    }
    const n = lines.size;
    var ncols: int = 0;
    for tok in lines[0].split(",") do ncols += 1;
    const nvars = ncols - 1;
    var ds = new Dataset(n, nvars);
    for i in 0..<n {
      var j: int = 0;
      for tok in lines[i].split(",") {
        const v: real = tok.strip():real;
        if j == nvars {
          ds.y[i] = v;
        } else {
          ds.X[i, j] = v;
        }
        j += 1;
      }
    }
    for i in 0..<n do for k in 0..<nvars do ds.XT[k, i] = ds.X[i, k];
    return ds;
  }
}
