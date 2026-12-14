#include "fp16_dot4.h"

#include <cmath>
#include <cstdio>
#include <cstdlib>

static unsigned rng_state = 12345u;
static float frand() {
    rng_state = rng_state * 1664525u + 1013904223u;
    return ((float)((rng_state >> 8) & 0xFFFF) / 65535.0f) * 2.0f - 1.0f;
}

int main() {
    const int n = 16;
    half x[n * 128];
    half w0[n * 32], w1[n * 32], w2[n * 32], w3[n * 32];
    float y[n];
    float ref[n];

    for (int i = 0; i < n * 128; ++i)
        x[i] = (half)(frand() * 0.5f);
    for (int i = 0; i < n * 32; ++i) {
        w0[i] = (half)(frand() * 0.5f);
        w1[i] = (half)(frand() * 0.5f);
        w2[i] = (half)(frand() * 0.5f);
        w3[i] = (half)(frand() * 0.5f);
    }

    for (int t = 0; t < n; ++t) {
        double acc = 0.0;
        for (int j = 0; j < 128; ++j) {
            half w = (j < 32) ? w0[t * 32 + j]
                   : (j < 64) ? w1[t * 32 + (j - 32)]
                   : (j < 96) ? w2[t * 32 + (j - 64)]
                              : w3[t * 32 + (j - 96)];
            acc += (double)(float)x[t * 128 + j] * (double)(float)w;
        }
        ref[t] = (float)acc;
    }

    fp16_dot4(x, w0, w1, w2, w3, y, n);

    int bad = 0;
    float max_abs = 0.0f, max_rel = 0.0f;
    for (int t = 0; t < n; ++t) {
        float e = std::fabs(y[t] - ref[t]);
        float r = e / (std::fabs(ref[t]) + 1e-6f);
        max_abs = std::fmax(max_abs, e);
        max_rel = std::fmax(max_rel, r);
        if (r > 2e-5f && e > 1e-3f) {
            std::printf("FAIL t=%d got=%f ref=%f rel=%g\n", t, y[t], ref[t], r);
            ++bad;
        }
    }
    std::printf("fp16_dot4 n=%d max_abs=%g max_rel=%g bad=%d\n",
                n, max_abs, max_rel, bad);
    if (bad) {
        std::printf("CSIM FAILED\n");
        return 1;
    }
    std::printf("CSIM PASSED\n");
    return 0;
}
