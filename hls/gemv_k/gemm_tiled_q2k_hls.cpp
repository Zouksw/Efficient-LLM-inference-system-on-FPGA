// P2 prototype: Q2_K weight-stationary tiled GEMM for Qwen prefill.
// This is intentionally a simple, self-contained HLS top. It reuses one
// Q2_K block decode across a tile of T activation rows, then runs the same
// integer dot / block-sum formula as the v5 GEMV kernel.
//
// Not the final 4-port dataflow: first version has one weight stream and
// sequential accumulation over the tile. It is for C-sim correctness and
// resource/timing estimation, not a bandwidth claim.

#include <stdint.h>
#include <string.h>

#define Q2K_BLOCK_BYTES 84
#define Q2K_MAX_K 12288
#define Q2K_MAX_TILE 32

static inline float q2k_f16_to_f32(uint16_t h) {
    uint32_t sign = (uint32_t)(h >> 15) << 31;
    uint32_t exp = (h >> 10) & 0x1F;
    uint32_t man = h & 0x3FF;
    uint32_t bits;
    if (exp == 0) {
        if (man == 0) {
            bits = sign;
        } else {
            uint32_t m = man;
            int e = 0;
            while ((m & 0x400) == 0) {
                m <<= 1;
                ++e;
            }
            bits = sign | ((uint32_t)(113 - e) << 23) | ((m & 0x3FF) << 13);
        }
    } else if (exp == 31) {
        bits = sign | 0x7F800000u | (man << 13);
    } else {
        bits = sign | ((exp + 112) << 23) | (man << 13);
    }
    float f;
    memcpy(&f, &bits, 4);
    return f;
}

static inline uint16_t q2k_load_u16(const uint8_t *p) {
    uint16_t v;
    memcpy(&v, p, 2);
    return v;
}

static void q2k_decode_block(const uint8_t *wp,
                             int8_t wdec[256],
                             uint8_t scale[16],
                             uint8_t mins[16],
                             float *d,
                             float *dmin) {
    const uint8_t *sc = wp;
    const uint8_t *qs = wp + 16;

    for (int idx = 0; idx < 256; ++idx) {
        wdec[idx] = (int8_t)((qs[(idx >> 7) * 32 + (idx & 31)] >>
                              (2 * ((idx >> 5) & 3))) & 3);
    }
    for (int g = 0; g < 16; ++g) {
        scale[g] = sc[g] & 0xF;
        mins[g] = sc[g] >> 4;
    }
    *d = q2k_f16_to_f32(q2k_load_u16(wp + 80));
    *dmin = q2k_f16_to_f32(q2k_load_u16(wp + 82));
}

extern "C" int gemm_tiled_q2k_hls(int m, int k, int t, int tile_t,
                                  const uint8_t *w,
                                  const float *xd,
                                  const int8_t *xqs,
                                  const int16_t *xbs,
                                  float *y) {
#pragma HLS INTERFACE m_axi port=w offset=slave bundle=gmem_w
#pragma HLS INTERFACE m_axi port=xd offset=slave bundle=gmem_x
#pragma HLS INTERFACE m_axi port=xqs offset=slave bundle=gmem_x
#pragma HLS INTERFACE m_axi port=xbs offset=slave bundle=gmem_x
#pragma HLS INTERFACE m_axi port=y offset=slave bundle=gmem_y
#pragma HLS INTERFACE s_axilite port=m bundle=control
#pragma HLS INTERFACE s_axilite port=k bundle=control
#pragma HLS INTERFACE s_axilite port=t bundle=control
#pragma HLS INTERFACE s_axilite port=tile_t bundle=control
#pragma HLS INTERFACE s_axilite port=return bundle=control

    if (m <= 0 || k <= 0 || t <= 0 || tile_t < 1 || tile_t > Q2K_MAX_TILE) {
        return -1;
    }
    if ((k % 256) != 0 || k > Q2K_MAX_K) {
        return -1;
    }

    const int nb = k / 256;

    for (int t0 = 0; t0 < t; t0 += tile_t) {
        const int tt = (t - t0 < tile_t) ? (t - t0) : tile_t;

        for (int i = 0; i < m; ++i) {
            float acc[Q2K_MAX_TILE];
#pragma HLS ARRAY_PARTITION variable=acc complete dim=1
            for (int j = 0; j < tt; ++j) {
                acc[j] = 0.0f;
            }

            for (int b = 0; b < nb; ++b) {
                int8_t wdec[256];
                uint8_t scale[16];
                uint8_t mins[16];
                float d;
                float dmin;
#pragma HLS ARRAY_PARTITION variable=wdec complete dim=1
#pragma HLS ARRAY_PARTITION variable=scale complete dim=1
#pragma HLS ARRAY_PARTITION variable=mins complete dim=1

                const uint8_t *wp = w + (i * nb + b) * Q2K_BLOCK_BYTES;
                q2k_decode_block(wp, wdec, scale, mins, &d, &dmin);

                for (int j = 0; j < tt; ++j) {
                    const int qb = (t0 + j) * nb + b;
                    const int8_t *xq = xqs + qb * 256;
                    const int16_t *xb = xbs + qb * 16;

                    int32_t lane0 = 0;
                    int32_t summs = 0;
                    for (int g = 0; g < 16; ++g) {
#pragma HLS UNROLL
                        int32_t gsum = 0;
                        for (int l = 0; l < 16; ++l) {
#pragma HLS UNROLL
                            const int at = g * 16 + l;
                            gsum += (int32_t)xq[at] * (int32_t)wdec[at];
                        }
                        lane0 += (int32_t)scale[g] * gsum;
                        summs += (int32_t)xb[g] * (int32_t)mins[g];
                    }

                    const float dall = xd[qb] * d;
                    const float dminv = xd[qb] * dmin;
                    acc[j] += dall * (float)lane0 - dminv * (float)summs;
                }
            }

            for (int j = 0; j < tt; ++j) {
                y[i * t + t0 + j] = acc[j];
            }
        }
    }

    return 0;
}
