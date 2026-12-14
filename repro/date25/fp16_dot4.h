#ifndef FP16_DOT4_H
#define FP16_DOT4_H

#include <ap_int.h>

// 128-lane FP16 GEMV: x is 16 x 128-bit beats (128 halves).  Each of the
// four weight ports supplies 32 halves per row = 4 x 128-bit beats.
extern "C" void fp16_gemv4_128(const ap_uint<128> *x,
                               const ap_uint<128> *w0,
                               const ap_uint<128> *w1,
                               const ap_uint<128> *w2,
                               const ap_uint<128> *w3,
                               float *y,
                               int rows);

#endif
