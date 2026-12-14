#include "fp16_dot4.h"

#include <cmath>
#include <cstdio>

static unsigned rng_state = 987654321u;
static float frand() {
    rng_state = rng_state * 1664525u + 1013904223u;
    return ((float)((rng_state >> 8) & 0xFFFF) / 65535.0f) * 2.0f - 1.0f;
}

int main() {
    const int rows = 16;
    half x[128];
    half w0[rows * 32], w1[rows * 32], w2[rows * 32], w3[rows * 32];
    float y[rows];
    float ref[rows];

    for (int i = 0; i < 128; ++i)
        x[i] = (half)(frand() * 0.5f);
    for (int i = 0; i < rows * 32; ++i) {
        w0[i] = (half)(frand() * 0.5f);
        w1[i] = (half)(frand() * 0.5f);
        w2[i] = (half)(frand() * 0.5f);
        w3[i] = (half)(frand() * 0.5f);
    }

    for (int r = 0; r < rows; ++r) {
        double acc = 0.0;
        for (int j = 0; j < 128; ++j) {
            half w = (j < 32) ? w0[r * 32 + j]
                   : (j < 64) ? w1[r * 32 + (j - 32)]
                   : (j < 96) ? w2[r * 32 + (j - 64)]
                              : w3[r * 32 + (j - 96)];
            acc += (double)(float)x[j] * (double)(float)w;
        }
        ref[r] = (float)acc;
    }

    fp16_gemv4(x, w0, w1, w2, w3, y, rows);

    int bad = 0;
    float max_abs = 0.0f, max_rel = 0.0f;
    for (int r = 0; r < rows; ++r) {
        float e = std::fabs(y[r] - ref[r]);
        float rel = e / (std::fabs(ref[r]) + 1e-6f);
        max_abs = std::fmax(max_abs, e);
        max_rel = std::fmax(max_rel, rel);
        if (rel > 2e-5f && e > 1e-3f) {
            std::printf("FAIL r=%d got=%f ref=%f rel=%g\n", r, y[r], ref[r], rel);
            ++bad;
        }
    }
    std::printf("fp16_gemv4 rows=%d max_abs=%g max_rel=%g bad=%d\n",
                rows, max_abs, max_rel, bad);
    if (bad) {
        std::printf("CSIM FAILED\n");
        return 1;
    }
    std::printf("CSIM PASSED\n");
    return 0;
}
