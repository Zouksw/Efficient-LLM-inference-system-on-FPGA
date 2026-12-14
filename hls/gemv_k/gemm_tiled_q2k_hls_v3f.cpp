// P2-v3e prototype: Q2_K tiled GEMM with a local activation tile and a
// four-row quad sharing one activation stream.
//
// v3c gave every engine its own 512-bit activation port.  That removed the
// port contention in the schedule, but it multiplied the activation traffic
// by four and left the reads on the non-unit-stride token dimension.  v3d
// loads the activation tile once per (t0, matrix) into local BRAM, then
// broadcasts one 512-bit word per cycle to four row engines.  The four
// weight ports stay independent and are read in the same cycle.
//
// The MAC loop is a fixed 4 x 32 = 128 iteration pipeline (four 64-weight
// groups, 32 tokens).  Tokens past tt are zero-padded in the tile, so the
// hot loop has no conditional read.  This is still a prototype for C-sim
// correctness, resource/timing evidence and a bandwidth model, not a board
// performance claim.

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
#define Q2K_MAX_NB (Q2K_MAX_K / 256)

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

extern "C" int gemm_tiled_q2k_hls_v3f(int m, int k, int t, int tile_t,
                                     const q2k_w128_t *w0,
                                     const q2k_w128_t *w1,
                                     const q2k_w128_t *w2,
                                     const q2k_w128_t *w3,
                                     const q2k_xq_t *xq,
                                     const q2k_xb_t *xb,
                                     const float *xd,
                                     float *y) {
#pragma HLS INTERFACE m_axi port=w0 offset=slave bundle=gmem_w0 depth=1024
#pragma HLS INTERFACE m_axi port=w1 offset=slave bundle=gmem_w1 depth=1024
#pragma HLS INTERFACE m_axi port=w2 offset=slave bundle=gmem_w2 depth=1024
#pragma HLS INTERFACE m_axi port=w3 offset=slave bundle=gmem_w3 depth=1024
#pragma HLS INTERFACE m_axi port=xq offset=slave bundle=gmem_xq depth=2112
#pragma HLS INTERFACE m_axi port=xb offset=slave bundle=gmem_xb depth=2112
#pragma HLS INTERFACE m_axi port=xd offset=slave bundle=gmem_xd depth=528
#pragma HLS INTERFACE m_axi port=y offset=slave bundle=gmem_y depth=128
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
    const int ng = nb / Q2K_BLOCKS_PER_GROUP;
    const int rows_p = (m + Q2K_PORTS - 1) / Q2K_PORTS;

    // One activation tile per t0.  j is the innermost dimension so the MAC
    // loop reads consecutive words from BRAM.
    static q2k_xq_t xq_tile[Q2K_MAX_NB][4][Q2K_MAX_TILE];
    static q2k_xb_t xb_tile[Q2K_MAX_NB][4][Q2K_MAX_TILE];
    static float xd_tile[Q2K_MAX_NB][Q2K_MAX_TILE];

    for (int t0 = 0; t0 < t; t0 += tile_t) {
        const int tt = (t - t0 < tile_t) ? (t - t0) : tile_t;

        // Load the valid tokens; zero-pad the rest of the 32-token tile.
        for (int j = 0; j < tt; ++j) {
            for (int b = 0; b < nb; ++b) {
                for (int g = 0; g < 4; ++g) {
#pragma HLS PIPELINE II=1
                    const int idx = (t0 + j) * nb * 4 + b * 4 + g;
                    xq_tile[b][g][j] = xq[idx];
                    xb_tile[b][g][j] = xb[idx];
                }
            }
        }
        for (int j = tt; j < Q2K_MAX_TILE; ++j) {
            for (int b = 0; b < nb; ++b) {
                for (int g = 0; g < 4; ++g) {
#pragma HLS PIPELINE II=1
                    xq_tile[b][g][j] = 0;
                    xb_tile[b][g][j] = 0;
                }
            }
        }
        for (int j = 0; j < tt; ++j) {
            for (int b = 0; b < nb; ++b) {
#pragma HLS PIPELINE II=1
                xd_tile[b][j] = xd[(t0 + j) * nb + b];
            }
        }
        for (int j = tt; j < Q2K_MAX_TILE; ++j) {
            for (int b = 0; b < nb; ++b) {
#pragma HLS PIPELINE II=1
                xd_tile[b][j] = 0.0f;
            }
        }

        for (int rq = 0; rq < rows_p; ++rq) {
            float acc[Q2K_PORTS][Q2K_MAX_TILE];
#pragma HLS ARRAY_PARTITION variable=acc complete dim=0
            for (int e = 0; e < Q2K_PORTS; ++e) {
#pragma HLS UNROLL
                for (int j = 0; j < Q2K_MAX_TILE; ++j) {
#pragma HLS UNROLL
                    acc[e][j] = 0.0f;
                }
            }

            for (int g = 0; g < ng; ++g) {
                q2k_w128_t wbuf[Q2K_PORTS][Q2K_WORDS_PER_GROUP];
#pragma HLS ARRAY_PARTITION variable=wbuf complete dim=0
                for (int wi = 0; wi < Q2K_WORDS_PER_GROUP; ++wi) {
#pragma HLS PIPELINE II=1
                    wbuf[0][wi] = w0[rq * ng * Q2K_WORDS_PER_GROUP +
                                     g * Q2K_WORDS_PER_GROUP + wi];
                    wbuf[1][wi] = w1[rq * ng * Q2K_WORDS_PER_GROUP +
                                     g * Q2K_WORDS_PER_GROUP + wi];
                    wbuf[2][wi] = w2[rq * ng * Q2K_WORDS_PER_GROUP +
                                     g * Q2K_WORDS_PER_GROUP + wi];
                    wbuf[3][wi] = w3[rq * ng * Q2K_WORDS_PER_GROUP +
                                     g * Q2K_WORDS_PER_GROUP + wi];
                }

                // Unpack 4 x 336 B.  This is a wire-level expansion of the
                // 128-bit words; the decode below indexes bytes directly.
                uint8_t buf[Q2K_PORTS][Q2K_BYTES_PER_GROUP];
#pragma HLS ARRAY_PARTITION variable=buf complete dim=0
                for (int e = 0; e < Q2K_PORTS; ++e) {
#pragma HLS UNROLL
                    for (int wi = 0; wi < Q2K_WORDS_PER_GROUP; ++wi) {
#pragma HLS UNROLL
                        for (int by = 0; by < 16; ++by) {
#pragma HLS UNROLL
                            buf[e][wi * 16 + by] =
                                (uint8_t)wbuf[e][wi].range(by * 8 + 7, by * 8);
                        }
                    }
                }

                for (int bb = 0; bb < Q2K_BLOCKS_PER_GROUP; ++bb) {
                    int8_t w64g[Q2K_PORTS][64];
                    uint8_t sc4g[Q2K_PORTS][4];
                    uint8_t mn4g[Q2K_PORTS][4];
                    float dv[Q2K_PORTS];
                    float dminv[Q2K_PORTS];
#pragma HLS ARRAY_PARTITION variable=w64g complete dim=0
#pragma HLS ARRAY_PARTITION variable=sc4g complete dim=0
#pragma HLS ARRAY_PARTITION variable=mn4g complete dim=0
#pragma HLS ARRAY_PARTITION variable=dv complete dim=0
#pragma HLS ARRAY_PARTITION variable=dminv complete dim=0

                    for (int e = 0; e < Q2K_PORTS; ++e) {
#pragma HLS UNROLL
                        const uint8_t *sc = buf[e] + bb * Q2K_BLOCK_BYTES;
                        dv[e] = q2k_f16_to_f32(q2k_load_u16(sc + 80));
                        dminv[e] = q2k_f16_to_f32(q2k_load_u16(sc + 82));
                    }

                    int32_t lane0[Q2K_PORTS][Q2K_MAX_TILE];
                    int32_t summs[Q2K_PORTS][Q2K_MAX_TILE];
#pragma HLS ARRAY_PARTITION variable=lane0 complete dim=0
#pragma HLS ARRAY_PARTITION variable=summs complete dim=0
                    for (int e = 0; e < Q2K_PORTS; ++e) {
#pragma HLS UNROLL
                        for (int j = 0; j < Q2K_MAX_TILE; ++j) {
#pragma HLS UNROLL
                            lane0[e][j] = 0;
                            summs[e][j] = 0;
                        }
                    }

                    const int bidx = g * Q2K_BLOCKS_PER_GROUP + bb;
                    for (int it = 0; it < 4 * Q2K_MAX_TILE; ++it) {
#pragma HLS PIPELINE II=1
                        const int g64 = it >> 5;
                        const int j = it & (Q2K_MAX_TILE - 1);

                        // Decode this 64-weight group just before its 32-token
                        // MAC slice.  The first token of the group pays the
                        // decode in the same pipeline iteration.
                        if (j == 0) {
                            for (int e = 0; e < Q2K_PORTS; ++e) {
#pragma HLS UNROLL
                                const uint8_t *sc = buf[e] + bb * Q2K_BLOCK_BYTES;
                                const uint8_t *qs = sc + 16;
                                const int base = (g64 >= 2) ? 32 : 0;
                                const int sh0 = 2 * ((2 * g64) & 3);
                                const int sh1 = 2 * ((2 * g64 + 1) & 3);
                                for (int l = 0; l < 32; ++l) {
#pragma HLS UNROLL
                                    w64g[e][l] =
                                        (int8_t)((qs[base + l] >> sh0) & 3);
                                    w64g[e][32 + l] =
                                        (int8_t)((qs[base + l] >> sh1) & 3);
                                }
                                for (int sg = 0; sg < 4; ++sg) {
#pragma HLS UNROLL
                                    const uint8_t s = sc[g64 * 4 + sg];
                                    sc4g[e][sg] = (uint8_t)(s & 0xF);
                                    mn4g[e][sg] = (uint8_t)(s >> 4);
                                }
                            }
                        }

                        const q2k_xq_t xw = xq_tile[bidx][g64][j];
                        const q2k_xb_t bw = xb_tile[bidx][g64][j];

                        int8_t xa[64];
                        int16_t ba[4];
#pragma HLS ARRAY_PARTITION variable=xa complete dim=1
#pragma HLS ARRAY_PARTITION variable=ba complete dim=1
                        for (int l = 0; l < 64; ++l) {
#pragma HLS UNROLL
                            xa[l] = (int8_t)xw.range(l * 8 + 7, l * 8);
                        }
                        for (int sg = 0; sg < 4; ++sg) {
#pragma HLS UNROLL
                            ba[sg] = (int16_t)bw.range(sg * 16 + 15, sg * 16);
                        }

                        for (int e = 0; e < Q2K_PORTS; ++e) {
#pragma HLS UNROLL
                            int32_t pv[4];
                            int32_t mv[4];
#pragma HLS ARRAY_PARTITION variable=pv complete dim=1
#pragma HLS ARRAY_PARTITION variable=mv complete dim=1
                            for (int sg = 0; sg < 4; ++sg) {
#pragma HLS UNROLL
                                int32_t gsum = 0;
                                for (int l = 0; l < 16; ++l) {
#pragma HLS UNROLL
                                    const int at = sg * 16 + l;
                                    gsum += (int32_t)xa[at] *
                                            (int32_t)w64g[e][at];
                                }
                                pv[sg] = (int32_t)sc4g[e][sg] * gsum;
                                mv[sg] = (int32_t)ba[sg] *
                                         (int32_t)mn4g[e][sg];
                            }
                            lane0[e][j] += (pv[0] + pv[1]) +
                                           (pv[2] + pv[3]);
                            summs[e][j] += (mv[0] + mv[1]) +
                                           (mv[2] + mv[3]);
                        }

                        if (g64 == 3) {
                            const float xv = xd_tile[bidx][j];
                            for (int e = 0; e < Q2K_PORTS; ++e) {
#pragma HLS UNROLL
                                acc[e][j] += xv * dv[e] * (float)lane0[e][j] -
                                             xv * dminv[e] * (float)summs[e][j];
                            }
                        }
                    }
                }
            }

            for (int j = 0; j < tt; ++j) {
                for (int e = 0; e < Q2K_PORTS; ++e) {
#pragma HLS PIPELINE II=1
                    const int i = e * rows_p + rq;
                    if (i < m) {
                        y[i * t + t0 + j] = acc[e][j];
                    }
                }
            }
        }
    }

    return 0;
}
