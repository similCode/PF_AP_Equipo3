#!/usr/bin/env python3
"""Convierte REPORTE_EQUIPO.md en REPORTE_EQUIPO.pdf con portada.

Uso:  python3 reporte_pdf/generar_pdf.py
Genera reporte_pdf/reporte.html y lo imprime a PDF con Edge/Chrome en modo
headless. Sin dependencias externas: el conversor de Markdown es mínimo y
cubre solo lo que usa el reporte (títulos, párrafos, listas, tablas,
negritas, cursivas y código en línea).
"""
import html
import re
import shutil
import subprocess
import sys
from pathlib import Path

AQUI = Path(__file__).resolve().parent
RAIZ = AQUI.parent
MD = RAIZ / "REPORTE_EQUIPO.md"
HTML = AQUI / "reporte.html"
PDF = RAIZ / "REPORTE_EQUIPO.pdf"

INTEGRANTES = [
    "Leandro Simil Rodriguez",
    "George Jesus Garcia Rada",
    "Miguel Betancourt Mayedo",
]

NAVEGADORES = [
    "/mnt/c/Program Files (x86)/Microsoft/Edge/Application/msedge.exe",
    "/mnt/c/Program Files/Microsoft/Edge/Application/msedge.exe",
    "/mnt/c/Program Files/Google/Chrome/Application/chrome.exe",
    "chromium", "chromium-browser", "google-chrome", "microsoft-edge",
]


def inline(t):
    codigos = []

    def guarda(m):
        codigos.append("<code>" + html.escape(m.group(1)) + "</code>")
        return f"\x00{len(codigos) - 1}\x00"

    t = re.sub(r"`([^`]+)`", guarda, t)
    t = t.replace("\\*", "\x01")
    t = html.escape(t, quote=False).replace("&lt;br&gt;", "<br>")
    t = re.sub(r"\*\*(.+?)\*\*", r"<strong>\1</strong>", t)
    t = re.sub(r"(?<![\w*])\*(?!\s)(.+?)(?<!\s)\*(?![\w*])", r"<em>\1</em>", t)
    t = t.replace("\x01", "*")
    return re.sub(r"\x00(\d+)\x00", lambda m: codigos[int(m.group(1))], t)


def celdas(linea):
    return [c.strip() for c in linea.strip().strip("|").split("|")]


def convertir(md):
    lineas = md.split("\n")
    out, i = [], 0
    while i < len(lineas):
        l = lineas[i]
        if not l.strip():
            i += 1
            continue
        m = re.match(r"(#{1,3}) (.*)", l)
        if m:
            n = len(m.group(1))
            out.append(f"<h{n}>{inline(m.group(2))}</h{n}>")
            i += 1
            continue
        if l.startswith("|"):
            filas = []
            while i < len(lineas) and lineas[i].startswith("|"):
                filas.append(lineas[i])
                i += 1
            cab = celdas(filas[0])
            cuerpo = [celdas(f) for f in filas[2:]]
            t = ["<table><thead><tr>"]
            t += [f"<th>{inline(c)}</th>" for c in cab]
            t.append("</tr></thead><tbody>")
            for f in cuerpo:
                t.append("<tr>" + "".join(f"<td>{inline(c)}</td>" for c in f) + "</tr>")
            t.append("</tbody></table>")
            out.append("".join(t))
            continue
        if re.match(r"(\* |\d+\. )", l):
            ordenada = bool(re.match(r"\d+\. ", l))
            items = []  # (nivel, texto)
            while i < len(lineas) and lineas[i].strip():
                s = lineas[i]
                m = re.match(r"( *)(\* |\d+\. )(.*)", s)
                if m:
                    items.append([len(m.group(1)) // 2, m.group(3)])
                else:
                    items[-1][1] += " " + s.strip()
                i += 1
            tag = "ol" if ordenada else "ul"
            h, nivel = [f"<{tag}>"], 0
            for k, (nv, txt) in enumerate(items):
                if nv > nivel:
                    h[-1] = h[-1].removesuffix("</li>")
                    h.append("<ul>")
                elif nv < nivel:
                    h.append("</ul></li>")
                nivel = nv
                h.append(f"<li>{inline(txt)}</li>")
            if nivel:
                h.append("</ul></li>")
            h.append(f"</{tag}>")
            out.append("".join(h))
            continue
        par = []
        while i < len(lineas) and lineas[i].strip() and not re.match(
                r"(#{1,3} |\||\* |\d+\. )", lineas[i]):
            par.append(lineas[i].strip())
            i += 1
        out.append(f"<p>{inline(' '.join(par))}</p>")
    return "\n".join(out)


CSS = """
@page { size: Letter; margin: 2cm 2cm 2cm 2cm; }
body { font-family: "Segoe UI", "DejaVu Sans", Arial, sans-serif; font-size: 10pt;
       line-height: 1.4; color: #1a1a1a; }
h1 { font-size: 17pt; color: #0b2f6b; margin: 0 0 .6em; }
h2 { font-size: 13.5pt; color: #0b2f6b; border-bottom: 1.5px solid #0b2f6b;
     padding-bottom: 2px; margin: 1.4em 0 .5em; break-after: avoid; }
h3 { font-size: 11pt; color: #0b2f6b; margin: 1.1em 0 .3em; break-after: avoid; }
p, li { text-align: left; }
ul, ol { padding-left: 1.4em; margin: .3em 0 .6em; }
code { font-family: Consolas, "DejaVu Sans Mono", monospace; font-size: 8.8pt;
       background: #f1f3f6; padding: 0 2px; border-radius: 2px; }
table { border-collapse: collapse; width: 100%; margin: .6em 0 .9em; font-size: 8.6pt;
        break-inside: avoid; }
th, td { border: 1px solid #c4ccd8; padding: 3px 5px; vertical-align: top; }
th { background: #e6ecf5; text-align: left; }
tbody tr:nth-child(even) td { background: #f8f9fb; }
td:not(:first-child) { font-variant-numeric: tabular-nums; }

.portada { height: 23.5cm; display: flex; flex-direction: column; align-items: center;
           text-align: center; break-after: page; }
.portada img { width: 7.5cm; margin-top: 1.5cm; }
.portada .curso { font-size: 13pt; color: #444; margin-top: 2.2cm; letter-spacing: .5px; }
.portada .titulo { font-size: 23pt; font-weight: 700; color: #0b2f6b; line-height: 1.25;
                   margin: .6cm 1cm 0; }
.portada .sub { font-size: 13pt; color: #444; margin-top: .4cm; }
.portada .linea { width: 5cm; border-top: 2px solid #0b2f6b; margin: 1.6cm 0 1cm; }
.portada .equipo { font-size: 12pt; font-weight: 600; color: #0b2f6b; margin-bottom: .5cm;
                   text-transform: uppercase; letter-spacing: 1px; }
.portada .nombre { font-size: 14pt; margin: .18cm 0; }
.portada .fecha { margin-top: auto; font-size: 11pt; color: #444; }
"""


def main():
    md = MD.read_text(encoding="utf-8")
    titulo = md.split("\n", 1)[0]
    cuerpo = md.split("\n", 1)[1]  # el título va en la portada
    nombres = "".join(f'<div class="nombre">{n}</div>' for n in INTEGRANTES)
    portada = f"""
<section class="portada">
  <img src="logo_cicese.png" alt="CICESE">
  <div class="curso">Algoritmia y Programación · Proyecto final</div>
  <div class="titulo">Programación Genética para regresión simbólica</div>
  <div class="sub">Reporte del equipo: implementaciones, benchmarks y verificación cruzada</div>
  <div class="linea"></div>
  <div class="equipo">Equipo 3</div>
  {nombres}
  <div class="fecha">30 de noviembre de 2026</div>
</section>"""
    doc = f"""<!doctype html><html lang="es"><head><meta charset="utf-8">
<title>{html.escape(titulo.lstrip('# '))}</title><style>{CSS}</style></head>
<body>{portada}
<h1>{inline(titulo.lstrip('# '))}</h1>
{convertir(cuerpo)}
</body></html>"""
    HTML.write_text(doc, encoding="utf-8")

    nav = next((n for n in NAVEGADORES if Path(n).exists() or shutil.which(n)), None)
    if not nav:
        sys.exit("No encontré Edge/Chrome/Chromium; abre reporte.html e imprime a PDF.")
    windows = nav.startswith("/mnt/")
    ruta = lambda p: subprocess.check_output(["wslpath", "-w", str(p)], text=True).strip() \
        if windows else str(p)
    url = "file:///" + ruta(HTML).replace("\\", "/") if windows else HTML.as_uri()
    subprocess.run([nav, "--headless", "--disable-gpu", "--no-pdf-header-footer",
                    f"--print-to-pdf={ruta(PDF)}", url], check=True,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    print("PDF generado:", PDF)


if __name__ == "__main__":
    main()
