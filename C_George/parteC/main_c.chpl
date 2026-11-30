/*
  Programa principal de la Parte C (Chapel, representación en arreglos planos).

  Modos:
    --mode=dump             genera árboles al azar y los exporta a CSV  id,depth,size,mse,expression
        ./main_c --mode=dump --count=500 --data=dataset3a.csv --outFile=dump_C.csv
    --mode=eval             lee una expresión (de cualquier implementación) y calcula su MSE
        ./main_c --mode=eval --expr="(x1 + (x2 * 0.5))" --data=dataset3a.csv
    --mode=gp               una corrida del GP completo
        ./main_c --mode=gp --data=dataset3a.csv --depth=7 --popSize=5000 --generations=50
    --mode=bench_crossover  benchmark del cruce (10,000 árboles llenos, profundidades 7,9,10,12,15)
        ./main_c --mode=bench_crossover --outFile=bench_crossover_C.csv
    --mode=bench_gp         benchmark del GP completo (población 5000, profundidades 7, 9, 12)
        ./main_c --mode=bench_gp --data=dataset3a.csv --generations=50 --outFile=bench_gp_C.csv
*/
module MainC {
  use GPTree, GP, IO, Time;

  config const mode = "dump";
  config const data = "";
  config const expr = "";
  config const count = 500;
  config const maxDepth = 6;
  config const depth = 7;
  config const seed = 1;
  config const outFile = "";
  config const popSize = 5000;
  config const generations = 50;
  config const nTrees = 10000;      // bench_crossover: árboles generados (= cruces realizados)
  config const nvars = 2;           // bench_crossover: número de variables de los árboles

  proc cargar(): Dataset throws {
    if data == "" then halt("falta --data=<archivo.csv>");
    return loadDataset(data);
  }

  proc main() throws {
    select mode {
      when "dump" {
        const ds = cargar();
        const salida = if outFile == "" then "dump_C.csv" else outFile;
        var rng = new Rng(seed);
        var f = open(salida, ioMode.cw);
        var w = f.writer(locking=false);
        w.writeln("id,depth,size,mse,expression");
        for i in 0..<count {
          const d = 1 + i % maxDepth;
          var t: Tree;
          if i % 2 == 0 then t = grow_full(d, ds.d, rng);
          else t = grow_random(d, ds.d, rng);
          w.writef("%i,%i,%i,%.17er,\"%s\"\n", i, treeDepth(t), t.n,
                   fitness(t, ds.X, ds.y), expression(t));
        }
        w.close();
        f.close();
        writeln("escrito ", salida, " (", count, " árboles)");
      }

      when "eval" {
        const ds = cargar();
        if expr == "" then halt("falta --expr=\"...\"");
        const t = parseExpression(expr);
        writeln("expresion = ", expression(t));
        writeln("depth     = ", treeDepth(t));
        writeln("size      = ", t.n);
        writef("mse       = %.17er\n", fitness(t, ds.X, ds.y));
      }

      when "gp" {
        const ds = cargar();
        writeln("GP completo: N=", popSize, " profundidad máx=", depth,
                " generaciones=", generations, " semilla=", seed);
        const r = full_gp(ds, popSize, depth, generations, seed, verbose=true);
        writef("tiempo = %.3dr s\n", r.secs);
        writef("mejor fitness = %.17er\n", r.bestFit);
        writeln("mejor profundidad = ", treeDepth(r.best), "   tamaño = ", r.best.n);
        writeln("mejor expresión = ", expression(r.best));
      }

      when "bench_crossover" {
        const salida = if outFile == "" then "bench_crossover_C.csv" else outFile;
        var f = open(salida, ioMode.cw);
        var w = f.writer(locking=false);
        w.writeln("depth,trees,crossovers,avg_size,seq_seconds,seq_us_per_crossover,par_seconds,par_us_per_crossover");
        writeln("Benchmark de cruce: ", nTrees, " árboles llenos, ", nTrees, " cruces por profundidad");
        writeln("profundidad | tamaño medio | secuencial: total (s)  µs/cruce | paralelo: total (s)  µs/cruce");
        for d in [7, 9, 10, 12, 15] {
          var T: [0..#nTrees] Tree;
          forall i in 0..<nTrees {                        // generación (no se mide)
            var r = new Rng(streamSeed(seed, d, i));
            T[i] = grow_full(d, nvars, r);
          }
          var total = 0;
          for i in 0..<nTrees do total += T[i].n;
          const avg = total: real / nTrees;

          // Secuencial: un solo hilo, cada cruce clona/arma 2 hijos nuevos (el padre queda intacto)
          var rs = new Rng(seed);
          var chk = 0;
          var sw: stopwatch;
          sw.start();
          for i in 0..<nTrees {
            const (h1, h2) = crossover(T[i], T[(i + 1) % nTrees], rs);
            chk += h1.n + h2.n;
          }
          sw.stop();
          const seqS = sw.elapsed();

          // Paralelo: los mismos cruces repartidos entre todos los hilos
          var chk2 = 0;
          sw.clear();
          sw.start();
          forall i in 0..<nTrees with (+ reduce chk2) {
            var r = new Rng(streamSeed(seed, 1000 + d, i));
            const (h1, h2) = crossover(T[i], T[(i + 1) % nTrees], r);
            chk2 += h1.n + h2.n;
          }
          sw.stop();
          const parS = sw.elapsed();

          writef("%11i | %12.1dr | %20.4dr %9.2dr | %18.4dr %9.2dr   (control %i %i)\n",
                 d, avg, seqS, seqS * 1e6 / nTrees, parS, parS * 1e6 / nTrees, chk % 1000, chk2 % 1000);
          w.writef("%i,%i,%i,%.1dr,%.6dr,%.3dr,%.6dr,%.3dr\n", d, nTrees, nTrees, avg,
                   seqS, seqS * 1e6 / nTrees, parS, parS * 1e6 / nTrees);
        }
        w.close();
        f.close();
        writeln("escrito ", salida);
      }

      when "bench_gp" {
        const ds = cargar();
        const salida = if outFile == "" then "bench_gp_C.csv" else outFile;
        var f = open(salida, ioMode.cw);
        var w = f.writer(locking=false);
        w.writeln("depth,popsize,generations,runtime_seconds,best_fitness,best_depth,best_size,best_expression");
        writeln("Benchmark GP completo: N=", popSize, " generaciones=", generations,
                " inicialización 100% full, cruce/mutación 50/50, datos=", data);
        for d in [7, 9, 12] {
          const r = full_gp(ds, popSize, d, generations, seed);
          writef("profundidad %2i: tiempo = %8.3dr s   mejor MSE = %.10er   (prof. %i, nodos %i)\n",
                 d, r.secs, r.bestFit, treeDepth(r.best), r.best.n);
          w.writef("%i,%i,%i,%.3dr,%.17er,%i,%i,\"%s\"\n", d, popSize, generations, r.secs,
                   r.bestFit, treeDepth(r.best), r.best.n, expression(r.best));
        }
        w.close();
        f.close();
        writeln("escrito ", salida);
      }

      otherwise do halt("modo desconocido: " + mode +
                        " (use dump, eval, gp, bench_crossover o bench_gp)");
    }
  }
}
