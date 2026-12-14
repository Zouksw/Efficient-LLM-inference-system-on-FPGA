#ifndef AWQ_MACRO_GEMV_H
#define AWQ_MACRO_GEMV_H

#include <cstdint>

// GS=64: one macro = 8 output channels x 64 inputs.
// Beat 0: 8 x fp16 scales; beat 1: 8 x int4 zeros + 96-bit pad;
// beats 2..17: 16 x 128-bit qweight beats (4 x uint32 each).
static const int AWQ_GS = 64;
static const int AWQ_MACRO_WORDS = 8 + (AWQ_GS / 4) * 4;  // 72 uint32 = 288 B

// packed: num_macros consecutive macros in group-major order:
//   macro index = group * (out_features/8) + output_block.
// x: (num_macros / (out_features/8)) * 64 activations.
// y: out_features floats.
extern "C" void awq_macro_gemv(const uint32_t *packed, int num_macros,
                               int out_features, const float *x, float *y);

#endif
