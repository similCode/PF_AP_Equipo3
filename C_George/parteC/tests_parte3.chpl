// Pruebas de la Parte 3: mutación, cruce y mutación con profundidad protegida.
use GPTree;

var fallos = 0;
proc check(nombre: string, ok: bool) {
  writeln(if ok then "  [OK]    " else "  [FALLO] ", nombre);
  if !ok then fallos += 1;
}

var rng = new Rng(31337);

// Padre aleatorio cuya profundidad es a lo sumo M
proc padre(M: int, k: int, nv: int, ref r: Rng): Tree {
  if k % 3 == 0 then return grow_full(M, nv, r);
  else return grow_random(1 + k % M, nv, r);
}

writeln("== Profundidad y altura de cada nodo ==");
{
  // (x1 + (x2 * 0.4)):  posiciones 0:+  1:x1  2:*  3:x2  4:0.4
  const t = makeTree([OP_ADD, VAR_BASE, OP_MUL, VAR_BASE+1, CONST_CODE], [0.0, 0.0, 0.0, 0.0, 0.4]);
  const d = nodeDepths(t);
  const h = nodeHeights(t);
  check("profundidades = [0,1,1,2,2]", d[0]==0 && d[1]==1 && d[2]==1 && d[3]==2 && d[4]==2);
  check("alturas       = [2,0,1,0,0]", h[0]==2 && h[1]==0 && h[2]==1 && h[3]==0 && h[4]==0);

  var ok = true;
  for k in 1..3000 {
    const u = if k % 2 == 0 then grow_full(1 + k % 9, 3, rng) else grow_random(1 + k % 9, 3, rng);
    const du = nodeDepths(u);
    const hu = nodeHeights(u);
    const total = treeDepth(u);
    var mx = 0;
    for i in 0..<u.n {
      mx = max(mx, du[i]);
      // el camino más largo que pasa por i mide depth(i) + altura(i): nunca excede el total
      if du[i] + hu[i] > total then ok = false;
    }
    if !(hu[0] == total && du[0] == 0 && mx == total) then ok = false;
  }
  check("3000 árboles: altura(raíz) = profundidad total, depth+altura <= total", ok);
}

writeln("== Mutación: ejemplo del manual (punto y subárbol fijos) ==");
{
  // (x1 + (x2 * 0.4)): se cambia (x2*0.4) por sqrt(x3 - -0.7)
  const t = makeTree([OP_ADD, VAR_BASE, OP_MUL, VAR_BASE+1, CONST_CODE], [0.0, 0.0, 0.0, 0.0, 0.4]);
  const antes = clone(t);
  const nuevo = makeTree([OP_SQRT, OP_SUB, VAR_BASE+2, CONST_CODE], [0.0, 0.0, 0.0, -0.7]);
  const m = mutationAt(t, 2, nuevo);
  writeln("      mutante = ", expression(m));
  check("mutante = (x1 + sqrt((x3 - -0.7)))", expression(m) == "(x1 + sqrt((x3 - -0.7)))");
  check("el padre quedó intacto", sameTree(t, antes));
  const m2 = mutationAt(t, 0, nuevo);
  check("mutar la raíz reemplaza todo el árbol", sameTree(m2, nuevo));
  const hoja = makeTree([VAR_BASE+1], [0.0]);
  check("mutar una hoja por otra hoja", expression(mutationAt(t, 1, hoja)) == "(x2 + (x2 * 0.4))");
}

writeln("== Mutación al azar: 20,000 mutaciones ==");
{
  var valido = true, intacto = true, cambia = false;
  for k in 1..20000 {
    const t = padre(2 + k % 8, k, 3, rng);
    const t0 = clone(t);
    const m = mutation(t, 3, rng);
    if !isValid(m) then valido = false;
    if !sameTree(t, t0) then intacto = false;
    if !sameTree(m, t) then cambia = true;
  }
  check("los mutantes son árboles válidos", valido);
  check("el padre nunca se modifica", intacto);
  check("la mutación sí cambia el árbol", cambia);
}

writeln("== La regla de profundidad: la fórmula O(1) coincide con la realidad ==");
{
  // Para cualquier par de puntos de corte, "caben" los hijos  <=>  da[pa]+hb[pb] <= M y db[pb]+ha[pa] <= M
  var coincide = true;
  var algunoRechazado = false, algunoAceptado = false;
  for k in 1..4000 {
    const M = 3 + k % 6;
    const a = padre(M, k, 3, rng);
    const b = padre(M, k + 1, 3, rng);
    const da = nodeDepths(a), ha = nodeHeights(a);
    const db = nodeDepths(b), hb = nodeHeights(b);
    for j in 1..5 {
      const pa = rng.nextInt(a.n);
      const pb = rng.nextInt(b.n);
      const (h1, h2) = crossoverAt(a, b, pa, pb);
      const realmenteCabe = treeDepth(h1) <= M && treeDepth(h2) <= M;
      const formula = da[pa] + hb[pb] <= M && db[pb] + ha[pa] <= M;
      if realmenteCabe != formula then coincide = false;
      if realmenteCabe then algunoAceptado = true; else algunoRechazado = true;
    }
  }
  check("fórmula = profundidad real de los hijos (20,000 cortes)", coincide);
  check("hay cortes que se aceptan y cortes que se rechazan (prueba no trivial)",
        algunoAceptado && algunoRechazado);
}

writeln("== Cruce con profundidad protegida: 20,000 cruces ==");
{
  var excedeSinProteccion = 0;
  var valido = true, noExcede = true, intactos = true, tamano = true;
  for k in 1..20000 {
    const M = 3 + k % 8;                                   // límites 3..10
    const a = padre(M, k, 3, rng);                         // padres al límite o por debajo
    const b = padre(M, k + 2, 3, rng);
    const a0 = clone(a);
    const b0 = clone(b);
    const (h1, h2) = depth_protected_crossover(a, b, M, rng);
    if !(isValid(h1) && isValid(h2)) then valido = false;
    if !(treeDepth(h1) <= M && treeDepth(h2) <= M) then noExcede = false;
    if !(sameTree(a, a0) && sameTree(b, b0)) then intactos = false;
    if h1.n + h2.n != a.n + b.n then tamano = false;
    // para comparar: el cruce SIN protección, ¿se pasa del límite?
    const (g1, g2) = crossover(a, b, rng);
    if treeDepth(g1) > M || treeDepth(g2) > M then excedeSinProteccion += 1;
  }
  check("hijos válidos", valido);
  check("NINGÚN hijo excede max_depth", noExcede);
  check("los padres no se modifican", intactos);
  check("tamaño hijo1 + hijo2 = tamaño padre1 + padre2", tamano);
  writeln("      (sin protección, ", excedeSinProteccion, " de 20000 cruces se pasaban del límite)");
  check("la protección hace falta: el cruce normal sí se pasa del límite", excedeSinProteccion > 0);
}

writeln("== Cruce protegido con padres EXACTAMENTE al límite ==");
{
  var ok = true;
  for k in 1..2000 {
    const M = 1 + k % 10;
    const a = grow_full(M, 3, rng);
    const b = grow_full(M, 3, rng);
    const (h1, h2) = depth_protected_crossover(a, b, M, rng);
    if !(isValid(h1) && isValid(h2) && treeDepth(h1) <= M && treeDepth(h2) <= M) then ok = false;
  }
  check("padres llenos a profundidad M: los hijos siguen cabiendo", ok);
}

writeln("== Mutación con profundidad protegida: 20,000 mutaciones ==");
{
  var valido = true, noExcede = true, intacto = true, cambia = false;
  var alLimiteMuto = false;
  for k in 1..20000 {
    const M = 1 + k % 10;
    const t = padre(M, k, 3, rng);
    const t0 = clone(t);
    const m = depth_protected_mutation(t, M, 3, rng);
    if !isValid(m) then valido = false;
    if treeDepth(m) > M then noExcede = false;
    if !sameTree(t, t0) then intacto = false;
    if !sameTree(m, t) then cambia = true;
  }
  check("mutantes válidos", valido);
  check("NINGÚN mutante excede max_depth", noExcede);
  check("el padre no se modifica", intacto);
  check("sí cambia el árbol", cambia);

  // Sin protección, la mutación sí puede pasarse
  var exceden = 0;
  for k in 1..20000 {
    const M = 1 + k % 10;
    const t = grow_full(M, 3, rng);
    if treeDepth(mutation(t, 3, rng)) > M then exceden += 1;
  }
  writeln("      (sin protección, ", exceden, " de 20000 mutaciones se pasaban del límite)");
  check("la protección hace falta: la mutación normal sí se pasa", exceden > 0);

  // Hojas a profundidad M: el presupuesto es 0, el subárbol nuevo solo puede ser una hoja
  var ok0 = true;
  for k in 1..2000 {
    const M = 1 + k % 8;
    const t = grow_full(M, 3, rng);
    if treeDepth(depth_protected_mutation(t, M, 3, rng)) > M then ok0 = false;
  }
  check("árboles llenos al límite: nunca se pasan (presupuesto 0 -> solo hojas)", ok0);
}

writeln(if fallos == 0 then "\nTODAS LAS PRUEBAS PASARON" else "\nFALLARON " + fallos:string + " PRUEBAS");
