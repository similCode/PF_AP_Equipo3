// Operadores genéticos: cruce, mutación y sus versiones protegidas por
// profundidad.
#pragma once

#include <algorithm>
#include <cstdint>
#include <utility>
#include <vector>
#include "random_tree.hpp"

namespace gp {

// ---------------------------------------------- variación (cruce/mutación) --
struct NodeInfo {
    const Node* node;
    int depth;   // profundidad del nodo dentro de su árbol
    int height;  // altura del subárbol que cuelga de él (hoja = 0)
};

// Recorrido completo en preorden (lo usan las pruebas; la variación ya no lo
// necesita porque cada nodo conoce el tamaño de su subárbol).
inline int collect(const Node* n, int depth, std::vector<NodeInfo>& out) {
    size_t i = out.size();
    out.push_back({n, depth, 0});
    int h = 0;
    if (is_internal(n->kind)) {
        h = 1 + collect(n->left, depth + 1, out);
        if (n->right) h = std::max(h, 1 + collect(n->right, depth + 1, out));
    }
    out[i].height = h;
    return h;
}

// Punto de variación: el nodo número `k` en preorden, su profundidad y la
// altura de su subárbol.
struct Pick {
    const Node* node;
    int depth;
    int height;
    uint32_t k;
};

// Nodo número `k` en preorden, bajando desde la raíz con los tamaños: O(profundidad).
inline Pick nth_node(const Node* root, uint32_t k) {
    const uint32_t k0 = k;
    const Node* n = root;
    int depth = 0;
    while (k > 0) {
        --k;
        const uint32_t sl = n->left->size;
        if (k < sl) {
            n = n->left;
        } else {
            k -= sl;
            n = n->right;
        }
        ++depth;
    }
    return {n, depth, n->height, k0};
}

// Elige el punto de variación: uniforme sobre todos los nodos (como el manual).
// Consume un solo número aleatorio.
inline Pick pick_node(const Node* root, Rng& rng) {
    return nth_node(root, rng.below(root->size));
}

// Cruce: devuelve dos hijos nuevos; los padres no se modifican.
inline std::pair<Node*, Node*> crossover(const Node* a, const Node* b, Rng& rng) {
    const Pick pa = pick_node(a, rng);
    const Pick pb = pick_node(b, rng);
    Node* c1 = clone_at(a, pa.k, clone(pb.node));
    Node* c2 = clone_at(b, pb.k, clone(pa.node));
    return {c1, c2};
}

// Cruce con protección de profundidad: reintenta puntos de corte hasta que
// ambos hijos respeten `max_depth`. Si no lo logra tras `max_tries`, devuelve
// copias de los padres (válidas).
inline std::pair<Node*, Node*> crossover_protected(const Node* a, const Node* b, int max_depth,
                                                   Rng& rng, int max_tries = 50) {
    for (int t = 0; t < max_tries; ++t) {
        const Pick pa = pick_node(a, rng);
        const Pick pb = pick_node(b, rng);
        if (pa.depth + pb.height <= max_depth && pb.depth + pa.height <= max_depth) {
            Node* c1 = clone_at(a, pa.k, clone(pb.node));
            Node* c2 = clone_at(b, pb.k, clone(pa.node));
            return {c1, c2};
        }
    }
    return {clone(a), clone(b)};
}

// Mutación: reemplaza un nodo al azar por un subárbol nuevo (grow_random).
inline Node* mutation(const Node* t, int grow_depth, int nvars, Rng& rng) {
    const Pick p = pick_node(t, rng);
    return clone_at(t, p.k, grow_random(rng, grow_depth, nvars));
}

// Mutación con protección: el subárbol nuevo cabe en el presupuesto de
// profundidad restante (max_depth - profundidad del punto de mutación).
inline Node* mutation_protected(const Node* t, int max_depth, int nvars, Rng& rng) {
    const Pick p = pick_node(t, rng);
    int budget = std::max(0, max_depth - p.depth);
    return clone_at(t, p.k, grow_random(rng, budget, nvars));
}

}  // namespace gp
