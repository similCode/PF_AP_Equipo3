#include <cerrno>
#include <climits>
#include <cmath>
#include <cstdlib>
#include <cstring>

#include "engine.hpp"

static void usage() {
    std::puts(
        "Uso:\n"
        "  gp run <dataset.csv> [--pop N] [--depth D] [--gens G] [--time S] [--seed K] [--quiet]\n"
        "         [--profile] [--no-cutoff] [--no-cache] [--cache-bits B] [--no-comm]\n"
        "  gp bench-cross [--depth D | --all] [--trees N] [--seed K]\n"
        "  gp bench-gp <dataset.csv> [--pop N] [--gens G] [--seed K]   (profundidades 7, 9, 12)\n"
        "  gp dump <dataset.csv> [--count N] [--max-depth D] [--seed K] [--out ARCHIVO.csv]\n"
        "         (verificacion cruzada: CSV id,depth,size,mse,expression)\n");
}

// ---- lectura y validación de argumentos --------------------------------------
// Un valor ausente, no numérico o fuera de rango termina el programa con un
// mensaje: sin esta comprobación, por ejemplo, --pop 0 accedía a una población
// vacía.

// Texto que sigue a la opción `name`, o nullptr si la opción no se pasó.
static const char* opt(int argc, char** argv, const char* name) {
    for (int i = 0; i < argc; ++i)
        if (!std::strcmp(argv[i], name)) {
            if (i + 1 >= argc) {
                std::fprintf(stderr, "Argumento no valido: falta el valor de %s\n", name);
                std::exit(1);
            }
            return argv[i + 1];
        }
    return nullptr;
}

// Entero entre `lo` y `hi`; `def` si la opción no se pasó.
static long long int_opt(int argc, char** argv, const char* name, long long def, long long lo,
                         long long hi) {
    const char* text = opt(argc, argv, name);
    if (!text) return def;
    char* end = nullptr;
    errno = 0;
    const long long v = std::strtoll(text, &end, 10);
    if (end == text || *end != '\0' || errno == ERANGE || v < lo || v > hi) {
        std::fprintf(stderr, "Argumento no valido: %s %s (se espera un entero entre %lld y %lld)\n",
                     name, text, lo, hi);
        std::exit(1);
    }
    return v;
}

// Número de segundos finito y no negativo; `def` si la opción no se pasó.
static double seconds_opt(int argc, char** argv, const char* name, double def) {
    const char* text = opt(argc, argv, name);
    if (!text) return def;
    char* end = nullptr;
    const double v = std::strtod(text, &end);
    if (end == text || *end != '\0' || !std::isfinite(v) || v < 0) {
        std::fprintf(stderr, "Argumento no valido: %s %s (se espera un numero de segundos >= 0)\n",
                     name, text);
        std::exit(1);
    }
    return v;
}

static bool flag(int argc, char** argv, const char* name) {
    for (int i = 0; i < argc; ++i)
        if (!std::strcmp(argv[i], name)) return true;
    return false;
}

// ---- exportación para la verificación cruzada (formato común del equipo) ----
// Igual que gp::expression, pero cada constante se imprime con el mínimo de
// dígitos que permite releerla EXACTAMENTE (expression() usa %.6g y pierde
// precisión, lo que impediría que otra implementación reproduzca el MSE).
static void exact_const(double v, std::string& s) {
    char buf[40];
    for (int prec = 1; prec <= 17; ++prec) {
        std::snprintf(buf, sizeof buf, "%.*g", prec, v);
        if (std::strtod(buf, nullptr) == v) break;
    }
    s += buf;
}
static void expression_exact(const gp::Node* n, std::string& s) {
    switch (n->kind) {
        case gp::VAR: s += 'x'; s += std::to_string(n->index + 1); break;
        case gp::CONST: exact_const(n->value, s); break;
        case gp::SQRT: s += "sqrt("; expression_exact(n->left, s); s += ')'; break;
        default: {
            static const char OPS[] = {'?', '?', '+', '-', '*', '/'};
            s += '('; expression_exact(n->left, s);
            s += ' '; s += OPS[n->kind]; s += ' ';
            expression_exact(n->right, s); s += ')';
        }
    }
}

int main(int argc, char** argv) {
    if (argc < 2) {
        usage();
        return 1;
    }
    const std::string cmd = argv[1];

    if (cmd == "run" || cmd == "bench-gp") {
        if (argc < 3) {
            usage();
            return 1;
        }
        gp::Dataset ds;
        if (!gp::load_csv(argv[2], ds)) {
            std::fprintf(stderr, "No se pudo leer el dataset: %s\n", argv[2]);
            return 1;
        }
        std::printf("Dataset: %d filas, %d variable(s)\n", ds.n, ds.d);

        if (ds.d > 65535) {  // Node::index es de 16 bits
            std::fprintf(stderr, "Demasiadas variables (%d, maximo 65535)\n", ds.d);
            return 1;
        }
        gp::GPParams prm;
        // Con menos de 2 individuos el reemplazo 50/50 no conserva a ninguno de P.
        prm.pop = (int)int_opt(argc, argv, "--pop", 5000, 2, 10000000);
        prm.generations = (int)int_opt(argc, argv, "--gens", 50, 0, 1000000);
        prm.seed = (uint64_t)int_opt(argc, argv, "--seed", 1, 0, LLONG_MAX);

        if (cmd == "run") {
            // 250: Node::height es de 8 bits. La población inicial es full, así que
            // una profundidad alta puede agotar la memoria mucho antes.
            prm.max_depth = (int)int_opt(argc, argv, "--depth", 9, 0, 250);
            prm.time_limit = seconds_opt(argc, argv, "--time", 0.0);
            prm.verbose = !flag(argc, argv, "--quiet");
            prm.profile = flag(argc, argv, "--profile");
            prm.cutoff = !flag(argc, argv, "--no-cutoff");
            prm.cache = !flag(argc, argv, "--no-cache");
            prm.cache_bits = (int)int_opt(argc, argv, "--cache-bits", 20, 1, 26);  // 26: 1.5 GiB
            gp::COMMUTATIVE_HASH = !flag(argc, argv, "--no-comm");  // solo para medir
            gp::GPResult r = gp::full_gp(ds, prm);
            if (prm.profile) {
                const gp::Profile& f = r.prof;
                double acc = f.init + f.variation + f.evaluation + f.replacement;
                std::printf("\nPerfil (total %.3fs, fuera de fases %.3fs):\n", r.seconds, r.seconds - acc);
                std::printf("  evaluacion (MSE)   %8.3fs  %5.1f%%\n", f.evaluation, 100 * f.evaluation / r.seconds);
                std::printf("  cruce/mutacion     %8.3fs  %5.1f%%\n", f.variation, 100 * f.variation / r.seconds);
                std::printf("  ordenar/liberar    %8.3fs  %5.1f%%\n", f.replacement, 100 * f.replacement / r.seconds);
                std::printf("  poblacion inicial  %8.3fs  %5.1f%%\n", f.init, 100 * f.init / r.seconds);
            }
            std::printf("\nMejor MSE: %.12g  | generaciones: %d | tiempo: %.3fs\n", r.best_fit,
                        r.generations, r.seconds);
            std::printf("Evaluaciones abandonadas por el corte: %llu\n", (unsigned long long)r.cutoff_hits);
            std::printf("Eventos de variacion: %llu cruces, %llu mutaciones\n",
                        (unsigned long long)r.crossovers, (unsigned long long)r.mutations);
            if (prm.cache)
                std::printf("Cache de fitness: %llu aciertos de %llu consultas (%.1f%%)\n",
                            (unsigned long long)r.cache_hits, (unsigned long long)r.cache_lookups,
                            r.cache_lookups ? 100.0 * r.cache_hits / r.cache_lookups : 0.0);
            std::printf("Profundidad: %d  nodos: %zu\n", gp::depth_of(r.best), gp::size_of(r.best));
            std::printf("Expresion: %s\n", gp::expression(r.best).c_str());
            gp::free_tree(r.best);
        } else {
            prm.verbose = false;
            std::printf("pop=%d gens=%d seed=%llu\n", prm.pop, prm.generations,
                        (unsigned long long)prm.seed);
            std::printf("%-6s %-12s %-14s\n", "depth", "runtime(s)", "best MSE");
            for (int depth : {7, 9, 12}) {
                prm.max_depth = depth;
                gp::GPResult r = gp::full_gp(ds, prm);
                std::printf("%-6d %-12.3f %-14.9g\n", depth, r.seconds, r.best_fit);
                std::fflush(stdout);
                gp::free_tree(r.best);
            }
        }
        return 0;
    }

    if (cmd == "bench-cross") {
        const int ntrees = (int)int_opt(argc, argv, "--trees", 10000, 1, 1000000);
        const uint64_t seed = (uint64_t)int_opt(argc, argv, "--seed", 1, 0, LLONG_MAX);
        std::vector<int> depths;
        if (flag(argc, argv, "--all")) depths = {7, 9, 10, 12, 15};
        // Los árboles full crecen de forma exponencial; el manual llega a 15.
        else depths = {(int)int_opt(argc, argv, "--depth", 7, 0, 20)};
        std::printf("%d arboles full por profundidad, %d cruces\n", ntrees, ntrees);
        std::printf("%-6s %-12s %-14s %-14s\n", "depth", "time(s)", "us/crossover", "nodos totales");
        for (int d : depths) {
            gp::CrossBench r = gp::bench_crossover(d, ntrees, 3, seed);
            std::printf("%-6d %-12.4f %-14.3f %-14zu\n", d, r.seconds, r.us_per_crossover,
                        r.total_nodes);
            std::fflush(stdout);
        }
        return 0;
    }

    if (cmd == "dump") {
        if (argc < 3) {
            usage();
            return 1;
        }
        gp::Dataset ds;
        if (!gp::load_csv(argv[2], ds)) {
            std::fprintf(stderr, "No se pudo leer el dataset: %s\n", argv[2]);
            return 1;
        }
        const int count = (int)int_opt(argc, argv, "--count", 500, 1, 10000000);
        const int maxd = (int)int_opt(argc, argv, "--max-depth", 6, 1, 20);
        gp::Rng rng((uint64_t)int_opt(argc, argv, "--seed", 1, 0, LLONG_MAX));
        const char* out = opt(argc, argv, "--out");
        if (!out) out = "dump_B.csv";
        FILE* f = std::fopen(out, "w");
        if (!f) {
            std::fprintf(stderr, "No se pudo escribir %s\n", out);
            return 1;
        }
        std::fprintf(f, "id,depth,size,mse,expression\n");
        for (int i = 0; i < count; ++i) {
            // Mitad full y mitad grow_random, profundidades 1..maxd (como A y C).
            const int d = 1 + i % maxd;
            gp::Node* t = (i % 2 == 0) ? gp::grow_full(rng, d, ds.d) : gp::grow_random(rng, d, ds.d);
            std::string e;
            expression_exact(t, e);
            // El MSE es el del evaluador rápido, el mismo que usa el GP.
            std::fprintf(f, "%d,%d,%zu,%.17g,\"%s\"\n", i, gp::depth_of(t), gp::size_of(t),
                         gp::mse(t, ds), e.c_str());
            gp::free_tree(t);
        }
        std::fclose(f);
        std::printf("escrito %s (%d arboles)\n", out, count);
        return 0;
    }

    usage();
    return 1;
}
