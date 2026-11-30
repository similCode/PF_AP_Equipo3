"""
Verificación independiente del MSE de la Parte C.

Evalúa el MISMO árbol (en el mismo formato de tokens prefijo) con una
implementación RECURSIVA en Python, distinta de la versión de Chapel (que usa
un ciclo con pila). Si ambos MSE coinciden, la evaluación es correcta.

Uso:  python -I verificar_python.py <dataset.csv> "<tokens>"
Tokens: "codigo[:constante],..." igual que en tests_parte1.chpl
"""
import sys, math

EPS = 1e-12

def parse(tokens):
    out = []
    for tok in tokens.split(","):
        p = tok.split(":")
        out.append((int(p[0]), float(p[1]) if len(p) > 1 else 0.0))
    return out

def build(toks, pos=0):
    """Devuelve (arbol_anidado, siguiente_pos). Árbol = tupla."""
    c, v = toks[pos]
    pos += 1
    if c >= 10:
        return ("var", c - 10), pos
    if c == 5:
        return ("const", v), pos
    if c == 4:
        a, pos = build(toks, pos)
        return ("sqrt", a), pos
    a, pos = build(toks, pos)
    b, pos = build(toks, pos)
    return (c, a, b), pos

def ev(node, row):
    k = node[0]
    if k == "var":   return row[node[1]]
    if k == "const": return node[1]
    if k == "sqrt":  return math.sqrt(max(ev(node[1], row), 0.0))
    a, b = ev(node[1], row), ev(node[2], row)
    if k == 0: return a + b
    if k == 1: return a - b
    if k == 2: return a * b
    return a / (EPS if abs(b) < EPS else b)

def main():
    path, tokens = sys.argv[1], sys.argv[2]
    tree, _ = build(parse(tokens))
    err, n = 0.0, 0
    with open(path) as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            v = [float(x) for x in line.split(",")]
            d = v[-1] - ev(tree, v[:-1])
            err += d * d
            n += 1
    print("filas = %d" % n)
    print("MSE   = %.15f" % (err / n))

main()
