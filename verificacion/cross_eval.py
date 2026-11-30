import csv, subprocess, sys, re, math, os
# uso (desde la raíz): python3 verificacion/cross_eval.py EVALUADOR(A|C) DUMP.csv DATASET N
who, dump, data, N = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4])
TOL = 1e-5 if who == "A" else 1e-9  # A imprime el MSE de eval con ~6 cifras
# Rutas relativas a la raíz del repositorio; se pueden cambiar con BIN_A / BIN_C.
binA = os.environ.get("BIN_A", "A_Leandro/target/release/PF_AP")
binC = os.environ.get("BIN_C", "C_George/parteC/main_c")
env = dict(os.environ, CHPL_RT_NUM_THREADS_PER_LOCALE="1")
rows = list(csv.DictReader(open(dump)))[:N]
same = close = bad = 0; worst = 0.0
for r in rows:
    b = binA if who == "A" else binC
    out = subprocess.run([b, "--mode=eval", "--expr=" + r["expression"], "--data=" + data],
                         capture_output=True, text=True, env=env).stdout
    if who == "A":
        alias = {"profundidad": "depth", "nodos": "size", "mse (eval)": "mse"}
        m = {alias[k.lower()]: v for k, v in re.findall(r"^(Profundidad|Nodos|MSE \(eval\))\s*:\s*(\S+)", out, re.M)}
    else:
        m = dict(re.findall(r"^\s*(depth|size|mse)\s*=\s*(\S+)", out, re.M))
    if not m: print("salida no reconocida:", out[:300]); sys.exit(1)
    got, exp = float(m["mse"]), float(r["mse"])
    okds = int(m["depth"]) == int(r["depth"]) and int(m["size"]) == int(r["size"])
    if got == exp or (math.isinf(got) and math.isinf(exp)): same += okds; bad += not okds; continue
    rel = abs(got - exp) / max(abs(exp), 1e-300); worst = max(worst, rel)
    if rel <= TOL and okds: close += 1
    else: bad += 1; print("DIFERENCIA", r["id"], exp, got, r["expression"][:80])
print(f"{who} evalua {os.path.basename(dump)}: {len(rows)} arboles, {same} identicos, {close} dentro de {TOL:g} (max rel {worst:.2e}), {bad} con diferencias")
