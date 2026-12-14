// tb_matmul1.cpp — LlamaF matmul1 的独立 C 测试平台
// 黄金模型严格按 kernel 的浮点顺序：组内 int32 累加 -> (int32)psum * (xs[g]*ws[g]) -> 浮点累加。
#include <ap_int.h>
#include <hls_vector.h>

#include <cmath>
#include <cstdint>
#include <cstdio>

#define GS 256
#define NGROUPS 8
typedef hls::vector<int8_t, GS> int8_vec_t;
typedef hls::vector<float, NGROUPS> float_vec_t;

extern "C" void matmul1(float* xout, int8_t* x, int8_vec_t* w,
                        float_vec_t* scale, int d);

static const int MAX_D = 32003;
static int8_vec_t w[MAX_D * NGROUPS];
static float_vec_t scale[MAX_D + 1];
static int8_t x[2048];
static float got[MAX_D];
static float want[MAX_D];

static uint32_t rng_state = 0x20261128u;
static uint32_t rnd() {
    rng_state = rng_state * 1664525u + 1013904223u;
    return rng_state;
}
static int8_t rnd8() { return (int8_t)(rnd() >> 24); }

static int run_case(int d, bool edge, const char* name) {
    for (int k = 0; k < 2048; ++k) {
        x[k] = edge ? ((k & 1) ? 127 : -128) : rnd8();
    }
    for (int i = 0; i < d; ++i) {
        for (int g = 0; g < NGROUPS; ++g) {
            for (int k = 0; k < GS; ++k) {
                w[i * NGROUPS + g][k] =
                    edge ? (((i + g + k) & 1) ? 127 : -128) : rnd8();
            }
        }
    }
    for (int g = 0; g < NGROUPS; ++g) {
        scale[0][g] = 0.001f * (float)(g + 1);
    }
    for (int i = 0; i < d; ++i) {
        for (int g = 0; g < NGROUPS; ++g) {
            scale[i + 1][g] = 0.0005f * (float)((i * 3 + g) % 17 + 1);
        }
    }

    for (int i = 0; i < d; ++i) {
        float sum = 0.0f;
        for (int g = 0; g < NGROUPS; ++g) {
            int32_t psum = 0;
            for (int k = 0; k < GS; ++k) {
                psum += (int32_t)x[g * GS + k] * (int32_t)w[i * NGROUPS + g][k];
            }
            float fs = scale[0][g] * scale[i + 1][g];
            sum += (float)psum * fs;
        }
        want[i] = sum;
    }

    matmul1(got, x, w, scale, d);

    int fail = 0;
    float max_abs = 0.0f;
    float max_rel = 0.0f;
    for (int i = 0; i < d; ++i) {
        float diff = std::fabs(got[i] - want[i]);
        float rel = diff / (1.0f + std::fabs(want[i]));
        if (diff > max_abs) max_abs = diff;
        if (rel > max_rel) max_rel = rel;
        // 同一段 C++ 代码、同一浮点顺序，正常情况下应逐位一致；留一点余量给编译器差异。
        if (!(diff <= 1e-3f * (1.0f + std::fabs(want[i])))) {
            if (fail < 8) {
                std::printf("  FAIL row=%d got=%g want=%g diff=%g\n",
                            i, (double)got[i], (double)want[i], (double)diff);
            }
            ++fail;
        }
    }
    std::printf("matmul1 %-10s d=%-5d max_abs=%g max_rel=%g %s\n",
                name, d, (double)max_abs, (double)max_rel,
                fail ? "FAIL" : "PASS");
    return fail;
}

int main() {
    int fail = 0;
    fail += run_case(1, false, "small");
    fail += run_case(7, true, "edge");
    fail += run_case(64, false, "medium");
    fail += run_case(2048, false, "large");
    fail += run_case(32003, false, "full");
    if (fail) {
        std::printf("CSIM FAILED (%d mismatches)\n", fail);
        return 1;
    }
    std::printf("CSIM PASSED\n");
    return 0;
}
