/*
  Algoritmo GP completo (Parte 4) — implementación de la Parte C.

  full_gp(N, ...):
    1. población inicial de N árboles "full" de profundidad max_depth
    2. evaluar el fitness (MSE) de todos
    3. repetir:
         a. torneos binarios repetidos -> "reserva de padres" (N)
         b. se toman padres al azar de la reserva y se aplica cruce o mutación (50/50)
            con profundidad protegida -> N hijos
         c. evaluar los hijos
         d. nueva población = mejor 50% de la población actual + mejor 50% de los hijos
    4. devolver el mejor individuo

  Dos decisiones de ingeniería importantes:
   - Todo lo aleatorio sale de un generador propio por "tarea" (semilla = f(semilla, generación, índice)),
     así el resultado NO depende de cuántos hilos haya ni de cómo se reparta el trabajo:
     la misma semilla da siempre la misma evolución.
   - El paralelismo es ENTRE árboles (forall sobre la población), con una pila de columnas
     privada por hilo.
*/
module GP {
  use GPTree, Sort, Time;

  config const P_CROSSOVER = 0.5;   // probabilidad de cruce (si no, mutación)

  // Mezcla de bits (la parte final de SplitMix64) para derivar semillas independientes
  proc mix64(x: uint(64)): uint(64) {
    var z = x;
    z = (z ^ (z >> 30)) * (0xBF58476D1CE4E5B9: uint(64));
    z = (z ^ (z >> 27)) * (0x94D049BB133111EB: uint(64));
    return z ^ (z >> 31);
  }

  // Semilla propia de cada "tarea" (a = etapa/generación, b = índice dentro de la etapa)
  proc streamSeed(seed: int, a: int, b: int): int {
    const s = mix64(mix64(seed: uint(64) + 0x9E3779B97F4A7C15: uint(64))
                    + (a: uint(64)) * (0xD1B54A32D192ED03: uint(64))
                    + (b: uint(64)));
    return s: int;
  }

  record GPResult {
    var gens: int;
    var history: [0..gens] real;   // mejor fitness al inicio y después de cada generación
    var best: Tree;
    var bestFit: real;
    var secs: real;
  }

  // Evalúa el fitness de toda la población, un árbol por hilo
  proc evaluateAll(const ref pop: [] Tree, ref fit: [] real,
                   const ref ds: Dataset, slots: int) {
    forall i in pop.domain with (var buf: [0..#(slots * ds.n)] real) {
      fit[i] = fitnessFast(pop[i], ds.XT, ds.y, buf);
    }
  }

  proc argMin(const ref fit: [] real): int {
    var b = 0;
    for i in fit.domain do if fit[i] < fit[b] then b = i;
    return b;
  }

  proc full_gp(const ref ds: Dataset, N: int, max_depth: int, generations: int,
               seed: int, verbose: bool = false): GPResult {
    if N % 2 != 0 || N < 4 then halt("N debe ser par y >= 4");
    var sw: stopwatch;
    sw.start();

    const nv = ds.d;
    const slots = max_depth + 2;            // columnas que puede necesitar la pila
    var res = new GPResult(generations);

    // 1. población inicial: 100% método "full"
    var pop: [0..#N] Tree;
    var fit: [0..#N] real;
    forall i in 0..<N {
      var r = new Rng(streamSeed(seed, 0, i));
      pop[i] = grow_full(max_depth, nv, r);
    }
    // 2. evaluación
    evaluateAll(pop, fit, ds, slots);
    res.history[0] = fit[argMin(fit)];
    if verbose then writef("  gen %3i   mejor MSE = %.10er\n", 0, res.history[0]);

    var kids: [0..#N] Tree;
    var kfit: [0..#N] real;
    var pool: [0..#N] int;

    for g in 1..generations {
      // 3a. torneos binarios: gana el de menor MSE
      forall k in 0..<N {
        var r = new Rng(streamSeed(seed, 2 * g, k));
        const i = r.nextInt(N);
        const j = r.nextInt(N);
        pool[k] = if fit[i] <= fit[j] then i else j;
      }

      // 3b. variación: cada tarea produce 2 hijos
      //     cruce (prob. 0.5): los 2 hijos son el resultado del cruce de 2 padres
      //     mutación (prob. 0.5): cada padre produce 1 hijo mutado
      forall s in 0..<(N / 2) {
        var r = new Rng(streamSeed(seed, 2 * g + 1, s));
        const ia = pool[r.nextInt(N)];
        const ib = pool[r.nextInt(N)];
        if r.nextReal() < P_CROSSOVER {
          const (h1, h2) = depth_protected_crossover(pop[ia], pop[ib], max_depth, r);
          kids[2 * s] = h1;
          kids[2 * s + 1] = h2;
        } else {
          kids[2 * s] = depth_protected_mutation(pop[ia], max_depth, nv, r);
          kids[2 * s + 1] = depth_protected_mutation(pop[ib], max_depth, nv, r);
        }
      }

      // 3c. evaluar los hijos
      evaluateAll(kids, kfit, ds, slots);

      // 3d. nueva población = mejor 50% de la actual + mejor 50% de los hijos.
      //     Los hijos elegidos ocupan los lugares del peor 50% de la población actual.
      var keyP: [0..#N] (real, int);
      var keyK: [0..#N] (real, int);
      forall i in 0..<N {
        keyP[i] = (fit[i], i);
        keyK[i] = (kfit[i], i);
      }
      sort(keyP);                           // de mejor (menor MSE) a peor; empates por índice
      sort(keyK);
      forall k in 0..<(N / 2) {
        const slot = keyP[N - 1 - k](1);    // k-ésimo peor de la población
        const kid = keyK[k](1);             // k-ésimo mejor de los hijos
        pop[slot] = kids[kid];
        fit[slot] = kfit[kid];
      }

      res.history[g] = fit[argMin(fit)];
      if verbose && (g % 10 == 0 || g == generations) then
        writef("  gen %3i   mejor MSE = %.10er\n", g, res.history[g]);
    }

    const b = argMin(fit);
    res.best = clone(pop[b]);
    res.bestFit = fit[b];
    sw.stop();
    res.secs = sw.elapsed();
    return res;
  }
}
