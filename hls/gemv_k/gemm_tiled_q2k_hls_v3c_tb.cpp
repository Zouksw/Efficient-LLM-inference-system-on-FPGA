#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>

#include <ap_int.h>

#include "gemm_tiled_q2k.h"
#include "gemv_k.hpp"

typedef ap_uint<128> q2k_w128_t;
typedef ap_uint<512> q2k_xq_t;
typedef ap_uint<64> q2k_xb_t;

extern "C" int gemm_tiled_q2k_hls_v3c(int m, int k, int t, int tile_t,
                                      const q2k_w128_t *w0,
                                      const q2k_w128_t *w1,
                                      const q2k_w128_t *w2,
                                      const q2k_w128_t *w3,
                                      const q2k_xq_t *xq0,
                                      const q2k_xq_t *xq1,
                                      const q2k_xq_t *xq2,
                                      const q2k_xq_t *xq3,
                                      const q2k_xb_t *xb0,
                                      const q2k_xb_t *xb1,
                                      const q2k_xb_t *xb2,
                                      const q2k_xb_t *xb3,
                                      const float *xd0,
                                      const float *xd1,
                                      const float *xd2,
                                      const float *xd3,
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

// Pack four 84-byte Q2_K blocks into 21 128-bit words (336 bytes).
static void pack_row(const uint8_t *src, int ng, q2k_w128_t *dst) {
    for (int g = 0; g < ng; ++g) {
        const uint8_t *blk = src + (size_t)g * 336u;
        for (int wi = 0; wi < 21; ++wi) {
            q2k_w128_t word = 0;
            for (int by = 0; by < 16; ++by) {
                word.range(by * 8 + 7, by * 8) = blk[wi * 16 + by];
            }
            dst[g * 21 + wi] = word;
        }
    }
}

static int check_case(int m, int k, int t, int tile_t) {
    const int nb = k / 256;
    const int ng = nb / 4;
    const int rows_p = (m + 3) / 4;

    std::vector<uint8_t> w((size_t)m * nb * 84u);
    std::vector<float> x((size_t)t * k);
    std::vector<float> y_ref((size_t)m * t);
    std::vector<float> y_hw((size_t)m * t);

    fill_q2k_weights(w.data(), m, k);
    for (size_t i = 0; i < x.size(); ++i) {
        x[i] = rnd_f32();
    }

    if (gemv_k_gemm_q2k_tiled(m, k, t, w.data(), x.data(), y_ref.data(), tile_t) != 0) {
        std::printf("host ref failed: m=%d k=%d t=%d tile=%d\n", m, k, t, tile_t);
        return 1;
    }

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
            std::memcpy(xqs.data() + (size_t)at * 256, src.qs, 256);
            std::memcpy(xbs.data() + (size_t)at * 16, src.bsums, 32);
        }
    }

    // v3b packing: 64 int8 per 512-bit word, 4 int16 per 64-bit word.
    std::vector<q2k_xq_t> xq_p((size_t)t * nb * 4);
    std::vector<q2k_xb_t> xb_p((size_t)t * nb * 4);
    for (int j = 0; j < t; ++j) {
        for (int b = 0; b < nb; ++b) {
            const int at = j * nb + b;
            for (int g = 0; g < 4; ++g) {
                q2k_xq_t xw = 0;
                for (int l = 0; l < 64; ++l) {
                    xw.range(l * 8 + 7, l * 8) =
                        (uint8_t)xqs[(size_t)at * 256 + g * 64 + l];
                }
                xq_p[(size_t)at * 4 + g] = xw;

                q2k_xb_t bw = 0;
                for (int sg = 0; sg < 4; ++sg) {
                    bw.range(sg * 16 + 15, sg * 16) =
                        (uint16_t)xbs[(size_t)at * 16 + g * 4 + sg];
                }
                xb_p[(size_t)at * 4 + g] = bw;
            }
        }
    }

    std::vector<q2k_w128_t> w_pack((size_t)4 * rows_p * ng * 21);
    for (int i = 0; i < m; ++i) {
        pack_row(w.data() + (size_t)i * nb * 84, ng,
                 w_pack.data() + (size_t)i * ng * 21);
    }

    const q2k_w128_t *w0 = w_pack.data();
    const q2k_w128_t *w1 = w0 + (size_t)rows_p * ng * 21;
    const q2k_w128_t *w2 = w1 + (size_t)rows_p * ng * 21;
    const q2k_w128_t *w3 = w2 + (size_t)rows_p * ng * 21;

    const int rc_hw = gemm_tiled_q2k_hls_v3c(
        m, k, t, tile_t, w0, w1, w2, w3,
        xq_p.data(), xq_p.data(), xq_p.data(), xq_p.data(),
        xb_p.data(), xb_p.data(), xb_p.data(), xb_p.data(),
        xd.data(), xd.data(), xd.data(), xd.data(),
        y_hw.data());

    int failures = 0;
    if (rc_hw != 0) {
        std::printf("DUT failed: m=%d k=%d t=%d tile=%d rc=%d\n", m, k, t, tile_t, rc_hw);
        ++failures;
    } else {
        for (size_t i = 0; i < y_ref.size(); ++i) {
            if (std::memcmp(&y_ref[i], &y_hw[i], sizeof(float)) != 0) {
                if (failures < 4) {
                    std::printf("mismatch i=%zu ref=%a hw=%a\n", i, y_ref[i], y_hw[i]);
                }
                ++failures;
            }
        }
    }
    return failures;
}

int main() {
    struct Case {
        int m, k, t, tile_t;
    };
    const Case cases[] = {
        {4, 1024, 8, 8},
        {2, 1024, 17, 8},
        {3, 4096, 33, 16},
        {1, 12288, 1, 1},
        {8, 1024, 8, 8},
    };

    int failures = 0;
    for (const Case &c : cases) {
        failures += check_case(c.m, c.k, c.t, c.tile_t);
    }

    std::vector<q2k_w128_t> dummy_w(21, 0);
    std::vector<q2k_xq_t> dummy_xq(4, 0);
    std::vector<q2k_xb_t> dummy_xb(4, 0);
    std::vector<float> dummy_xd(1, 1.0f);
    std::vector<float> dummy_y(1, 0.0f);

    const Case inv[] = {
        {0, 1024, 1, 1},
        {1, 0, 1, 1},
        {1, 1024, 0, 1},
        {1, 1024, 1, 0},
        {1, 1024, 1, 33},
        {1, 1024 + 1, 1, 1},
    };
    for (int i = 0; i < 6; ++i) {
        const int rc = gemm_tiled_q2k_hls_v3c(
            inv[i].m, inv[i].k, inv[i].t, inv[i].tile_t,
            dummy_w.data(), dummy_w.data(), dummy_w.data(), dummy_w.data(),
            dummy_xq.data(), dummy_xq.data(), dummy_xq.data(), dummy_xq.data(),
            dummy_xb.data(), dummy_xb.data(), dummy_xb.data(), dummy_xb.data(),
            dummy_xd.data(), dummy_xd.data(), dummy_xd.data(), dummy_xd.data(),
            dummy_y.data());
        if (rc != -1) {
            std::printf("invalid case %d returned %d, expected -1\n", i, rc);
            ++failures;
        }
    }

    std::printf("HLS_TILED_Q2K_V3C cases=%d failures=%d\n",
                (int)(sizeof(cases) / sizeof(cases[0])), failures);
    if (failures == 0) {
        std::printf("HLS_TILED_Q2K_V3C PASSED\n");
        return 0;
    }
    return 1;
}
