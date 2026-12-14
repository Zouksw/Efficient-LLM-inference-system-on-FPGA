/* gemm_tiled_q2k_tb.cpp —— P2 Q2_K tiled GEMM 黄金模型的主机对拍
 *
 * 参考实现是 v5 的单行 GEMV：gemv_k_gemv_f32(GEMV_K_Q2_K, ...)。
 * 对每个 token 行分别算参考值，再按 y[i*T + t] 重排；要求逐位相同。
 */
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <vector>

#include "gemm_tiled_q2k.h"
#include "gemv_k.hpp"
#include "gemv_k_abi.h"

static uint32_t g_seed = 0x20261208u;

static uint32_t rnd() {
    g_seed = g_seed * 1664525u + 1013904223u;
    return g_seed;
}

/* 正常的 fp16：指数 1..30，不产生 NaN/Inf/次正规数，保证结果可逐位比较。 */
static uint16_t rnd_f16() {
    return (uint16_t) ((rnd() & 0x83FFu) | (((rnd() >> 11) % 30u + 1u) << 10));
}

static int g_cases = 0;
static int g_failures = 0;

static void fill_q2k(std::vector<uint8_t> & w, int blocks) {
    for (size_t i = 0; i < w.size(); ++i) {
        w[i] = (uint8_t) rnd();
    }
    for (int b = 0; b < blocks; ++b) {
        uint8_t * p = w.data() + (size_t) b * 84;
        const uint16_t d = rnd_f16();
        const uint16_t dmin = rnd_f16();
        p[80] = (uint8_t) d;
        p[81] = (uint8_t) (d >> 8);
        p[82] = (uint8_t) dmin;
        p[83] = (uint8_t) (dmin >> 8);
    }
}

static int run_case(int m, int k, int t, int tile_t) {
    ++g_cases;
    const int nb = k / GEMV_K_QK;

    std::vector<uint8_t> w((size_t) m * (size_t) nb * 84);
    fill_q2k(w, m * nb);

    std::vector<float> x((size_t) t * (size_t) k);
    for (int j = 0; j < t; ++j) {
        for (int i = 0; i < k; ++i) {
            float v = ((int) (rnd() >> 8) / 8388608.0f - 1.0f);
            if (i % 7 == 0) v *= 0.01f;
            x[(size_t) j * (size_t) k + (size_t) i] = v;
        }
    }

    std::vector<float> y((size_t) m * (size_t) t, 0.0f);
    std::vector<float> ref((size_t) m * (size_t) t, 0.0f);
    std::vector<float> col((size_t) m, 0.0f);

    const int rc = gemv_k_gemm_q2k_tiled(m, k, t, w.data(), x.data(), y.data(), tile_t);
    if (rc != 0) {
        std::printf("FAIL m=%d k=%d t=%d tile=%d rc=%d\n", m, k, t, tile_t, rc);
        ++g_failures;
        return 1;
    }

    for (int j = 0; j < t; ++j) {
        gemv_k_gemv_f32(GEMV_K_Q2_K, m, k, w.data(),
                        x.data() + (size_t) j * (size_t) k, col.data());
        for (int i = 0; i < m; ++i) {
            ref[(size_t) i * (size_t) t + (size_t) j] = col[(size_t) i];
        }
    }

    for (int i = 0; i < m; ++i) {
        for (int j = 0; j < t; ++j) {
            const float a = y[(size_t) i * (size_t) t + (size_t) j];
            const float b = ref[(size_t) i * (size_t) t + (size_t) j];
            if (std::memcmp(&a, &b, sizeof(float)) != 0) {
                uint32_t ua = 0;
                uint32_t ub = 0;
                std::memcpy(&ua, &a, sizeof(ua));
                std::memcpy(&ub, &b, sizeof(ub));
                std::printf("FAIL m=%d k=%d t=%d tile=%d i=%d j=%d "
                            "y=%.9g (0x%08x) ref=%.9g (0x%08x)\n",
                            m, k, t, tile_t, i, j, a, ua, b, ub);
                ++g_failures;
                return 1;
            }
        }
    }
    return 0;
}

static void expect_invalid(const char * label, int rc) {
    ++g_cases;
    if (rc != -1) {
        std::printf("FAIL invalid case '%s': rc=%d (expected -1)\n", label, rc);
        ++g_failures;
    }
}

int main() {
    const int ms[] = { 1, 8, 16 };
    const int ks[] = { 256, 1024, 12288 };
    const int ts[] = { 1, 8, 17, 33 };
    const int tiles[] = { 1, 8, 16, 32 };

    for (int mi = 0; mi < (int) (sizeof(ms) / sizeof(ms[0])); ++mi) {
        for (int ki = 0; ki < (int) (sizeof(ks) / sizeof(ks[0])); ++ki) {
            for (int ti = 0; ti < (int) (sizeof(ts) / sizeof(ts[0])); ++ti) {
                for (int gi = 0; gi < (int) (sizeof(tiles) / sizeof(tiles[0])); ++gi) {
                    run_case(ms[mi], ks[ki], ts[ti], tiles[gi]);
                }
            }
        }
    }

    uint8_t w[84] = { 0 };
    float x[GEMV_K_MAX_K] = { 0 };
    float y[16] = { 0 };

    expect_invalid("null w", gemv_k_gemm_q2k_tiled(1, 256, 1, NULL, x, y, 8));
    expect_invalid("null x", gemv_k_gemm_q2k_tiled(1, 256, 1, w, NULL, y, 8));
    expect_invalid("null y", gemv_k_gemm_q2k_tiled(1, 256, 1, w, x, NULL, 8));
    expect_invalid("m=0", gemv_k_gemm_q2k_tiled(0, 256, 1, w, x, y, 8));
    expect_invalid("k=0", gemv_k_gemm_q2k_tiled(1, 0, 1, w, x, y, 8));
    expect_invalid("t=0", gemv_k_gemm_q2k_tiled(1, 256, 0, w, x, y, 8));
    expect_invalid("k%256!=0", gemv_k_gemm_q2k_tiled(1, 255, 1, w, x, y, 8));
    expect_invalid("k>max", gemv_k_gemm_q2k_tiled(1, GEMV_K_MAX_K + 256, 1, w, x, y, 8));
    expect_invalid("tile=0", gemv_k_gemm_q2k_tiled(1, 256, 1, w, x, y, 0));
    expect_invalid("tile>max", gemv_k_gemm_q2k_tiled(1, 256, 1, w, x, y, GEMV_K_TILE_MAX + 1));

    std::printf("GEMM_TILED_Q2K cases=%d failures=%d\n", g_cases, g_failures);
    if (g_failures != 0) {
        return 1;
    }
    std::printf("GEMM_TILED_Q2K PASSED\n");
    return 0;
}
