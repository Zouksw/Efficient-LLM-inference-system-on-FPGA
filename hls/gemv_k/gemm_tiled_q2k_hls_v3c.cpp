// P2-v3c prototype: Q2_K tiled GEMM with 128-bit weight ports, packed
// activation ports, one activation port set per engine, and a flattened
// four-group MAC pipeline.
//
// v3c difference from v3b:
//   1. Each of the four engines owns its own xq/xb/xd AXI bundles.  v3b made
//      the four engines share one 512-bit xq port, so four engines at II=1
//      needed 4 x 64 B/cycle from one port.  v3c removes that structural
//      contention; the testbench passes the same packed arrays to all four
//      ports, exactly as a broadcast would.
//   2. The four 64-weight groups of one 256-weight block are flattened into a
//      single 4*T loop.  The loop pays one pipeline fill per block instead of
//      four, and the final acc update is fused into the last group.  T is
//      fixed at Q2K_MAX_TILE (32) for the pipeline; j >= tt is masked, so the
//      tail tile is correct but pays the full 32-token loop.
//
// It is still a prototype: C-sim correctness, port-width and resource/timing
// evidence, not a board performance claim.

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
#define Q2K_GROUPS_PER_BLOCK 4

typedef ap_uint<128> q2k_w128_t;
typedef ap_uint<512> q2k_xq_t;
typedef ap_uint<64> q2k_xb_t;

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

// Decode one 256-weight Q2_K block and consume it with T activation rows.
// All four 64-weight groups are decoded up front, then one flattened
// 4*T loop walks (group, token) pairs.  The integer lane0/summs sums are
// exact, so the single acc update per block keeps the host bit-exact order.
static void q2k_mac_block(const uint8_t *blk,
                          int b,
                          int t0,
                          int tt,
                          int nb,
                          const q2k_xq_t *xq,
                          const q2k_xb_t *xb,
                          const float *xd,
                          float acc[Q2K_MAX_TILE]) {
#pragma HLS INLINE

    const uint8_t *sc = blk;
    const uint8_t *qs = blk + 16;
    const float d = q2k_f16_to_f32(q2k_load_u16(blk + 80));
    const float dmin = q2k_f16_to_f32(q2k_load_u16(blk + 82));

    int8_t w64g[Q2K_GROUPS_PER_BLOCK][64];
    uint8_t sc4g[Q2K_GROUPS_PER_BLOCK][4];
    uint8_t mn4g[Q2K_GROUPS_PER_BLOCK][4];
#pragma HLS ARRAY_PARTITION variable=w64g complete dim=0
#pragma HLS ARRAY_PARTITION variable=sc4g complete dim=0
#pragma HLS ARRAY_PARTITION variable=mn4g complete dim=0

    for (int g64 = 0; g64 < Q2K_GROUPS_PER_BLOCK; ++g64) {
#pragma HLS UNROLL
        for (int l = 0; l < 64; ++l) {
#pragma HLS UNROLL
            const int idx = g64 * 64 + l;
            const int qi = (idx >> 7) * 32 + (idx & 31);
            const int sh = 2 * ((idx >> 5) & 3);
            w64g[g64][l] = (int8_t)((qs[qi] >> sh) & 3);
        }
        for (int sg = 0; sg < 4; ++sg) {
#pragma HLS UNROLL
            const int si = g64 * 4 + sg;
            sc4g[g64][sg] = (uint8_t)(sc[si] & 0xF);
            mn4g[g64][sg] = (uint8_t)(sc[si] >> 4);
        }
    }

    int32_t lane0[Q2K_MAX_TILE];
    int32_t summs[Q2K_MAX_TILE];
#pragma HLS ARRAY_PARTITION variable=lane0 complete dim=1
#pragma HLS ARRAY_PARTITION variable=summs complete dim=1
    for (int j = 0; j < Q2K_MAX_TILE; ++j) {
#pragma HLS UNROLL
        lane0[j] = 0;
        summs[j] = 0;
    }

    for (int it = 0; it < Q2K_GROUPS_PER_BLOCK * Q2K_MAX_TILE; ++it) {
#pragma HLS PIPELINE II=1
        const int g64 = it / Q2K_MAX_TILE;
        const int j = it % Q2K_MAX_TILE;
        if (j < tt) {
            const int ib = (t0 + j) * nb + b;
            const q2k_xq_t xw = xq[ib * Q2K_GROUPS_PER_BLOCK + g64];
            const q2k_xb_t bw = xb[ib * Q2K_GROUPS_PER_BLOCK + g64];

            int32_t l0 = lane0[j];
            int32_t sm = summs[j];
            for (int sg = 0; sg < 4; ++sg) {
#pragma HLS UNROLL
                int32_t gsum = 0;
                for (int l = 0; l < 16; ++l) {
#pragma HLS UNROLL
                    const int at = sg * 16 + l;
                    const int8_t xv = (int8_t)xw.range(at * 8 + 7, at * 8);
                    gsum += (int32_t)xv * (int32_t)w64g[g64][at];
                }
                l0 += (int32_t)sc4g[g64][sg] * gsum;
                const int16_t bv = (int16_t)bw.range(sg * 16 + 15, sg * 16);
                sm += (int32_t)bv * (int32_t)mn4g[g64][sg];
            }
            lane0[j] = l0;
            summs[j] = sm;

            if (g64 == Q2K_GROUPS_PER_BLOCK - 1) {
                const float dall = xd[ib] * d;
                const float dminv = xd[ib] * dmin;
                acc[j] += dall * (float)l0 - dminv * (float)sm;
            }
        }
    }
}

// One engine: a contiguous group of rows, one 128-bit weight port and one
// activation port set.  Each row walks groups of four packed Q2_K blocks
// (21 x 16 B).
static void q2k_rows_one(const q2k_w128_t *w,
                         int local_row,
                         int i,
                         int m,
                         int t,
                         int t0,
                         int tt,
                         int nb,
                         const q2k_xq_t *xq,
                         const q2k_xb_t *xb,
                         const float *xd,
                         float *y) {
#pragma HLS INLINE

    if (i >= m) {
        return;
    }

    const int ng = nb / Q2K_BLOCKS_PER_GROUP;
    float acc[Q2K_MAX_TILE];
#pragma HLS ARRAY_PARTITION variable=acc complete dim=1
    for (int j = 0; j < Q2K_MAX_TILE; ++j) {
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
                          t0, tt, nb, xq, xb, xd, acc);
        }
    }

    for (int j = 0; j < tt; ++j) {
#pragma HLS PIPELINE II=1
        y[i * t + t0 + j] = acc[j];
    }
}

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
                                      float *y) {
#pragma HLS INTERFACE m_axi port=w0 offset=slave bundle=gmem_w0
#pragma HLS INTERFACE m_axi port=w1 offset=slave bundle=gmem_w1
#pragma HLS INTERFACE m_axi port=w2 offset=slave bundle=gmem_w2
#pragma HLS INTERFACE m_axi port=w3 offset=slave bundle=gmem_w3
#pragma HLS INTERFACE m_axi port=xq0 offset=slave bundle=gmem_xq0
#pragma HLS INTERFACE m_axi port=xq1 offset=slave bundle=gmem_xq1
#pragma HLS INTERFACE m_axi port=xq2 offset=slave bundle=gmem_xq2
#pragma HLS INTERFACE m_axi port=xq3 offset=slave bundle=gmem_xq3
#pragma HLS INTERFACE m_axi port=xb0 offset=slave bundle=gmem_xb0
#pragma HLS INTERFACE m_axi port=xb1 offset=slave bundle=gmem_xb1
#pragma HLS INTERFACE m_axi port=xb2 offset=slave bundle=gmem_xb2
#pragma HLS INTERFACE m_axi port=xb3 offset=slave bundle=gmem_xb3
#pragma HLS INTERFACE m_axi port=xd0 offset=slave bundle=gmem_xd0
#pragma HLS INTERFACE m_axi port=xd1 offset=slave bundle=gmem_xd1
#pragma HLS INTERFACE m_axi port=xd2 offset=slave bundle=gmem_xd2
#pragma HLS INTERFACE m_axi port=xd3 offset=slave bundle=gmem_xd3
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
            q2k_rows_one(w0, r, r, m, t, t0, tt, nb, xq0, xb0, xd0, y);
        }
        for (int r = 0; r < rows_p; ++r) {
            q2k_rows_one(w1, r, rows_p + r, m, t, t0, tt, nb, xq1, xb1, xd1, y);
        }
        for (int r = 0; r < rows_p; ++r) {
            q2k_rows_one(w2, r, 2 * rows_p + r, m, t, t0, tt, nb, xq2, xb2, xd2, y);
        }
        for (int r = 0; r < rows_p; ++r) {
            q2k_rows_one(w3, r, 3 * rows_p + r, m, t, t0, tt, nb, xq3, xb3, xd3, y);
        }
    }

    return 0;
}
