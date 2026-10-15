#pragma once
#include <ap_int.h>

using w_t   = ap_int<8>;    // INT8 权重/激活
using acc_t = ap_int<32>;   // INT32 累加

// 解码阶段核心算子：y[N_OUT] = W[N_OUT][N_IN] · x[N_IN]
// W 行主序，双 128bit 宽读流式过 PL（W1 = W0 + 16B，奇偶字交错）；
// x 预取到片上缓冲（cyclic 划分）
// LANES = 每拍处理字节数（16 的倍数），v3 = 32（2×128bit 双端口）
template <int N_IN, int N_OUT, int LANES>
void gemv_core(const w_t *W0, const w_t *W1, const w_t *x, acc_t *y);

// 顶层（定义在 gemv_int8.cpp，供 TB 与综合共用声明）
extern "C" void gemv_1024(const w_t *W0, const w_t *W1,
                          const w_t *x, acc_t *y);
