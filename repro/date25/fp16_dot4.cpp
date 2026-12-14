#include "fp16_dot4.h"

static inline float half_to_float(uint16_t h) {
    uint32_t sign = (uint32_t)(h & 0x8000u) << 16;
    uint32_t exp = (h >> 10) & 0x1fu;
    uint32_t mant = h & 0x3ffu;
    uint32_t bits;

    if (exp == 0) {
        if (mant == 0) {
            bits = sign;
        } else {
            // Subnormal half: normalize into an FP32 normal.
            exp = 1;
            while ((mant & 0x400u) == 0) {
                mant <<= 1;
                exp--;
            }
            mant &= 0x3ffu;
            bits = sign | ((exp + 112u) << 23) | (mant << 13);
        }
    } else if (exp == 31) {
        bits = sign | 0x7f800000u | (mant << 13);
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

static inline float beat_lane(ap_uint<128> beat, int lane) {
#pragma HLS INLINE
    return half_to_float((uint16_t)beat.range(lane * 16 + 15, lane * 16));
}

extern "C" void fp16_gemv4_128(const ap_uint<128> *x,
                               const ap_uint<128> *w0,
                               const ap_uint<128> *w1,
                               const ap_uint<128> *w2,
                               const ap_uint<128> *w3,
                               float *y,
                               int rows) {
#pragma HLS INTERFACE m_axi port = x offset = slave bundle = gmem_x depth = 16
#pragma HLS INTERFACE m_axi port = w0 offset = slave bundle = gmem_w0 depth = 1024
#pragma HLS INTERFACE m_axi port = w1 offset = slave bundle = gmem_w1 depth = 1024
#pragma HLS INTERFACE m_axi port = w2 offset = slave bundle = gmem_w2 depth = 1024
#pragma HLS INTERFACE m_axi port = w3 offset = slave bundle = gmem_w3 depth = 1024
#pragma HLS INTERFACE m_axi port = y offset = slave bundle = gmem_y depth = 256
#pragma HLS INTERFACE s_axilite port = rows
#pragma HLS INTERFACE s_axilite port = return

    float xf[128];
#pragma HLS ARRAY_PARTITION variable = xf complete dim = 1

    // Cache the activation vector once for all output rows.
    for (int b = 0; b < 16; ++b) {
#pragma HLS UNROLL
        ap_uint<128> xb = x[b];
        for (int k = 0; k < 8; ++k) {
#pragma HLS UNROLL
            xf[b * 8 + k] = beat_lane(xb, k);
        }
    }

    for (int r = 0; r < rows; ++r) {
#pragma HLS PIPELINE II = 4
        float g0 = 0.0f, g1 = 0.0f, g2 = 0.0f, g3 = 0.0f;
        for (int b = 0; b < 4; ++b) {
#pragma HLS UNROLL
            ap_uint<128> a0 = w0[r * 4 + b];
            ap_uint<128> a1 = w1[r * 4 + b];
            ap_uint<128> a2 = w2[r * 4 + b];
            ap_uint<128> a3 = w3[r * 4 + b];
            for (int k = 0; k < 8; ++k) {
#pragma HLS UNROLL
                g0 += xf[b * 8 + k] * beat_lane(a0, k);
                g1 += xf[32 + b * 8 + k] * beat_lane(a1, k);
                g2 += xf[64 + b * 8 + k] * beat_lane(a2, k);
                g3 += xf[96 + b * 8 + k] * beat_lane(a3, k);
            }
        }
        y[r] = (g0 + g1) + (g2 + g3);
    }
}
