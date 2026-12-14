// P2-v3 prototype: Q2_K tiled GEMM with 128-bit weight ports and
// decode/MAC fusion.  Four row-parallel engines, one 128-bit AXI weight
// port per engine.  Weight blocks are packed four at a time:
//   4 * 84 B = 336 B = 21 * 16 B.
// This is still a prototype: it is for C-sim correctness, port-width and
// resource/timing evidence, not a board performance claim.

#include <stdint.h>
#include <string.h>

#include <ap_int.h>

#define Q2K_BLOCK_BYTES 84
#define Q2K_MAX_K 12288
#define Q2K_MAX_TILE 32
#define Q2K_PORTS 4
#define Q2K_BLOCKS_PER_GROUP 4
#define Q2K_WORDS_PER_GROUP 21
#define Q2K_BYTES_PER_GROUP 336

typedef ap_uint<128> q2k_w128_t;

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

// Decode one 256-weight Q2_K block and immediately consume it with T
// activation rows.  The 256 weights are processed as four 64-weight
// groups; each group decodes 64 weights in parallel, then performs one
// 64-lane MAC per token.  T accumulators stay live across blocks.
static void q2k_mac_block(const uint8_t *blk,
                          int b,
                          int t0,
                          int tt,
                          int nb,
                          const float *xd,
                          const int8_t *xqs,
                          const int16_t *xbs,
                          float acc[Q2K_MAX_TILE]) {
#pragma HLS INLINE

    const uint8_t *sc = blk;
    const uint8_t *qs = blk + 16;
    const float d = q2k_f16_to_f32(q2k_load_u16(blk + 80));
    const float dmin = q2k_f16_to_f32(q2k_load_u16(blk + 82));

    int32_t lane0[Q2K_MAX_TILE];
    int32_t summs[Q2K_MAX_TILE];
#pragma HLS ARRAY_PARTITION variable=lane0 complete dim=1
#pragma HLS ARRAY_PARTITION variable=summs complete dim=1
    for (int j = 0; j < tt; ++j) {
#pragma HLS UNROLL
        lane0[j] = 0;
        summs[j] = 0;
    }

    for (int g64 = 0; g64 < 4; ++g64) {
#pragma HLS LOOP_FLATTEN off
        int8_t w64[64];
        uint8_t sc4[4];
        uint8_t mn4[4];
#pragma HLS ARRAY_PARTITION variable=w64 complete dim=1
#pragma HLS ARRAY_PARTITION variable=sc4 complete dim=1
#pragma HLS ARRAY_PARTITION variable=mn4 complete dim=1

        for (int l = 0; l < 64; ++l) {
#pragma HLS UNROLL
            const int idx = g64 * 64 + l;
            const int qi = (idx >> 7) * 32 + (idx & 31);
            const int sh = 2 * ((idx >> 5) & 3);
            w64[l] = (int8_t)((qs[qi] >> sh) & 3);
        }
        for (int sg = 0; sg < 4; ++sg) {
#pragma HLS UNROLL
            const int si = g64 * 4 + sg;
            sc4[sg] = (uint8_t)(sc[si] & 0xF);
            mn4[sg] = (uint8_t)(sc[si] >> 4);
        }

        for (int j = 0; j < tt; ++j) {
#pragma HLS PIPELINE II=1
            const int qb = (t0 + j) * nb + b;
            const int8_t *xq = xqs + qb * 256 + g64 * 64;
            const int16_t *xb = xbs + qb * 16 + g64 * 4;

            for (int sg = 0; sg < 4; ++sg) {
#pragma HLS UNROLL
                int32_t gsum = 0;
                for (int l = 0; l < 16; ++l) {
#pragma HLS UNROLL
                    const int at = sg * 16 + l;
                    gsum += (int32_t)xq[at] * (int32_t)w64[at];
                }
                lane0[j] += (int32_t)sc4[sg] * gsum;
                summs[j] += (int32_t)xb[sg] * (int32_t)mn4[sg];
            }
        }
    }

    // One acc update per 256-weight block, matching the host reference order.
    for (int j = 0; j < tt; ++j) {
#pragma HLS PIPELINE II=1
        const int qb = (t0 + j) * nb + b;
        const float dall = xd[qb] * d;
        const float dminv = xd[qb] * dmin;
        acc[j] += dall * (float)lane0[j] - dminv * (float)summs[j];
    }
}

// One engine: a contiguous group of rows, all sharing one 128-bit weight
// port.  Each row walks groups of four packed Q2_K blocks (21 x 16 B).
static void q2k_rows_one(const q2k_w128_t *w,
                         int local_row,
                         int i,
                         int m,
                         int t,
                         int t0,
                         int tt,
                         int nb,
                         const float *xd,
                         const int8_t *xqs,
                         const int16_t *xbs,
                         float *y) {
#pragma HLS INLINE

    if (i >= m) {
        return;
    }

    const int ng = nb / Q2K_BLOCKS_PER_GROUP;
    float acc[Q2K_MAX_TILE];
#pragma HLS ARRAY_PARTITION variable=acc complete dim=1
    for (int j = 0; j < tt; ++j) {
#pragma HLS UNROLL
        acc[j] = 0.0f;
    }

    const q2k_w128_t *wrow = w + local_row * ng * Q2K_WORDS_PER_GROUP;
    for (int g = 0; g < ng; ++g) {
        uint8_t buf[Q2K_BYTES_PER_GROUP];
#pragma HLS ARRAY_PARTITION variable=buf complete dim=1
        const q2k_w128_t *wp = wrow + g * Q2K_WORDS_PER_GROUP;
        for (int wi = 0; wi < Q2K_WORDS_PER_GROUP; ++wi) {
#pragma HLS PIPELINE II=1
            const q2k_w128_t word = wp[wi];
            for (int by = 0; by < 16; ++by) {
#pragma HLS UNROLL
                buf[wi * 16 + by] = (uint8_t)word.range(by * 8 + 7, by * 8);
            }
        }
        for (int bb = 0; bb < Q2K_BLOCKS_PER_GROUP; ++bb) {
            q2k_mac_block(buf + bb * Q2K_BLOCK_BYTES,
                          g * Q2K_BLOCKS_PER_GROUP + bb,
                          t0, tt, nb, xd, xqs, xbs, acc);
        }
    }

    for (int j = 0; j < tt; ++j) {
#pragma HLS PIPELINE II=1
        y[i * t + t0 + j] = acc[j];
    }
}

extern "C" int gemm_tiled_q2k_hls_v3(int m, int k, int t, int tile_t,
                                     const q2k_w128_t *w0,
                                     const q2k_w128_t *w1,
                                     const q2k_w128_t *w2,
                                     const q2k_w128_t *w3,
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
    if ((k % 1024) != 0 || k > Q2K_MAX_K) {
        return -1;
    }

    const int nb = k / 256;
    const int rows_p = (m + Q2K_PORTS - 1) / Q2K_PORTS;

    for (int t0 = 0; t0 < t; t0 += tile_t) {
        const int tt = (t - t0 < tile_t) ? (t - t0) : tile_t;

#pragma HLS DATAFLOW
        for (int r = 0; r < rows_p; ++r) {
            q2k_rows_one(w0, r, r, m, t, t0, tt, nb, xd, xqs, xbs, y);
        }
        for (int r = 0; r < rows_p; ++r) {
            q2k_rows_one(w1, r, rows_p + r, m, t, t0, tt, nb, xd, xqs, xbs, y);
        }
        for (int r = 0; r < rows_p; ++r) {
            q2k_rows_one(w2, r, 2 * rows_p + r, m, t, t0, tt, nb, xd, xqs, xbs, y);
        }
        for (int r = 0; r < rows_p; ++r) {
            q2k_rows_one(w3, r, 3 * rows_p + r, m, t, t0, tt, nb, xd, xqs, xbs, y);
        }
    }

    return 0;
}
