/* gemm_tiled_q2k.h —— Qwen3-8B prefill 的 Q2_K weight-stationary tiled GEMM 黄金模型
 *
 * 这不是 v5 GEMV 的替代品，而是 P2 的“先算清楚”模型：
 *   Y[M x T] = W[M x K] * X[K x T]
 * 其中 W 是 Q2_K 块（每 256 个权重 84 字节），X 是 T 行 F32 激活（每行 K 个）。
 *
 * 计算顺序刻意与 gemv_k.hpp 的单行 GEMV 保持一致：
 *   - 每个权重块先解码一次（w[256] + 16 个 scale + 16 个 min scale + d/dmin）；
 *   - 同一个解码块对 T 行激活复用，分别累加 T 组 base；
 *   - 每个输出元素的 block 累加顺序不变，因此可与 gemv_k_gemv_f32 逐位对拍。
 *
 * 数据布局：
 *   w: M 行 × K 列的 Q2_K 块，行优先连续；每行 K/256 个块。
 *   x: T 行 × K 列的 F32，行优先连续（每个 token 一行）。
 *   y: M 行 × T 列的 F32，行优先连续；y[i*T + t]。
 */
#ifndef GEMM_TILED_Q2K_H
#define GEMM_TILED_Q2K_H

#include <stdint.h>

#include "gemv_k.hpp"

#ifdef __cplusplus
extern "C" {
#endif

#define GEMV_K_TILE_MAX 32

/* 一个 Q2_K 块解码后的权重表示。d/dmin 已转成 float，避免在 T 行循环里反复解 fp16。 */
typedef struct {
    int8_t  w[GEMV_K_QK];      /* 0..3 */
    uint8_t scale[16];         /* scales[g] & 0xF */
    uint8_t min_scale[16];     /* scales[g] >> 4 */
    float   d;
    float   dmin;
} gemv_k_q2k_decoded_block;

/* 把一个 84 字节的 Q2_K 块解码到 out。 */
void gemv_k_q2k_decode_block(const uint8_t * w, gemv_k_q2k_decoded_block * out);

/* 解码块 × 一个 Q8_K 激活块，累加到 *base。数学顺序与 v5 的 Q2_K 路径一致。 */
void gemv_k_q2k_add_decoded_block(const gemv_k_q2k_decoded_block * w,
                                  const gemv_k_q8k * x, float * base);

/* tiled GEMM：tile_t 取 8/16/32；tile_t 只影响权重复用粒度，不改变每个输出的累加顺序。
 * 返回 0 成功；-1 参数不合法（K 非 256 倍数、超过 12288、tile 不在 1..32 等）。 */
int gemv_k_gemm_q2k_tiled(int m, int k, int t, const void * w,
                          const float * x, float * y, int tile_t);

#ifdef __cplusplus
}
#endif

#endif /* GEMM_TILED_Q2K_H */
