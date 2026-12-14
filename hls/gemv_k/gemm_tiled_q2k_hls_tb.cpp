#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>

#include "gemm_tiled_q2k.h"
#include "gemv_k.hpp"

extern "C" int gemm_tiled_q2k_hls(int m, int k, int t, int tile_t,
                                  const uint8_t *w,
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
            std::memcpy(blk + 80, &d, 2);
            std::memcpy(blk + 82, &dmin, 2);
        }
    }
}

static int check_case(int m, int k, int t, int tile_t) {
    const int nb = k / 256;
    std::vector<uint8_t> w((size_t)m * nb * 84u);
    std::vector<float> x((size_t)t * k);
    std::vector<float> y_ref((size_t)m * t);
    std::vector<float> y_hw((size_t)m * t);

    fill_q2k_weights(w.data(), m, k);
    for (size_t i = 0; i < x.size(); ++i) {
        x[i] = rnd_f32();
    }

    const int rc_ref = gemv_k_gemm_q2k_tiled(
        m, k, t, w.data(), x.data(), y_ref.data(), tile_t);

    std::vector<gemv_k_q8k> q((size_t)t * nb);
    for (int j = 0; j < t; ++j) {
        gemv_k_quantize_row_q8k(x.data() + (size_t)j * k,
                                q.data() + (size_t)j * nb, k);
    }

    std::vector<float> xd((size_t)t * nb);
    std::vector<int8_t> xqs((size_t)t * nb * 256);
    std::vector<int16_t> xbs((size_t)t * nb * 16);
    for (int j = 0; j < t; ++j) {
        for (int b = 0; b < nb; ++b) {
            const gemv_k_q8k &src = q[(size_t)j * nb + b];
            const size_t at = (size_t)j * nb + b;
            xd[at] = src.d;
            std::memcpy(xqs.data() + at * 256, src.qs, 256);
            std::memcpy(xbs.data() + at * 16, src.bsums, 32);
        }
    }

    const int rc_hw = gemm_tiled_q2k_hls(
        m, k, t, tile_t, w.data(), xd.data(), xqs.data(), xbs.data(),
        y_hw.data());

    int bad = 0;
    if (rc_ref != 0 || rc_hw != 0) {
        std::printf("case m=%d k=%d t=%d tile=%d rc_ref=%d rc_hw=%d\n",
                    m, k, t, tile_t, rc_ref, rc_hw);
        bad = 1;
    } else {
        for (size_t i = 0; i < y_ref.size(); ++i) {
            if (std::memcmp(&y_ref[i], &y_hw[i], sizeof(float)) != 0) {
                std::printf("case m=%d k=%d t=%d tile=%d index=%zu ref=%a hw=%a\n",
                            m, k, t, tile_t, i, (double)y_ref[i], (double)y_hw[i]);
                bad = 1;
                break;
            }
        }
    }
    return bad;
}

int main() {
    int failures = 0;

    const int cases[][4] = {
        {4, 256, 8, 8},
        {2, 512, 17, 8},
        {3, 1024, 33, 16},
        {1, 12288, 1, 1},
    };
    const int ncase = (int)(sizeof(cases) / sizeof(cases[0]));

    for (int i = 0; i < ncase; ++i) {
        failures += check_case(cases[i][0], cases[i][1], cases[i][2], cases[i][3]);
    }

    std::vector<uint8_t> dummy_w(84);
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
        {1, 256, 1, 1},
    };
    for (int i = 0; i < 6; ++i) {
        const int rc = gemm_tiled_q2k_hls(
            inv[i][0], inv[i][1], inv[i][2], inv[i][3],
            dummy_w.data(), dummy_xd.data(), dummy_xqs.data(),
            dummy_xbs.data(), dummy_y.data());
        if (rc != -1) {
            std::printf("invalid case %d returned %d\n", i, rc);
            ++failures;
        }
    }

    std::printf("HLS_TILED_Q2K cases=%d failures=%d\n", ncase, failures);
    if (failures == 0) {
        std::printf("HLS_TILED_Q2K PASSED\n");
        return 0;
    }
    return 1;
}
