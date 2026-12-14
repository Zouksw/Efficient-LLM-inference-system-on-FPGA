// P2-v2 prototype: 4-port Q2_K weight-stationary tiled GEMM for Qwen prefill.
//
// Each of the four ports owns a contiguous group of output rows. The same
// activation tile is reused across the rows of a port, so a decoded Q2_K block
// is used T times instead of once. This is still a prototype: the reduction
// and scheduling are simplified, and the four ports are expected to be
// resource-heavy. It is not a bandwidth or performance claim.

#include <stdint.h>
#include <string.h>

#define Q2K_BLOCK_BYTES 84
#define Q2K_MAX_K 12288
#define Q2K_MAX_TILE 32
#define Q2K_PORTS 4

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

    // Decode 16 weights per cycle. The v1 prototype decoded one weight per
    // cycle; this is the first fusion step before the full 64-lane unpack.
    for (int idx = 0; idx < 256; ++idx) {
#pragma HLS UNROLL factor=16
        wdec[idx] = (int8_t)((qs[(idx >> 7) * 32 + (idx & 31)] >>
                              (2 * ((idx >> 5) & 3))) & 3);
    }
    for (int g = 0; g < 16; ++g) {
#pragma HLS UNROLL
        scale[g] = sc[g] & 0xF;
        mins[g] = sc[g] >> 4;
    }
    *d = q2k_f16_to_f32(q2k_load_u16(wp + 80));
    *dmin = q2k_f16_to_f32(q2k_load_u16(wp + 82));
}

// One weight port: rows [row0, row0+rows), with the activation tile reused
// across T tokens. The helper is inlined so the top-level m_axi pointers stay
// distinct after expansion.
static void q2k_rows(const uint8_t *w,
                     int row0,
                     int rows,
                     int m,
                     int k,
                     int t,
                     int t0,
                     int tt,
                     int nb,
                     const float *xd,
                     const int8_t *xqs,
                     const int16_t *xbs,
                     float *y) {
#pragma HLS INLINE

    for (int r = 0; r < rows; ++r) {
        const int i = row0 + r;
        if (i >= m) {
            break;
        }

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

            const uint8_t *wp = w + (r * nb + b) * Q2K_BLOCK_BYTES;
            q2k_decode_block(wp, wdec, scale, mins, &d, &dmin);

            for (int j = 0; j < tt; ++j) {
#pragma HLS PIPELINE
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
#pragma HLS PIPELINE
            y[i * t + t0 + j] = acc[j];
        }
    }
}

extern "C" int gemm_tiled_q2k_hls_v2(int m, int k, int t, int tile_t,
                                     const uint8_t *w0,
                                     const uint8_t *w1,
                                     const uint8_t *w2,
                                     const uint8_t *w3,
                                     const float *xd,
                                     const int8_t *xqs,
                                     const int16_t *xbs,
                                     float *y) {
#pragma HLS INTERFACE m_axi port=w0 offset=slave bundle=gmem_w0
#pragma HLS INTERFACE m_axi port=w1 offset=slave bundle=gmem_w1
#pragma HLS INTERFACE m_axi port=w2 offset=slave bundle=gmem_w2
#pragma HLS INTERFACE m_axi port=w3 offset=slave bundle=gmem_w3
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
    const int rows_p = (m + Q2K_PORTS - 1) / Q2K_PORTS;

    for (int t0 = 0; t0 < t; t0 += tile_t) {
        const int tt = (t - t0 < tile_t) ? (t - t0) : tile_t;

        q2k_rows(w0, 0 * rows_p, rows_p, m, k, t, t0, tt, nb, xd, xqs, xbs, y);
        q2k_rows(w1, 1 * rows_p, rows_p, m, k, t, t0, tt, nb, xd, xqs, xbs, y);
        q2k_rows(w2, 2 * rows_p, rows_p, m, k, t, t0, tt, nb, xd, xqs, xbs, y);
        q2k_rows(w3, 3 * rows_p, rows_p, m, k, t, t0, tt, nb, xd, xqs, xbs, y);
    }

    return 0;
}
