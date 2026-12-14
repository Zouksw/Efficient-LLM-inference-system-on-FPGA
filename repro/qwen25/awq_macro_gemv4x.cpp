// Four-port AWQ_MACRO GEMV, shaped after the On-Device Qwen2.5 paper.
//
// One 128-bit weight port feeds one MACRO_MAC (8x8 PE).  A macro is 18 beats:
//   beat 0      : 8 fp16 scales
//   beat 1      : 8 int4 zeros in the low 32 bits, upper 96 bits padding
//   beats 2..17 : 16 qweight beats, each 4 little-endian uint32 words
// Word w of a qweight beat is input index (4*t + w); its nibble o is the
// weight for output o of the macro.
//
// Each port owns a separate group-major stream.  Within a group, port p's
// macro j is output block b = 4*j + p.  This matches a four-channel DMA
// distribution of the single packed stream produced by awq_macro.py.

#include "awq_macro_gemv4x.h"

#include <cstdint>
#include <cstdio>

static float half_to_float(uint16_t h) {
    uint32_t sign = (uint32_t)(h >> 15) & 1u;
    uint32_t exp = (uint32_t)(h >> 10) & 0x1fu;
    uint32_t frac = (uint32_t)h & 0x3ffu;
    uint32_t out;
    if (exp == 0) {
        if (frac == 0) {
            out = sign << 31;
        } else {
            int e = -14;
            while ((frac & 0x400u) == 0) {
                frac <<= 1;
                --e;
            }
            frac &= 0x3ffu;
            out = (sign << 31) | ((uint32_t)(e + 127) << 23) | (frac << 13);
        }
    } else if (exp == 31) {
        out = (sign << 31) | 0x7f800000u | (frac << 13);
    } else {
        out = (sign << 31) | ((exp + 112u) << 23) | (frac << 13);
    }
    float f;
    __builtin_memcpy(&f, &out, sizeof(f));
    return f;
}

static inline uint32_t word_of(ap_uint<128> beat, int w) {
    return (uint32_t)beat.range(32 * w + 31, 32 * w);
}

static inline int nibble_of(uint32_t word, int o) {
    return (int)((word >> (4 * o)) & 0x0fu);
}

static inline void load_macro(const ap_uint<128> *w, int base,
                              ap_uint<128> q[16], ap_uint<128> &scale_bits,
                              uint32_t &zero_bits) {
    scale_bits = w[base + 0];
    ap_uint<128> z = w[base + 1];
    zero_bits = word_of(z, 0);
    for (int j = 0; j < 16; ++j) {
#pragma HLS UNROLL
        q[j] = w[base + 2 + j];
    }
}

extern "C" void awq_macro_gemv4x(const ap_uint<128> *w0,
                                 const ap_uint<128> *w1,
                                 const ap_uint<128> *w2,
                                 const ap_uint<128> *w3,
                                 const float *x,
                                 float *y,
                                 int num_groups,
                                 int blocks) {
#pragma HLS INTERFACE m_axi port = w0 offset = slave bundle = gmem0 depth = 4096
#pragma HLS INTERFACE m_axi port = w1 offset = slave bundle = gmem1 depth = 4096
#pragma HLS INTERFACE m_axi port = w2 offset = slave bundle = gmem2 depth = 4096
#pragma HLS INTERFACE m_axi port = w3 offset = slave bundle = gmem3 depth = 4096
#pragma HLS INTERFACE m_axi port = x  offset = slave bundle = gmem4 depth = 1024
#pragma HLS INTERFACE m_axi port = y  offset = slave bundle = gmem5 depth = 1024
#pragma HLS INTERFACE s_axilite port = num_groups
#pragma HLS INTERFACE s_axilite port = blocks
#pragma HLS INTERFACE s_axilite port = return

    const int blocks4 = (blocks + 3) >> 2;

    for (int g = 0; g < num_groups; ++g) {
#pragma HLS LOOP_TRIPCOUNT min = 1 max = 32

        float xg[64];
#pragma HLS ARRAY_PARTITION variable = xg complete dim = 1
        for (int i = 0; i < 64; ++i) {
#pragma HLS UNROLL
            xg[i] = x[g * 64 + i];
        }

        for (int j = 0; j < blocks4; ++j) {
            const int base = (g * blocks4 + j) * 18;

            ap_uint<128> qb[4][16];
#pragma HLS ARRAY_PARTITION variable = qb complete dim = 0
            ap_uint<128> sbits[4];
            uint32_t zbits[4];
#pragma HLS ARRAY_PARTITION variable = sbits complete dim = 1
#pragma HLS ARRAY_PARTITION variable = zbits complete dim = 1
            load_macro(w0, base, qb[0], sbits[0], zbits[0]);
            load_macro(w1, base, qb[1], sbits[1], zbits[1]);
            load_macro(w2, base, qb[2], sbits[2], zbits[2]);
            load_macro(w3, base, qb[3], sbits[3], zbits[3]);

            float scale[4][8];
            int zero[4][8];
#pragma HLS ARRAY_PARTITION variable = scale complete dim = 0
#pragma HLS ARRAY_PARTITION variable = zero complete dim = 0
            for (int p = 0; p < 4; ++p) {
#pragma HLS UNROLL
                for (int o = 0; o < 8; ++o) {
#pragma HLS UNROLL
                    uint16_t h = (uint16_t)sbits[p].range(16 * o + 15, 16 * o);
                    scale[p][o] = half_to_float(h);
                    zero[p][o] = (int)((zbits[p] >> (4 * o)) & 0x0fu);
                }
            }

            float acc[4][8];
#pragma HLS ARRAY_PARTITION variable = acc complete dim = 0
            for (int p = 0; p < 4; ++p) {
#pragma HLS UNROLL
                for (int o = 0; o < 8; ++o) {
#pragma HLS UNROLL
                    acc[p][o] = 0.0f;
                }
            }

            // 64 inputs = 8 chunks of 8; each chunk feeds the 4x8x8 PE array.
            for (int i0 = 0; i0 < 8; ++i0) {
                // II=1 put 8 serial FP32 adds (one per lane) into a single
                // 5 ns stage; the 8-input tree alone measured 394 ns. Give
                // each lane its own cycle so 200 MHz is reachable.
#pragma HLS PIPELINE II = 8
                for (int ii = 0; ii < 8; ++ii) {
#pragma HLS UNROLL
                    const int i = i0 * 8 + ii;
                    const int beat = i >> 2;
                    const int word = i & 3;
                    for (int p = 0; p < 4; ++p) {
#pragma HLS UNROLL
                        uint32_t qw = word_of(qb[p][beat], word);
                        for (int o = 0; o < 8; ++o) {
#pragma HLS UNROLL
                            acc[p][o] += (float)(nibble_of(qw, o) - zero[p][o]) *
                                         xg[i] * scale[p][o];
                        }
                    }
                }
            }

            for (int p = 0; p < 4; ++p) {
#pragma HLS UNROLL
                const int b = 4 * j + p;
                if (b < blocks) {
                    for (int o = 0; o < 8; ++o) {
#pragma HLS UNROLL
                        if (g == 0) {
                            y[b * 8 + o] = acc[p][o];
                        } else {
                            y[b * 8 + o] += acc[p][o];
                        }
                    }
                }
            }
        }
    }
}
