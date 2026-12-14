/* gemm_tiled_q2k.cpp —— Q2_K weight-stationary tiled GEMM 的可移植 C 黄金模型 */
#include "gemm_tiled_q2k.h"

#include <stdlib.h>
#include <string.h>

#include "gemv_k_abi.h"

#define Q2K_BLOCK_BYTES 84
#define Q2K_D_OFF       80
#define Q2K_DMIN_OFF    82

static inline uint16_t load_f16_bits(const uint8_t * p) {
    return (uint16_t) (p[0] | (p[1] << 8));
}

void gemv_k_q2k_decode_block(const uint8_t * w, gemv_k_q2k_decoded_block * out) {
    const uint8_t * sc = w;
    const uint8_t * qs = w + 16;

    for (int idx = 0; idx < GEMV_K_QK; ++idx) {
        const int l = idx & 31;
        const int byte_at = (idx >> 7) * 32 + l;
        const int shift = 2 * ((idx >> 5) & 3);
        out->w[idx] = (int8_t) ((qs[byte_at] >> shift) & 3);
    }
    for (int g = 0; g < 16; ++g) {
        out->scale[g] = (uint8_t) (sc[g] & 0x0F);
        out->min_scale[g] = (uint8_t) (sc[g] >> 4);
    }
    out->d = gemv_k_f16_to_f32(load_f16_bits(w + Q2K_D_OFF));
    out->dmin = gemv_k_f16_to_f32(load_f16_bits(w + Q2K_DMIN_OFF));
}

GEMV_K_NO_FMA void gemv_k_q2k_add_decoded_block(const gemv_k_q2k_decoded_block * w,
                                                const gemv_k_q8k * x, float * base) {
    int32_t lane0 = 0;
    int32_t summs = 0;

    for (int g = 0; g < 16; ++g) {
        int32_t gsum = 0;
        for (int l = 0; l < 16; ++l) {
            const int at = g * 16 + l;
            gsum += (int32_t) x->qs[at] * (int32_t) w->w[at];
        }
        lane0 += (int32_t) w->scale[g] * gsum;
        summs += (int32_t) x->bsums[g] * (int32_t) w->min_scale[g];
    }

    /* 与 gemv_k_acc_add_block 的 Q2_K 分支同式、同顺序：
     *   dall = x->d * d; dmin = x->d * dmin;
     *   base += dall * lane0 - dmin * summs;
     */
    const float dall = x->d * w->d;
    const float dmin = x->d * w->dmin;
    *base += dall * (float) lane0 - dmin * (float) summs;
}

int gemv_k_gemm_q2k_tiled(int m, int k, int t, const void * w,
                          const float * x, float * y, int tile_t) {
    if (!w || !x || !y) return -1;
    if (m <= 0 || k <= 0 || t <= 0) return -1;
    if (k % GEMV_K_QK != 0 || k > GEMV_K_MAX_K) return -1;
    if (tile_t <= 0 || tile_t > GEMV_K_TILE_MAX) return -1;

    const int nb = k / GEMV_K_QK;
    const uint8_t * wp = (const uint8_t *) w;

    gemv_k_q8k * q8 = (gemv_k_q8k *) malloc((size_t) tile_t * (size_t) nb * sizeof(gemv_k_q8k));
    if (!q8) return -1;

    for (int t0 = 0; t0 < t; t0 += tile_t) {
        int tt = t - t0;
        if (tt > tile_t) tt = tile_t;

        for (int j = 0; j < tt; ++j) {
            const float * xrow = x + (size_t) (t0 + j) * (size_t) k;
            gemv_k_quantize_row_q8k(xrow, q8 + (size_t) j * (size_t) nb, k);
        }

        for (int i = 0; i < m; ++i) {
            const uint8_t * row = wp + (size_t) i * (size_t) nb * Q2K_BLOCK_BYTES;
            float acc[GEMV_K_TILE_MAX];
            for (int j = 0; j < tt; ++j) acc[j] = 0.0f;

            for (int b = 0; b < nb; ++b) {
                gemv_k_q2k_decoded_block dec;
                gemv_k_q2k_decode_block(row + (size_t) b * Q2K_BLOCK_BYTES, &dec);
                for (int j = 0; j < tt; ++j) {
                    gemv_k_q2k_add_decoded_block(&dec, q8 + (size_t) j * (size_t) nb + b, &acc[j]);
                }
            }

            for (int j = 0; j < tt; ++j) {
                y[(size_t) i * (size_t) t + (size_t) t0 + (size_t) j] = acc[j];
            }
        }
    }

    free(q8);
    return 0;
}
