// gemv_int8.cpp —— WP1 M1：INT8 解码 GEMV 算子 v4（扁平化流式版）
//
// 演进史（1024×1024 INT8 GEMV，等效权重带宽 = 1MB / 延迟）：
//   v1  逐字节加载 + UNROLL=8      → II=8，10ns，10.5ms，~0.10 GB/s
//   v2  2×64bit 宽读                → II=2， 4ns，0.594ms，1.77 GB/s（端口 64bit 下限）
//   v2a 128bit 宽读                 → II=1， 4ns，0.332ms，3.16 GB/s（单端口上限）
//   v3  双 128bit 端口（LANES=32）  → II=1， 4ns，0.238ms，4.41 GB/s（行开销 14 拍/行）
//   v4  段循环扁平化（去行边界）+ y 写回挪 gmem1 → 目标 ~7.9 GB/s（M1 验收 ≥8 GB/s）
// 关键观察：W 在 DDR 中本就是连续 1MB 流；行边界纯粹是软件结构，
//   扁平化后 1024×32 段一气呵成，段间零开销，AXI 突发跨行连续。
// 维度：Qwen3-0.6B hidden=1024（方阵 1024×1024；FFN 同模板实例化后续加入）
// 约束：W 基址需 16 字节对齐；W1 = W0 + 16 字节（行内奇偶 128bit 字交错）
#include "gemv_int8.hpp"

// 取宽字第 k 字节为 int8（补码位型截断，C 仿真与综合语义一致）
template <int BW>
static inline int8_t b8(const ap_uint<BW> &w, int k) {
#pragma HLS INLINE
    return (int8_t)(uint8_t)(w >> (8 * k));
}

// LANES=32：每拍两个 128bit 宽字（W0 偶字 + W1 奇字）= 32×int8 并行乘加
template <int N_IN, int N_OUT, int LANES>
void gemv_core(const w_t *W0, const w_t *W1, const w_t *x, acc_t *y) {
    using word_t = ap_uint<128>;            // 每端口每拍一个 128bit 字
    constexpr int HALF = LANES / 2;         // 每字承载字节数 = 16
    constexpr int SEGS = N_IN / LANES;      // 每行段数 = 32（2 的幂，位运算取模）

    // W 的全局宽字视图（跨行连续流，无行指针）
    const word_t *p0 = reinterpret_cast<const word_t *>(W0);
    const word_t *p1 = reinterpret_cast<const word_t *>(W1);

    // 激活向量预取：128bit 宽读（64 拍 vs 逐字节 1024 拍），驻留片上；
    // cyclic 划分保证 SEG 每拍 LANES 路并发读
    int16_t xbuf[N_IN];
#pragma HLS ARRAY_PARTITION variable=xbuf cyclic factor=LANES
    const ap_uint<128> *xw = reinterpret_cast<const ap_uint<128> *>(x);
X_RD:
    for (int c = 0; c < N_IN / 16; c++) {
#pragma HLS PIPELINE II=1
        const ap_uint<128> xseg = xw[c];
        for (int l = 0; l < 16; l++) {
#pragma HLS UNROLL
            xbuf[c * 16 + l] =
                (int16_t)(int8_t)(uint8_t)(xseg >> (8 * l));
        }
    }

    // 扁平段循环：s = 段全局序号，行号 o = s >> 5，行内段号 c = s & 31
    acc_t acc = 0;
    int cur_o = 0;
SEG:
    for (int s = 0; s < N_OUT * SEGS; s++) {
#pragma HLS PIPELINE II=1
        const int o = s >> 5;               // SEGS=32 → 移位/掩码，无除法器
        const int c = s & (SEGS - 1);
        if (o != cur_o) {                   // 行切换：交上一行结果，累加器清零
            y[cur_o] = acc;
            acc = 0;
            cur_o = o;
        }
        // 扁平流寻址：段 s 覆盖字节 [32s, 32s+32)，前半字 p0[2s]、后半字 p1[2s]
        const word_t w_lo = p0[s * 2];
        const word_t w_hi = p1[s * 2];
    MAC:
        for (int l = 0; l < LANES; l++) {
#pragma HLS UNROLL
            const word_t &w = (l < HALF) ? w_lo : w_hi;
            acc += (int)b8(w, l & (HALF - 1)) * xbuf[c * LANES + l];
        }
    }
    y[N_OUT - 1] = acc;                     // 收尾交最后一行
}

// ---------------- 顶层：带 AXI 接口的可综合入口 ----------------
extern "C" void gemv_1024(const w_t *W0, const w_t *W1,
                          const w_t *x, acc_t *y) {
#pragma HLS INTERFACE m_axi port=W0 offset=slave bundle=gmem0 depth=1024*1024
#pragma HLS INTERFACE m_axi port=W1 offset=slave bundle=gmem2 depth=1024*1024
#pragma HLS INTERFACE m_axi port=x offset=slave bundle=gmem1 depth=1024
#pragma HLS INTERFACE m_axi port=y offset=slave bundle=gmem1 depth=1024
#pragma HLS INTERFACE s_axilite port=W0
#pragma HLS INTERFACE s_axilite port=W1
#pragma HLS INTERFACE s_axilite port=x
#pragma HLS INTERFACE s_axilite port=y
#pragma HLS INTERFACE s_axilite port=return
    gemv_core<1024, 1024, 32>(W0, W1, x, y);
}
