// gemv_int8.cpp —— WP1 M1：INT8 解码 GEMV 算子（batch=1，访存受限场景）
//
// 目标：把 A53 上算力受限的 INT8 GEMV 搬到 PL，权重流式读入，
//       激活向量驻留片上，乘加阵列按 UNROLL 并行展开。
// 维度：Qwen3-0.6B hidden=1024（v1 先做方阵 1024×1024，
//       FFN 的 1024×3072 / 3072×1024 为同模板实例化，后续加入）
#include "gemv_int8.hpp"

template <int N_IN, int N_OUT, int UNROLL>
void gemv_core(const w_t *W, const w_t *x, acc_t *y) {
    // 激活向量预取：N_IN=1024 字节，驻留 BRAM
    int16_t xbuf[N_IN];
#pragma HLS ARRAY_PARTITION variable=xbuf cyclic factor=UNROLL
X_RD:
    for (int i = 0; i < N_IN; i++) {
#pragma HLS PIPELINE II=1
        xbuf[i] = (int16_t)x[i];
    }

ROW:
    for (int o = 0; o < N_OUT; o++) {
        acc_t acc = 0;
    COL:
        for (int i = 0; i < N_IN; i += UNROLL) {
#pragma HLS PIPELINE II=1
        UNROLL_L:
            for (int u = 0; u < UNROLL; u++) {
#pragma HLS UNROLL
                acc += (int16_t)W[o * N_IN + i + u] * xbuf[i + u];
            }
        }
        y[o] = acc;
    }
}

// ---------------- 顶层：带 AXI 接口的可综合入口 ----------------
extern "C" void gemv_1024(const w_t *W, const w_t *x, acc_t *y) {
#pragma HLS INTERFACE m_axi port=W offset=slave bundle=gmem0 depth=1024*1024
#pragma HLS INTERFACE m_axi port=x offset=slave bundle=gmem1 depth=1024
#pragma HLS INTERFACE m_axi port=y offset=slave bundle=gmem0 depth=1024
#pragma HLS INTERFACE s_axilite port=W
#pragma HLS INTERFACE s_axilite port=x
#pragma HLS INTERFACE s_axilite port=y
#pragma HLS INTERFACE s_axilite port=return
    gemv_core<1024, 1024, 8>(W, x, y);
}
