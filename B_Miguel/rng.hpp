// Generador de números aleatorios con semilla.
#pragma once

#include <cstdint>

namespace gp {

// ------------------------------------------------------------------ RNG ----
// xoshiro256** (rápido, buena calidad), semilla con splitmix64.
struct Rng {
    uint64_t s[4];
    explicit Rng(uint64_t seed = 1) {
        for (auto& w : s) {
            seed += 0x9E3779B97F4A7C15ULL;
            uint64_t z = seed;
            z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ULL;
            z = (z ^ (z >> 27)) * 0x94D049BB133111EBULL;
            w = z ^ (z >> 31);
        }
    }
    static uint64_t rotl(uint64_t x, int k) { return (x << k) | (x >> (64 - k)); }
    uint64_t next() {
        const uint64_t r = rotl(s[1] * 5, 7) * 9;
        const uint64_t t = s[1] << 17;
        s[2] ^= s[0]; s[3] ^= s[1]; s[1] ^= s[2]; s[0] ^= s[3];
        s[2] ^= t;
        s[3] = rotl(s[3], 45);
        return r;
    }
    double uniform() { return (next() >> 11) * (1.0 / 9007199254740992.0); }  // [0,1)
    double range(double lo, double hi) { return lo + (hi - lo) * uniform(); }
    uint32_t below(uint32_t n) {  // entero en [0, n)
        return (uint32_t)(((next() >> 32) * (uint64_t)n) >> 32);
    }
};

}  // namespace gp
