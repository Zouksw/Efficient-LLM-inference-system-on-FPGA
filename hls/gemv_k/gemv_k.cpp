/* gemv_k.cpp —— v5 K-quant GEMV 核的可移植 C 模型（接口与出处见 gemv_k.hpp）
 *
 * 四种 GGUF 块的布局（llama.cpp ggml/src/ggml-common.h，QK_K = 256，小端）：
 *   Q2_K（84 字节）  scales[16]  qs[64]              d(fp16) dmin(fp16)
 *   Q3_K（110 字节） hmask[32]   qs[64]  scales[12]  d(fp16)
 *   Q4_K（144 字节） d(fp16) dmin(fp16) scales[12]  qs[128]
 *   Q6_K（210 字节） ql[128]     qh[64]  scales[16](int8)  d(fp16)
 */
#if defined(__clang__)
#pragma clang fp contract(off)      // clang 认不了 gemv_k.hpp 里的 GCC 属性，用它自己的开关
#endif
#include "gemv_k.hpp"

#include <math.h>
#include <string.h>

/* 偏移表：[类型序号][0]=scales 的偏移，[1]=quants 的偏移；类型序号 0..3 对应 Q2_K、Q3_K、Q4_K、Q6_K */
static const int kScaleOff[4] = { 0, 96, 4, 192 };
static const int kQuantOff[4]  = { 16, 32, 16, 0 };

static inline int type_slot(int wtype) {
    return wtype == GEMV_K_Q2_K ? 0 : wtype == GEMV_K_Q3_K ? 1 : wtype == GEMV_K_Q4_K ? 2 : 3;
}

static inline uint16_t load_f16(const uint8_t * p) {
    return (uint16_t)(p[0] | (p[1] << 8));
}

int gemv_k_supported(int wtype) {
    return wtype == GEMV_K_Q2_K || wtype == GEMV_K_Q3_K || wtype == GEMV_K_Q4_K || wtype == GEMV_K_Q6_K;
}

const char *gemv_k_type_name(int wtype) {
    switch (wtype) {
        case GEMV_K_Q2_K: return "Q2_K";
        case GEMV_K_Q3_K: return "Q3_K";
        case GEMV_K_Q4_K: return "Q4_K";
        case GEMV_K_Q6_K: return "Q6_K";
        default:          return "?";
    }
}

int gemv_k_block_bytes(int wtype) {
    switch (wtype) {
        case GEMV_K_Q2_K: return 84;
        case GEMV_K_Q3_K: return 110;
        case GEMV_K_Q4_K: return 144;
        case GEMV_K_Q6_K: return 210;
        default:          return 0;
    }
}

/* IEEE 754 half → single，逐位精确 */
float gemv_k_f16_to_f32(uint16_t h) {
    const uint32_t sign = (uint32_t)(h >> 15) << 31;
    const uint32_t exp  = (h >> 10) & 0x1F;
    const uint32_t man  = h & 0x3FF;
    uint32_t bits;
    if (exp == 0) {
        if (man == 0) {
            bits = sign;
        } else {
            /* 次正规数：先规格化 */
            uint32_t m = man;
            int e = 0;
            while ((m & 0x400) == 0) {
                m <<= 1;
                e++;
            }
            bits = sign | ((uint32_t)(113 - e) << 23) | ((m & 0x3FF) << 13);
        }
    } else if (exp == 31) {
        bits = sign | 0x7F800000u | (man << 13);
    } else {
        bits = sign | ((exp + 112) << 23) | (man << 13);
    }
    float f;
    memcpy(&f, &bits, 4);
    return f;
}

/* Q3_K 的 16 个 6 位 scale（j = 4q + b）：低 4 位在 scales[4·(q mod 2) + b] 的第 q div 2 个半字节里，
 * 高 2 位在 scales[8+b] 的第 2q、2q+1 位。通用内核用完就减 32，取值 −32..31。 */
static inline int q3k_scale(const uint8_t * w, int j) {
    const uint8_t * sc = w + kScaleOff[1];
    const int b = j & 3;
    const int q = j >> 2;
    const int lo = (sc[4 * (q & 1) + b] >> (4 * (q >> 1))) & 0xF;
    const int hi = (sc[8 + b] >> (2 * q)) & 3;
    return (lo | (hi << 4)) - 32;
}

/* Q4_K 的 8 个 6 位 scale 与 8 个 6 位 min（通用内核里那段 utmp 重排的等价写法） */
static inline int q4k_scale32(const uint8_t * w, int j) {
    const uint8_t * sc = w + kScaleOff[2];
    return (j < 4) ? (sc[j] & 0x3F) : ((sc[8 + j - 4] & 0xF) | (((sc[j - 4] >> 6) & 3) << 4));
}

static inline int q4k_min32(const uint8_t * w, int j) {
    const uint8_t * sc = w + kScaleOff[2];
    return (j < 4) ? (sc[4 + j] & 0x3F)
                   : (((sc[8 + j - 4] >> 4) & 0xF) | (((sc[4 + j - 4] >> 6) & 3) << 4));
}

int gemv_k_weight_at(int wtype, const uint8_t * w, int idx) {
    const int slot = type_slot(wtype);
    const uint8_t * q = w + kQuantOff[slot];
    const int l = idx & 31;
    switch (wtype) {
        case GEMV_K_Q2_K:
            /* 128 权重大块 → 32 字节；32 权重小组 → 2 位的平面 */
            return (q[(idx >> 7) * 32 + l] >> (2 * ((idx >> 5) & 3))) & 3;
        case GEMV_K_Q3_K: {
            const uint8_t * hm = w;
            const int h = idx >> 7, p = (idx >> 5) & 3;
            const int two = (q[h * 32 + l] >> (2 * p)) & 3;
            const int hi  = (hm[l] >> (p + 4 * h)) & 1;
            return two - (hi ? 0 : 4);
        }
        case GEMV_K_Q4_K: {
            /* 32 权重小组 c = idx/32：偶数小组取低半字节，奇数小组取高半字节 */
            const int c = idx >> 5;
            const uint8_t byte = q[(c >> 1) * 32 + l];
            return (c & 1) ? (byte >> 4) : (byte & 0xF);
        }
        case GEMV_K_Q6_K: {
            const uint8_t * qh = w + 128;
            const int h = idx >> 7, quarter = (idx >> 5) & 3;
            const uint8_t lowb = q[h * 64 + (quarter & 1) * 32 + l];
            const int low = (quarter < 2) ? (lowb & 0xF) : (lowb >> 4);
            const int hi = (qh[h * 32 + l] >> (2 * quarter)) & 3;
            return (low | (hi << 4)) - 32;
        }
        default:
            return 0;
    }
}

int gemv_k_scale_at(int wtype, const uint8_t * w, int group16) {
    switch (wtype) {
        case GEMV_K_Q2_K: return w[group16] & 0xF;
        case GEMV_K_Q3_K: return q3k_scale(w, group16);
        case GEMV_K_Q6_K: return (int)(int8_t)w[kScaleOff[3] + group16];
        default:          return 0;
    }
}

int gemv_k_scale32_at(const uint8_t * w, int group32) {
    return q4k_scale32(w, group32);
}

int gemv_k_min32_at(const uint8_t * w, int group32) {
    return q4k_min32(w, group32);
}

int gemv_k_summs_scale_at(int wtype, const uint8_t * w, int j) {
    switch (wtype) {
        case GEMV_K_Q2_K: return w[j] >> 4;
        case GEMV_K_Q4_K: return q4k_min32(w, j >> 1);
        default:          return 0;
    }
}

uint16_t gemv_k_d_bits(int wtype, const uint8_t * w) {
    switch (wtype) {
        case GEMV_K_Q2_K: return load_f16(w + 80);
        case GEMV_K_Q3_K: return load_f16(w + 108);
        case GEMV_K_Q4_K: return load_f16(w + 0);
        case GEMV_K_Q6_K: return load_f16(w + 208);
        default:          return 0;
    }
}

uint16_t gemv_k_dmin_bits(int wtype, const uint8_t * w) {
    switch (wtype) {
        case GEMV_K_Q2_K: return load_f16(w + 82);
        case GEMV_K_Q4_K: return load_f16(w + 2);
        default:          return 0;
    }
}

/* 与 ggml/src/ggml-quants.c 的 nearest_int 相同：借浮点加法的舍入做到「四舍六入五成双」 */
static inline int nearest_int(float fval) {
    float val = fval + 12582912.0f;
    int i;
    memcpy(&i, &val, 4);
    return (i & 0x007fffff) - 0x00400000;
}

/* 与 quantize_row_q8_K_ref 逐句相同。全零块那一条分支照 ref 不写 bsums（ref 里是沿用缓冲区原有内容）：
 * 真实激活里不会出现全零的 256 元组，但这里保持一致，后端才好用 llama.cpp 自己的量化函数。 */
void gemv_k_quantize_row_q8k(const float * x, gemv_k_q8k * y, int k) {
    const int nb = k / GEMV_K_QK;
    for (int i = 0; i < nb; i++) {
        float max = 0.0f;
        float amax = 0.0f;
        for (int j = 0; j < GEMV_K_QK; ++j) {
            const float ax = fabsf(x[j]);
            if (ax > amax) {
                amax = ax;
                max = x[j];
            }
        }
        if (!amax) {
            y[i].d = 0.0f;
            memset(y[i].qs, 0, GEMV_K_QK);
            x += GEMV_K_QK;
            continue;
        }
        const float iscale = -127.0f / max;
        for (int j = 0; j < GEMV_K_QK; ++j) {
            const int v = nearest_int(iscale * x[j]);
            y[i].qs[j] = v < 127 ? v : 127;
        }
        for (int j = 0; j < GEMV_K_QK / 16; ++j) {
            int sum = 0;
            for (int ii = 0; ii < 16; ++ii) {
                sum += y[i].qs[j * 16 + ii];
            }
            y[i].bsums[j] = (int16_t)sum;
        }
        y[i].d = 1.0f / iscale;
        x += GEMV_K_QK;
    }
}

/* 一个块的整数部分和。整数加法与顺序无关，所以这里按「先逐权重乘、再按组求和、再乘 scale」写，
 * 与通用内核的累加顺序不同，但结果相同。prod[] 是逐权重的 int8 × 解量化值。 */
void gemv_k_calc_block_sums(int wtype, const uint8_t * w, const gemv_k_q8k * x, gemv_k_block_sums * out) {
    int32_t prod[GEMV_K_QK];
    int32_t lane[8] = { 0, 0, 0, 0, 0, 0, 0, 0 };
    int32_t summs = 0;
    const int8_t * q8 = x->qs;
    int g, l;

    switch (wtype) {
        case GEMV_K_Q2_K: {
            const uint8_t * sc = w;
            const uint8_t * qs = w + kQuantOff[0];
            for (int chunk = 0; chunk < 2; ++chunk) {
                for (int plane = 0; plane < 4; ++plane) {
                    for (l = 0; l < 32; ++l) {
                        const int at = chunk * 128 + plane * 32 + l;
                        prod[at] = q8[at] * ((qs[chunk * 32 + l] >> (2 * plane)) & 3);
                    }
                }
            }
            for (g = 0; g < 16; ++g) {
                int32_t gsum = 0;
                for (l = 0; l < 16; ++l) gsum += prod[g * 16 + l];
                lane[0] += (sc[g] & 0xF) * gsum;
                summs += x->bsums[g] * (sc[g] >> 4);
            }
            break;
        }
        case GEMV_K_Q3_K: {
            const uint8_t * hm = w;
            const uint8_t * qs = w + kQuantOff[1];
            for (int h = 0; h < 2; ++h) {
                for (int p = 0; p < 4; ++p) {
                    for (l = 0; l < 32; ++l) {
                        const int at = h * 128 + p * 32 + l;
                        const int two = (qs[h * 32 + l] >> (2 * p)) & 3;
                        const int hi  = (hm[l] >> (p + 4 * h)) & 1;
                        prod[at] = q8[at] * (two - (hi ? 0 : 4));
                    }
                }
            }
            for (g = 0; g < 16; ++g) {
                const int32_t s = q3k_scale(w, g);
                for (l = 0; l < 8; ++l) lane[l] += s * (prod[g * 16 + l] + prod[g * 16 + 8 + l]);
            }
            break;
        }
        case GEMV_K_Q4_K: {
            const uint8_t * qs = w + kQuantOff[2];
            for (int c = 0; c < 8; ++c) {
                for (l = 0; l < 32; ++l) {
                    const uint8_t byte = qs[(c >> 1) * 32 + l];
                    prod[c * 32 + l] = q8[c * 32 + l] * ((c & 1) ? (byte >> 4) : (byte & 0xF));
                }
            }
            for (int j = 0; j < 8; ++j) {
                const int32_t s = q4k_scale32(w, j);
                for (l = 0; l < 8; ++l) {
                    lane[l] += s * (prod[j * 32 + l] + prod[j * 32 + 8 + l] + prod[j * 32 + 16 + l] + prod[j * 32 + 24 + l]);
                }
                summs += x->bsums[2 * j] * q4k_min32(w, j) + x->bsums[2 * j + 1] * q4k_min32(w, j);
            }
            break;
        }
        case GEMV_K_Q6_K: {
            const uint8_t * ql = w;
            const uint8_t * qh = w + 128;
            for (int h = 0; h < 2; ++h) {
                for (int quarter = 0; quarter < 4; ++quarter) {
                    for (l = 0; l < 32; ++l) {
                        const int at = h * 128 + quarter * 32 + l;
                        const uint8_t lowb = ql[h * 64 + (quarter & 1) * 32 + l];
                        const int low = (quarter < 2) ? (lowb & 0xF) : (lowb >> 4);
                        const int hi  = (qh[h * 32 + l] >> (2 * quarter)) & 3;
                        prod[at] = q8[at] * ((low | (hi << 4)) - 32);
                    }
                }
            }
            for (g = 0; g < 16; ++g) {
                const int32_t s = (int8_t)w[kScaleOff[3] + g];
                for (l = 0; l < 8; ++l) lane[l] += s * (prod[g * 16 + l] + prod[g * 16 + 8 + l]);
            }
            break;
        }
        default:
            break;
    }
    for (l = 0; l < 8; ++l) out->lane[l] = lane[l];
    out->summs = summs;
}

void gemv_k_acc_init(gemv_k_row_acc * acc) {
    for (int l = 0; l < 8; ++l) acc->lane[l] = 0.0f;
    acc->base = 0.0f;
}

GEMV_K_NO_FMA void gemv_k_acc_add_block(int wtype, gemv_k_row_acc * acc, const uint8_t * w, const gemv_k_q8k * x) {
    gemv_k_block_sums s;
    gemv_k_calc_block_sums(wtype, w, x, &s);
    switch (wtype) {
        case GEMV_K_Q2_K: {
            /* 通用内核：sumf += dall * isum - dmin * summs */
            const float dall = x->d * gemv_k_f16_to_f32(gemv_k_d_bits(wtype, w));
            const float dmin = x->d * gemv_k_f16_to_f32(gemv_k_dmin_bits(wtype, w));
            acc->base += dall * (float)s.lane[0] - dmin * (float)s.summs;
            break;
        }
        case GEMV_K_Q3_K:
        case GEMV_K_Q6_K:
        case GEMV_K_Q4_K: {
            /* 通用内核：sums[l] += d * aux32[l] */
            const float d = gemv_k_f16_to_f32(gemv_k_d_bits(wtype, w)) * x->d;
            for (int l = 0; l < 8; ++l) acc->lane[l] += d * (float)s.lane[l];
            if (wtype == GEMV_K_Q4_K) {
                /* 通用内核：sumf -= dmin * sumi */
                const float dmin = gemv_k_f16_to_f32(gemv_k_dmin_bits(wtype, w)) * x->d;
                acc->base -= dmin * (float)s.summs;
            }
            break;
        }
        default:
            break;
    }
}

GEMV_K_NO_FMA float gemv_k_acc_final(int wtype, const gemv_k_row_acc * acc) {
    if (wtype == GEMV_K_Q2_K) return acc->base;
    float sumf = acc->base;
    for (int l = 0; l < 8; ++l) sumf += acc->lane[l];
    return sumf;
}

float gemv_k_dot_row(int wtype, int k, const void * w, const gemv_k_q8k * x) {
    const int nb = k / GEMV_K_QK;
    const int bs = gemv_k_block_bytes(wtype);
    gemv_k_row_acc acc;
    gemv_k_acc_init(&acc);
    const uint8_t * wp = (const uint8_t *)w;
    for (int i = 0; i < nb; ++i) {
        gemv_k_acc_add_block(wtype, &acc, wp + (size_t)i * bs, x + i);
    }
    return gemv_k_acc_final(wtype, &acc);
}

void gemv_k_gemv_f32(int wtype, int m, int k, const void * w, const float * x, float * y) {
    const int nb = k / GEMV_K_QK;
    gemv_k_q8k q8[48]; /* K ≤ 12288 → 48 块 */
    gemv_k_quantize_row_q8k(x, q8, k);
    const int bs = gemv_k_block_bytes(wtype);
    const uint8_t * wp = (const uint8_t *)w;
    for (int i = 0; i < m; ++i) {
        y[i] = gemv_k_dot_row(wtype, k, wp + (size_t)i * nb * bs, q8);
    }
}
