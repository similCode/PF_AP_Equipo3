// Pruebas de la Parte 2: grow_full, grow_random, clone, crossover.
use GPTree;

var fallos = 0;
proc check(nombre: string, ok: bool) {
  writeln(if ok then "  [OK]    " else "  [FALLO] ", nombre);
  if !ok then fallos += 1;
}
proc cerca(a: real, b: real): bool do return abs(a - b) < 1e-9;

// ¿El árbol respeta las reglas de generación? (válido, variables y constantes en rango)
proc respetaReglas(const ref t: Tree, nvars: int): bool {
  if !isValid(t) then return false;
  for i in 0..<t.n {
    const c = t.code[i];
    if c >= VAR_BASE && c >= VAR_BASE + nvars then return false;
    if c > OP_SQRT && c < CONST_CODE then return false;
    if c > CONST_CODE && c < VAR_BASE then return false;
    if c == CONST_CODE && (t.cst[i] < -1.0 || t.cst[i] > 1.0) then return false;
  }
  return true;
}

var rng = new Rng(2024);

writeln("== grow_full: todas las hojas EXACTAMENTE a la profundidad pedida ==");
{
  var ok = true;
  for d in 0..10 {
    for k in 1..300 {
      const t = grow_full(d, 3, rng);
      const (mn, mx) = depthInfo(t);
      if !(respetaReglas(t, 3) && mn == d && mx == d) then ok = false;
    }
  }
  check("profundidades 0..10, 300 árboles cada una", ok);
}

writeln("== grow_random: profundidad hasta la pedida, ramas de distinto largo ==");
{
  var ok = true;
  var algunoMasCorto = false;
  var algunoIrregular = false;
  for d in 1..10 {
    for k in 1..300 {
      const t = grow_random(d, 3, rng);
      const (mn, mx) = depthInfo(t);
      if !(respetaReglas(t, 3) && mx <= d && mx >= 1) then ok = false;
      if mx < d then algunoMasCorto = true;
      if mn != mx then algunoIrregular = true;
    }
  }
  check("válidos, nunca pasan de la profundidad pedida", ok);
  check("a veces quedan más cortos que el máximo", algunoMasCorto);
  check("a veces tienen ramas de distinta profundidad", algunoIrregular);
}

writeln("== Variables: pueden repetirse y no todas tienen que aparecer ==");
{
  var repetida = false;
  var faltante = false;
  for k in 1..300 {
    const t = grow_full(3, 4, rng);
    var cuenta: [0..3] int;
    for i in 0..<t.n do if t.code[i] >= VAR_BASE then cuenta[t.code[i] - VAR_BASE] += 1;
    for v in 0..3 {
      if cuenta[v] >= 2 then repetida = true;
      if cuenta[v] == 0 then faltante = true;
    }
  }
  check("alguna variable aparece repetida", repetida);
  check("alguna variable no aparece", faltante);
}

writeln("== Semilla: misma semilla, mismos árboles ==");
{
  var r1 = new Rng(7);
  var r2 = new Rng(7);
  var r3 = new Rng(8);
  const a = grow_full(6, 2, r1);
  const b = grow_full(6, 2, r2);
  const c = grow_full(6, 2, r3);
  check("misma semilla -> mismo árbol", sameTree(a, b));
  check("otra semilla -> árbol distinto", !sameTree(a, c));
}

writeln("== clone: copia profunda ==");
{
  const original = grow_full(5, 2, rng);
  var copia = clone(original);
  check("el clon es igual al original", sameTree(original, copia));
  const antes = clone(original);
  copia.code[0] = OP_ADD;
  copia.code[copia.n - 1] = VAR_BASE;
  copia.cst[copia.n - 1] = 99.0;
  check("modificar el clon NO modifica el original", sameTree(original, antes));
}

writeln("== crossover del manual (puntos de corte fijos) ==");
{
  // Padre 1: x1 + (x2 * 0.4)        Padre 2: sqrt(x3) - x4
  const p1 = makeTree([OP_ADD, VAR_BASE, OP_MUL, VAR_BASE+1, CONST_CODE],
                      [0.0, 0.0, 0.0, 0.0, 0.4]);
  const p2 = makeTree([OP_SUB, OP_SQRT, VAR_BASE+2, VAR_BASE+3],
                      [0.0, 0.0, 0.0, 0.0]);
  const antes1 = clone(p1);
  const antes2 = clone(p2);
  // se corta (x2 * 0.4) en el padre 1 (posición 2) y sqrt(x3) en el padre 2 (posición 1)
  const (h1, h2) = crossoverAt(p1, p2, 2, 1);
  writeln("      hijo 1 = ", expression(h1));
  writeln("      hijo 2 = ", expression(h2));
  check("hijo 1 = (x1 + sqrt(x3))", expression(h1) == "(x1 + sqrt(x3))");
  check("hijo 2 = ((x2 * 0.4) - x4)", expression(h2) == "((x2 * 0.4) - x4)");
  check("los padres quedaron intactos", sameTree(p1, antes1) && sameTree(p2, antes2));
  check("hijo 1 evalúa igual que la fórmula esperada",
        cerca(evalVector(h1, [2.0, 0.0, 9.0, 0.0]), 2.0 + 3.0));
  check("hijo 2 evalúa igual que la fórmula esperada",
        cerca(evalVector(h2, [0.0, 5.0, 0.0, 1.5]), 5.0 * 0.4 - 1.5));
}

writeln("== crossover al azar: 20,000 cruces ==");
{
  var ok = true, padresIntactos = true, tamanoConservado = true, hubo_cambio = false;
  for k in 1..20000 {
    const a = if k % 2 == 0 then grow_full(1 + k % 7, 3, rng) else grow_random(2 + k % 6, 3, rng);
    const b = grow_full(1 + (k / 3) % 7, 3, rng);
    const a0 = clone(a);
    const b0 = clone(b);
    const (h1, h2) = crossover(a, b, rng);
    if !(respetaReglas(h1, 3) && respetaReglas(h2, 3)) then ok = false;
    if !(sameTree(a, a0) && sameTree(b, b0)) then padresIntactos = false;
    // los nodos no se crean ni se pierden: solo cambian de lugar
    if h1.n + h2.n != a.n + b.n then tamanoConservado = false;
    if !sameTree(h1, a) then hubo_cambio = true;
  }
  check("los hijos son árboles válidos", ok);
  check("los padres nunca se modifican", padresIntactos);
  check("tamaño hijo1 + hijo2 = tamaño padre1 + padre2", tamanoConservado);
  check("el cruce sí produce hijos distintos", hubo_cambio);
}

writeln("== Casos borde del crossover ==");
{
  const a = makeTree([VAR_BASE], [0.0]);                  // árbol de un solo nodo
  const b = makeTree([OP_ADD, VAR_BASE+1, CONST_CODE], [0.0, 0.0, 0.5]);
  const (h1, h2) = crossoverAt(a, b, 0, 0);               // se cambia TODO el árbol
  check("cruzar las raíces intercambia los árboles completos",
        expression(h1) == "(x2 + 0.5)" && expression(h2) == "x1");
}

writeln(if fallos == 0 then "\nTODAS LAS PRUEBAS PASARON" else "\nFALLARON " + fallos:string + " PRUEBAS");
