#include "awq_macro_gemv.h"

#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <random>
#include <vector>

static inline float fp16_to_float(uint16_t h) {
    uint32_t sign = (uint32_t)(h & 0x8000u) << 16;
    uint32_t exp = (h >> 10) & 0x1Fu;
    uint32_t mant = h & 0x3FFu;
    uint32_t bits;
    if (exp == 0) {
        if (mant == 0) {
            bits = sign;
        } else {
            exp = 127 - 15 + 1;
            while ((mant & 0x400u) == 0) {
                mant <<= 1;
                --exp;
            }
            mant &= 0x3FFu;
            bits = sign | (exp << 23) | (mant << 13);
        }
    } else if (exp == 31) {
        bits = sign | 0x7F800000u | (mant << 13);
    } else {
        bits = sign | ((exp + 112u) << 23) | (mant << 13);
    }
    union {
        uint32_t u;
        float f;
    } v;
    v.u = bits;
    return v.f;
}

static uint32_t pack_nibbles(const uint8_t v[8]) {
    uint32_t w = 0;
    for (int o = 0; o < 8; ++o) {
        w |= (uint32_t)(v[o] & 0xFu) << (4 * o);
    }
    return w;
}

static void pack_macro(std::vector<uint32_t> &buf, const uint8_t q[8][AWQ_GS],
                       const uint16_t sbits[8], const uint8_t z[8]) {
    for (int w = 0; w < 4; ++w) {
        buf.push_back((uint32_t)sbits[2 * w] |
                      ((uint32_t)sbits[2 * w + 1] << 16));
    }
    buf.push_back(pack_nibbles(z));
    buf.push_back(0);
    buf.push_back(0);
    buf.push_back(0);
    for (int t = 0; t < AWQ_GS / 4; ++t) {
        for (int w = 0; w < 4; ++w) {
            uint8_t col[8];
            for (int o = 0; o < 8; ++o) {
                col[o] = q[o][t * 4 + w];
            }
            buf.push_back(pack_nibbles(col));
        }
    }
}

static bool run_case(const char *name, int out_features, int in_features,
                     uint32_t seed) {
    const int out_blocks = out_features / 8;
    const int groups = in_features / AWQ_GS;
    const int num_macros = out_blocks * groups;

    std::mt19937 rng(seed);
    std::uniform_int_distribution<int> nib(0, 15);
    std::uniform_int_distribution<int> half_exp(1, 30);
    std::uniform_int_distribution<int> half_mant(0, 1023);

    std::vector<uint32_t> packed;
    packed.reserve((size_t)num_macros * AWQ_MACRO_WORDS);
    std::vector<float> x((size_t)in_features);
    std::vector<float> y((size_t)out_features, 0.0f);
    std::vector<float> ref((size_t)out_features, 0.0f);

    std::vector<uint8_t> q((size_t)num_macros * 8 * AWQ_GS);
    std::vector<uint16_t> sbits((size_t)num_macros * 8);
    std::vector<uint8_t> z((size_t)num_macros * 8);

    for (int m = 0; m < num_macros; ++m) {
        uint8_t qm[8][AWQ_GS];
        uint16_t sm[8];
        uint8_t zm[8];
        for (int o = 0; o < 8; ++o) {
            zm[o] = (uint8_t)nib(rng);
            sm[o] = (uint16_t)((half_exp(rng) << 10) | half_mant(rng));
            for (int i = 0; i < AWQ_GS; ++i) {
                qm[o][i] = (uint8_t)nib(rng);
            }
        }
        for (int o = 0; o < 8; ++o) {
            for (int i = 0; i < AWQ_GS; ++i) {
                q[(size_t)m * 8 * AWQ_GS + o * AWQ_GS + i] = qm[o][i];
            }
            sbits[(size_t)m * 8 + o] = sm[o];
            z[(size_t)m * 8 + o] = zm[o];
        }
        pack_macro(packed, qm, sm, zm);
    }

    std::uniform_real_distribution<float> xr(-1.0f, 1.0f);
    for (int i = 0; i < in_features; ++i) {
        x[i] = xr(rng);
    }

    // Reference: exact paper formula, (q - zero) * (x * scale), summed in
    // increasing input order.  Use double for the reference accumulation.
    for (int g = 0; g < groups; ++g) {
        for (int ob = 0; ob < out_blocks; ++ob) {
            int m = g * out_blocks + ob;
            for (int o = 0; o < 8; ++o) {
                double sum = 0.0;
                float sc = fp16_to_float(sbits[(size_t)m * 8 + o]);
                int zz = (int)z[(size_t)m * 8 + o];
                for (int i = 0; i < AWQ_GS; ++i) {
                    int qq = (int)q[(size_t)m * 8 * AWQ_GS + o * AWQ_GS + i];
                    sum += (double)(qq - zz) * ((double)x[g * AWQ_GS + i] * sc);
                }
                ref[(size_t)ob * 8 + o] = (float)sum;
            }
        }
    }

    awq_macro_gemv(packed.data(), num_macros, out_features, x.data(), y.data());

    double max_abs = 0.0;
    double max_rel = 0.0;
    int bad = 0;
    for (int o = 0; o < out_features; ++o) {
        double d = std::fabs((double)y[o] - (double)ref[o]);
        double r = d / std::max(1.0, std::fabs((double)ref[o]));
        max_abs = std::max(max_abs, d);
        max_rel = std::max(max_rel, r);
        if (d > 2e-3 * std::max(1.0, std::fabs((double)ref[o]))) {
            ++bad;
        }
    }
    bool ok = (bad == 0);
    std::printf("%-28s out=%4d in=%4d macros=%5d max_abs=%.6g "
                "max_rel=%.6g bad=%d %s\n",
                name, out_features, in_features, num_macros, max_abs, max_rel,
                bad, ok ? "PASS" : "FAIL");
    return ok;
}

int main() {
    bool ok = true;
    ok &= run_case("one macro (tail)", 8, 64, 1);
    ok &= run_case("3 blocks (tail)", 24, 128, 2);
    ok &= run_case("q_proj 896x896", 896, 896, 3);
    ok &= run_case("mlp gate 4864x896", 4864, 896, 4);
    if (ok) {
        std::printf("CSIM PASSED\n");
    } else {
        std::printf("CSIM FAILED\n");
    }
    return ok ? 0 : 1;
}
