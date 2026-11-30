// Evaluador rápido del MSE: compilación del árbol, evaluación por bloques de
// filas, corte por umbral exacto y caché de fitness.
#pragma once

#include <algorithm>
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <limits>
#include <vector>
#include "dataset.hpp"

namespace gp {

// ------------------------------------------------- evaluador rápido (MSE) --
// El árbol (por punteros) no cambia: solo la forma de evaluarlo. Cada árbol se
// "compila" una vez a un programa postfijo con las constantes plegadas, y se
// ejecuta sobre bloques de filas: cada instrucción procesa BLOCK valores
// contiguos, así el costo de interpretar se reparte entre todo el bloque.
// Los resultados son idénticos bit a bit a mse_ref (mismas operaciones, mismo
// orden de suma; se compila con -ffp-contract=off).
// Las hojas se "fusionan" con la operación que las consume: una variable no se
// copia a la pila, el operador lee la columna del dataset directamente. Una
// constante se pliega o se incrusta como inmediato. S = valor en la pila,
// V = columna del dataset, C = constante.
enum Op : uint8_t {
    // S op S : top2 = top2 op top1, sp-1
    O_ADD, O_SUB, O_MUL, O_DIV,
    // S : in place
    O_SQRT,
    // S op C / C op S : in place
    O_ADDC,   // top + c  (= c + top)
    O_SUBCR,  // top - c
    O_SUBCL,  // c - top
    O_MULC,   // top * c  (= c * top)
    O_DIVCR,  // top / c  (c ya protegido)
    O_DIVCL,  // c / prot(top)
    // S op V / V op S : in place
    O_ADDV,   // top + col  (= col + top)
    O_SUBSV,  // top - col
    O_SUBVS,  // col - top
    O_MULV,   // top * col  (= col * top)
    O_DIVSV,  // top / prot(col)
    O_DIVVS,  // col / prot(top)
    // V op V : empuja un valor nuevo
    O_ADDVV, O_SUBVV, O_MULVV, O_DIVVV,
    // V op C / C op V : empuja un valor nuevo
    O_ADDVC,  // col + c  (= c + col)
    O_SUBVC,  // col - c
    O_SUBCV,  // c - col
    O_MULVC,  // col * c  (= c * col)
    O_DIVVC,  // col / c  (c ya protegido)
    O_DIVCV,  // c / prot(col)
    // V : empuja un valor nuevo
    O_SQRTV,  // sqrt(max(col,0))
    O_VAR     // push col (solo si la raíz es una variable)
};
struct Instr {
    Op op;
    int32_t idx;   // columna (primer operando V)
    int32_t idx2;  // columna (segundo operando V)
    double c;
};
struct Program {
    std::vector<Instr> code;
    int sp = 0, max_sp = 0;
    bool is_const = false;  // todo el árbol se pliega a una constante
    double cval = 0.0;
    bool hashing = false;   // calcular también el hash estructural (solo si hay caché)
};

// ---- hash estructural (clave de la caché de fitness) ------------------------
// Hash de 128 bits tipo Merkle del árbol ya plegado: cada nodo se resume a partir
// de los hashes de sus hijos. En la suma y el producto los hashes de los dos
// operandos se ordenan antes de combinarlos, así que a+b y b+a (o a*b y b*a)
// dan la misma clave. Es exacto: la suma y el producto IEEE son conmutativos
// bit a bit, por lo que ambos árboles tienen el mismo MSE. La resta y la
// división no son conmutativas y conservan el orden. El divisor constante se
// hashea ya protegido (0 y 1e-13 dan el mismo programa).
inline uint64_t mix64(uint64_t x) {
    x ^= x >> 30; x *= 0xBF58476D1CE4E5B9ULL;
    x ^= x >> 27; x *= 0x94D049BB133111EBULL;
    x ^= x >> 31;
    return x;
}
// Si es false, los operandos no se ordenan (solo para medir el efecto del orden).
inline bool COMMUTATIVE_HASH = true;

constexpr uint64_t HK1 = 0x9E3779B97F4A7C15ULL, HK2 = 0xC2B2AE3D27D4EB4FULL,
                   HK3 = 0x165667B19E3779F9ULL;
inline uint64_t rotl64(uint64_t x, int k) { return (x << k) | (x >> (64 - k)); }

// Operando: constante (t=0), columna del dataset (t=1) o valor en la pila (t=2).
struct Opd {
    int t = 0;
    double v = 0.0;     // t == 0
    int32_t idx = 0;    // t == 1
    uint64_t h1 = 0, h2 = 0;  // hash estructural (solo si Program::hashing)
};

inline Opd opd_const(double v, bool H) {
    Opd o;
    o.t = 0;
    o.v = v;
    if (H) {
        uint64_t b;
        std::memcpy(&b, &v, sizeof b);
        o.h1 = mix64(b ^ HK1);
        o.h2 = mix64(b + HK2);
    }
    return o;
}
inline Opd opd_var(int32_t idx, bool H) {
    Opd o;
    o.t = 1;
    o.idx = idx;
    if (H) {
        o.h1 = mix64(((uint64_t)(uint32_t)idx << 8 | 0x5A) * HK3);
        o.h2 = mix64(((uint64_t)(uint32_t)idx << 8 | 0xA5) + HK1);
    }
    return o;
}
// Resultado de un nodo (valor en la pila) a partir de los hashes de sus operandos.
inline Opd opd_stack(Kind k, const Opd& a, const Opd& b, bool H) {
    Opd o;
    o.t = 2;
    if (H) {
        const Opd* x = &a;
        const Opd* y = &b;
        if (COMMUTATIVE_HASH && (k == ADD || k == MUL) &&
            (b.h1 < a.h1 || (b.h1 == a.h1 && b.h2 < a.h2))) {
            x = &b;
            y = &a;
        }
        o.h1 = mix64((x->h1 ^ rotl64(y->h1, 29)) + (uint64_t)k * HK1);
        o.h2 = mix64((x->h2 + rotl64(y->h2, 37)) ^ ((uint64_t)k * HK2 + HK3));
    }
    return o;
}
inline Opd opd_stack1(Kind k, const Opd& a, bool H) {
    Opd o;
    o.t = 2;
    if (H) {
        o.h1 = mix64(a.h1 + ((uint64_t)k * HK1 ^ HK3));
        o.h2 = mix64(a.h2 ^ ((uint64_t)k * HK2 + HK1));
    }
    return o;
}

inline double fold_div(double a, double b) { return a / safe_divisor(b); }

inline Opd compile_rec(const Node* n, Program& P) {
    auto push_instr = [&](Op op, int32_t i1, int32_t i2, double c, bool pushes) {
        P.code.push_back({op, i1, i2, c});
        if (pushes && ++P.sp > P.max_sp) P.max_sp = P.sp;
    };
    const bool H = P.hashing;
    switch (n->kind) {
        case VAR:
            return opd_var(n->index, H);
        case CONST:
            return opd_const(n->value, H);
        case SQRT: {
            Opd a = compile_rec(n->left, P);
            if (a.t == 0) return opd_const(std::sqrt(a.v > 0.0 ? a.v : 0.0), H);
            if (a.t == 1) push_instr(O_SQRTV, a.idx, 0, 0.0, true);
            else push_instr(O_SQRT, 0, 0, 0.0, false);
            return opd_stack1(SQRT, a, H);
        }
        default: {
            const Kind k = n->kind;
            Opd a = compile_rec(n->left, P);
            Opd b = compile_rec(n->right, P);
            if (a.t == 0 && b.t == 0) {
                switch (k) {
                    case ADD: return opd_const(a.v + b.v, H);
                    case SUB: return opd_const(a.v - b.v, H);
                    case MUL: return opd_const(a.v * b.v, H);
                    default:  return opd_const(fold_div(a.v, b.v), H);
                }
            }
            const double bp = safe_divisor(b.v);  // divisor constante protegido
            if (a.t == 2 && b.t == 2) {
                push_instr((Op)(O_ADD + (k - ADD)), 0, 0, 0.0, false);
                --P.sp;
            } else if (a.t == 2 && b.t == 0) {  // S op C
                switch (k) {
                    case ADD: push_instr(O_ADDC, 0, 0, b.v, false); break;
                    case SUB: push_instr(O_SUBCR, 0, 0, b.v, false); break;
                    case MUL: push_instr(O_MULC, 0, 0, b.v, false); break;
                    default:  push_instr(O_DIVCR, 0, 0, bp, false); break;
                }
            } else if (a.t == 0 && b.t == 2) {  // C op S
                switch (k) {
                    case ADD: push_instr(O_ADDC, 0, 0, a.v, false); break;
                    case SUB: push_instr(O_SUBCL, 0, 0, a.v, false); break;
                    case MUL: push_instr(O_MULC, 0, 0, a.v, false); break;
                    default:  push_instr(O_DIVCL, 0, 0, a.v, false); break;
                }
            } else if (a.t == 2 && b.t == 1) {  // S op V
                switch (k) {
                    case ADD: push_instr(O_ADDV, b.idx, 0, 0.0, false); break;
                    case SUB: push_instr(O_SUBSV, b.idx, 0, 0.0, false); break;
                    case MUL: push_instr(O_MULV, b.idx, 0, 0.0, false); break;
                    default:  push_instr(O_DIVSV, b.idx, 0, 0.0, false); break;
                }
            } else if (a.t == 1 && b.t == 2) {  // V op S
                switch (k) {
                    case ADD: push_instr(O_ADDV, a.idx, 0, 0.0, false); break;
                    case SUB: push_instr(O_SUBVS, a.idx, 0, 0.0, false); break;
                    case MUL: push_instr(O_MULV, a.idx, 0, 0.0, false); break;
                    default:  push_instr(O_DIVVS, a.idx, 0, 0.0, false); break;
                }
            } else if (a.t == 1 && b.t == 1) {  // V op V
                push_instr((Op)(O_ADDVV + (k - ADD)), a.idx, b.idx, 0.0, true);
            } else if (a.t == 1 && b.t == 0) {  // V op C
                switch (k) {
                    case ADD: push_instr(O_ADDVC, a.idx, 0, b.v, true); break;
                    case SUB: push_instr(O_SUBVC, a.idx, 0, b.v, true); break;
                    case MUL: push_instr(O_MULVC, a.idx, 0, b.v, true); break;
                    default:  push_instr(O_DIVVC, a.idx, 0, bp, true); break;
                }
            } else {  // C op V
                switch (k) {
                    case ADD: push_instr(O_ADDVC, b.idx, 0, a.v, true); break;
                    case SUB: push_instr(O_SUBCV, b.idx, 0, a.v, true); break;
                    case MUL: push_instr(O_MULVC, b.idx, 0, a.v, true); break;
                    default:  push_instr(O_DIVCV, b.idx, 0, a.v, true); break;
                }
            }
            if (H && k == DIV && b.t == 0) return opd_stack(k, a, opd_const(bp, true), true);
            return opd_stack(k, a, b, H);
        }
    }
}

constexpr int BLOCK = 128;

// Cantidad de evaluaciones abandonadas por superar la cota (estadística).
inline uint64_t CUTOFF_HITS = 0;

// ---- caché de fitness -------------------------------------------------------
// El MSE de un árbol depende solo de su estructura ya plegada (y del dataset),
// así que dos árboles con el mismo hash estructural (clones, mutaciones neutras,
// árboles que solo difieren en constantes plegadas o en el orden de los
// operandos de una suma o un producto) comparten resultado. Clave = hash de 128
// bits (ver más arriba; la probabilidad de colisión es despreciable); tabla de
// correspondencia directa con reemplazo. Solo se guardan evaluaciones
// completas: un corte por cota no produce un valor exacto y no se guarda.
struct FitCache {
    struct Entry {
        uint64_t h1 = 0, h2 = 0;  // h2 nunca es 0 en una entrada ocupada
        double value = 0;
    };
    std::vector<Entry> table;
    uint64_t mask = 0;
    uint64_t lookups = 0, hits = 0;
    explicit FitCache(int bits) : table((size_t)1 << bits), mask(((uint64_t)1 << bits) - 1) {}
    bool find(uint64_t h1, uint64_t h2, double& v) {
        ++lookups;
        const Entry& e = table[h1 & mask];
        if (e.h1 == h1 && e.h2 == h2) {
            ++hits;
            v = e.value;
            return true;
        }
        return false;
    }
    void store(uint64_t h1, uint64_t h2, double v) { table[h1 & mask] = {h1, h2, v}; }
};
inline FitCache* ACTIVE_CACHE = nullptr;  // lo fija full_gp mientras corre

// MSE del árbol. `bound` permite abandonar la evaluación: el error acumulado
// solo crece (suma de cuadrados), así que si el MSE parcial ya supera `bound`
// el MSE final también lo supera y se devuelve INF sin evaluar el resto. Con
// bound = INF (por defecto) nunca se abandona y el resultado es el de siempre.
// Un árbol cuyo MSE final es <= bound se evalúa completo y devuelve su valor
// exacto.
inline double mse(const Node* root, const Dataset& ds, double bound = INF) {
    static Program P;
    static std::vector<double> stack;
    P.code.clear();
    P.sp = P.max_sp = 0;
    P.hashing = (ACTIVE_CACHE != nullptr);
    Opd r = compile_rec(root, P);
    if (r.t == 1) {  // raíz = variable
        P.code.push_back({O_VAR, r.idx, 0, 0.0});
        P.max_sp = std::max(P.max_sp, 1);
    }
    P.is_const = (r.t == 0);
    P.cval = r.v;

    FitCache* const fc = (ACTIVE_CACHE && !P.is_const) ? ACTIVE_CACHE : nullptr;
    uint64_t h1 = 0, h2 = 0;
    if (fc) {
        h1 = r.h1;
        h2 = r.h2 | 1;  // h2 nunca es 0 en una entrada ocupada
        double v;
        if (fc->find(h1, h2, v)) return v;
    }

    const int n = ds.n;
    const double* y = ds.y.data();
    double s = 0.0;

    if (P.is_const) {
        for (int i = 0; i < n; ++i) {
            double e = y[i] - P.cval;
            s += e * e;
        }
    } else {
        if ((int)stack.size() < P.max_sp * BLOCK) stack.resize((size_t)P.max_sp * BLOCK);
        double* const base = stack.data();
        const double* const Xc = ds.Xc.data();
        for (int start = 0; start < n; start += BLOCK) {
            const int len = std::min(BLOCK, n - start);
            int sp = 0;
#define COL(i) (Xc + (size_t)(i) * n + start)
// S op S
#define BINOP(EXPR)                                              \
    {                                                            \
        double* __restrict a = base + (size_t)(sp - 2) * BLOCK;  \
        const double* __restrict b = a + BLOCK;                  \
        for (int j = 0; j < len; ++j) a[j] = (EXPR);             \
        --sp;                                                    \
        break;                                                   \
    }
// S (in place) con constante
#define UNOP(EXPR)                                               \
    {                                                            \
        double* __restrict a = base + (size_t)(sp - 1) * BLOCK;  \
        const double c = in.c;                                   \
        (void)c;                                                 \
        for (int j = 0; j < len; ++j) a[j] = (EXPR);             \
        break;                                                   \
    }
// S (in place) con columna x
#define SVOP(EXPR)                                               \
    {                                                            \
        double* __restrict a = base + (size_t)(sp - 1) * BLOCK;  \
        const double* __restrict x = COL(in.idx);                \
        for (int j = 0; j < len; ++j) a[j] = (EXPR);             \
        break;                                                   \
    }
// push desde una columna x (y constante c)
#define PUSH1(EXPR)                                              \
    {                                                            \
        double* __restrict d = base + (size_t)sp * BLOCK;        \
        const double* __restrict x = COL(in.idx);                \
        const double c = in.c;                                   \
        (void)c;                                                 \
        for (int j = 0; j < len; ++j) d[j] = (EXPR);             \
        ++sp;                                                    \
        break;                                                   \
    }
// push desde dos columnas x, z
#define PUSH2(EXPR)                                              \
    {                                                            \
        double* __restrict d = base + (size_t)sp * BLOCK;        \
        const double* x = COL(in.idx);                           \
        const double* z = COL(in.idx2);                          \
        for (int j = 0; j < len; ++j) d[j] = (EXPR);             \
        ++sp;                                                    \
        break;                                                   \
    }
            for (const Instr& in : P.code) {
                switch (in.op) {
                    case O_ADD:   BINOP(a[j] + b[j])
                    case O_SUB:   BINOP(a[j] - b[j])
                    case O_MUL:   BINOP(a[j] * b[j])
                    case O_DIV:   BINOP(a[j] / safe_divisor(b[j]))
                    case O_SQRT:  UNOP(std::sqrt(a[j] > 0.0 ? a[j] : 0.0))
                    case O_ADDC:  UNOP(a[j] + c)
                    case O_SUBCR: UNOP(a[j] - c)
                    case O_SUBCL: UNOP(c - a[j])
                    case O_MULC:  UNOP(a[j] * c)
                    case O_DIVCR: UNOP(a[j] / c)
                    case O_DIVCL: UNOP(c / safe_divisor(a[j]))
                    case O_ADDV:  SVOP(a[j] + x[j])
                    case O_SUBSV: SVOP(a[j] - x[j])
                    case O_SUBVS: SVOP(x[j] - a[j])
                    case O_MULV:  SVOP(a[j] * x[j])
                    case O_DIVSV: SVOP(a[j] / safe_divisor(x[j]))
                    case O_DIVVS: SVOP(x[j] / safe_divisor(a[j]))
                    case O_ADDVV: PUSH2(x[j] + z[j])
                    case O_SUBVV: PUSH2(x[j] - z[j])
                    case O_MULVV: PUSH2(x[j] * z[j])
                    case O_DIVVV: PUSH2(x[j] / safe_divisor(z[j]))
                    case O_ADDVC: PUSH1(x[j] + c)
                    case O_SUBVC: PUSH1(x[j] - c)
                    case O_SUBCV: PUSH1(c - x[j])
                    case O_MULVC: PUSH1(x[j] * c)
                    case O_DIVVC: PUSH1(x[j] / c)
                    case O_DIVCV: PUSH1(c / safe_divisor(x[j]))
                    case O_SQRTV: PUSH1(std::sqrt(x[j] > 0.0 ? x[j] : 0.0))
                    case O_VAR:   PUSH1(x[j])
                }
            }
#undef COL
#undef BINOP
#undef UNOP
#undef SVOP
#undef PUSH1
#undef PUSH2
            const double* res = base;  // el resultado queda en la base de la pila
            for (int j = 0; j < len; ++j) {
                double e = y[start + j] - res[j];
                s += e * e;
            }
            if (!(s <= std::numeric_limits<double>::max())) {  // inf o NaN: ya no se recupera
                if (fc) fc->store(h1, h2, INF);
                return INF;
            }
            // s/n es monótona en s (misma división que el valor final), por lo
            // que s/n > bound implica MSE final > bound.
            if (s / n > bound) {
                ++CUTOFF_HITS;
                return INF;
            }
        }
    }
    double m = s / n;
    const double res = std::isfinite(m) ? m : INF;
    if (fc) fc->store(h1, h2, res);
    return res;
}

}  // namespace gp
