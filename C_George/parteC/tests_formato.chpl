// Pruebas del FORMATO COMÚN del Equipo 3 (documento de Leandro):
// expression(), constantes, lector de expresiones, y reglas de semántica compartidas.
use GPTree, IO, Math;

var fallos = 0;
proc check(nombre: string, ok: bool) {
  writeln(if ok then "  [OK]    " else "  [FALLO] ", nombre);
  if !ok then fallos += 1;
}
proc cerca(a: real, b: real): bool do return abs(a - b) < 1e-9;
proc cst1(v: real): string do return expression(makeTree([CONST_CODE], [v]));

writeln("== Constantes: tabla del documento ==");
check("0.5 -> 0.5", cst1(0.5) == "0.5");
check("1.0 -> 1.0", cst1(1.0) == "1.0");
check("-0.37202220518954854 -> igual", cst1(-0.37202220518954854) == "-0.37202220518954854");
check("0.8493858906507752 -> igual", cst1(0.8493858906507752) == "0.8493858906507752");
check("1e-20 -> 9.99999999999999945e-21", cst1(1e-20) == "9.99999999999999945e-21");
check("0 -> 0.0 (el cero NO va en notación científica)", cst1(0.0) == "0.0");
check("|c| >= 1e15 -> notación científica", cst1(1e15) == "1.00000000000000000e+15");
check("(x1 - -0.92): dos guiones, sin paréntesis",
      expression(makeTree([OP_SUB, VAR_BASE, CONST_CODE], [0.0, 0.0, -0.92])) == "(x1 - -0.92)");
check("árbol de un solo nodo: x1", expression(makeTree([VAR_BASE], [0.0])) == "x1");

writeln("== Lector de expresiones: ejemplos del documento ==");
proc probar(s: string, size: int, depth: int) {
  try {
    const t = parseExpression(s);
    check("'" + s + "' -> tamaño " + size:string + ", profundidad " + depth:string,
          t.n == size && treeDepth(t) == depth && isValid(t));
    check("   y expression(parse(s)) devuelve el mismo texto", expression(t) == s);
  } catch e {
    check("'" + s + "' se pudo leer (" + e.message() + ")", false);
  }
}
probar("(x1 * 0.8493858906507752)", 3, 1);
probar("sqrt((x2 + x1))", 4, 2);
probar("((sqrt(x2) + (x2 + x2)) / ((x1 - x1) + (x2 / x2)))", 14, 3);   // ejemplo real del documento
probar("(x1 + (x2 * 0.5))", 5, 2);
probar("x1", 1, 0);
probar("sqrt(x2)", 2, 1);
probar("-0.37202220518954854", 1, 0);

writeln("== Lector: tolera espacios extra y literales distintos ==");
try {
  const a = parseExpression("(  x1   +  (x2 *  0.5 ) )");
  check("espacios extra", expression(a) == "(x1 + (x2 * 0.5))");
  const b = parseExpression("(.25 + (+0.5 * 1e-3))");
  check("literales .25, +0.5, 1e-3", a.n == 5 && b.n == 5 &&
        cerca(evalVector(b, [0.0]), 0.25 + 0.5e-3));
} catch e {
  check("lectura tolerante (" + e.message() + ")", false);
}

writeln("== Lector: rechaza expresiones mal formadas ==");
proc rechaza(s: string) {
  var fallo = false;
  try { const t = parseExpression(s); } catch { fallo = true; }
  check("rechaza '" + s + "'", fallo);
}
rechaza("(x1 + x2");
rechaza("x1 + x2");
rechaza("(x1 ^ x2)");
rechaza("sqrt x1");
rechaza("(x1 + x2) x3");
rechaza("");

writeln("== Ida y vuelta con árboles aleatorios ==");
{
  var rng = new Rng(5);
  var ok = true;
  for k in 1..2000 {
    const t = if k % 2 == 0 then grow_full(1 + k % 8, 3, rng) else grow_random(1 + k % 8, 3, rng);
    try {
      const t2 = parseExpression(expression(t));
      if !sameTree(t, t2) then ok = false;
    } catch { ok = false; }
  }
  check("2000 árboles: imprimir y volver a leer da el MISMO árbol", ok);
}

writeln("== Semántica común ==");
{
  const X = reshape([1e300, 1e300, 4.0, 0.0], {0..1, 0..1});
  // sqrt(NaN) = 0 (como fmax de C): NaN sale de inf - inf
  var tnan = parseExpression("sqrt(((x1 * x2) - (x1 * x2)))");
  var stack: [0..#tnan.n] real;
  check("sqrt(NaN) = 0", evalRow(tnan, X, 0, stack) == 0.0);
  // división protegida con b negativo pequeño: se divide entre +1e-12
  var td = parseExpression("(x1 / x2)");
  var s2: [0..#td.n] real;
  const Y = reshape([1.0, -1e-20], {0..0, 0..1});
  check("1 / -1e-20 = 1/(+1e-12)", cerca(evalRow(td, Y, 0, s2), 1.0e12));
  check("tamaño de sqrt(x2) = 2", parseExpression("sqrt(x2)").n == 2);
  check("profundidad de x1 = 0", treeDepth(parseExpression("x1")) == 0);
}

writeln(if fallos == 0 then "\nTODAS LAS PRUEBAS PASARON" else "\nFALLARON " + fallos:string + " PRUEBAS");
