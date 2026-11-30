"""
Verificador independiente (sin dependencias) de un CSV de intercambio del Equipo 3.

Para cada fila id,depth,size,mse,expression: lee la expresión, y RECALCULA
profundidad, tamaño y MSE con una implementación recursiva en Python.
Reporta las diferencias y termina con código 1 si hay alguna (MSE: tolerancia relativa 1e-9).

Uso:
  python -I verificar_dump.py dump.csv dataset3a.csv
  python -I verificar_dump.py --eval "(x1 + (x2 * 0.5))" dataset3a.csv   (una sola expresión)
"""
import sys, math, csv

EPS = 1e-12

def tokenizar(s):
    return s.replace("(", " ( ").replace(")", " ) ").split()

def leer(toks, i=0):
    """Devuelve (nodo, siguiente_i). Nodo: ('v',k) ('c',x) ('s',hijo) (op,izq,der)"""
    t = toks[i]
    if t == "(":
        izq, i = leer(toks, i + 1)
        op = toks[i]
        if op not in ("+", "-", "*", "/"):
            raise ValueError("operador inválido: " + op)
        der, i = leer(toks, i + 1)
        if toks[i] != ")":
            raise ValueError("falta ')'")
        return (op, izq, der), i + 1
    if t == "sqrt":
        if toks[i + 1] != "(":
            raise ValueError("falta '(' tras sqrt")
        h, i = leer(toks, i + 2)
        if toks[i] != ")":
            raise ValueError("falta ')' de sqrt")
        return ("s", h), i + 1
    if t[0] == "x" and t[1:].isdigit():
        return ("v", int(t[1:]) - 1), i + 1
    return ("c", float(t)), i + 1

def parse(s):
    toks = tokenizar(s)
    nodo, fin = leer(toks)
    if fin != len(toks):
        raise ValueError("texto sobrante")
    return nodo

def tamano(n):
    if n[0] in ("v", "c"): return 1
    if n[0] == "s": return 1 + tamano(n[1])
    return 1 + tamano(n[1]) + tamano(n[2])

def profundidad(n):
    if n[0] in ("v", "c"): return 0
    if n[0] == "s": return 1 + profundidad(n[1])
    return 1 + max(profundidad(n[1]), profundidad(n[2]))

def ev(n, fila):
    k = n[0]
    if k == "v": return fila[n[1]]
    if k == "c": return n[1]
    if k == "s":
        v = ev(n[1], fila)
        return math.sqrt(v) if v > 0 else 0.0      # max(NaN,0)=0 como fmax
    a, b = ev(n[1], fila), ev(n[2], fila)
    if k == "+": return a + b
    if k == "-": return a - b
    if k == "*": return a * b
    return a / (EPS if abs(b) < EPS else b)

def mse(n, filas):
    e = 0.0
    for f in filas:
        with_err = f[-1] - ev(n, f[:-1])
        e += with_err * with_err
    r = e / len(filas)
    return math.inf if r != r else r

def cargar(path):
    filas = []
    with open(path) as fh:
        for linea in fh:
            linea = linea.strip()
            if linea:
                filas.append([float(x) for x in linea.split(",")])
    return filas

def cerca(a, b):
    if a == b: return True                        # incluye inf == inf
    if math.isinf(a) or math.isinf(b): return False
    return abs(a - b) <= 1e-9 * max(abs(a), abs(b), 1e-300)

def main():
    a = sys.argv[1:]
    if len(a) == 3 and a[0] == "--eval":
        n = parse(a[1])
        filas = cargar(a[2])
        print("depth =", profundidad(n))
        print("size  =", tamano(n))
        print("mse   = %.17e" % mse(n, filas))
        return 0
    # opciones de columnas (mismos nombres que el verificador de Leandro); por defecto las del CSV de intercambio
    cols = {"--expr-col": "expression", "--mse-col": "mse", "--depth-col": "depth", "--size-col": "size"}
    pos = []
    i = 0
    while i < len(a):
        if a[i] in cols and i + 1 < len(a):
            cols[a[i]] = a[i + 1]; i += 2
        else:
            pos.append(a[i]); i += 1
    if len(pos) != 2:
        print(__doc__); return 2
    filas = cargar(pos[1])
    malas, total = 0, 0
    with open(pos[0], newline="") as fh:
        for k, r in enumerate(csv.DictReader(fh)):
            total += 1
            ident = r.get("id", str(k))
            try:
                n = parse(r[cols["--expr-col"]])
                d, s, m = profundidad(n), tamano(n), mse(n, filas)
            except Exception as e:
                print("fila %s: no se pudo leer la expresión (%s)" % (ident, e))
                malas += 1; continue
            errores = []
            if d != int(r[cols["--depth-col"]]): errores.append("depth %s != %d" % (r[cols["--depth-col"]], d))
            if s != int(r[cols["--size-col"]]):  errores.append("size %s != %d" % (r[cols["--size-col"]], s))
            if not cerca(float(r[cols["--mse-col"]]), m):
                errores.append("mse %s != %.17e" % (r[cols["--mse-col"]], m))
            if errores:
                malas += 1
                print("fila %s: %s" % (ident, "; ".join(errores)))
    print("%d filas revisadas, %d con diferencias" % (total, malas))
    return 1 if malas else 0

sys.exit(main())
