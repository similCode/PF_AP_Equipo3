// Datos: lectura del CSV y MSE de referencia.
#pragma once

#include <cmath>
#include <cstddef>
#include <cstdio>
#include <cstdlib>
#include <string>
#include <vector>
#include "tree.hpp"

namespace gp {

// ------------------------------------------------------- datos / fitness ----
struct Dataset {
    int n = 0;                // filas
    int d = 0;                // variables (columnas - 1)
    std::vector<double> X;    // n*d, por filas (evaluador de referencia)
    std::vector<double> Xc;   // d*n, por columnas (evaluador rápido)
    std::vector<double> y;    // n
};

// CSV numérico sin encabezado; la última columna es y.
inline bool load_csv(const std::string& path, Dataset& ds) {
    FILE* f = std::fopen(path.c_str(), "rb");
    if (!f) return false;
    std::fseek(f, 0, SEEK_END);
    long sz = std::ftell(f);
    std::fseek(f, 0, SEEK_SET);
    std::string buf((size_t)sz, '\0');
    size_t got = std::fread(&buf[0], 1, (size_t)sz, f);
    std::fclose(f);
    buf.resize(got);

    std::vector<double> vals;
    int cols = 0, cur = 0;
    const char* p = buf.c_str();
    const char* end = p + buf.size();
    auto end_line = [&]() -> bool {
        if (cur > 0) {
            if (cols == 0) cols = cur;
            else if (cur != cols) return false;
            cur = 0;
        }
        return true;
    };
    while (p < end) {
        while (p < end && (*p == ' ' || *p == '\t' || *p == '\r')) ++p;
        if (p >= end) break;
        if (*p == '\n') {
            if (!end_line()) return false;
            ++p;
            continue;
        }
        char* e;
        double v = std::strtod(p, &e);
        if (e == p) return false;
        vals.push_back(v);
        ++cur;
        p = e;
        while (p < end && (*p == ' ' || *p == '\t' || *p == '\r')) ++p;
        if (p < end && *p == ',') ++p;
    }
    if (!end_line()) return false;
    if (cols < 2) return false;

    ds.d = cols - 1;
    ds.n = (int)(vals.size() / (size_t)cols);
    ds.X.resize((size_t)ds.n * ds.d);
    ds.Xc.resize((size_t)ds.n * ds.d);
    ds.y.resize((size_t)ds.n);
    for (int i = 0; i < ds.n; ++i) {
        for (int j = 0; j < ds.d; ++j) {
            double v = vals[(size_t)i * cols + j];
            ds.X[(size_t)i * ds.d + j] = v;
            ds.Xc[(size_t)j * ds.n + i] = v;
        }
        ds.y[i] = vals[(size_t)i * cols + ds.d];
    }
    return true;
}

// MSE de referencia (recorrido recursivo fila a fila). Lento: se usa solo para
// validar el evaluador rápido. Si el resultado no es finito devuelve INF.
inline double mse_ref(const Node* root, const Dataset& ds) {
    double s = 0.0;
    const double* X = ds.X.data();
    const int d = ds.d;
    for (int i = 0; i < ds.n; ++i) {
        double e = ds.y[i] - eval(root, X + (size_t)i * d);
        s += e * e;
    }
    double m = s / ds.n;
    return std::isfinite(m) ? m : INF;
}

}  // namespace gp
