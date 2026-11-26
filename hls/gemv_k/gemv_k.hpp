/* gemv_k.hpp —— v5 K-quant GEMV 核的可移植 C 模型接口
 *
 * 这是 v5 核的「黄金模型」：HLS 实现（gemv_k_hls.cpp）在 C 仿真与协同仿真里拿它当参照，
 * llama.cpp 的 ggml-fpga 后端在仿真模式下直接调用它。它在主机上只用 g++ 就能编译，不依赖任何库。
 *
 * 算法出处：llama.cpp 的通用（标量）内核，ggml/src/ggml-cpu/quants.c 里的
 *   ggml_vec_dot_q2_K_q8_K_generic、ggml_vec_dot_q3_K_q8_K_generic、
 *   ggml_vec_dot_q4_K_q8_K_generic、ggml_vec_dot_q6_K_q8_K_generic，
 * 以及 ggml/src/ggml-quants.c 里的 quantize_row_q8_K_ref（都在 commit f5027fb 读过）。
 * 整数部分和与浮点合成顺序都照通用内核写：主机对拍（host/check_gemv_k.cpp）要求逐位相同。
 * 设计出处：docs/archive/qwen3-8b/deployment-plan.md §3.4、§4.1。
 */
#pragma once

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* GGML 类型值（与 ggml.h 的枚举一致） */
#define GEMV_K_Q2_K 10
#define GEMV_K_Q3_K 11
#define GEMV_K_Q4_K 12
#define GEMV_K_Q6_K 14

#define GEMV_K_QK 256     /* 超块大小 */

/* 浮点合成时不许编译器把「乘再加」融合成 FMA：融合会少一次舍入，与通用内核不再逐位相同。
 * GCC 用函数属性；clang 系（含 Vitis HLS）不认这个属性，HLS 侧由 RTL 的乘法、加法分离来保证。 */
#if defined(__GNUC__) && !defined(__clang__)
#define GEMV_K_NO_FMA __attribute__((optimize("fp-contract=off")))
#else
#define GEMV_K_NO_FMA
#endif

/* 与 llama.cpp 的 block_q8_K 同布局（ggml-common.h）：float d、256 个 int8、16 个 int16 的分组和。 */
typedef struct {
    float   d;
    int8_t  qs[GEMV_K_QK];
    int16_t bsums[GEMV_K_QK / 16];
} gemv_k_q8k;

/* 一个 256 权重块的整数部分和。lane 的划分照通用内核：
 *   Q3_K、Q6_K：16 权重一组，每组前 8 个进 lane[0..7]、后 8 个再进 lane[0..7]，所以 lane[l] 收的是
 *               下标 ≡ l (mod 8) 与下标 ≡ l+8 (mod 16) 的权重；
 *   Q4_K：32 权重一组，4 个 8 元小组依次进 lane[0..7]；
 *   Q2_K：整块只有 1 个整数和，放在 lane[0]（通用内核里的 isum），summs 是 mins 那一项。 */
typedef struct {
    int32_t summs;    /* Q2_K：Σ bsums[j]·(scales[j]>>4)；Q4_K：Σ bsums[j]·mins[j>>1]；Q3_K、Q6_K：0 */
    int32_t lane[8];
} gemv_k_block_sums;

/* 行累加器。通用内核把每块的「d × lane」先累进 8 条浮点车道，最后按 lane[0] 到 lane[7] 顺序相加；
 * base 是与车道无关的那一项（Q2_K 的 dall·isum − dmin·summs，Q4_K 的 −dmin·summs）。 */
typedef struct {
    float lane[8];
    float base;
} gemv_k_row_acc;

/* 四种类型是否支持 */
int gemv_k_supported(int wtype);
const char *gemv_k_type_name(int wtype);
/* 一个 256 权重块在 GGUF 里的字节数：84 / 110 / 144 / 210 */
int gemv_k_block_bytes(int wtype);

/* —— 单个权重与 scale 的解法（HLS 展开后逐个调用；上面的模型按循环调用，对拍时两条路都验） —— */
/* 第 idx 个权重解出来的整数值：Q2_K 0..3；Q3_K −4..3；Q4_K 0..15；Q6_K −32..31 */
int gemv_k_weight_at(int wtype, const uint8_t * w, int idx);
/* 第 group 个 16 权重组的整数 scale：Q2_K 为 scales[group] & 0xF；Q3_K 为 6 位 scale 减 32；Q6_K 为 int8；Q4_K 不用（见下） */
int gemv_k_scale_at(int wtype, const uint8_t * w, int group16);
/* Q4_K：第 group 个 32 权重组的 scale 与 min */
int gemv_k_scale32_at(const uint8_t * w, int group32);
int gemv_k_min32_at(const uint8_t * w, int group32);
/* summs 那一项里乘 bsums[j] 的整数：Q2_K 为 scales[j] >> 4（16 个）；Q4_K 为 mins[j >> 1]；其余 0 */
int gemv_k_summs_scale_at(int wtype, const uint8_t * w, int j);
/* 块首的 fp16 位模式：d 与 dmin（Q3_K、Q6_K 没有 dmin，返回 0） */
uint16_t gemv_k_d_bits(int wtype, const uint8_t * w);
uint16_t gemv_k_dmin_bits(int wtype, const uint8_t * w);
float gemv_k_f16_to_f32(uint16_t h);

/* 与 llama.cpp 的 quantize_row_q8_K_ref 相同：F32 行 → Q8_K 块数组（k 是 256 的倍数） */
void gemv_k_quantize_row_q8k(const float * x, gemv_k_q8k * y, int k);
/* 一个块的整数部分和 */
void gemv_k_calc_block_sums(int wtype, const uint8_t * w, const gemv_k_q8k * x, gemv_k_block_sums * out);
/* 行累加：init → 每块 add → final */
void gemv_k_acc_init(gemv_k_row_acc * acc);
void gemv_k_acc_add_block(int wtype, gemv_k_row_acc * acc, const uint8_t * w, const gemv_k_q8k * x);
float gemv_k_acc_final(int wtype, const gemv_k_row_acc * acc);
/* 一行：K 个权重（256 的倍数）对 K 个 Q8_K 激活 */
float gemv_k_dot_row(int wtype, int k, const void * w, const gemv_k_q8k * x);
/* 矩阵级：y[i] = Σ_k w[i][k]·x[k]。w 是 M 行 × K 个权重，GGUF 的行优先连续块数组；x 是 F32 激活行。 */
void gemv_k_gemv_f32(int wtype, int m, int k, const void * w, const float * x, float * y);

#ifdef __cplusplus
}
#endif
