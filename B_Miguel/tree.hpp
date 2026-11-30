// El árbol: nodos, memoria (pool), construcción, evaluación recursiva,
// expresión en texto y clonado profundo.
//
// Implementación convencional: árboles con nodos enlazados por punteros,
// alojados en un pool (arena + free-list) para evitar un malloc por nodo.
// Un solo hilo, sin paralelismo (requisito de la competencia).
//
// Convenciones del manual:
//   - Operadores internos: + - * / sqrt  (sqrt es unario: usa solo `left`)
//   - División protegida:  a / (|b| < EPS ? EPS : b)
//   - Raíz protegida:      sqrt(max(x, 0))
//   - Constantes aleatorias en [-1, 1]
//   - Profundidad: la raíz está en profundidad 0 (un árbol de una hoja tiene profundidad 0)
#pragma once

#include <cmath>
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <limits>
#include <string>
#include <vector>

namespace gp {

constexpr double EPS = 1e-12;
constexpr double INF = std::numeric_limits<double>::infinity();

// Divisor protegido del manual: solo se sustituye por EPS el divisor cuyo valor
// ABSOLUTO es menor que EPS; los demás, también los negativos, se usan tal cual.
// Es la única definición de la regla: la usan eval y el evaluador rápido.
inline double safe_divisor(double b) { return std::fabs(b) < EPS ? EPS : b; }

// ---------------------------------------------------------------- nodos ----
enum Kind : uint8_t { VAR, CONST, ADD, SUB, MUL, DIV, SQRT };

inline bool is_internal(Kind k) { return k >= ADD; }
inline bool is_binary(Kind k) { return k >= ADD && k <= DIV; }

// Un único tipo con etiqueta (tagged struct): equivalente a la jerarquía
// Node / NodeInternal / NodeVariable / NodeConstant del manual, pero sin
// despacho virtual (más rápido).
//
// Compacto (24 B en vez de 32): las hojas no tienen hijos y los nodos internos
// no tienen valor, así que `value` comparte almacenamiento con `left/right`.
// POR ESO solo se pueden leer `left/right` en nodos internos y `value` en CONST
// (la prueba de "es hoja" se hace por `kind`, no comparando punteros con null).
// Además cada nodo guarda el tamaño y la altura de su subárbol: permite elegir
// el punto de cruce bajando por el árbol (O(profundidad)) en vez de recorrerlo
// entero, y hace que size_of / depth_of sean O(1). make_op, clone y clone_at
// mantienen estos campos.
struct Node {
    union {
        struct {
            Node* left;   // hijo izquierdo (o único hijo en SQRT)
            Node* right;  // hijo derecho (nullptr en SQRT)
        };
        double value;     // CONST
    };
    uint32_t size;    // nodos del subárbol (incluido este)
    uint16_t index;   // VAR (base 0)
    Kind kind;
    uint8_t height;   // altura del subárbol (hoja = 0); las profundidades usadas son << 255
};
static_assert(sizeof(Node) == 24, "Node debe ocupar 24 bytes");

// ----------------------------------------------------------------- pool ----
// Pool de nodos de tamaño fijo: asignación O(1) por bump-pointer y reciclaje
// mediante lista libre. Los nodos viven contiguos en bloques grandes.
class Pool {
public:
    Pool() = default;
    Pool(const Pool&) = delete;
    Pool& operator=(const Pool&) = delete;
    ~Pool() {
        for (Node* c : chunks_) ::operator delete(c);
    }
    Node* alloc() {
        ++live_;
        if (free_) {
            Node* n = free_;
            free_ = n->left;
            return n;
        }
        if (used_ == CHUNK) {
            cur_ = static_cast<Node*>(::operator new(sizeof(Node) * CHUNK));
            chunks_.push_back(cur_);
            used_ = 0;
        }
        return &cur_[used_++];
    }
    void release(Node* n) {
        --live_;
        n->left = free_;
        free_ = n;
    }
    size_t live() const { return live_; }  // nodos en uso (para tests de fugas)
    size_t reserved_bytes() const { return chunks_.size() * sizeof(Node) * CHUNK; }

private:
    static constexpr size_t CHUNK = 1 << 16;
    std::vector<Node*> chunks_;
    Node* cur_ = nullptr;
    Node* free_ = nullptr;
    size_t used_ = CHUNK;  // fuerza la creación del primer bloque
    size_t live_ = 0;
};

inline Pool POOL;  // único hilo => un pool global

inline Node* make_var(int index) {
    Node* n = POOL.alloc();
    n->value = 0.0;
    n->size = 1;
    n->index = (uint16_t)index;
    n->kind = VAR;
    n->height = 0;
    return n;
}
inline Node* make_const(double v) {
    Node* n = POOL.alloc();
    n->value = v;
    n->size = 1;
    n->index = 0;
    n->kind = CONST;
    n->height = 0;
    return n;
}
inline Node* make_op(Kind k, Node* l, Node* r) {
    Node* n = POOL.alloc();
    n->left = l;
    n->right = r;
    n->size = 1 + l->size + (r ? r->size : 0);
    n->index = 0;
    n->kind = k;
    n->height = (uint8_t)(1 + (r && r->height > l->height ? r->height : l->height));
    return n;
}

inline void free_tree(Node* n) {
    if (!n) return;
    if (is_internal(n->kind)) {
        free_tree(n->left);
        free_tree(n->right);
    }
    POOL.release(n);
}

// ------------------------------------------------- evaluación / consultas ---
inline double eval(const Node* n, const double* x) {
    switch (n->kind) {
        case VAR:   return x[n->index];
        case CONST: return n->value;
        case ADD:   return eval(n->left, x) + eval(n->right, x);
        case SUB:   return eval(n->left, x) - eval(n->right, x);
        case MUL:   return eval(n->left, x) * eval(n->right, x);
        case DIV: {
            double a = eval(n->left, x);
            double b = eval(n->right, x);
            return a / safe_divisor(b);
        }
        case SQRT: {
            double a = eval(n->left, x);
            return std::sqrt(a > 0.0 ? a : 0.0);
        }
    }
    return 0.0;
}

inline void expression_rec(const Node* n, std::string& s) {
    switch (n->kind) {
        case VAR:
            s += 'x';
            s += std::to_string(n->index + 1);
            break;
        case CONST: {
            char buf[40];
            std::snprintf(buf, sizeof buf, "%.6g", n->value);
            s += buf;
            break;
        }
        case SQRT:
            s += "sqrt(";
            expression_rec(n->left, s);
            s += ')';
            break;
        default: {
            static const char OPS[] = {'?', '?', '+', '-', '*', '/'};
            s += '(';
            expression_rec(n->left, s);
            s += ' ';
            s += OPS[n->kind];
            s += ' ';
            expression_rec(n->right, s);
            s += ')';
        }
    }
}
inline std::string expression(const Node* n) {
    std::string s;
    expression_rec(n, s);
    return s;
}

inline int depth_of(const Node* n) { return n->height; }  // hoja = 0
inline size_t size_of(const Node* n) { return n ? n->size : 0; }

// Copia profunda (nuevos nodos del pool, nunca se comparten punteros).
// El tamaño y la altura se copian con el nodo (el subárbol es idéntico).
inline Node* clone(const Node* n) {
    Node* c = POOL.alloc();
    *c = *n;
    if (is_internal(n->kind)) {
        c->left = clone(n->left);
        if (n->right) c->right = clone(n->right);
    }
    return c;
}

// Copia profunda de `n` en la que el nodo número `k` en preorden (0 = la raíz)
// se sustituye por `repl` (que se adopta tal cual: el llamador cede su
// propiedad). Equivale a "clonar y luego intercambiar el subárbol", pero en una
// sola pasada y sin clonar el subárbol que se descarta. Solo se desciende por
// la ruta hacia el nodo; el resto de ramas se copia con `clone`. Los nodos de la
// ruta recalculan su tamaño y altura.
inline Node* clone_at(const Node* n, uint32_t k, Node* repl) {
    if (k == 0) return repl;
    Node* c = POOL.alloc();
    *c = *n;
    --k;
    const uint32_t sl = n->left->size;
    if (k < sl) {
        c->left = clone_at(n->left, k, repl);
        if (n->right) c->right = clone(n->right);
    } else {
        c->left = clone(n->left);
        c->right = clone_at(n->right, k - sl, repl);
    }
    c->size = 1 + c->left->size + (c->right ? c->right->size : 0);
    c->height = (uint8_t)(1 + (c->right && c->right->height > c->left->height ? c->right->height
                                                                               : c->left->height));
    return c;
}

}  // namespace gp
