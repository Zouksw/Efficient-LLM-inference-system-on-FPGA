#include "fp16_dot4.h"
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>

static uint16_t float_to_half(float f) {
    union {
        float f;
        uint32_t u;
    } v;
    v.f = f;
    uint32_t sign = (v.u >> 16) & 0x8000u;
    int32_t exp = (int32_t)((v.u >> 23) & 0xffu) - 127;
    uint32_t mant = v.u & 0x7fffffu;

    if (exp >= 16) return (uint16_t)(sign | 0x7c00u);
    if (exp <= -15) {
        if (exp < -24) return (uint16_t)sign;
        mant |= 0x800000u;
        int shift = -exp - 14;
        return (uint16_t)(sign | (mant >> (13 + shift)));
    }
    return (uint16_t)(sign | ((uint32_t)(exp + 15) << 10) | (mant >> 13));
}

static ap_uint<128> pack8(const float *v) {
    ap_uint<128> w = 0;
    for (int k = 0; k < 8; ++k) {
        w.range(k * 16 + 15, k * 16) = float_to_half(v[k]);
    }
    return w;
}

int main() {
    const int ROWS = 16;
    float xv[128];
    float wv[ROWS][128];
    ap_uint<128> xw[16];
    ap_uint<128> wp[4][ROWS * 4];
    float y[ROWS];

    for (int j = 0; j < 128; ++j) {
        xv[j] = (float)((rand() % 17) - 8) * 0.25f;
    }
    for (int r = 0; r < ROWS; ++r) {
        for (int j = 0; j < 128; ++j) {
            wv[r][j] = (float)((rand() % 17) - 8) * 0.25f;
        }
    }

    for (int b = 0; b < 16; ++b) {
        xw[b] = pack8(&xv[b * 8]);
    }
    for (int p = 0; p < 4; ++p) {
        for (int r = 0; r < ROWS; ++r) {
            for (int b = 0; b < 4; ++b) {
                wp[p][r * 4 + b] = pack8(&wv[r][p * 32 + b * 8]);
            }
        }
    }

    fp16_gemv4_128(xw, wp[0], wp[1], wp[2], wp[3], y, ROWS);

    double max_abs = 0.0, max_rel = 0.0;
    int bad = 0;
    for (int r = 0; r < ROWS; ++r) {
        double ref = 0.0;
        for (int j = 0; j < 128; ++j) {
            ref += (double)xv[j] * (double)wv[r][j];
        }
        double err = std::fabs((double)y[r] - ref);
        double rel = err / (std::fabs(ref) + 1e-9);
        if (err > max_abs) max_abs = err;
        if (rel > max_rel) max_rel = rel;
        if (err > 1e-3 || rel > 2e-5) {
            if (bad < 5) {
                std::printf("BAD row %d got %.9g ref %.9g abs %.3g rel %.3g\n",
                            r, y[r], ref, err, rel);
            }
            ++bad;
        }
    }
    std::printf("fp16_gemv4_128 rows=%d max_abs=%.9g max_rel=%.9g bad=%d\n",
                ROWS, max_abs, max_rel, bad);
    std::printf("%s\n", bad == 0 ? "CSIM PASSED" : "CSIM FAILED");
    return bad == 0 ? 0 : 1;
}
