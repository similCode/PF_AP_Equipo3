// Pruebas de validación: expresión, evaluación, clonación, generación,
// cruce, mutación, restricciones de profundidad y ausencia de fugas.
#include <cstring>
#include <iterator>

#include "engine.hpp"

using namespace gp;

static int failures = 0, checks = 0;
#define CHECK(cond)                                                          \
    do {                                                                     \
        ++checks;                                                            \
        if (!(cond)) {                                                       \
            ++failures;                                                      \
            std::printf("FALLO %s:%d  %s\n", __FILE__, __LINE__, #cond);     \
        }                                                                    \
    } while (0)

static bool same_structure(const Node* a, const Node* b) {
    if (!a || !b) return a == b;
    if (a->kind != b->kind) return false;
    if (a->kind == VAR && a->index != b->index) return false;
    if (a->kind == CONST && a->value != b->value) return false;
    if (!is_internal(a->kind)) return true;
    return same_structure(a->left, b->left) && same_structure(a->right, b->right);
}
// Recoge todos los punteros de un árbol para comprobar que no se comparten.
static void ptrs(const Node* n, std::vector<const Node*>& v) {
    if (!n) return;
    v.push_back(n);
    if (!is_internal(n->kind)) return;
    ptrs(n->left, v);
    ptrs(n->right, v);
}
// Recalcula tamaño y altura de forma independiente y los compara con los
// campos almacenados en cada nodo. También valida la aridad (SQRT: 1 hijo).
static bool meta_ok(const Node* n, uint32_t& size, int& height) {
    if (!is_internal(n->kind)) {
        size = 1;
        height = 0;
        return n->size == 1 && n->height == 0;
    }
    if (!n->left || (is_binary(n->kind) != (n->right != nullptr))) return false;
    uint32_t sl, sr = 0;
    int hl, hr = -1;
    if (!meta_ok(n->left, sl, hl)) return false;
    if (n->right && !meta_ok(n->right, sr, hr)) return false;
    size = 1 + sl + sr;
    height = 1 + std::max(hl, hr);
    return n->size == size && n->height == height;
}
static bool meta_ok(const Node* n) {
    uint32_t s;
    int h;
    return meta_ok(n, s, h);
}
static bool disjoint(const Node* a, const Node* b) {
    std::vector<const Node*> va, vb;
    ptrs(a, va);
    ptrs(b, vb);
    std::sort(va.begin(), va.end());
    std::sort(vb.begin(), vb.end());
    std::vector<const Node*> inter;
    std::set_intersection(va.begin(), va.end(), vb.begin(), vb.end(), std::back_inserter(inter));
    return inter.empty();
}

int main() {
    // --- expresión y evaluación (ejemplo del manual: x1 + x2 * 0.5) ----------
    {
        Node* t = make_op(ADD, make_var(0), make_op(MUL, make_var(1), make_const(0.5)));
        CHECK(expression(t) == "(x1 + (x2 * 0.5))");
        double x[2] = {2.0, 3.0};
        CHECK(eval(t, x) == 3.5);
        CHECK(depth_of(t) == 2);
        CHECK(size_of(t) == 5);
        free_tree(t);
    }
    // --- operadores protegidos ----------------------------------------------
    {
        double x[1] = {0.0};
        Node* d0 = make_op(DIV, make_const(1.0), make_const(0.0));
        CHECK(eval(d0, x) == 1.0 / EPS);             // |b| < EPS -> EPS
        Node* dn = make_op(DIV, make_const(1.0), make_const(-5.0));
        CHECK(eval(dn, x) == -0.2);                  // |-5| >= EPS: se divide por -5 (manual)
        Node* dok = make_op(DIV, make_const(1.0), make_const(4.0));
        CHECK(eval(dok, x) == 0.25);
        Node* sq = make_op(SQRT, make_const(-9.0), nullptr);
        CHECK(eval(sq, x) == 0.0);                   // sqrt(max(x,0))
        Node* sp = make_op(SQRT, make_const(9.0), nullptr);
        CHECK(eval(sp, x) == 3.0);
        CHECK(expression(sp) == "sqrt(9)");
        free_tree(d0); free_tree(dn); free_tree(dok); free_tree(sq); free_tree(sp);
    }
    // --- división protegida en TODAS las formas del evaluador ------------------
    // Los valores esperados se escriben según la fórmula del manual,
    // a / (|b| < EPS ? EPS : b), sin llamar al código que se prueba.
    {
        struct Case { double b, q; };            // q = cociente esperado para a = 1
        const Case cases[] = {
            {-5.0, -0.2},          {-0.25, -4.0},        {4.0, 0.25},
            {0.0, 1.0 / 1e-12},    {-0.0, 1.0 / 1e-12},
            {1e-13, 1.0 / 1e-12},  {-1e-13, 1.0 / 1e-12},   // |b| < EPS
            {1e-12, 1.0 / 1e-12},  {-1e-12, -1.0 / 1e-12},  // |b| == EPS: no se sustituye
        };
        for (const Case& c : cases) {
            Dataset ds;                           // una fila: x1 = 1, x2 = b
            ds.n = 1; ds.d = 2; ds.X = {1.0, c.b}; ds.Xc = {1.0, c.b}; ds.y = {c.q};
            // operandos: C = constante, V = columna, S = valor en la pila
            auto A = [&](int t) {
                if (t == 0) return make_const(1.0);
                if (t == 1) return make_var(0);
                return make_op(ADD, make_var(0), make_const(0.0));
            };
            auto B = [&](int t) {
                if (t == 0) return make_const(c.b);
                if (t == 1) return make_var(1);
                return make_op(MUL, make_var(1), make_const(1.0));
            };
            for (int ta = 0; ta < 3; ++ta)
                for (int tb = 0; tb < 3; ++tb) {
                    Node* q = make_op(DIV, A(ta), B(tb));
                    CHECK(eval(q, ds.X.data()) == c.q);
                    CHECK(mse_ref(q, ds) == 0.0);
                    CHECK(mse(q, ds) == 0.0);
                    free_tree(q);
                }
        }
    }
    // --- clonación profunda --------------------------------------------------
    {
        Rng rng(7);
        for (int i = 0; i < 200; ++i) {
            Node* a = grow_random(rng, 6, 3);
            Node* c = clone(a);
            CHECK(same_structure(a, c));
            CHECK(disjoint(a, c));
            CHECK(expression(a) == expression(c));
            free_tree(a);
            free_tree(c);
        }
    }
    // --- generación: grow_full / grow_random --------------------------------
    {
        Rng rng(11);
        for (int depth = 0; depth <= 12; ++depth) {
            for (int i = 0; i < 100; ++i) {
                Node* f = grow_full(rng, depth, 4);
                CHECK(depth_of(f) == depth);
                // Todas las hojas a profundidad exacta.
                std::vector<NodeInfo> v;
                collect(f, 0, v);
                bool ok = true;
                for (auto& ni : v)
                    if (!is_internal(ni.node->kind) && ni.depth != depth) ok = false;
                CHECK(ok);
                free_tree(f);
                Node* r = grow_random(rng, depth, 4);
                CHECK(depth_of(r) <= depth);
                free_tree(r);
            }
        }
        // Constantes en [-1,1] y variables dentro de rango.
        bool ok = true;
        for (int i = 0; i < 300; ++i) {
            Node* t = grow_full(rng, 8, 3);
            std::vector<NodeInfo> v;
            collect(t, 0, v);
            for (auto& ni : v) {
                if (ni.node->kind == CONST && (ni.node->value < -1 || ni.node->value > 1)) ok = false;
                if (ni.node->kind == VAR && ni.node->index >= 3) ok = false;
            }
            free_tree(t);
        }
        CHECK(ok);
    }
    // --- cruce: padres intactos, hijos válidos e independientes -------------
    {
        Rng rng(21);
        for (int i = 0; i < 300; ++i) {
            Node* a = grow_random(rng, 7, 3);
            Node* b = grow_random(rng, 7, 3);
            std::string ea = expression(a), eb = expression(b);
            auto [c1, c2] = crossover(a, b, rng);
            CHECK(expression(a) == ea);
            CHECK(expression(b) == eb);
            CHECK(disjoint(a, c1) && disjoint(a, c2) && disjoint(b, c1) && disjoint(b, c2));
            CHECK(disjoint(c1, c2));
            // Conservación de nodos: size(c1)+size(c2) == size(a)+size(b)
            CHECK(size_of(c1) + size_of(c2) == size_of(a) + size_of(b));
            free_tree(a); free_tree(b); free_tree(c1); free_tree(c2);
        }
    }
    // --- cruce y mutación protegidos por profundidad -------------------------
    {
        Rng rng(31);
        const int maxd = 6;
        for (int i = 0; i < 1000; ++i) {
            Node* a = grow_random(rng, maxd, 3);
            Node* b = grow_full(rng, maxd, 3);
            auto [c1, c2] = crossover_protected(a, b, maxd, rng);
            CHECK(depth_of(c1) <= maxd);
            CHECK(depth_of(c2) <= maxd);
            Node* m = mutation_protected(a, maxd, 3, rng);
            CHECK(depth_of(m) <= maxd);
            Node* m2 = mutation(a, 3, 3, rng);
            CHECK(m2 != nullptr);
            free_tree(a); free_tree(b); free_tree(c1); free_tree(c2); free_tree(m); free_tree(m2);
        }
    }
    // --- tamaño/altura almacenados, selección por preorden y clone_at --------
    {
        Rng rng(71);
        // Reemplazo ingenuo del nodo número k (preorden) por una copia de `d`.
        struct Naive {
            static Node* rep(const Node* n, uint32_t& k, const Node* d) {
                if (k == 0) {
                    k = UINT32_MAX;  // ya sustituido
                    return clone(d);
                }
                if (k != UINT32_MAX) --k;
                if (!is_internal(n->kind)) return clone(n);
                Node* l = rep(n->left, k, d);
                Node* r = n->right ? rep(n->right, k, d) : nullptr;
                return make_op(n->kind, l, r);
            }
        };
        for (int i = 0; i < 150; ++i) {
            Node* a = (i % 2) ? grow_full(rng, 1 + (int)rng.below(8), 3)
                              : grow_random(rng, 1 + (int)rng.below(9), 3);
            Node* d = grow_random(rng, (int)rng.below(6), 3);
            CHECK(meta_ok(a));
            CHECK(meta_ok(d));
            Node* ac = clone(a);
            CHECK(meta_ok(ac));
            std::vector<NodeInfo> v;
            collect(a, 0, v);
            CHECK(v.size() == a->size);
            for (uint32_t k = 0; k < v.size(); ++k) {
                Pick p = nth_node(a, k);
                CHECK(p.node == v[k].node && p.depth == v[k].depth && p.height == v[k].height);
                Node* r = clone_at(a, k, clone(d));
                uint32_t kk = k;
                Node* nr = Naive::rep(a, kk, d);
                CHECK(same_structure(r, nr));
                CHECK(meta_ok(r));
                CHECK(r->size == a->size - p.node->size + d->size);
                CHECK(disjoint(r, a));
                free_tree(r);
                free_tree(nr);
            }
            CHECK(same_structure(a, ac));  // el padre no se modificó
            free_tree(a); free_tree(d); free_tree(ac);
        }
        // Hijos de cruce y mutación mantienen los metadatos.
        for (int i = 0; i < 500; ++i) {
            Node* a = grow_random(rng, 7, 3);
            Node* b = grow_full(rng, 6, 3);
            auto [c1, c2] = crossover(a, b, rng);
            auto [p1, p2] = crossover_protected(a, b, 7, rng);
            Node* m = mutation(a, 4, 3, rng);
            Node* mp = mutation_protected(b, 6, 3, rng);
            CHECK(meta_ok(c1) && meta_ok(c2) && meta_ok(p1) && meta_ok(p2) && meta_ok(m) && meta_ok(mp));
            free_tree(a); free_tree(b); free_tree(c1); free_tree(c2);
            free_tree(p1); free_tree(p2); free_tree(m); free_tree(mp);
        }
        // pick_node: nodo válido y un solo número aleatorio por elección.
        for (int i = 0; i < 200; ++i) {
            Node* a = grow_random(rng, 6, 3);
            Rng used = rng, expected = rng;
            Pick p = pick_node(a, used);
            const uint32_t k = expected.below(a->size);
            CHECK(p.k == k && nth_node(a, k).node == p.node && used.next() == expected.next());
            rng = used;
            free_tree(a);
        }
    }
    // --- sin fugas de nodos --------------------------------------------------
    CHECK(POOL.live() == 0);

    // --- evaluador rápido == evaluador de referencia (bit a bit) --------------
    {
        const char* files[] = {"dataset1a.csv", "dataset2.csv", "dataset3a.csv"};
        const char* dirs[] = {"../Datasets/", "Datasets/"};
        Rng rng(41);
        for (const char* fn : files) {
            Dataset ds;
            bool loaded = false;
            for (const char* dir : dirs)
                if (!loaded) loaded = load_csv(std::string(dir) + fn, ds);
            if (!loaded) {
                std::printf("(%s no encontrado: se omite)\n", fn);
                continue;
            }
            int exact = 0, infs = 0, total = 0;
            for (int i = 0; i < 400; ++i) {
                Node* t = (i % 2) ? grow_full(rng, 1 + (int)rng.below(10), ds.d)
                                  : grow_random(rng, 1 + (int)rng.below(10), ds.d);
                double a = mse(t, ds), b = mse_ref(t, ds);
                ++total;
                if (a == b) ++exact;
                if (b == INF) ++infs;
                CHECK(a == b);
                free_tree(t);
            }
            std::printf("rapido vs referencia en %s: %d/%d identicos (%d con MSE no finito)\n", fn,
                        exact, total, infs);
        }
        // Constantes plegadas, raíz constante y árbol de una sola hoja.
        Dataset ds;
        ds.n = 3; ds.d = 1; ds.X = {1, 2, 3}; ds.Xc = {1, 2, 3}; ds.y = {1, 2, 3};
        Node* c = make_op(ADD, make_const(0.25), make_op(MUL, make_const(2), make_const(3)));
        CHECK(mse(c, ds) == mse_ref(c, ds));
        Node* v = make_var(0);
        CHECK(mse(v, ds) == 0.0);
        Node* m = make_op(DIV, make_const(1.0), make_op(SUB, make_var(0), make_const(1.0)));
        CHECK(mse(m, ds) == mse_ref(m, ds));
        free_tree(c); free_tree(v); free_tree(m);
    }
    CHECK(POOL.live() == 0);

    // --- caché: segundas consultas devuelven el mismo MSE exacto ---------------
    {
        Dataset ds;
        if (load_csv("../Datasets/dataset3a.csv", ds) || load_csv("Datasets/dataset3a.csv", ds)) {
            Rng rng(61);
            FitCache fc(10);  // 1024 entradas: habrá reemplazos y colisiones de índice
            ACTIVE_CACHE = &fc;
            std::vector<Node*> ts;
            for (int i = 0; i < 600; ++i) ts.push_back(grow_random(rng, 1 + (int)rng.below(8), ds.d));
            for (int pass = 0; pass < 3; ++pass)
                for (Node* t : ts) CHECK(mse(t, ds) == mse_ref(t, ds));
            ACTIVE_CACHE = nullptr;
            std::printf("cache: %llu aciertos de %llu consultas\n", (unsigned long long)fc.hits,
                        (unsigned long long)fc.lookups);
            CHECK(fc.hits > 0);
            for (Node* t : ts) free_tree(t);
        }
    }
    CHECK(POOL.live() == 0);

    // --- hash conmutativo: intercambiar operandos de + y * no cambia el MSE ----
    {
        // Copia con los hijos de cada + y * intercambiados al azar.
        struct Swap {
            static Node* go(const Node* n, Rng& rng) {
                if (!is_internal(n->kind)) return clone(n);
                Node* l = go(n->left, rng);
                Node* r = n->right ? go(n->right, rng) : nullptr;
                if ((n->kind == ADD || n->kind == MUL) && rng.below(2)) std::swap(l, r);
                return make_op(n->kind, l, r);
            }
        };
        Dataset ds;
        if (load_csv("../Datasets/dataset3a.csv", ds) || load_csv("Datasets/dataset3a.csv", ds)) {
            Rng rng(81);
            int hit_swapped = 0, tried = 0;
            for (int i = 0; i < 800; ++i) {
                Node* a = (i % 2) ? grow_full(rng, 1 + (int)rng.below(9), ds.d)
                                  : grow_random(rng, 1 + (int)rng.below(9), ds.d);
                Node* b = Swap::go(a, rng);
                // mismo MSE bit a bit con y sin caché, y frente a la referencia del original
                CHECK(mse_ref(a, ds) == mse_ref(b, ds));
                CHECK(mse(a, ds) == mse_ref(b, ds));
                // con caché: evaluar a y luego b debe dar el mismo valor, y b suele acertar
                FitCache fc(12);
                ACTIVE_CACHE = &fc;
                double fa = mse(a, ds);
                const uint64_t h0 = fc.hits;
                const bool used_cache = fc.lookups > 0;  // un árbol constante no pasa por la caché
                double fb = mse(b, ds);
                ACTIVE_CACHE = nullptr;
                CHECK(fa == fb);
                CHECK(fa == mse_ref(a, ds));
                if (used_cache) {
                    ++tried;
                    if (fc.hits > h0) ++hit_swapped;
                }
                free_tree(a);
                free_tree(b);
            }
            std::printf("hash conmutativo: %d/%d arboles con operandos intercambiados acertaron la cache\n",
                        hit_swapped, tried);
            // Con el orden de operandos ignorado en + y *, el árbol intercambiado
            // debe encontrar siempre la entrada del original (sin colisiones de índice,
            // pues cada árbol usa una caché nueva).
            CHECK(hit_swapped == tried);
        }
        // Desactivado el orden, el intercambio puede fallar la caché pero nunca el valor.
        COMMUTATIVE_HASH = false;
        if (load_csv("../Datasets/dataset3a.csv", ds) || load_csv("Datasets/dataset3a.csv", ds)) {
            Rng rng(82);
            for (int i = 0; i < 200; ++i) {
                Node* a = grow_random(rng, 1 + (int)rng.below(8), ds.d);
                Node* b = Swap::go(a, rng);
                FitCache fc(12);
                ACTIVE_CACHE = &fc;
                double fa = mse(a, ds), fb = mse(b, ds);
                ACTIVE_CACHE = nullptr;
                CHECK(fa == fb);
                free_tree(a);
                free_tree(b);
            }
        }
        COMMUTATIVE_HASH = true;
    }
    CHECK(POOL.live() == 0);

    // --- cota del evaluador: exacto si MSE <= cota, INF o exacto si la supera --
    {
        Dataset ds;
        if (load_csv("../Datasets/dataset3a.csv", ds) || load_csv("Datasets/dataset3a.csv", ds)) {
            Rng rng(51);
            int under = 0, over = 0, aborted = 0;
            for (int i = 0; i < 500; ++i) {
                Node* t = grow_full(rng, 1 + (int)rng.below(9), ds.d);
                double full = mse(t, ds);
                // cotas alrededor del valor real: justo encima, justo debajo y muy por debajo
                double bounds[] = {full, std::nextafter(full, INF), full * 0.5, full * 0.001, 0.0, INF};
                for (double b : bounds) {
                    double r = mse(t, ds, b);
                    if (full <= b) {
                        CHECK(r == full);  // nunca se abandona un árbol que cabe
                        ++under;
                    } else {
                        CHECK(r == INF || r == full);  // abandonado o evaluado completo
                        ++over;
                        if (r == INF && full != INF) ++aborted;
                    }
                }
                free_tree(t);
            }
            std::printf("cota: %d casos dentro, %d fuera (%d abandonados antes de terminar)\n", under,
                        over, aborted);
        }
    }
    CHECK(POOL.live() == 0);

    // --- GP con y sin corte: mismo resultado (misma trayectoria) -------------
    {
        const char* files[] = {"dataset1a.csv", "dataset2.csv", "dataset3a.csv"};
        const char* dirs[] = {"../Datasets/", "Datasets/"};
        for (const char* fn : files) {
            Dataset ds;
            bool loaded = false;
            for (const char* dir : dirs)
                if (!loaded) loaded = load_csv(std::string(dir) + fn, ds);
            if (!loaded) continue;
            for (uint64_t seed = 1; seed <= 3; ++seed) {
                GPParams prm;
                prm.pop = 301;  // impar: ejercita el hijo sobrante de un cruce
                prm.max_depth = 6;
                prm.generations = 12;
                prm.seed = seed;
                prm.verbose = false;
                prm.cutoff = false;
                prm.cache = false;
                GPResult a = full_gp(ds, prm);  // base: sin corte y sin cache
                prm.cutoff = true;
                prm.cache = true;
                prm.cache_bits = 12;  // tabla pequeña: fuerza reemplazos
                GPResult b = full_gp(ds, prm);  // corte + cache
                prm.cutoff = false;
                GPResult c = full_gp(ds, prm);  // solo cache
                prm.cutoff = true;
                prm.cache = false;
                GPResult d = full_gp(ds, prm);  // solo corte
                bool same = a.best_fit == b.best_fit && a.best_fit == c.best_fit && a.best_fit == d.best_fit &&
                            expression(a.best) == expression(b.best) && expression(a.best) == expression(c.best) &&
                            expression(a.best) == expression(d.best);
                CHECK(same);
                std::printf("corte+cache %s semilla %llu: MSE %.9g (identico en las 4 combinaciones: %s), "
                            "%llu abandonadas, %llu/%llu aciertos de cache\n",
                            fn, (unsigned long long)seed, a.best_fit, same ? "si" : "NO",
                            (unsigned long long)b.cutoff_hits, (unsigned long long)b.cache_hits,
                            (unsigned long long)b.cache_lookups);
                free_tree(a.best);
                free_tree(b.best);
                free_tree(c.best);
                free_tree(d.best);
            }
        }
    }
    CHECK(POOL.live() == 0);

    // --- conformidad con el manual: formato de expresión y mutación -----------
    {
        // x1 + x2 * 0.5 con raíz cuadrada y constante negativa (ejemplos del manual)
        Node* t = make_op(MUL, make_op(SQRT, make_var(2), nullptr), make_const(-0.7));
        CHECK(expression(t) == "(sqrt(x3) * -0.7)");
        double x[3] = {1.0, 2.0, 9.0};
        CHECK(eval(t, x) == 3.0 * -0.7);
        free_tree(t);
        Node* u = make_op(SUB, make_op(DIV, make_var(0), make_const(0.4)), make_const(2.0));
        CHECK(expression(u) == "((x1 / 0.4) - 2)");
        free_tree(u);

        // La mutación conserva el padre, devuelve un árbol válido y distinto objeto.
        Rng rng(95);
        int changed = 0;
        for (int i = 0; i < 300; ++i) {
            Node* a = grow_random(rng, 2 + (int)rng.below(7), 3);
            const std::string ea = expression(a);
            Node* m = mutation(a, 3, 3, rng);
            Node* mp = mutation_protected(a, 8, 3, rng);
            CHECK(expression(a) == ea);
            CHECK(meta_ok(m) && meta_ok(mp));
            CHECK(disjoint(a, m) && disjoint(a, mp));
            CHECK(depth_of(mp) <= std::max(8, depth_of(a)));
            if (expression(m) != ea) ++changed;
            free_tree(a); free_tree(m); free_tree(mp);
        }
        CHECK(changed > 150);  // casi siempre cambia el árbol
    }
    CHECK(POOL.live() == 0);

    // --- conformidad con el manual: algoritmo completo --------------------------
    {
        Dataset ds;
        if (load_csv("../Datasets/dataset1a.csv", ds) || load_csv("Datasets/dataset1a.csv", ds)) {
            // Con reemplazo 50/50 el mejor individuo nunca empeora: ejecutar g y g+1
            // generaciones con la misma semilla (misma trayectoria) no debe subir el MSE.
            double prev = INF;
            bool monotone = true;
            for (int g = 0; g <= 8; ++g) {
                GPParams prm;
                prm.pop = 200;
                prm.max_depth = 5;
                prm.generations = g;
                prm.verbose = false;
                GPResult r = full_gp(ds, prm);
                if (r.best_fit > prev) monotone = false;
                prev = r.best_fit;
                CHECK(r.generations == g);
                free_tree(r.best);
            }
            CHECK(monotone);

            // Cruce y mutación 50/50 por evento de variación.
            GPParams prm;
            prm.pop = 600;
            prm.max_depth = 6;
            prm.generations = 8;
            prm.verbose = false;
            GPResult r = full_gp(ds, prm);
            const double total = (double)(r.crossovers + r.mutations);
            const double frac = total > 0 ? (double)r.crossovers / total : 0.0;
            std::printf("operadores: %llu cruces, %llu mutaciones (%.1f%% cruces por evento)\n",
                        (unsigned long long)r.crossovers, (unsigned long long)r.mutations, 100 * frac);
            CHECK(total > 2000 && std::fabs(frac - 0.5) < 0.05);
            free_tree(r.best);
        }
    }
    CHECK(POOL.live() == 0);

    // --- GP completo en dataset si se encuentra ------------------------------
    {
        Dataset ds;
        if (load_csv("../Datasets/dataset1a.csv", ds) || load_csv("Datasets/dataset1a.csv", ds)) {
            CHECK(ds.n == 100 && ds.d == 1);
            GPParams prm;
            prm.pop = 300;
            prm.max_depth = 7;
            prm.generations = 15;
            prm.verbose = false;
            GPResult r = full_gp(ds, prm);
            // Con elitismo 50/50 el mejor MSE nunca empeora y debe ser finito.
            CHECK(std::isfinite(r.best_fit));
            CHECK(depth_of(r.best) <= 7);
            CHECK(std::fabs(mse(r.best, ds) - r.best_fit) < 1e-12);
            free_tree(r.best);
            CHECK(POOL.live() == 0);
            std::printf("GP smoke (dataset1a): MSE=%.6g\n", r.best_fit);
        } else {
            std::puts("(dataset1a.csv no encontrado: se omite la prueba de GP completo)");
        }
    }

    CHECK(POOL.live() == 0);
    std::printf("%d comprobaciones, %d fallos\n", checks, failures);
    return failures ? 1 : 0;
}
