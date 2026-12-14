#ifndef AWQ_MACRO_GEMV4X_H
#define AWQ_MACRO_GEMV4X_H

#include <ap_int.h>

// Four weight ports, each feeding one MACRO_MAC.  A macro is 18 x 128-bit
// beats: 1 scale beat, 1 zero beat, 16 qweight beats (4 uint32 each).
// Port p owns output blocks b = 4*t + p; port streams are contiguous:
//   beat_index = (group * blocks4 + t) * 18
// x is [num_groups * 64] floats, y is [blocks * 8] floats.
extern "C" void awq_macro_gemv4x(const ap_uint<128> *w0,
                                 const ap_uint<128> *w1,
                                 const ap_uint<128> *w2,
                                 const ap_uint<128> *w3,
                                 const float *x,
                                 float *y,
                                 int num_groups,
                                 int blocks);

#endif
