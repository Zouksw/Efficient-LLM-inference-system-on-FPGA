// P2-v2 HLS testbench: 4 weight ports, one contiguous row group per port.
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>

#include "gemm_tiled_q2k.h"
#include "gemv_k.hpp"

extern "C" int gemm_tiled_q2k_hls_v2(int m, int k, int t, int tile_t,
                                     const uint8_t *w0,
                                     const uint8_t *w1,
                                     const uint8_t *w2,
                                     const uint8_t *w3,
                                     const float *xd,
                                     const int8_t *xqs,
                                     const int16_t *xbs,
                                     float *y);

static uint32_t g_rng = 0x12345678u;

static uint32_t rnd_u32() {
    g_rng = g_rng * 1664525u + 1013904223u;
    return g_rng;
}

static float rnd_f32() {
    return ((float)(int32_t)(rnd_u32() & 0xffffu) - 32768.0f) / 32768.0f;
}

static uint16_t rnd_f16() {
    const uint16_t sign = (uint16_t)((rnd_u32() & 1u) << 15);
    const uint16_t exp = (uint16_t)(1u + (rnd_u32() % 30u));
    const uint16_t man = (uint16_t)(rnd_u32() & 0x3ffu);
    return (uint16_t)(sign | (exp << 10) | man);
}

static void fill_q2k_weights(uint8_t *w, int m, int k) {
    const int nb = k / 256;
    for (int row = 0; row < m; ++row) {
        for (int b = 0; b < nb; ++b) {
            uint8_t *blk = w + (size_t)(row * nb + b) * 84u;
            for (int g = 0; g < 16; ++g) {
                const uint8_t sc = (uint8_t)(rnd_u32() & 0x0fu);
                const uint8_t mn = (uint8_t)(rnd_u32() & 0x0fu);
                blk[g] = (uint8_t)(sc | (mn << 4));
            }
            for (int j = 0; j < 64; ++j) {
                blk[16 + j] = (uint8_t)(rnd_u32() & 0xffu);
            }
            const uint16_t d = rnd_f16();
            const uint16_t dmin = rnd_f16();
            memcpy(blk + 80, &d, 2);
            memcpy(blk + 82, &dmin, 2);
        }
    }
}

static int check_case(int m, int k, int t, int tile_t) {
    const int nb = k / 256;
    const int rows_p = (m + 3) / 4;

    std::vector<uint8_t> w_pad((size_t)4 * rows_p * nb * 84u, 0);
    std::vector<float> x((size_t)t * k);
    std::vector<float> y_ref((size_t)m * t);
    std::vector<float> y_hw((size_t)m * t);

    fill_q2k_weights(w_pad.data(), m, k);
    for (size_t i = 0; i < x.size(); ++i) {
        x[i] = rnd_f32();
    }

    gemv_k_gemm_q2k_tiled(m, k, t, w_pad.data(), x.data(), y_ref.data(), tile_t);

    std::vector<gemv_k_q8k> q((size_t)t * nb);
    for (int j = 0; j < t; ++j) {
        gemv_k_quantize_row_q8k(x.data() + (size_t)j * k, q.data() + (size_t)j * nb, k);
    }

    std::vector<float> xd((size_t)t * nb);
    std::vector<int8_t> xqs((size_t)t * nb * 256);
    std::vector<int16_t> xbs((size_t)t * nb * 16);
    for (int j = 0; j < t; ++j) {
        for (int b = 0; b < nb; ++b) {
            const int at = j * nb + b;
            const gemv_k_q8k &src = q[(size_t)at];
            xd[at] = src.d;
            memcpy(xqs.data() + (size_t)at * 256, src.qs, 256);
            memcpy(xbs.data() + (size_t)at * 16, src.bsums, 32);
        }
    }

    const uint8_t *w0 = w_pad.data();
    const uint8_t *w1 = w0 + (size_t)rows_p * nb * 84u;
    const uint8_t *w2 = w1 + (size_t)rows_p * nb * 84u;
    const uint8_t *w3 = w2 + (size_t)rows_p * nb * 84u;

    const int rc_hw = gemm_tiled_q2k_hls_v2(
        m, k, t, tile_t, w0, w1, w2, w3,
        xd.data(), xqs.data(), xbs.data(), y_hw.data());

    int fail = 0;
    if (rc_hw != 0) {
        std::printf("case m=%d k=%d t=%d tile=%d: DUT rc=%d\n",
                    m, k, t, tile_t, rc_hw);
        fail = 1;
    } else {
        for (int i = 0; i < m * t; ++i) {
            if (memcmp(&y_ref[(size_t)i], &y_hw[(size_t)i], sizeof(float)) != 0) {
                std::printf("case m=%d k=%d t=%d tile=%d: idx=%d ref=%.9g hw=%.9g\n",
                            m, k, t, tile_t, i, y_ref[(size_t)i], y_hw[(size_t)i]);
                fail = 1;
                break;
            }
        }
    }
    return fail;
}

int main() {
    const int cases[][4] = {
        {4, 256, 8, 8},
        {2, 512, 17, 8},
        {3, 1024, 33, 16},
        {1, 12288, 1, 1},
        {8, 256, 8, 8},
    };
    const int ncases = (int)(sizeof(cases) / sizeof(cases[0]));

    int failures = 0;
    for (int i = 0; i < ncases; ++i) {
        failures += check_case(cases[i][0], cases[i][1], cases[i][2], cases[i][3]);
    }

    std::vector<uint8_t> dummy_w(4u * 84u, 0);
    std::vector<float> dummy_xd(1, 1.0f);
    std::vector<int8_t> dummy_xqs(256, 0);
    std::vector<int16_t> dummy_xbs(16, 0);
    std::vector<float> dummy_y(1, 0.0f);
    const int inv[][4] = {
        {0, 256, 1, 1},
        {1, 0, 1, 1},
        {1, 256, 0, 1},
        {1, 256, 1, 0},
        {1, 256, 1, 33},
        {1, 257, 1, 1},
    };
    for (int i = 0; i < 6; ++i) {
        const int rc = gemm_tiled_q2k_hls_v2(
            inv[i][0], inv[i][1], inv[i][2], inv[i][3],
            dummy_w.data(), dummy_w.data(), dummy_w.data(), dummy_w.data(),
            dummy_xd.data(), dummy_xqs.data(), dummy_xbs.data(), dummy_y.data());
        if (rc != -1) {
            std::printf("invalid case %d: rc=%d, expected -1\n", i, rc);
            ++failures;
        }
    }

    std::printf("HLS_TILED_Q2K_V2 cases=%d failures=%d\n", ncases, failures);
    if (failures == 0) {
        std::printf("HLS_TILED_Q2K_V2 PASSED\n");
        return 0;
    }
    return 1;
}
