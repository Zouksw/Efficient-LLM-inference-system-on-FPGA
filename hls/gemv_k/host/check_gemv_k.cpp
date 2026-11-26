// check_gemv_k.cpp —— v5 K-quant GEMV 核可移植模型的主机对拍（方案 S4 的第 ① 项）
//
// 参照是 llama.cpp 的通用（标量）内核。为了不依赖 llama.cpp 的构建，下面「参照实现」一节把
// ggml/src/ggml-cpu/quants.c 的四个 ggml_vec_dot_*_K_q8_K_generic 与 ggml/src/ggml-quants.c 的
// quantize_row_q8_K_ref、nearest_int 照抄（commit f5027fb）。只去掉了用不着的跨度参数、restrict 限定与断言，
// 把 GGML_RESTRICT 等宏换成等价写法；算术语句一个没动。程序会先核对这几段源码的指纹：
// 上游改了这几行，对拍就报「参照漂移」而不是悄悄比错东西。
//
// 检查项（任何一项不符都打印明细并以非零退出）：
//   1) 参照源码指纹
//   2) fp16 → fp32 转换对全部 65536 个位模式逐位相同
//   3) 四种类型各几千个随机 256 权重块：整数部分和（summs 与 8 条车道）与通用内核的中间量逐位相同；
//      行结果（单块）与通用内核的浮点结果逐位相同
//   4) 随机行：K ∈ {1024, 2560, 3072, 4096, 9728, 12288}，行结果与通用内核逐位相同
//   5) 矩阵级接口 gemv_k_gemv_f32 与「quantize_row_q8_K_ref + 通用内核逐行」逐位相同
//   6) HLS 要逐个展开调用的那组小函数（gemv_k_weight_at 等）算出的车道和，与模型按循环算出的一致
// 通过时打印一行 GEMV_K_HOST_CHECK PASSED。

#include "gemv_k.hpp"

#include <cassert>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <map>
#include <sstream>
#include <string>
#include <vector>

#define QK_K 256
#define UNUSED(x) (void) (x)
#ifndef MIN
#define MIN(a, b) ((a) < (b) ? (a) : (b))
#endif

// =====================================================================
// 参照实现：块布局（ggml-common.h）与通用内核（ggml-cpu/quants.c、ggml-quants.c）
// =====================================================================

typedef uint16_t ggml_half_t;

typedef struct {
    uint8_t scales[QK_K / 16];
    uint8_t qs[QK_K / 4];
    ggml_half_t d;
    ggml_half_t dmin;
} block_q2_K;

typedef struct {
    uint8_t hmask[QK_K / 8];
    uint8_t qs[QK_K / 4];
    uint8_t scales[12];
    ggml_half_t d;
} block_q3_K;

typedef struct {
    ggml_half_t d;
    ggml_half_t dmin;
    uint8_t scales[12];
    uint8_t qs[QK_K / 2];
} block_q4_K;

typedef struct {
    uint8_t ql[QK_K / 2];
    uint8_t qh[QK_K / 4];
    int8_t scales[QK_K / 16];
    ggml_half_t d;
} block_q6_K;

typedef struct {
    float d;
    int8_t qs[QK_K];
    int16_t bsums[QK_K / 16];
} block_q8_K;

static_assert(sizeof(block_q2_K) == 84, "wrong q2_K block size");
static_assert(sizeof(block_q3_K) == 110, "wrong q3_K block size");
static_assert(sizeof(block_q4_K) == 144, "wrong q4_K block size");
static_assert(sizeof(block_q6_K) == 210, "wrong q6_K block size");
static_assert(sizeof(block_q8_K) == 292, "wrong q8_K block size");
static_assert(sizeof(gemv_k_q8k) == sizeof(block_q8_K), "gemv_k_q8k must match block_q8_K");

// GGML_CPU_FP16_TO_FP32：参照侧用编译器自带的半精度类型做转换（与被测的 gemv_k_f16_to_f32 是两套实现）
#if defined(__x86_64__) || defined(__i386__)
#define GGML_HALF_NATIVE _Float16
#elif defined(__aarch64__) || defined(__arm__)
#define GGML_HALF_NATIVE __fp16
#endif

#ifdef GGML_HALF_NATIVE
static inline float GGML_CPU_FP16_TO_FP32(ggml_half_t h) {
    GGML_HALF_NATIVE v;
    memcpy(&v, &h, sizeof v);
    return (float) v;
}
#else
// 没有原生半精度时退回与 gemv_k_f16_to_f32 相同的算法（这一项检查此时只是自洽）
static inline float GGML_CPU_FP16_TO_FP32(ggml_half_t h) { return gemv_k_f16_to_f32(h); }
#endif

// ---- ggml/src/ggml-quants.c:621-626 ----
static inline int nearest_int(float fval) {
    float val = fval + 12582912.f;
    int i;
    memcpy(&i, &val, sizeof(int));
    return (i & 0x007fffff) - 0x00400000;
}

// ---- ggml/src/ggml-quants.c:2769-2806 ----
static void quantize_row_q8_K_ref(const float *x, block_q8_K *y, int64_t k) {
    const int64_t nb = k / QK_K;

    for (int i = 0; i < nb; i++) {
        float max = 0;
        float amax = 0;
        for (int j = 0; j < QK_K; ++j) {
            float ax = fabsf(x[j]);
            if (ax > amax) {
                amax = ax;
                max = x[j];
            }
        }
        if (!amax) {
            y[i].d = 0;
            memset(y[i].qs, 0, QK_K);
            x += QK_K;
            continue;
        }
        const float iscale = -127.f / max;
        for (int j = 0; j < QK_K; ++j) {
            int v = nearest_int(iscale * x[j]);
            y[i].qs[j] = MIN(127, v);
        }
        for (int j = 0; j < QK_K / 16; ++j) {
            int sum = 0;
            for (int ii = 0; ii < 16; ++ii) {
                sum += y[i].qs[j * 16 + ii];
            }
            y[i].bsums[j] = sum;
        }
        y[i].d = 1 / iscale;
        x += QK_K;
    }
}

// ---- ggml/src/ggml-cpu/quants.c:565-615 ----
static void ggml_vec_dot_q2_K_q8_K_generic(int n, float *s, const void *vx, const void *vy, int nrc) {
    assert(nrc == 1);
    UNUSED(nrc);

    const block_q2_K *x = (const block_q2_K *) vx;
    const block_q8_K *y = (const block_q8_K *) vy;

    const int nb = n / QK_K;

    float sumf = 0;

    for (int i = 0; i < nb; ++i) {
        const uint8_t *q2 = x[i].qs;
        const int8_t *q8 = y[i].qs;
        const uint8_t *sc = x[i].scales;

        int summs = 0;
        for (int j = 0; j < 16; ++j) {
            summs += y[i].bsums[j] * (sc[j] >> 4);
        }

        const float dall = y[i].d * GGML_CPU_FP16_TO_FP32(x[i].d);
        const float dmin = y[i].d * GGML_CPU_FP16_TO_FP32(x[i].dmin);

        int isum = 0;
        int is = 0;
        int d;
        for (int k = 0; k < QK_K / 128; ++k) {
            int shift = 0;
            for (int j = 0; j < 4; ++j) {
                d = sc[is++] & 0xF;
                int isuml = 0;
                for (int l = 0; l < 16; ++l) isuml += q8[l] * ((q2[l] >> shift) & 3);
                isum += d * isuml;
                d = sc[is++] & 0xF;
                isuml = 0;
                for (int l = 16; l < 32; ++l) isuml += q8[l] * ((q2[l] >> shift) & 3);
                isum += d * isuml;
                shift += 2;
                q8 += 32;
            }
            q2 += 32;
        }
        sumf += dall * isum - dmin * summs;
    }
    *s = sumf;
}

// ---- ggml/src/ggml-cpu/quants.c:617-694 ----
static void ggml_vec_dot_q3_K_q8_K_generic(int n, float *s, const void *vx, const void *vy, int nrc) {
    assert(nrc == 1);
    UNUSED(nrc);

    const uint32_t kmask1 = 0x03030303;
    const uint32_t kmask2 = 0x0f0f0f0f;

    const block_q3_K *x = (const block_q3_K *) vx;
    const block_q8_K *y = (const block_q8_K *) vy;

    const int nb = n / QK_K;

    int8_t aux8[QK_K];
    int16_t aux16[8];
    float sums[8];
    int32_t aux32[8];
    memset(sums, 0, 8 * sizeof(float));

    uint32_t auxs[4];
    const int8_t *scales = (const int8_t *) auxs;

    float sumf = 0;
    for (int i = 0; i < nb; ++i) {
        const uint8_t *q3 = x[i].qs;
        const uint8_t *hm = x[i].hmask;
        const int8_t *q8 = y[i].qs;
        memset(aux32, 0, 8 * sizeof(int32_t));
        int8_t *a = aux8;
        uint8_t m = 1;
        for (int j = 0; j < QK_K; j += 128) {
            for (int l = 0; l < 32; ++l) a[l] = q3[l] & 3;
            for (int l = 0; l < 32; ++l) a[l] -= (hm[l] & m ? 0 : 4);
            a += 32;
            m <<= 1;
            for (int l = 0; l < 32; ++l) a[l] = (q3[l] >> 2) & 3;
            for (int l = 0; l < 32; ++l) a[l] -= (hm[l] & m ? 0 : 4);
            a += 32;
            m <<= 1;
            for (int l = 0; l < 32; ++l) a[l] = (q3[l] >> 4) & 3;
            for (int l = 0; l < 32; ++l) a[l] -= (hm[l] & m ? 0 : 4);
            a += 32;
            m <<= 1;
            for (int l = 0; l < 32; ++l) a[l] = (q3[l] >> 6) & 3;
            for (int l = 0; l < 32; ++l) a[l] -= (hm[l] & m ? 0 : 4);
            a += 32;
            m <<= 1;
            q3 += 32;
        }
        a = aux8;

        memcpy(auxs, x[i].scales, 12);
        uint32_t tmp = auxs[2];
        auxs[2] = ((auxs[0] >> 4) & kmask2) | (((tmp >> 4) & kmask1) << 4);
        auxs[3] = ((auxs[1] >> 4) & kmask2) | (((tmp >> 6) & kmask1) << 4);
        auxs[0] = (auxs[0] & kmask2) | (((tmp >> 0) & kmask1) << 4);
        auxs[1] = (auxs[1] & kmask2) | (((tmp >> 2) & kmask1) << 4);
        for (int j = 0; j < QK_K / 16; ++j) {
            for (int l = 0; l < 8; ++l) aux16[l] = q8[l] * a[l];
            for (int l = 0; l < 8; ++l) aux32[l] += (scales[j] - 32) * aux16[l];
            q8 += 8;
            a += 8;
            for (int l = 0; l < 8; ++l) aux16[l] = q8[l] * a[l];
            for (int l = 0; l < 8; ++l) aux32[l] += (scales[j] - 32) * aux16[l];
            q8 += 8;
            a += 8;
        }
        const float d = GGML_CPU_FP16_TO_FP32(x[i].d) * y[i].d;
        for (int l = 0; l < 8; ++l) sums[l] += d * aux32[l];
    }
    for (int l = 0; l < 8; ++l) sumf += sums[l];
    *s = sumf;
}

// ---- ggml/src/ggml-cpu/quants.c:696-769 ----
static void ggml_vec_dot_q4_K_q8_K_generic(int n, float *s, const void *vx, const void *vy, int nrc) {
    assert(nrc == 1);
    UNUSED(nrc);

    const block_q4_K *x = (const block_q4_K *) vx;
    const block_q8_K *y = (const block_q8_K *) vy;

    const int nb = n / QK_K;

    static const uint32_t kmask1 = 0x3f3f3f3f;
    static const uint32_t kmask2 = 0x0f0f0f0f;
    static const uint32_t kmask3 = 0x03030303;

    uint32_t utmp[4];

    const uint8_t *scales = (const uint8_t *) &utmp[0];
    const uint8_t *mins = (const uint8_t *) &utmp[2];

    int8_t aux8[QK_K];
    int16_t aux16[8];
    float sums[8];
    int32_t aux32[8];
    memset(sums, 0, 8 * sizeof(float));

    float sumf = 0;
    for (int i = 0; i < nb; i++) {
        const uint8_t *q4 = x[i].qs;
        const int8_t *q8 = y[i].qs;
        memset(aux32, 0, 8 * sizeof(int32_t));
        int8_t *a = aux8;
        for (int j = 0; j < QK_K / 64; ++j) {
            for (int l = 0; l < 32; ++l) a[l] = (int8_t) (q4[l] & 0xF);
            a += 32;
            for (int l = 0; l < 32; ++l) a[l] = (int8_t) (q4[l] >> 4);
            a += 32;
            q4 += 32;
        }
        memcpy(utmp, x[i].scales, 12);
        utmp[3] = ((utmp[2] >> 4) & kmask2) | (((utmp[1] >> 6) & kmask3) << 4);
        const uint32_t uaux = utmp[1] & kmask1;
        utmp[1] = (utmp[2] & kmask2) | (((utmp[0] >> 6) & kmask3) << 4);
        utmp[2] = uaux;
        utmp[0] &= kmask1;

        int sumi = 0;
        for (int j = 0; j < QK_K / 16; ++j) sumi += y[i].bsums[j] * mins[j / 2];
        a = aux8;
        int is = 0;
        for (int j = 0; j < QK_K / 32; ++j) {
            int32_t scale = scales[is++];
            for (int l = 0; l < 8; ++l) aux16[l] = q8[l] * a[l];
            for (int l = 0; l < 8; ++l) aux32[l] += scale * aux16[l];
            q8 += 8;
            a += 8;
            for (int l = 0; l < 8; ++l) aux16[l] = q8[l] * a[l];
            for (int l = 0; l < 8; ++l) aux32[l] += scale * aux16[l];
            q8 += 8;
            a += 8;
            for (int l = 0; l < 8; ++l) aux16[l] = q8[l] * a[l];
            for (int l = 0; l < 8; ++l) aux32[l] += scale * aux16[l];
            q8 += 8;
            a += 8;
            for (int l = 0; l < 8; ++l) aux16[l] = q8[l] * a[l];
            for (int l = 0; l < 8; ++l) aux32[l] += scale * aux16[l];
            q8 += 8;
            a += 8;
        }
        const float d = GGML_CPU_FP16_TO_FP32(x[i].d) * y[i].d;
        for (int l = 0; l < 8; ++l) sums[l] += d * aux32[l];
        const float dmin = GGML_CPU_FP16_TO_FP32(x[i].dmin) * y[i].d;
        sumf -= dmin * sumi;
    }
    for (int l = 0; l < 8; ++l) sumf += sums[l];
    *s = sumf;
}

// ---- ggml/src/ggml-cpu/quants.c:851-904 ----
static void ggml_vec_dot_q6_K_q8_K_generic(int n, float *s, const void *vx, const void *vy, int nrc) {
    assert(nrc == 1);
    UNUSED(nrc);

    const block_q6_K *x = (const block_q6_K *) vx;
    const block_q8_K *y = (const block_q8_K *) vy;

    const int nb = n / QK_K;

    int8_t aux8[QK_K];
    int16_t aux16[8];
    float sums[8];
    int32_t aux32[8];
    memset(sums, 0, 8 * sizeof(float));

    float sumf = 0;
    for (int i = 0; i < nb; i++) {
        const uint8_t *q4 = x[i].ql;
        const uint8_t *qh = x[i].qh;
        const int8_t *q8 = y[i].qs;
        memset(aux32, 0, 8 * sizeof(int32_t));
        int8_t *a = aux8;
        for (int j = 0; j < QK_K; j += 128) {
            for (int l = 0; l < 32; ++l) {
                a[l + 0] = (int8_t) ((q4[l + 0] & 0xF) | (((qh[l] >> 0) & 3) << 4)) - 32;
                a[l + 32] = (int8_t) ((q4[l + 32] & 0xF) | (((qh[l] >> 2) & 3) << 4)) - 32;
                a[l + 64] = (int8_t) ((q4[l + 0] >> 4) | (((qh[l] >> 4) & 3) << 4)) - 32;
                a[l + 96] = (int8_t) ((q4[l + 32] >> 4) | (((qh[l] >> 6) & 3) << 4)) - 32;
            }
            a += 128;
            q4 += 64;
            qh += 32;
        }
        a = aux8;
        int is = 0;
        for (int j = 0; j < QK_K / 16; ++j) {
            int scale = x[i].scales[is++];
            for (int l = 0; l < 8; ++l) aux16[l] = q8[l] * a[l];
            for (int l = 0; l < 8; ++l) aux32[l] += scale * aux16[l];
            q8 += 8;
            a += 8;
            for (int l = 0; l < 8; ++l) aux16[l] = q8[l] * a[l];
            for (int l = 0; l < 8; ++l) aux32[l] += scale * aux16[l];
            q8 += 8;
            a += 8;
        }
        const float d = GGML_CPU_FP16_TO_FP32(x[i].d) * y[i].d;
        for (int l = 0; l < 8; ++l) sums[l] += d * aux32[l];
    }
    for (int l = 0; l < 8; ++l) sumf += sums[l];
    *s = sumf;
}

static float ref_dot(int wtype, int n, const void *w, const void *x) {
    float s = 0.0f;
    switch (wtype) {
        case GEMV_K_Q2_K: ggml_vec_dot_q2_K_q8_K_generic(n, &s, w, x, 1); break;
        case GEMV_K_Q3_K: ggml_vec_dot_q3_K_q8_K_generic(n, &s, w, x, 1); break;
        case GEMV_K_Q4_K: ggml_vec_dot_q4_K_q8_K_generic(n, &s, w, x, 1); break;
        case GEMV_K_Q6_K: ggml_vec_dot_q6_K_q8_K_generic(n, &s, w, x, 1); break;
        default: abort();
    }
    return s;
}

// 单块的整数中间量：把上面各内核第一轮循环（i = 0）里「浮点合成之前」的部分原样再写一遍。
// 结构上必须与上面的内核逐句对应，改一处就要改两处。
static void ref_block_sums(int wtype, const uint8_t *wbytes, const block_q8_K *y, int32_t *summs_out, int32_t *lane) {
    int8_t aux8[QK_K];
    int16_t aux16[8];
    int32_t aux32[8];
    memset(aux32, 0, 8 * sizeof(int32_t));
    int32_t summs = 0;
    const int8_t *q8 = y->qs;
    switch (wtype) {
        case GEMV_K_Q2_K: {
            const block_q2_K *x = (const block_q2_K *) wbytes;
            const uint8_t *q2 = x->qs;
            const uint8_t *sc = x->scales;
            for (int j = 0; j < 16; ++j) summs += y->bsums[j] * (sc[j] >> 4);
            int isum = 0;
            int is = 0;
            int d;
            for (int k = 0; k < QK_K / 128; ++k) {
                int shift = 0;
                for (int j = 0; j < 4; ++j) {
                    d = sc[is++] & 0xF;
                    int isuml = 0;
                    for (int l = 0; l < 16; ++l) isuml += q8[l] * ((q2[l] >> shift) & 3);
                    isum += d * isuml;
                    d = sc[is++] & 0xF;
                    isuml = 0;
                    for (int l = 16; l < 32; ++l) isuml += q8[l] * ((q2[l] >> shift) & 3);
                    isum += d * isuml;
                    shift += 2;
                    q8 += 32;
                }
                q2 += 32;
            }
            aux32[0] = isum;
            break;
        }
        case GEMV_K_Q3_K: {
            const block_q3_K *x = (const block_q3_K *) wbytes;
            const uint32_t kmask1 = 0x03030303;
            const uint32_t kmask2 = 0x0f0f0f0f;
            uint32_t auxs[4];
            const int8_t *scales = (const int8_t *) auxs;
            const uint8_t *q3 = x->qs;
            const uint8_t *hm = x->hmask;
            int8_t *a = aux8;
            uint8_t m = 1;
            for (int j = 0; j < QK_K; j += 128) {
                for (int l = 0; l < 32; ++l) a[l] = q3[l] & 3;
                for (int l = 0; l < 32; ++l) a[l] -= (hm[l] & m ? 0 : 4);
                a += 32;
                m <<= 1;
                for (int l = 0; l < 32; ++l) a[l] = (q3[l] >> 2) & 3;
                for (int l = 0; l < 32; ++l) a[l] -= (hm[l] & m ? 0 : 4);
                a += 32;
                m <<= 1;
                for (int l = 0; l < 32; ++l) a[l] = (q3[l] >> 4) & 3;
                for (int l = 0; l < 32; ++l) a[l] -= (hm[l] & m ? 0 : 4);
                a += 32;
                m <<= 1;
                for (int l = 0; l < 32; ++l) a[l] = (q3[l] >> 6) & 3;
                for (int l = 0; l < 32; ++l) a[l] -= (hm[l] & m ? 0 : 4);
                a += 32;
                m <<= 1;
                q3 += 32;
            }
            a = aux8;
            memcpy(auxs, x->scales, 12);
            uint32_t tmp = auxs[2];
            auxs[2] = ((auxs[0] >> 4) & kmask2) | (((tmp >> 4) & kmask1) << 4);
            auxs[3] = ((auxs[1] >> 4) & kmask2) | (((tmp >> 6) & kmask1) << 4);
            auxs[0] = (auxs[0] & kmask2) | (((tmp >> 0) & kmask1) << 4);
            auxs[1] = (auxs[1] & kmask2) | (((tmp >> 2) & kmask1) << 4);
            for (int j = 0; j < QK_K / 16; ++j) {
                for (int l = 0; l < 8; ++l) aux16[l] = q8[l] * a[l];
                for (int l = 0; l < 8; ++l) aux32[l] += (scales[j] - 32) * aux16[l];
                q8 += 8;
                a += 8;
                for (int l = 0; l < 8; ++l) aux16[l] = q8[l] * a[l];
                for (int l = 0; l < 8; ++l) aux32[l] += (scales[j] - 32) * aux16[l];
                q8 += 8;
                a += 8;
            }
            break;
        }
        case GEMV_K_Q4_K: {
            const block_q4_K *x = (const block_q4_K *) wbytes;
            static const uint32_t kmask1 = 0x3f3f3f3f;
            static const uint32_t kmask2 = 0x0f0f0f0f;
            static const uint32_t kmask3 = 0x03030303;
            uint32_t utmp[4];
            const uint8_t *scales = (const uint8_t *) &utmp[0];
            const uint8_t *mins = (const uint8_t *) &utmp[2];
            const uint8_t *q4 = x->qs;
            int8_t *a = aux8;
            for (int j = 0; j < QK_K / 64; ++j) {
                for (int l = 0; l < 32; ++l) a[l] = (int8_t) (q4[l] & 0xF);
                a += 32;
                for (int l = 0; l < 32; ++l) a[l] = (int8_t) (q4[l] >> 4);
                a += 32;
                q4 += 32;
            }
            memcpy(utmp, x->scales, 12);
            utmp[3] = ((utmp[2] >> 4) & kmask2) | (((utmp[1] >> 6) & kmask3) << 4);
            const uint32_t uaux = utmp[1] & kmask1;
            utmp[1] = (utmp[2] & kmask2) | (((utmp[0] >> 6) & kmask3) << 4);
            utmp[2] = uaux;
            utmp[0] &= kmask1;
            int sumi = 0;
            for (int j = 0; j < QK_K / 16; ++j) sumi += y->bsums[j] * mins[j / 2];
            summs = sumi;
            a = aux8;
            int is = 0;
            for (int j = 0; j < QK_K / 32; ++j) {
                int32_t scale = scales[is++];
                for (int l = 0; l < 8; ++l) aux16[l] = q8[l] * a[l];
                for (int l = 0; l < 8; ++l) aux32[l] += scale * aux16[l];
                q8 += 8;
                a += 8;
                for (int l = 0; l < 8; ++l) aux16[l] = q8[l] * a[l];
                for (int l = 0; l < 8; ++l) aux32[l] += scale * aux16[l];
                q8 += 8;
                a += 8;
                for (int l = 0; l < 8; ++l) aux16[l] = q8[l] * a[l];
                for (int l = 0; l < 8; ++l) aux32[l] += scale * aux16[l];
                q8 += 8;
                a += 8;
                for (int l = 0; l < 8; ++l) aux16[l] = q8[l] * a[l];
                for (int l = 0; l < 8; ++l) aux32[l] += scale * aux16[l];
                q8 += 8;
                a += 8;
            }
            break;
        }
        case GEMV_K_Q6_K: {
            const block_q6_K *x = (const block_q6_K *) wbytes;
            const uint8_t *q4 = x->ql;
            const uint8_t *qh = x->qh;
            int8_t *a = aux8;
            for (int j = 0; j < QK_K; j += 128) {
                for (int l = 0; l < 32; ++l) {
                    a[l + 0] = (int8_t) ((q4[l + 0] & 0xF) | (((qh[l] >> 0) & 3) << 4)) - 32;
                    a[l + 32] = (int8_t) ((q4[l + 32] & 0xF) | (((qh[l] >> 2) & 3) << 4)) - 32;
                    a[l + 64] = (int8_t) ((q4[l + 0] >> 4) | (((qh[l] >> 4) & 3) << 4)) - 32;
                    a[l + 96] = (int8_t) ((q4[l + 32] >> 4) | (((qh[l] >> 6) & 3) << 4)) - 32;
                }
                a += 128;
                q4 += 64;
                qh += 32;
            }
            a = aux8;
            int is = 0;
            for (int j = 0; j < QK_K / 16; ++j) {
                int scale = x->scales[is++];
                for (int l = 0; l < 8; ++l) aux16[l] = q8[l] * a[l];
                for (int l = 0; l < 8; ++l) aux32[l] += scale * aux16[l];
                q8 += 8;
                a += 8;
                for (int l = 0; l < 8; ++l) aux16[l] = q8[l] * a[l];
                for (int l = 0; l < 8; ++l) aux32[l] += scale * aux16[l];
                q8 += 8;
                a += 8;
            }
            break;
        }
        default:
            abort();
    }
    *summs_out = summs;
    for (int l = 0; l < 8; ++l) lane[l] = aux32[l];
}

// =====================================================================
// 测试数据与检查
// =====================================================================

static uint32_t lcg_state = 2463534242u;

static uint32_t lcg() {
    lcg_state = lcg_state * 1664525u + 1013904223u;
    return lcg_state;
}

static float frand() {
    // [-1, 1) 的浮点数
    return ((int) (lcg() >> 8) - (1 << 23)) / (float) (1 << 23);
}

static uint16_t f32_to_f16_bits(float f) {
    // 精度无关紧要：两边读的是同一串位
    union { float f; uint32_t u; } v;
    v.f = f;
    const uint32_t sign = (v.u >> 16) & 0x8000;
    const int32_t exp = ((v.u >> 23) & 0xFF) - 127 + 15;
    const uint32_t man = v.u & 0x7FFFFF;
    if (exp <= 0) return (uint16_t) sign;
    if (exp >= 31) return (uint16_t) (sign | 0x7C00);
    return (uint16_t) (sign | ((uint32_t) exp << 10) | (man >> 13));
}

static void random_f16_at(uint8_t *p) {
    // 取 1e-4 到 1 之间的值，避免 NaN/Inf
    const uint16_t h = f32_to_f16_bits(1e-4f + 0.9999f * (lcg() / (float) 0xFFFFFFFFu));
    p[0] = (uint8_t) (h & 0xFF);
    p[1] = (uint8_t) (h >> 8);
}

static void random_weight_block(int wtype, uint8_t *w) {
    const int bs = gemv_k_block_bytes(wtype);
    for (int i = 0; i < bs; ++i) w[i] = (uint8_t) lcg();
    switch (wtype) {
        case GEMV_K_Q2_K: random_f16_at(w + 80); random_f16_at(w + 82); break;
        case GEMV_K_Q3_K: random_f16_at(w + 108); break;
        case GEMV_K_Q4_K: random_f16_at(w + 0); random_f16_at(w + 2); break;
        case GEMV_K_Q6_K: random_f16_at(w + 208); break;
        default: break;
    }
}

static uint64_t fnv1a(const std::string &text) {
    uint64_t h = 0xcbf29ce484222325ull;
    for (unsigned char c : text) {
        h ^= c;
        h *= 0x100000001b3ull;
    }
    return h;
}

static std::string read_lines(const char *path, int first, int last) {
    std::ifstream in(path, std::ios::binary);
    if (!in) {
        fprintf(stderr, "读不到 %s\n", path);
        exit(2);
    }
    std::stringstream ss;
    ss << in.rdbuf();
    std::string all = ss.str();
    std::string crlf = "\r\n";
    size_t at;
    while ((at = all.find(crlf)) != std::string::npos) all.replace(at, 2, "\n");
    std::vector<std::string> lines;
    size_t start = 0;
    while (true) {
        size_t nl = all.find('\n', start);
        if (nl == std::string::npos) {
            lines.push_back(all.substr(start));
            break;
        }
        lines.push_back(all.substr(start, nl - start));
        start = nl + 1;
    }
    if ((int) lines.size() < last) {
        fprintf(stderr, "%s 只有 %zu 行，不够 %d\n", path, lines.size(), last);
        exit(2);
    }
    std::string out;
    for (int i = first - 1; i < last; ++i) {
        out += lines[i];
        if (i + 1 < last) out += '\n';
    }
    return out;
}

static int failures = 0;
static std::map<std::string, int> failure_by_kind;

static void report_mismatch(const char *what, int wtype, int case_no, const char *detail) {
    const std::string key = std::string(what) + "/" + gemv_k_type_name(wtype);
    if (failure_by_kind[key] < 3) {
        fprintf(stderr, "MISMATCH %-12s %-5s case %d: %s\n", what, gemv_k_type_name(wtype), case_no, detail);
    }
    failure_by_kind[key]++;
    failures++;
}

// 两边都是 NaN 就算相同：参照用的编译器半精度转换会把信号 NaN 静默化，负载位不同但都是 NaN；
// 真实权重里 d、dmin 从来不是 NaN
static bool same_float(float a, float b) {
    if (std::isnan(a) && std::isnan(b)) return true;
    return memcmp(&a, &b, sizeof(float)) == 0;
}

// HLS 展开后逐个调用的那组小函数算出的车道和
static void helper_block_sums(int wtype, const uint8_t *w, const gemv_k_q8k *x, gemv_k_block_sums *out) {
    int32_t lane[8] = { 0, 0, 0, 0, 0, 0, 0, 0 };
    int32_t summs = 0;
    for (int idx = 0; idx < GEMV_K_QK; ++idx) {
        const int a = gemv_k_weight_at(wtype, w, idx);
        const int s = (wtype == GEMV_K_Q4_K) ? gemv_k_scale32_at(w, idx >> 5) : gemv_k_scale_at(wtype, w, idx >> 4);
        const int l = (wtype == GEMV_K_Q2_K) ? 0 : (idx & 7);
        lane[l] += s * x->qs[idx] * a;
    }
    for (int j = 0; j < 16; ++j) summs += x->bsums[j] * gemv_k_summs_scale_at(wtype, w, j);
    out->summs = summs;
    for (int l = 0; l < 8; ++l) out->lane[l] = lane[l];
}

int main(int argc, char **argv) {
    if (argc != 9) {
        fprintf(stderr, "用法：check_gemv_k <quants.c> <ggml-quants.c> <指纹×6>\n");
        return 2;
    }
    const char *quants_c = argv[1];
    const char *ggml_quants_c = argv[2];
    const uint64_t expect[6] = { strtoull(argv[3], nullptr, 16), strtoull(argv[4], nullptr, 16), strtoull(argv[5], nullptr, 16),
                                 strtoull(argv[6], nullptr, 16), strtoull(argv[7], nullptr, 16), strtoull(argv[8], nullptr, 16) };
    struct { const char *file; int first, last; const char *what; } ranges[6] = {
        { quants_c, 565, 615, "ggml_vec_dot_q2_K_q8_K_generic" },
        { quants_c, 617, 694, "ggml_vec_dot_q3_K_q8_K_generic" },
        { quants_c, 696, 769, "ggml_vec_dot_q4_K_q8_K_generic" },
        { quants_c, 851, 904, "ggml_vec_dot_q6_K_q8_K_generic" },
        { ggml_quants_c, 621, 626, "nearest_int" },
        { ggml_quants_c, 2769, 2806, "quantize_row_q8_K_ref" },
    };

    // 1) 参照源码指纹
    for (int i = 0; i < 6; ++i) {
        const uint64_t got = fnv1a(read_lines(ranges[i].file, ranges[i].first, ranges[i].last));
        if (got != expect[i]) {
            fprintf(stderr, "参照漂移：%s %s:%d-%d 的指纹是 %016llx，本程序照抄时是 %016llx\n", ranges[i].what, ranges[i].file,
                    ranges[i].first, ranges[i].last, (unsigned long long) got, (unsigned long long) expect[i]);
            fprintf(stderr, "上游改了这几行：请对照新源码重新核对「参照实现」一节，再更新 run_host_check.sh 里的指纹。\n");
            return 3;
        }
    }

    // 2) fp16 → fp32
    for (uint32_t h = 0; h < 65536; ++h) {
        float a = gemv_k_f16_to_f32((uint16_t) h);
        float b = GGML_CPU_FP16_TO_FP32((uint16_t) h);
        if (!same_float(a, b)) {
            report_mismatch("fp16→fp32", GEMV_K_Q2_K, (int) h, "位模式不同");
        }
    }

    const int types[4] = { GEMV_K_Q2_K, GEMV_K_Q3_K, GEMV_K_Q4_K, GEMV_K_Q6_K };
    const int kCases[] = { 1024, 2560, 3072, 4096, 9728, 12288 };
    const int blocks_per_type = 3000;
    long block_checks = 0, row_checks = 0, mat_checks = 0;

    for (int ti = 0; ti < 4; ++ti) {
        const int t = types[ti];
        const int bs = gemv_k_block_bytes(t);

        // 3) 单块：整数中间量 + 浮点结果
        for (int n = 0; n < blocks_per_type; ++n) {
            uint8_t w[256];
            block_q8_K x8;
            random_weight_block(t, w);
            float xf[GEMV_K_QK];
            for (int j = 0; j < GEMV_K_QK; ++j) xf[j] = 2.0f * frand();
            quantize_row_q8_K_ref(xf, &x8, GEMV_K_QK);

            const float ref = ref_dot(t, GEMV_K_QK, w, &x8);
            const float got = gemv_k_dot_row(t, GEMV_K_QK, w, (gemv_k_q8k *) &x8);
            if (!same_float(ref, got)) {
                char msg[96];
                snprintf(msg, sizeof msg, "浮点 期望 %a(%g) 得到 %a(%g)", ref, ref, got, got);
                report_mismatch("单块浮点", t, n, msg);
            }
            int32_t rsumms, rl[8];
            gemv_k_block_sums gl, hl;
            ref_block_sums(t, w, &x8, &rsumms, rl);
            gemv_k_calc_block_sums(t, w, (gemv_k_q8k *) &x8, &gl);
            helper_block_sums(t, w, (gemv_k_q8k *) &x8, &hl);
            if (rsumms != gl.summs || memcmp(rl, gl.lane, sizeof rl) != 0) {
                char msg[160];
                snprintf(msg, sizeof msg, "整数和 期望 summs=%d lane=%d,%d,%d,%d,%d,%d,%d,%d 得到 summs=%d lane=%d,%d,%d,%d,%d,%d,%d,%d",
                         rsumms, rl[0], rl[1], rl[2], rl[3], rl[4], rl[5], rl[6], rl[7],
                         gl.summs, gl.lane[0], gl.lane[1], gl.lane[2], gl.lane[3], gl.lane[4], gl.lane[5], gl.lane[6], gl.lane[7]);
                report_mismatch("单块整数和", t, n, msg);
            }
            if (gl.summs != hl.summs || memcmp(gl.lane, hl.lane, sizeof gl.lane) != 0) {
                report_mismatch("单块小函数", t, n, "gemv_k_weight_at 等小函数算出的车道和与按循环算的不一致");
            }
            block_checks++;
        }

        // 4) 随机行
        for (int kc = 0; kc < 6; ++kc) {
            const int k = kCases[kc];
            const int nb = k / GEMV_K_QK;
            std::vector<uint8_t> row((size_t) nb * bs);
            for (int b = 0; b < nb; ++b) random_weight_block(t, row.data() + (size_t) b * bs);
            std::vector<float> xf(k);
            for (int j = 0; j < k; ++j) xf[j] = 2.0f * frand();
            std::vector<block_q8_K> x8(nb);
            quantize_row_q8_K_ref(xf.data(), x8.data(), k);
            const float ref = ref_dot(t, k, row.data(), x8.data());
            const float got = gemv_k_dot_row(t, k, row.data(), (gemv_k_q8k *) x8.data());
            if (!same_float(ref, got)) {
                char msg[96];
                snprintf(msg, sizeof msg, "K=%d 浮点 期望 %a 得到 %a", k, ref, got);
                report_mismatch("随机行", t, kc, msg);
            }
            row_checks++;

            // 5) 矩阵级
            const int m = 1 + (int) (lcg() % 257);
            std::vector<uint8_t> mat((size_t) m * nb * bs);
            for (size_t i = 0; i < mat.size(); i += bs) random_weight_block(t, mat.data() + i);
            std::vector<float> y(m), yref(m);
            gemv_k_gemv_f32(t, m, k, mat.data(), xf.data(), y.data());
            for (int r = 0; r < m; ++r) {
                yref[r] = ref_dot(t, k, mat.data() + (size_t) r * nb * bs, x8.data());
                if (!same_float(y[r], yref[r])) {
                    char msg[110];
                    snprintf(msg, sizeof msg, "K=%d M=%d 第 %d 行 期望 %a 得到 %a", k, m, r, yref[r], y[r]);
                    report_mismatch("矩阵级", t, kc, msg);
                }
            }
            mat_checks += m;
        }
    }

    if (failures > 0) {
        for (const auto &kv : failure_by_kind) {
            fprintf(stderr, "  %-24s %d 处\n", kv.first.c_str(), kv.second);
        }
        fprintf(stderr, "GEMV_K_HOST_CHECK FAILED：共 %d 处不一致\n", failures);
        return 1;
    }
    printf("GEMV_K_HOST_CHECK PASSED: 单块 %ld（整数和与浮点逐位相同），随机行 %ld，矩阵级行 %ld，fp16 全部 65536 个位模式\n",
           block_checks, row_checks, mat_checks);
    return 0;
}
