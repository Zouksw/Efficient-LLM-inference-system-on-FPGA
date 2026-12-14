#include "awq_macro_gemv.h"

// Portable IEEE-754 binary16 -> binary32 conversion.  Kept explicit so the
// kernel compiles in both Vitis HLS and a plain host g++ without the Xilinx
// floating-point co-simulation library.
static inline float fp16_to_float(uint16_t h) {
    uint32_t sign = (uint32_t)(h & 0x8000u) << 16;
    uint32_t exp = (h >> 10) & 0x1Fu;
    uint32_t mant = h & 0x3FFu;
    uint32_t bits;
    if (exp == 0) {
        if (mant == 0) {
            bits = sign;
        } else {
            exp = 127 - 15 + 1;
            while ((mant & 0x400u) == 0) {
                mant <<= 1;
                --exp;
            }
            mant &= 0x3FFu;
            bits = sign | (exp << 23) | (mant << 13);
        }
    } else if (exp == 31) {
        bits = sign | 0x7F800000u | (mant << 13);
    } else {
        bits = sign | ((exp + 112u) << 23) | (mant << 13);
    }
    union {
        uint32_t u;
        float f;
    } v;
    v.u = bits;
    return v.f;
}

// Four MACRO_MAC units.  Each unit owns one 8x8 PE array and an 8-input adder
// tree, and consumes one 288-byte macro.  Within a group the four units cover
// four consecutive 8-output blocks, so 32 output channels are produced per
// outer iteration.
extern "C" void awq_macro_gemv(const uint32_t *packed, int num_macros,
                               int out_features, const float *x, float *y) {
#pragma HLS INTERFACE m_axi port = packed offset = slave bundle = gmem0
#pragma HLS INTERFACE m_axi port = x offset = slave bundle = gmem1
#pragma HLS INTERFACE m_axi port = y offset = slave bundle = gmem2
#pragma HLS INTERFACE s_axilite port = num_macros bundle = control
#pragma HLS INTERFACE s_axilite port = out_features bundle = control
#pragma HLS INTERFACE s_axilite port = return bundle = control

    const int out_blocks = out_features >> 3;
    const int groups = num_macros / out_blocks;

    for (int g = 0; g < groups; ++g) {
        for (int ob0 = 0; ob0 < out_blocks; ob0 += 4) {
            float acc[4][8][8];
            float scale[4][8];
            uint8_t zero[4][8];
            int base[4];
            bool active[4];

#pragma HLS ARRAY_PARTITION variable = acc complete dim = 0
#pragma HLS ARRAY_PARTITION variable = scale complete dim = 0
#pragma HLS ARRAY_PARTITION variable = zero complete dim = 0
#pragma HLS ARRAY_PARTITION variable = base complete dim = 1
#pragma HLS ARRAY_PARTITION variable = active complete dim = 1

            for (int u = 0; u < 4; ++u) {
#pragma HLS UNROLL
                int ob = ob0 + u;
                active[u] = (ob < out_blocks);
                base[u] = active[u] ? (g * out_blocks + ob) * AWQ_MACRO_WORDS : 0;
                for (int o = 0; o < 8; ++o) {
#pragma HLS UNROLL
                    scale[u][o] = 0.0f;
                    zero[u][o] = 0;
                    for (int lane = 0; lane < 8; ++lane) {
#pragma HLS UNROLL
                        acc[u][o][lane] = 0.0f;
                    }
                }
                if (active[u]) {
                    for (int w = 0; w < 4; ++w) {
#pragma HLS UNROLL
                        uint32_t sw = packed[base[u] + w];
                        scale[u][2 * w] = fp16_to_float((uint16_t)(sw & 0xFFFFu));
                        scale[u][2 * w + 1] = fp16_to_float((uint16_t)(sw >> 16));
                    }
                    uint32_t zw = packed[base[u] + 4];
                    for (int o = 0; o < 8; ++o) {
#pragma HLS UNROLL
                        zero[u][o] = (uint8_t)((zw >> (4 * o)) & 0xFu);
                    }
                }
            }

            // 8 input chunks x 8 lanes = 64 inputs per macro.  The lane loop
            // is the 8 columns of each PE array; i0 is the time-multiplexed
            // dimension, so this reuses 4*8*8 = 256 multipliers.
            for (int i0 = 0; i0 < 8; ++i0) {
                for (int lane = 0; lane < 8; ++lane) {
#pragma HLS UNROLL
                    int i = i0 * 8 + lane;
                    float xv = x[g * AWQ_GS + i];
                    for (int u = 0; u < 4; ++u) {
#pragma HLS UNROLL
                        uint32_t qw = active[u] ? packed[base[u] + 8 + i] : 0u;
                        for (int o = 0; o < 8; ++o) {
#pragma HLS UNROLL
                            int q = (int)((qw >> (4 * o)) & 0xFu);
                            acc[u][o][lane] +=
                                (float)(q - (int)zero[u][o]) *
                                (xv * scale[u][o]);
                        }
                    }
                }
            }

            // 8-input adder tree per output channel.
            for (int u = 0; u < 4; ++u) {
#pragma HLS UNROLL
                int ob = ob0 + u;
                if (ob < out_blocks) {
                    for (int o = 0; o < 8; ++o) {
#pragma HLS UNROLL
                        float s0 = acc[u][o][0] + acc[u][o][1];
                        float s1 = acc[u][o][2] + acc[u][o][3];
                        float s2 = acc[u][o][4] + acc[u][o][5];
                        float s3 = acc[u][o][6] + acc[u][o][7];
                        y[ob * 8 + o] = (s0 + s1) + (s2 + s3);
                    }
                }
            }
        }
    }
}
