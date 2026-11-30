// El algoritmo completo (full_gp) y el benchmark de cruce.
#pragma once

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <queue>
#include <utility>
#include <vector>
#include "evaluator.hpp"
#include "operators.hpp"
// evaluador_simple.hpp no se entregó: solo se incluye al compilar con -DEVAL_SIMPLE.
#if defined(EVAL_SIMPLE)
#include "../evaluador_simple.hpp"
#define EVAL_MSE(t, ds, cota) mse_simple(t, ds)
#elif defined(EVAL_REF)
#define EVAL_MSE(t, ds, cota) mse_ref(t, ds)
#else
#define EVAL_MSE(t, ds, cota) mse(t, ds, cota)
#endif

namespace gp {

// ------------------------------------------------------------- GP completo --
struct Individual {
    Node* root;
    double fit;
};

struct GPParams {
    int pop = 5000;
    int max_depth = 9;       // profundidad de inicialización (full) y límite de variación
    int generations = 50;    // tope de generaciones
    double time_limit = 0;   // segundos (0 = sin límite)
    uint64_t seed = 1;
    bool verbose = true;
    bool cache = true;       // caché de fitness por programa repetido (no cambia el resultado)
    int cache_bits = 20;     // 2^bits entradas (24 B cada una)
    bool cutoff = true;      // corte por umbral exacto (no cambia el resultado)
    bool profile = false;    // medir tiempo por fase (ligero sobrecosto por llamadas al reloj)
};

// Segundos acumulados por fase (solo si GPParams::profile).
struct Profile {
    double init = 0;         // generar la población inicial
    double variation = 0;    // cruce / mutación (incluye clonar y generar subárboles)
    double evaluation = 0;   // MSE de la población inicial y de los hijos
                             // (en los hijos incluye liberar el hijo sobrante de un cruce)
    double replacement = 0;  // ordenar + liberar árboles descartados
};

struct GPResult {
    Node* best = nullptr;  // propiedad del llamador (free_tree)
    double best_fit = INF;
    int generations = 0;
    double seconds = 0;
    uint64_t cutoff_hits = 0;  // evaluaciones abandonadas por el corte
    uint64_t cache_lookups = 0, cache_hits = 0;
    uint64_t crossovers = 0, mutations = 0;  // eventos de variación (50/50 por evento)
    Profile prof;
};

inline double now_seconds() {
    using clk = std::chrono::steady_clock;
    return std::chrono::duration<double>(clk::now().time_since_epoch()).count();
}

inline bool fit_less(const Individual& a, const Individual& b) { return a.fit < b.fit; }

inline GPResult full_gp(const Dataset& ds, const GPParams& prm) {
    Rng rng(prm.seed);
    const int N = prm.pop;
    const double t0 = now_seconds();

    Profile prof;
    FitCache cache(prm.cache ? prm.cache_bits : 1);
    ACTIVE_CACHE = prm.cache ? &cache : nullptr;
    const uint64_t hits0 = CUTOFF_HITS;
    uint64_t n_cross = 0, n_mut = 0;
    std::vector<Individual> P(N), Q;
    Q.reserve(N);
    for (auto& ind : P) {
        double ta = prm.profile ? now_seconds() : 0.0;
        ind.root = grow_full(rng, prm.max_depth, ds.d);
        if (prm.profile) { double tb = now_seconds(); prof.init += tb - ta; ta = tb; }
        ind.fit = EVAL_MSE(ind.root, ds, INF);
        if (prm.profile) prof.evaluation += now_seconds() - ta;
    }
    std::vector<uint32_t> pool(N);

    int gen = 0;
    for (; gen < prm.generations; ++gen) {
        if (prm.time_limit > 0 && now_seconds() - t0 >= prm.time_limit) break;

        // Pool de padres: N torneos binarios repetidos.
        for (int i = 0; i < N; ++i) {
            uint32_t a = rng.below(N), b = rng.below(N);
            pool[i] = (P[a].fit <= P[b].fit) ? a : b;
        }

        // Corte por umbral exacto: solo sobrevive el mejor 50% de los hijos. Con
        // un max-heap de los K mejores MSE vistos, un hijo cuyo MSE parcial ya
        // supera el K-ésimo mejor queda fuera de los K mejores con certeza, así
        // que no hace falta terminar de evaluarlo (su valor exacto se descarta).
        const int K = N - N / 2;
        std::priority_queue<double> heap;
        auto eval_child = [&](const Node* c) -> double {
            double bound = (prm.cutoff && (int)heap.size() >= K) ? heap.top() : INF;
            double f = EVAL_MSE(c, ds, bound);
            heap.push(f);
            if ((int)heap.size() > K) heap.pop();
            return f;
        };

        // Descendencia: cruce o mutación (50/50) hasta completar N hijos.
        Q.clear();
        while ((int)Q.size() < N) {
            const Node* pa = P[pool[rng.below(N)]].root;
            if (rng.uniform() < 0.5) {
                const Node* pb = P[pool[rng.below(N)]].root;
                double ta = prm.profile ? now_seconds() : 0.0;
                ++n_cross;
                auto [c1, c2] = crossover_protected(pa, pb, prm.max_depth, rng);
                if (prm.profile) { double tb = now_seconds(); prof.variation += tb - ta; ta = tb; }
                Q.push_back({c1, eval_child(c1)});
                if ((int)Q.size() < N) Q.push_back({c2, eval_child(c2)});
                else free_tree(c2);
                if (prm.profile) prof.evaluation += now_seconds() - ta;
            } else {
                double ta = prm.profile ? now_seconds() : 0.0;
                ++n_mut;
                Node* c = mutation_protected(pa, prm.max_depth, ds.d, rng);
                if (prm.profile) { double tb = now_seconds(); prof.variation += tb - ta; ta = tb; }
                Q.push_back({c, eval_child(c)});
                if (prm.profile) prof.evaluation += now_seconds() - ta;
            }
        }

        // Reemplazo steady-state 50/50: mejor 50% de P + mejor 50% de Q.
        double tr = prm.profile ? now_seconds() : 0.0;
        std::stable_sort(P.begin(), P.end(), fit_less);
        std::stable_sort(Q.begin(), Q.end(), fit_less);
        const int keepP = N / 2, keepQ = N - keepP;
        for (int i = keepP; i < N; ++i) free_tree(P[i].root);
        for (int i = 0; i < keepQ; ++i) P[keepP + i] = Q[i];
        for (int i = keepQ; i < N; ++i) free_tree(Q[i].root);
        if (prm.profile) prof.replacement += now_seconds() - tr;

        if (prm.verbose) {
            double best = INF;
            for (auto& ind : P) best = std::min(best, ind.fit);
            // Diagnóstico: fitness distintos, individuos con MSE finito y tamaño medio.
            std::vector<double> fs;
            size_t nodes = 0;
            int finite = 0;
            for (auto& ind : P) {
                fs.push_back(ind.fit);
                nodes += size_of(ind.root);
                finite += std::isfinite(ind.fit);
            }
            std::sort(fs.begin(), fs.end());
            int distinct = (int)(std::unique(fs.begin(), fs.end()) - fs.begin());
            std::printf("gen %4d  best MSE %.9g  distintos %d/%d  finitos %d  nodos medios %.1f  (%.2fs)\n",
                        gen + 1, best, distinct, N, finite, (double)nodes / N, now_seconds() - t0);
            std::fflush(stdout);
        }
    }

    // Mejor individuo; el resto se libera.
    int bi = 0;
    for (int i = 1; i < N; ++i)
        if (P[i].fit < P[bi].fit) bi = i;
    GPResult res;
    res.best = P[bi].root;
    res.best_fit = P[bi].fit;
    res.generations = gen;
    for (int i = 0; i < N; ++i)
        if (i != bi) free_tree(P[i].root);
    res.seconds = now_seconds() - t0;
    res.prof = prof;
    res.cutoff_hits = CUTOFF_HITS - hits0;
    res.cache_lookups = cache.lookups;
    res.cache_hits = cache.hits;
    res.crossovers = n_cross;
    res.mutations = n_mut;
    ACTIVE_CACHE = nullptr;
    return res;
}

// ---------------------------------------------------- benchmark de cruce ----
struct CrossBench {
    double seconds = 0;
    double us_per_crossover = 0;
    size_t total_nodes = 0;  // nodos totales de los árboles generados
};

// Genera `ntrees` árboles full de profundidad `depth` y realiza `ntrees`
// cruces entre pares consecutivos. El tiempo cubre el cruce y la liberación de
// los hijos (para mantener la memoria acotada); no incluye la generación.
inline CrossBench bench_crossover(int depth, int ntrees, int nvars, uint64_t seed) {
    Rng rng(seed);
    std::vector<Node*> trees(ntrees);
    CrossBench r;
    for (auto& t : trees) {
        t = grow_full(rng, depth, nvars);
        r.total_nodes += size_of(t);
    }
    const double t0 = now_seconds();
    for (int i = 0; i < ntrees; ++i) {
        auto [c1, c2] = crossover(trees[i], trees[(i + 1) % ntrees], rng);
        free_tree(c1);
        free_tree(c2);
    }
    r.seconds = now_seconds() - t0;
    r.us_per_crossover = r.seconds * 1e6 / ntrees;
    for (auto& t : trees) free_tree(t);
    return r;
}

}  // namespace gp
