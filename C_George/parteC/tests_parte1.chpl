// Pruebas de la Parte 1. Compilar con: chpl --fast tests_parte1.chpl gptree.chpl
use GPTree, IO, List, Math;

config const data = "";          // ruta de un dataset (opcional)
config const treeCodes = "";     // árbol a evaluar, ej: "0,2,10,11,..." (opcional)

var fallos = 0;
proc check(nombre: string, ok: bool) {
  writeln(if ok then "  [OK]    " else "  [FALLO] ", nombre);
  if !ok then fallos += 1;
}
proc cerca(a: real, b: real): bool do return abs(a - b) < 1e-9;

writeln("== Pruebas del manual ==");

// x1 + (x2 * 0.5)
var t = makeTree([OP_ADD, VAR_BASE, OP_MUL, VAR_BASE+1, CONST_CODE],
                 [0.0, 0.0, 0.0, 0.0, 0.5]);
check("expression() = (x1 + (x2 * 0.5))", expression(t) == "(x1 + (x2 * 0.5))");
writeln("      expression = ", expression(t));

// eval([2.0, 3.0]) = 2 + 3*0.5 = 3.5
check("eval([2.0, 3.0]) = 3.5", cerca(evalVector(t, [2.0, 3.0]), 3.5));

// MSE del manual: X = [[1,2,0],[0,1,1],[2,0.5,1]], y = [2.5, 1.0, 3.5]
// predicciones: 2.0, 0.5, 2.25 -> MSE = (0.25 + 0.25 + 1.5625)/3 = 0.6875
var X = reshape([1.0, 2.0, 0.0,
                 0.0, 1.0, 1.0,
                 2.0, 0.5, 1.0], {0..2, 0..2});
var y: [0..2] real = [2.5, 1.0, 3.5];
check("MSE ejemplo del manual = 0.6875", cerca(fitness(t, X, y), 0.6875));

writeln("== Operadores protegidos ==");
var tdiv = makeTree([OP_DIV, VAR_BASE, VAR_BASE+1], [0.0, 0.0, 0.0]);
check("x1 / 0 no explota (usa epsilon)", cerca(evalVector(tdiv, [1.0, 0.0]), 1.0 / EPS));
check("6 / 3 = 2", cerca(evalVector(tdiv, [6.0, 3.0]), 2.0));
var tsq = makeTree([OP_SQRT, VAR_BASE], [0.0, 0.0]);
check("sqrt(-4) = 0 (protegida)", cerca(evalVector(tsq, [-4.0]), 0.0));
check("sqrt(9) = 3", cerca(evalVector(tsq, [9.0]), 3.0));
check("expression() de sqrt", expression(tsq) == "sqrt(x1)");

writeln("== Orden de operandos (resta y división no conmutan) ==");
var tsub = makeTree([OP_SUB, VAR_BASE, VAR_BASE+1], [0.0, 0.0, 0.0]);
check("x1 - x2 con (5, 2) = 3", cerca(evalVector(tsub, [5.0, 2.0]), 3.0));
check("expression() de resta = (x1 - x2)", expression(tsub) == "(x1 - x2)");

// Árbol del manual: (x2 + sqrt(x1 - 0.1)) * ... (parte sin sin)
var tm = makeTree([OP_MUL, OP_ADD, VAR_BASE+1, OP_SQRT, OP_SUB, VAR_BASE, CONST_CODE, VAR_BASE+2],
                  [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.1, 0.0]);
check("expression() anidada", expression(tm) == "((x2 + sqrt((x1 - 0.1))) * x3)");

writeln("== Formato común de constantes (acordado con Leandro) ==");
{
  proc cst1(v: real): string {
    return expression(makeTree([CONST_CODE], [v]));
  }
  check("0.5 -> 0.5", cst1(0.5) == "0.5");
  check("1.0 -> 1.0 (al menos un decimal)", cst1(1.0) == "1.0");
  check("-0.37202220518954854 -> idéntico (mínimos decimales exactos)",
        cst1(-0.37202220518954854) == "-0.37202220518954854");
  check("0.1 -> 0.1 (no 0.10000000000000001)", cst1(0.1) == "0.1");
  check("|c| < 1e-4 -> notación científica %.17e", cst1(1e-5) == "1.00000000000000008e-05");
  var ta = makeTree([OP_SUB, VAR_BASE, CONST_CODE], [0.0, 0.0, -0.92]);
  check("constante negativa: (x1 - -0.92)", expression(ta) == "(x1 - -0.92)");

  // Ida y vuelta: el texto impreso debe releerse como EXACTAMENTE el mismo número
  var r = new Rng(99);
  var exacto = true;
  for k in 1..5000 {
    const v = 2.0 * r.nextReal() - 1.0;
    if (try! cst1(v):real) != v then exacto = false;
  }
  check("5000 constantes al azar: imprimir y releer da el mismo número", exacto);
}

writeln("== NaN cuenta como +infinito ==");
{
  // sqrt(x1) / 0  -> protegido, pero inf - inf produce NaN
  var X = reshape([1e300, 1e300], {0..0, 0..1});
  var y: [0..0] real = [0.0];
  // (x1 * x2) = inf ;  inf - (x1 * x2) = NaN
  var tn = makeTree([OP_SUB, OP_MUL, VAR_BASE, VAR_BASE+1, OP_MUL, VAR_BASE, VAR_BASE+1],
                    [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]);
  check("MSE = NaN se convierte en +infinito", fitness(tn, X, y) == inf);
}

if data != "" {
  writeln("== Dataset: ", data, " ==");
  const ds = try! loadDataset(data);
  writeln("  filas = ", ds.n, ", variables = ", ds.d);
  if treeCodes != "" {
    // formato: "codigo:constante,codigo:constante,..."  (la constante solo importa si codigo=5)
    var cs: list(int);
    var vs: list(real);
    for tok in treeCodes.split(",") {
      var parts: list(string);
      for q in tok.split(":") do parts.pushBack(q);
      cs.pushBack(parts[0]:int);
      vs.pushBack(if parts.size > 1 then parts[1]:real else 0.0);
    }
    const tt = makeTree(cs.toArray(), vs.toArray());
    writeln("  arbol = ", expression(tt));
    writef("  MSE   = %.15r\n", fitness(tt, ds.X, ds.y));
  }
}

writeln(if fallos == 0 then "\nTODAS LAS PRUEBAS PASARON" else "\nFALLARON " + fallos:string + " PRUEBAS");
