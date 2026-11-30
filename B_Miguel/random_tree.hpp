// Creación de árboles aleatorios: grow_full y grow_random.
#pragma once

#include "rng.hpp"
#include "tree.hpp"

namespace gp {

// ------------------------------------------------ creación aleatoria -------
inline Node* random_terminal(Rng& rng, int nvars) {
    if (rng.below(2) == 0) return make_var((int)rng.below((uint32_t)nvars));
    return make_const(rng.range(-1.0, 1.0));
}
inline Kind random_op(Rng& rng) { return (Kind)(ADD + rng.below(5)); }

// Todas las hojas están exactamente a profundidad `depth`.
inline Node* grow_full(Rng& rng, int depth, int nvars) {
    if (depth <= 0) return random_terminal(rng, nvars);
    Kind k = random_op(rng);
    Node* l = grow_full(rng, depth - 1, nvars);
    Node* r = is_binary(k) ? grow_full(rng, depth - 1, nvars) : nullptr;
    return make_op(k, l, r);
}

// Profundidad como máximo `depth`: en cada nodo se elige uniformemente entre
// los 7 símbolos (variable, constante y 5 operadores).
inline Node* grow_random(Rng& rng, int depth, int nvars) {
    if (depth <= 0) return random_terminal(rng, nvars);
    uint32_t s = rng.below(7);
    if (s == 0) return make_var((int)rng.below((uint32_t)nvars));
    if (s == 1) return make_const(rng.range(-1.0, 1.0));
    Kind k = (Kind)(ADD + (s - 2));
    Node* l = grow_random(rng, depth - 1, nvars);
    Node* r = is_binary(k) ? grow_random(rng, depth - 1, nvars) : nullptr;
    return make_op(k, l, r);
}

}  // namespace gp
