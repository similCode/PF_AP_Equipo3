# Proyecto final de Algoritmia y Programación — Integración del Equipo 3

## Contexto
Proyecto de maestría: un sistema de Programación Genética (GP) para regresión
simbólica, implementado tres veces por los tres integrantes del Equipo 3.
El manual está en docs/Manual proyecto final.pdf (7 páginas, son imágenes).
Si no puedes renderizarlo, pide que instalen poppler-utils. Las reglas del
profesor están en docs/correos.txt.
Fecha límite: HOY, lunes 30 de noviembre de 2026. Prioriza lo indispensable.

## Estructura de la carpeta
- A_Leandro/ — Estudiante A (Leandro): implementación convencional de alto nivel
  en Chapel 2.10, orientada a objetos. Completa: 33 pruebas (`mason test`),
  benchmarks en results/, REPORTE.md y README.md. Ya está en
  https://github.com/similCode/PF_AP. NO la modifiques salvo que se pida.
- B_Miguel/ — Estudiante B (Miguel): implementación convencional de bajo
  nivel en C++ (main.cpp, tests.cpp y headers .hpp; sin instrucciones de compilación aún). Compite en la categoría 5a (la más rápida).
- C_George/ — Estudiante C (George): implementación NO convencional en
  Chapel (parteC/; sus scripts son PowerShell y sus resultados en resultados/
  se corrieron en Windows, hay que repetirlos aquí). Compite en la categoría 5b.
- docs/ — manual, correos y datasets (dataset1a, dataset2 y dataset3a, que es
  el de la competencia).

## Lo que pide el manual (página 7)
Rúbrica de 15 puntos: 12 individuales (Partes 1–4, defensa oral) y 3 de
competencia (5a: B más rápido; 5b: C más rápido; 1.5/1.0/0.5 puntos por lugar).
Para entrar a la competencia, cada implementación debe pasar la validación
básica: expression, evaluación, operadores genéticos y restricción de
profundidad.

## Entregables por equipo
1. Código fuente: una implementación por estudiante, cada una con
   instrucciones claras para compilar y correr.
2. Reporte de benchmarks: (1) cruza con 10,000 árboles completos a
   profundidades 7, 9, 10, 12 y 15; (2) GP completo con N=5000, inicialización
   100% full, cruza/mutación 50/50 y profundidades máximas 7, 9 y 12, sobre
   dataset3a.
3. Validación/pruebas: evidencia de comportamiento correcto.
4. Reporte de equipo conciso (≈3–5 páginas sin contar código): decisiones de
   implementación, hallazgos principales, comparación de rendimiento y
   conclusiones.

Convenciones comunes: división protegida a/(|b|<1e-12 ? 1e-12 : b); raíz
sqrt(max(x,0)); la raíz del árbol está a profundidad 0; un MSE NaN cuenta como +inf.

## Reglas
- Sin paralelismo ni multihilo en los benchmarks. Todo en un solo hilo
  (Chapel: CHPL_RT_NUM_THREADS_PER_LOCALE=1) y en la MISMA máquina para las
  tres implementaciones.
- docs/correos.txt y el PDF son privados (calificaciones y nombres de otros
  alumnos): nunca los subas a un repositorio público ni los cites en el reporte.
- No hagas commit ni push sin preguntar.
- No inventes resultados: todos los números del reporte deben salir de
  corridas reales.

## Notas
- A_Leandro no trae target/: compila con `mason build --release` antes de usarla.
- Si esta carpeta se sube a un repo público, el .gitignore debe excluir
  docs/correos.txt y docs/*.pdf.

## Tareas
1. Revisa B y C: que compilen, que corran y que cumplan las Partes 1–4 del
   manual. Haz una lista de lo que les falte.
2. Verificación cruzada (Parte 5-B): A exporta árboles con
   `--mode=dump` y los evalúa con `--mode=eval`; el formato de expresión común y
   el CSV `id,depth,size,mse,expression` están en el README de A. Verifica
   las salidas de B y C con `python3 A_Leandro/scripts/verify_dump.py DUMP.csv
   docs/dataset3a.csv`. Si B o C no exportan ese formato, agrégales un modo
   de exportación mínimo.
3. Corre los dos benchmarks de B y C con los mismos parámetros que A, en un
   solo hilo y en esta máquina. Los resultados de A están en A_Leandro/results/.
   Si vuelves a correr A para comparar en igualdad de condiciones, usa
   A_Leandro/scripts/run_benchmarks.sh.
4. Escribe REPORTE_EQUIPO.md (3–5 páginas): una sección breve por
   implementación, una tabla comparativa A/B/C (tiempo por cruza por
   profundidad; tiempo y mejor MSE del GP por profundidad), los resultados de
   la verificación cruzada y conclusiones sobre el efecto del lenguaje y de
   la representación en el rendimiento.
5. Al final, dame una lista de lo que queda pendiente para la entrega.
