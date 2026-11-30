// Pruebas de la Parte 4: evaluación rápida (fitnessFast) y GP completo.
// Necesita los datasets (dataset1a.csv, dataset2.csv, dataset3a.csv) en la carpeta actual.
use GPTree, GP, IO, Math;

var fallos = 0;
proc check(nombre: string, ok: bool) {
  writeln(if ok then "  [OK]    " else "  [FALLO] ", nombre);
  if !ok then fallos += 1;
}
proc iguales(a: real, b: real): bool {
  if a == b then return true;                       // incluye inf == inf
  if a != a || b != b then return false;
  return abs(a - b) <= 1e-9 * max(abs(a), abs(b), 1e-300);
}

// Cuántas columnas llega a tener la pila al evaluar el árbol (recorrido de derecha a izquierda)
proc maxPila(const ref t: Tree): int {
  var sp = 0, mx = 0;
  for i in 0..<t.n by -1 {
    const c = t.code[i];
    if isBinary(c) then sp -= 1;
    else if !isUnary(c) { sp += 1; mx = max(mx, sp); }
  }
  return mx;
}

var rng = new Rng(4242);
const nombres = ["dataset1a.csv", "dataset2.csv", "dataset3a.csv"];

writeln("== La pila de columnas necesita como máximo (profundidad + 1) lugares ==");
{
  var ok = true;
  for k in 1..5000 {
    const M = 1 + k % 12;
    const t = if k % 2 == 0 then grow_full(M, 2, rng) else grow_random(M, 2, rng);
    if maxPila(t) > treeDepth(t) + 1 then ok = false;
  }
  check("5000 árboles: altura de pila <= profundidad + 1 (cabe en max_depth + 2 columnas)", ok);
}

writeln("== fitnessFast = fitness (evaluación por filas) ==");
for nom in nombres {
  const ds = try! loadDataset(nom);
  var ok = true;
  var peor = 0.0;
  var buf: [0..#(16 * ds.n)] real;
  for k in 1..1500 {
    const M = 1 + k % 12;
    const t = if k % 2 == 0 then grow_full(M, ds.d, rng) else grow_random(M, ds.d, rng);
    const a = fitness(t, ds.X, ds.y);
    const b = fitnessFast(t, ds.XT, ds.y, buf);
    if !iguales(a, b) then ok = false;
    else if a == a && a != inf then peor = max(peor, abs(a - b) / max(abs(a), 1e-300));
  }
  check(nom + ": 1500 árboles dan el mismo MSE (mayor diferencia relativa " + peor:string + ")", ok);
}

writeln("== Casos especiales de fitnessFast ==");
{
  const ds = try! loadDataset("dataset2.csv");
  var buf: [0..#(8 * ds.n)] real;
  var ok = true;
  // árbol de una sola hoja (variable y constante)
  const t1 = makeTree([VAR_BASE], [0.0]);
  const t2 = makeTree([CONST_CODE], [0.25]);
  check("árbol de un nodo (variable)", iguales(fitnessFast(t1, ds.XT, ds.y, buf), fitness(t1, ds.X, ds.y)));
  check("árbol de un nodo (constante)", iguales(fitnessFast(t2, ds.XT, ds.y, buf), fitness(t2, ds.X, ds.y)));
  // división entre cero exacto y raíz de negativos
  const t3 = try! parseExpression("(sqrt((x1 - 5.0)) / (x2 - x2))");
  check("división entre 0 y raíz de negativo", iguales(fitnessFast(t3, ds.XT, ds.y, buf), fitness(t3, ds.X, ds.y)));
}

writeln("== GP completo (población pequeña) ==");
{
  const ds = try! loadDataset("dataset2.csv");
  const N = 400, M = 6, G = 25;
  const r1 = full_gp(ds, N, M, G, 1234);
  const r2 = full_gp(ds, N, M, G, 1234);
  const r3 = full_gp(ds, N, M, G, 9999);

  var monotono = true;
  for g in 1..G do if r1.history[g] > r1.history[g-1] then monotono = false;
  check("el mejor MSE nunca empeora de una generación a otra (elitismo del 50%)", monotono);
  check("el GP mejora: MSE final < MSE de la población inicial", r1.history[G] < r1.history[0]);
  writeln("      MSE inicial = ", r1.history[0], "   MSE final = ", r1.history[G]);

  check("el mejor individuo es un árbol válido", isValid(r1.best));
  check("el mejor individuo respeta max_depth", treeDepth(r1.best) <= M);
  check("bestFit coincide con recalcularlo (fitness por filas)", iguales(r1.bestFit, fitness(r1.best, ds.X, ds.y)));
  try {
    const rt = parseExpression(expression(r1.best));
    check("expression() del mejor se relee como el mismo árbol", sameTree(rt, r1.best));
  } catch { check("expression() del mejor se relee", false); }

  check("misma semilla -> exactamente la misma evolución",
        r1.bestFit == r2.bestFit && sameTree(r1.best, r2.best));
  var historiaIgual = true;
  for g in 0..G do if r1.history[g] != r2.history[g] then historiaIgual = false;
  check("misma semilla -> misma historia de fitness generación por generación", historiaIgual);
  check("otra semilla -> otra evolución", r1.bestFit != r3.bestFit || !sameTree(r1.best, r3.best));
}

writeln("== GP en dataset1a (1 variable, función real del curso) ==");
{
  const ds = try! loadDataset("dataset1a.csv");
  const r = full_gp(ds, 600, 6, 40, 7);
  writeln("      MSE inicial = ", r.history[0], "   MSE final = ", r.history[40]);
  check("el GP mejora el MSE en dataset1a", r.history[40] < r.history[0]);
}

writeln("== GP recupera una fórmula CONOCIDA: y = x1*x1 + 0.5*x2 ==");
{
  // Datos sintéticos: 200 puntos al azar en [-2, 2]
  const n = 200;
  var ds = new Dataset(n, 2);
  var rd = new Rng(77);
  for i in 0..<n {
    const a = 4.0 * rd.nextReal() - 2.0;
    const b = 4.0 * rd.nextReal() - 2.0;
    ds.X[i, 0] = a; ds.X[i, 1] = b;
    ds.XT[0, i] = a; ds.XT[1, i] = b;
    ds.y[i] = a * a + 0.5 * b;
  }
  const G = 200;
  const r = full_gp(ds, 1000, 6, G, 3);
  for g in [0, 20, 60, 100, 150, 200] do
    writeln("      generación ", g, ":  mejor MSE = ", r.history[g]);
  check("el MSE final es mucho menor que el inicial (al menos 100 veces)",
        r.history[G] * 100.0 < r.history[0]);
}

writeln(if fallos == 0 then "\nTODAS LAS PRUEBAS PASARON" else "\nFALLARON " + fallos:string + " PRUEBAS");
