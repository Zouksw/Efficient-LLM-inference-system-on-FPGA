#include "awq_macro_gemv4x.h"

#include <ap_int.h>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <random>
#include <vector>

static float half_to_float(uint16_t h) {
    uint32_t sign = (uint32_t)(h >> 15) & 1u;
    uint32_t exp = (uint32_t)(h >> 10) & 0x1fu;
    uint32_t frac = (uint32_t)h & 0x3ffu;
    uint32_t out;
    if (exp == 0) {
        if (frac == 0) {
            out = sign << 31;
        } else {
            int e = -14;
            while ((frac & 0x400u) == 0) {
                frac <<= 1;
                --e;
            }
            frac &= 0x3ffu;
            out = (sign << 31) | ((uint32_t)(e + 127) << 23) | (frac << 13);
        }
    } else if (exp == 31) {
        out = (sign << 31) | 0x7f800000u | (frac << 13);
    } else {
        out = (sign << 31) | ((exp + 112u) << 23) | (frac << 13);
    }
    float f;
    std::memcpy(&f, &out, sizeof(f));
    return f;
}

static void set_word(ap_uint<128> &beat, int w, uint32_t value) {
    beat.range(32 * w + 31, 32 * w) = value;
}

int main() {
    const int groups = 2;
    const int blocks = 8;
    const int blocks4 = (blocks + 3) / 4;
    const int port_beats = groups * blocks4 * 18;

    std::mt19937 rng(12345);
    std::uniform_int_distribution<int> qdist(0, 15);
    std::uniform_int_distribution<int> zdist(0, 15);
    std::uniform_int_distribution<int> xdist(-8, 8);
    const uint16_t scale_bits[3] = {0x3800, 0x3c00, 0x4000}; // 0.5, 1, 2

    int q[8][2][8][64];
    int z[8][2][8];
    uint16_t sc[8][2][8];
    float x[2 * 64];

    for (int i = 0; i < groups * 64; ++i) {
        x[i] = (float)xdist(rng) * 0.25f;
    }

    std::vector<ap_uint<128>> w[4];
    for (int p = 0; p < 4; ++p) {
        w[p].assign(port_beats, ap_uint<128>(0));
        for (int g = 0; g < groups; ++g) {
            for (int j = 0; j < blocks4; ++j) {
                const int b = 4 * j + p;
                const int base = (g * blocks4 + j) * 18;
                ap_uint<128> sbeat(0), zbeat(0);
                uint32_t zero_word = 0;
                for (int o = 0; o < 8; ++o) {
                    z[b][g][o] = zdist(rng);
                    sc[b][g][o] = scale_bits[o % 3];
                    sbeat.range(16 * o + 15, 16 * o) = sc[b][g][o];
                    zero_word |= (uint32_t)z[b][g][o] << (4 * o);
                }
                set_word(zbeat, 0, zero_word);
                w[p][base + 0] = sbeat;
                w[p][base + 1] = zbeat;
                for (int i = 0; i < 64; ++i) {
                    for (int o = 0; o < 8; ++o) {
                        q[b][g][o][i] = qdist(rng);
                    }
                }
                for (int beat = 0; beat < 16; ++beat) {
                    ap_uint<128> qbeat(0);
                    for (int word = 0; word < 4; ++word) {
                        const int i = beat * 4 + word;
                        uint32_t packed = 0;
                        for (int o = 0; o < 8; ++o) {
                            packed |= (uint32_t)(q[b][g][o][i] & 0xf) << (4 * o);
                        }
                        set_word(qbeat, word, packed);
                    }
                    w[p][base + 2 + beat] = qbeat;
                }
            }
        }
    }

    std::vector<float> y(blocks * 8, 0.0f);
    awq_macro_gemv4x(w[0].data(), w[1].data(), w[2].data(), w[3].data(),
                     x, y.data(), groups, blocks);

    double max_abs = 0.0;
    double max_rel = 0.0;
    int bad = 0;
    for (int b = 0; b < blocks; ++b) {
        for (int o = 0; o < 8; ++o) {
            double ref = 0.0;
            for (int g = 0; g < groups; ++g) {
                const double s = (double)half_to_float(sc[b][g][o]);
                for (int i = 0; i < 64; ++i) {
                    ref += (double)(q[b][g][o][i] - z[b][g][o]) *
                           (double)x[g * 64 + i] * s;
                }
            }
            const double got = (double)y[b * 8 + o];
            const double ae = std::fabs(got - ref);
            const double re = ae / (std::fabs(ref) + 1e-9);
            if (ae > max_abs) max_abs = ae;
            if (re > max_rel) max_rel = re;
            if (ae > 1e-3 && re > 2e-5) ++bad;
        }
    }

    std::printf("awq_macro_gemv4x blocks=%d groups=%d max_abs=%.9g max_rel=%.9g bad=%d\n",
                blocks, groups, max_abs, max_rel, bad);
    if (bad) {
        std::printf("CSIM FAILED\n");
        return 1;
    }
    std::printf("CSIM PASSED\n");
    return 0;
}
