// gemv_k_hls.cpp —— v5 K-quant GEMV 核的 Vitis HLS 实现
//
// 算法出处：hls/gemv_k/gemv_k.cpp（可移植 C 模型，与 llama.cpp 通用内核逐位相同）；设计出处：
// docs/archive/qwen3-8b/deployment-plan.md §3.4（通路表与 v5 设计规格）、§3.7（控制面三个出口）；寄存器与段表 ABI：gemv_k_abi.h。
//
// 一条描述符（PS 写好寄存器后启动）做一次 GEMV：y[0..M) = W(M×K) · x(K)。
//   控制面   AXI-Lite 从口：类型、K、行数、段表起始项与段数、出口、激活环与结果环地址这些寄存器；
//            同一个从口上还挂着两块存储：段表（4096 项 × 16 字节）与结果 RAM（151,936 个 float，出口 B 由 PS 经这里读）。
//   权重流   4 个 128 位主口。行数四等分，每个口读自己那一段（连续突发，最长 256 拍），各喂一个处理单元。
//            （不做成「4 口 → 合并成一条流」：128 位的口每拍只出 16 字节，按突发粒度交织后合并流每拍仍只能取一个字，
//            另外三个口等于白接；四个口各带一个处理单元才吃得满。乘法阵列总量不变，拆成 4 份。）
//   激活与结果环  1 个 128 位主口：读 Q8_K 激活行；出口 A/C 把结果从结果 RAM 搬到结果环。
//
// 每个处理单元每拍处理 LANES 个权重（一个 256 权重块用 256/LANES 拍）。整数部分和的分组与通用内核不同，
// 但整数加法与顺序无关，所以每块的 8 条车道部分和（aux32）与 summs 与通用内核逐位相同；浮点合成照通用内核的顺序：
// 逐块「先乘、再加」（不融合成 FMA），行末按车道 0 到 7 顺序求和。
//
// 对软件的要求（见 gemv_k_abi.h）：段表项里除最后一段外长度都是 16 的倍数；激活环地址 16 字节对齐；
// 出口 A/C 下行数是 4 的倍数（结果按 128 位字写环），不是就报 GEMV_K_ERR_ROWS；出口 B 不限。

#include <ap_int.h>
#include <hls_stream.h>
#include <hls_vector.h>
#include <string.h>

#include "gemv_k_abi.h"

namespace {

constexpr int QK              = 256;
constexpr int MAX_NB          = GEMV_K_MAX_K / QK;              // 48
constexpr int NPORT           = 4;
constexpr int LANES           = 64;                             // 每个处理单元每拍的权重数
constexpr int CYC             = QK / LANES;                     // 4
constexpr int NG              = LANES / 16;                     // 4：每拍的 16 权重组数
constexpr int BLK_BYTES       = GEMV_K_Q8K_BLOCK_BYTES;         // 292：块寄存器按最大的块（Q8_K）开
constexpr int MAX_SEGS_PER_OP = 64;                             // 一次调用最多段数
constexpr int BURST_BEATS     = 256;
constexpr int RESULT_WORDS    = GEMV_K_RESULT_FLOATS / 4;       // 结果 RAM 的 128 位字数
constexpr u32  T_Q2_K = 10, T_Q3_K = 11, T_Q4_K = 12, T_Q6_K = 14;   // GGML 类型值

typedef ap_uint<128> u128;
typedef ap_uint<64>  u64;
typedef ap_uint<32>  u32;
typedef ap_uint<16>  u16;
typedef ap_uint<8>   u8;

typedef hls::vector<u8, BLK_BYTES> blk_t;     // 一个块的字节

struct burst_t { u64 addr; u16 beats; };
struct resw_t   { u32 widx; u128 data; };     // 结果 RAM 的一个字：4 个 float
struct stat_t   { u32 beats; u32 ars; };
struct cfg_t    { u32 row0; u32 rows; };      // 给处理单元：本口负责的行范围
struct fcfg_t   { u32 count; u32 skip; u32 bs; };   // 给组块：块数、起点要丢的字节数、块长

inline u32 block_bytes(u32 type) {
    return type == T_Q2_K ? 84 : type == T_Q3_K ? 110 : type == T_Q4_K ? 144 : type == T_Q6_K ? 210 : 0;
}

inline float f32_from_bits(u32 bits) {
    float f;
    memcpy(&f, &bits, 4);
    return f;
}

inline u32 f32_bits(float f) {
    u32 bits;
    memcpy(&bits, &f, 4);
    return bits;
}

// IEEE 754 half → single，逐位精确（与可移植模型同一写法）
inline float f16_to_f32(u16 h) {
    const u32 sign = ((u32) (h >> 15)) << 31;
    const u32 exp  = (h >> 10) & 0x1F;
    const u32 man  = h & 0x3FF;
    u32 bits;
    if (exp == 0) {
        if (man == 0) {
            bits = sign;
        } else {
            u32 m = man;
            int e = 0;
            while ((m & 0x400) == 0) {
                m <<= 1;
                ++e;
            }
            bits = sign | ((u32) (113 - e) << 23) | ((m & 0x3FF) << 13);
        }
    } else if (exp == 31) {
        bits = sign | 0x7F800000u | (man << 13);
    } else {
        bits = sign | ((exp + 112) << 23) | (man << 13);
    }
    return f32_from_bits(bits);
}

inline u16 d_bits(u32 type, const blk_t & blk) {
    return type == T_Q2_K ? (u16) (blk[80](7, 0) | (blk[81](7, 0) << 8))
         : type == T_Q3_K ? (u16) (blk[108](7, 0) | (blk[109](7, 0) << 8))
         : type == T_Q4_K ? (u16) (blk[0](7, 0) | (blk[1](7, 0) << 8))
         :                  (u16) (blk[208](7, 0) | (blk[209](7, 0) << 8));
}

inline u16 dmin_bits(u32 type, const blk_t & blk) {
    return type == T_Q2_K ? (u16) (blk[82](7, 0) | (blk[83](7, 0) << 8)) : (u16) (blk[2](7, 0) | (blk[3](7, 0) << 8));
}

// 块内第 idx 个权重解出来的整数值（idx = c·LANES + j；c 是拍号 0..3，j 是拍内道号 0..63）。
//   Q2_K 0..3；Q3_K −4..3；Q4_K 0..15；Q6_K −32..31。与可移植模型的 gemv_k_weight_at 同式：
//     Q2_K  q[(idx>>7)*32 + (idx&31)] 的第 2*((idx>>5)&3) 位平面
//     Q3_K  同上的两位，再按 hmask[idx&31] 的第 ((idx>>5)&3) + 4*(idx>>7) 位决定要不要减 4
//     Q4_K  q[((idx>>5)>>1)*32 + (idx&31)] 的低/高半字节（按 (idx>>5) 的奇偶）
//     Q6_K  ql[(idx>>7)*64 + (((idx>>5)&3)&1)*32 + (idx&31)] 的低/高四位，拼上 qh[(idx>>7)*32 + (idx&31)] 的两位，减 32
inline ap_int<8> weight_at(u32 type, const blk_t & blk, u32 c, int j) {
    const u32 odd  = c & 1;
    const u32 half = c >> 1;
    const int pl   = (int) ((odd << 1) | (u32) (j >> 5));          // (idx >> 5) & 3
    const u8 qb    = blk[16 + (int) c * 32 + (j & 31)];             // Q4_K
    const u8 q23   = blk[16 + (int) half * 32 + (j & 31)];          // Q2_K / Q3_K
    const u8 hm    = blk[j & 31];                                    // Q3_K 高位掩码
    const u8 ql    = blk[(int) half * 64 + j];                       // Q6_K 低四位
    const u8 qh    = blk[128 + (int) half * 32 + (j & 31)];          // Q6_K 高两位
    ap_int<8> w = 0;
    if (type == T_Q2_K) {
        w = ap_int<8>((q23 >> (2 * pl)) & 3);
    } else if (type == T_Q3_K) {
        const u8 two = (q23 >> (2 * pl)) & 3;
        const u8 hi  = (hm >> (pl + 4 * (int) half)) & 1;
        w = ap_int<8>(two) - (hi ? 0 : 4);
    } else if (type == T_Q4_K) {
        w = ap_int<8>(pl & 1 ? (qb >> 4) : (qb & 0xF));
    } else {
        const int low = (pl < 2) ? (int) (ql & 0xF) : (int) (ql >> 4);
        const u8  hi  = (qh >> (2 * pl)) & 3;
        w = ap_int<8>(low | ((int) hi << 4)) - 32;
    }
    return w;
}

// 第 G 组（16 个权重，G = 0..15）的整数 scale（乘到车道部分和上）与 summs 那一项里乘 bsums 的整数。
//   Q2_K：sc[G] & 0xF，summs 用 sc[G] >> 4；Q3_K：6 位 scale 减 32；Q6_K：int8；
//   Q4_K：按 32 权重组（G>>1）取 scale 与 min。与可移植模型同式。
inline void scales_at(u32 type, const blk_t & blk, int G, ap_int<8> & sc, ap_int<8> & summs_sc) {
    const u8 s2 = blk[G];
    const u8 s6 = blk[192 + G];
    const int q = G >> 2, b = G & 3;
    const int lo3 = ((int) blk[96 + 4 * (q & 1) + b] >> (4 * (q >> 1))) & 0xF;
    const int hi3 = ((int) blk[96 + 8 + b] >> (2 * q)) & 3;
    const int j = G >> 1;
    const int sc4 = (j < 4) ? ((int) blk[4 + j] & 0x3F)
                            : (((int) blk[12 + j - 4] & 0xF) | ((((int) blk[4 + j - 4] >> 6) & 3) << 4));
    const int mn4 = (j < 4) ? ((int) blk[8 + j] & 0x3F)
                            : ((((int) blk[12 + j - 4] >> 4) & 0xF) | ((((int) blk[8 + j - 4] >> 6) & 3) << 4));
    if (type == T_Q2_K) {
        sc = ap_int<8>(s2 & 0xF);
        summs_sc = ap_int<8>(s2 >> 4);
    } else if (type == T_Q3_K) {
        sc = ap_int<8>(lo3 | (hi3 << 4)) - 32;
        summs_sc = 0;
    } else if (type == T_Q4_K) {
        sc = ap_int<8>(sc4);
        summs_sc = ap_int<8>(mn4);
    } else {
        sc = ((s6 & 0x80) != 0) ? ap_int<8>((int) s6 - 256) : ap_int<8>(s6);
        summs_sc = 0;
    }
}

//------------------------------------------------------------------------------------------
// 规划：读段表、校验、算每口的字节范围与突发清单
//------------------------------------------------------------------------------------------
void plan(u32 type, u32 k, u32 rows, u32 seg_start, u32 seg_count, u32 exit_mode,
          const u32 segments[GEMV_K_SEG_COUNT * 4],
          hls::stream<burst_t> bursts[NPORT], hls::stream<cfg_t> cfgs[NPORT], hls::stream<fcfg_t> fcfgs[NPORT],
          hls::stream<u32> & err_s) {
    u64 s_addr[MAX_SEGS_PER_OP];
    u32 s_len[MAX_SEGS_PER_OP];
    const u32 nseg = (seg_count < MAX_SEGS_PER_OP) ? seg_count : MAX_SEGS_PER_OP;
    const u32 bs        = block_bytes(type);
    const u32 nb        = k >> 8;
    const u32 row_bytes = nb * bs;

    u32 err = GEMV_K_ERR_NONE;
    if (bs == 0)                                                          err = GEMV_K_ERR_TYPE;
    if (k == 0 || k > GEMV_K_MAX_K || (k & 255))                          err = GEMV_K_ERR_K;
    if (seg_count == 0 || seg_count > MAX_SEGS_PER_OP ||
        seg_start > GEMV_K_SEG_COUNT || seg_start + seg_count > GEMV_K_SEG_COUNT) err = GEMV_K_ERR_SEGS;
    if (rows == 0 || rows > GEMV_K_RESULT_FLOATS)                         err = GEMV_K_ERR_ROWS;
    if (exit_mode != GEMV_K_EXIT_B && (rows & 3))                         err = GEMV_K_ERR_ROWS;

    u64 total = 0;
    for (u32 i = 0; i < nseg; ++i) {
        s_addr[i] = ((u64) segments[(seg_start + i) * 4 + 1] << 32) | (u64) segments[(seg_start + i) * 4 + 0];
        s_len[i]  = segments[(seg_start + i) * 4 + 2];
        total += s_len[i];
        if (i + 1 < nseg && (s_len[i] & 15))                              err = GEMV_K_ERR_LEN;
    }
    if (total != (u64) rows * row_bytes)                                   err = GEMV_K_ERR_LEN;
    err_s.write(err);
    if (err != GEMV_K_ERR_NONE) {
        rows = 0;
    }

    // 行数尽量均分到 4 个口；出口 A/C 按 4 行一个结果字来分，每个口的结果字才是对齐的
    const u32 unit = (exit_mode == GEMV_K_EXIT_B) ? 1 : 4;
    const u32 nu   = rows / unit;
    u32 start = 0;
    for (u32 p = 0; p < NPORT; ++p) {
        const u32 np = (nu >> 2) + ((p < (nu & 3)) ? 1 : 0);        // 本口的 unit 数
        const u64 b0 = (u64) start * unit * row_bytes;              // 逻辑字节范围 [b0, b1)
        const u64 b1 = b0 + (u64) np * unit * row_bytes;

        cfg_t cf;
        cf.row0 = start * unit;
        cf.rows = np * unit;
        cfgs[p].write(cf);
        fcfg_t ff;
        ff.count = np * unit * nb;
        ff.skip  = (u32) (b0 & 15);   // 起点落在字中间：头几个字节属于上一个口最后一行，丢掉
        ff.bs    = bs;
        fcfgs[p].write(ff);

        const u64 beat0 = b0 >> 4;
        const u64 beat1 = (b1 + 15) >> 4;
        // 逐段求交，切成不超过 BURST_BEATS 拍的突发
        u64 off = 0;
        for (u32 s = 0; s < nseg; ++s) {
            const u64 f0 = off >> 4;                   // 段首的逻辑拍（非末段的长度都是 16 的倍数）
            const u64 f1 = (off + s_len[s] + 15) >> 4;
            const u64 a  = (beat0 > f0) ? beat0 : f0;
            const u64 b  = (beat1 < f1) ? beat1 : f1;
            if (a < b) {
                u64 addr = s_addr[s] + ((a - f0) << 4);
                u64 n    = b - a;
                while (n > 0) {
                    const u64 m = (n > BURST_BEATS) ? (u64) BURST_BEATS : n;
                    burst_t bu;
                    bu.addr  = addr;
                    bu.beats = (u16) m;
                    bursts[p].write(bu);
                    addr += m << 4;
                    n    -= m;
                }
            }
            off += s_len[s];
        }
        start += np;
    }
}

//------------------------------------------------------------------------------------------
// 读口：按突发清单从一个主口读权重流
//------------------------------------------------------------------------------------------
void read_port(hls::stream<burst_t> & bursts, u128 * port, hls::stream<u128> & out, hls::stream<stat_t> & stat) {
    stat_t st;
    st.beats = 0;
    st.ars   = 0;
    while (!bursts.empty()) {
        const burst_t bu = bursts.read();
        const u32 base = (u32) (bu.addr >> 4);
        for (u32 i = 0; i < bu.beats; ++i) {
#pragma HLS PIPELINE II=1
            out.write(port[base + i]);
        }
        st.beats += bu.beats;
        ++st.ars;
    }
    stat.write(st);
}

//------------------------------------------------------------------------------------------
// 组块：把 128 位的字流按块长 bs 组成一个个块。每拍吃一个字 16 字节，跨界的那几个字节落进下一块。
//------------------------------------------------------------------------------------------
void fill_blocks(hls::stream<fcfg_t> & fcfgs, hls::stream<u128> & in, hls::stream<blk_t> & out) {
    const fcfg_t ff = fcfgs.read();
    const int bs = (int) ff.bs;
    blk_t cur, nxt;
    for (int i = 0; i < BLK_BYTES; ++i) {
#pragma HLS UNROLL
        cur[i] = 0;
        nxt[i] = 0;
    }
    int pos     = -(int) ff.skip;   // 当前块里已填的字节数（起点为负：先丢掉属于上一个口的头几个字节）
    u32 emitted = 0;
    while (emitted < ff.count) {
#pragma HLS PIPELINE II=1
        const u128 w = in.read();
        for (int l = 0; l < 16; ++l) {
#pragma HLS UNROLL
            const int idx  = pos + l;
            const u8  byte = w(8 * l + 7, 8 * l);
            if (idx >= bs) {
                nxt[idx - bs] = byte;
            } else if (idx >= 0) {
                cur[idx] = byte;
            }
        }
        pos += 16;
        if (pos >= bs) {
            out.write(cur);
            for (int i = 0; i < BLK_BYTES; ++i) {
#pragma HLS UNROLL
                cur[i] = nxt[i];
            }
            pos -= bs;
            ++emitted;
        }
    }
}

//------------------------------------------------------------------------------------------
// 处理：一个块一个块地算，每 unit_rows 行出一个结果字
//------------------------------------------------------------------------------------------
void process_port(hls::stream<cfg_t> & cfgs, hls::stream<blk_t> & blocks, u32 type, u32 k, u32 unit_rows,
                  const float act_d[MAX_NB], const ap_uint<1024> act_q[MAX_NB][2], const ap_int<16> act_s[MAX_NB][16],
                  hls::stream<resw_t> & out) {
    const cfg_t cf = cfgs.read();
    const u32 nb   = k >> 8;
    ap_int<32> lane_acc[8];
    ap_int<32> summs;
    float lane_f[8];
    float base;
    float pack[4];
    u32 bi = 0, np = 0, row = cf.row0;
    const u32 total_blocks = cf.rows * nb;

    for (u32 b = 0; b < total_blocks; ++b) {
        const blk_t blk = blocks.read();
        if (bi == 0) {
            for (int l = 0; l < 8; ++l) {
#pragma HLS UNROLL
                lane_f[l] = 0.0f;
            }
            base = 0.0f;
        }
        for (int l = 0; l < 8; ++l) {
#pragma HLS UNROLL
            lane_acc[l] = 0;
        }
        summs = 0;

        for (u32 c = 0; c < CYC; ++c) {
#pragma HLS PIPELINE II=1
            ap_int<16> a[NG][8];
            ap_int<8>  sc[NG];
            ap_int<8>  ssc[NG];
            ap_int<16> bsv[NG];
            const ap_uint<1024> qw = act_q[bi][c >> 1];
            for (int g = 0; g < NG; ++g) {
                for (int l = 0; l < 8; ++l) {
#pragma HLS UNROLL
                    const int j0 = g * 16 + l;
                    const int j1 = j0 + 8;
                    const int s  = (int) ((c & 1) << 6);   // 拍内前半在字的低 64 字节，后半在高 64 字节
                    const ap_int<8> q0 = ap_int<8>(qw(8 * (s + j0) + 7, 8 * (s + j0)));
                    const ap_int<8> q1 = ap_int<8>(qw(8 * (s + j1) + 7, 8 * (s + j1)));
                    a[g][l] = weight_at(type, blk, c, j0) * q0 + weight_at(type, blk, c, j1) * q1;
                }
                const int G = (int) (c * NG) + g;
                scales_at(type, blk, G, sc[g], ssc[g]);
                bsv[g] = act_s[bi][G];
            }
            // lane_acc[l] += Σ_g a[g][l]·sc[g]。Q2_K 也走这里（scale 对 16 个权重都一样，8 条车道最后并成一个和就是 isum）
            ap_int<26> s[8];
            for (int l = 0; l < 8; ++l) {
#pragma HLS UNROLL
                s[l] = 0;
                for (int g = 0; g < NG; ++g) {
#pragma HLS UNROLL
                    s[l] += a[g][l] * sc[g];
                }
                lane_acc[l] += s[l];
            }
            for (int g = 0; g < NG; ++g) {
#pragma HLS UNROLL
                summs += bsv[g] * ssc[g];
            }
        }

        // 浮点合成：照通用内核的顺序，乘与加分开写（不融合）
        const float xd = act_d[bi];
        const float d  = f16_to_f32(d_bits(type, blk)) * xd;
        if (type == T_Q2_K) {
            ap_int<32> isum = lane_acc[0];
            for (int l = 1; l < 8; ++l) {
                isum += lane_acc[l];
            }
            const float dmin = f16_to_f32(dmin_bits(type, blk)) * xd;
            const float t = d * (float) isum;
            const float u = dmin * (float) summs;
            const float v = t - u;
            base = base + v;
        } else {
            for (int l = 0; l < 8; ++l) {
                const float t = d * (float) lane_acc[l];
                lane_f[l] = lane_f[l] + t;
            }
            if (type == T_Q4_K) {
                const float dmin = f16_to_f32(dmin_bits(type, blk)) * xd;
                const float t = dmin * (float) summs;
                base = base - t;
            }
        }

        ++bi;
        if (bi == nb) {   // 行末：base 加 8 条车道，顺序求和
            bi = 0;
            float sumf = base;
            for (int l = 0; l < 8; ++l) {
                sumf = sumf + lane_f[l];
            }
            pack[np] = sumf;
            ++np;
            ++row;
            if (np == unit_rows) {   // 凑够一个结果字
                resw_t r;
                // 行号换成结果字号：unit_rows 只会是 1 或 4
                r.widx = (unit_rows == 1) ? (row - 1) : ((row >> 2) - 1);
                r.data = 0;
                for (int i = 0; i < 4; ++i) {
#pragma HLS UNROLL
                    if (i < (int) unit_rows) {
                        r.data(32 * i + 31, 32 * i) = f32_bits(pack[i]);
                    }
                }
                out.write(r);
                np = 0;
            }
        }
    }
}

//------------------------------------------------------------------------------------------
// 结果：4 个处理单元的结果字写进结果 RAM（出口 B 由 PS 经 AXI-Lite 读；出口 A/C 再由 copy_out 搬到环）
//------------------------------------------------------------------------------------------
void write_results(hls::stream<resw_t> in[NPORT], u32 nwords, u128 result_ram[RESULT_WORDS], hls::stream<u32> & done) {
    u32 n = 0;
    while (n < nwords) {
#pragma HLS PIPELINE II=1
        bool got = false;
        resw_t r;
        for (int p = 0; p < NPORT; ++p) {
#pragma HLS UNROLL
            resw_t t;
            if (!got && in[p].read_nb(t)) {
                got = true;
                r = t;
            }
        }
        if (got) {
            result_ram[r.widx] = r.data;
            ++n;
        }
    }
    done.write(1);
}

// 出口 A/C：结果 RAM → 结果环
void copy_out(hls::stream<u32> & done, u32 exit_mode, u64 res_addr, u32 nwords, const u128 result_ram[RESULT_WORDS], u128 * ring) {
    const u32 d = done.read();
    const u32 base = (u32) (res_addr >> 4);
    for (u32 i = 0; i < nwords; ++i) {
#pragma HLS PIPELINE II=1
        if (exit_mode != GEMV_K_EXIT_B) {
            ring[base + i] = result_ram[i];
        }
    }
}

//------------------------------------------------------------------------------------------
// 激活：从环里读 Q8_K 行，组块后装进片上 RAM
//------------------------------------------------------------------------------------------
void read_act(u128 * ring, u32 act_base, u32 act_beats, hls::stream<u128> & out) {
    for (u32 i = 0; i < act_beats; ++i) {
#pragma HLS PIPELINE II=1
        out.write(ring[act_base + i]);
    }
}

void fill_act(hls::stream<u128> & in, u32 nb, hls::stream<blk_t> & out) {
    blk_t cur, nxt;
    for (int i = 0; i < BLK_BYTES; ++i) {
#pragma HLS UNROLL
        cur[i] = 0;
        nxt[i] = 0;
    }
    int pos     = 0;
    u32 emitted = 0;
    while (emitted < nb) {
#pragma HLS PIPELINE II=1
        const u128 w = in.read();
        for (int l = 0; l < 16; ++l) {
#pragma HLS UNROLL
            const int idx  = pos + l;
            const u8  byte = w(8 * l + 7, 8 * l);
            if (idx >= BLK_BYTES) {
                nxt[idx - BLK_BYTES] = byte;
            } else {
                cur[idx] = byte;
            }
        }
        pos += 16;
        if (pos >= BLK_BYTES) {
            out.write(cur);
            for (int i = 0; i < BLK_BYTES; ++i) {
#pragma HLS UNROLL
                cur[i] = nxt[i];
            }
            pos -= BLK_BYTES;
            ++emitted;
        }
    }
}

void pack_act(hls::stream<blk_t> & in, u32 nb, float act_d[MAX_NB], ap_uint<1024> act_q[MAX_NB][2], ap_int<16> act_s[MAX_NB][16]) {
    for (u32 b = 0; b < nb; ++b) {
        const blk_t blk = in.read();
        u32 d = 0;
        ap_uint<1024> q0 = 0, q1 = 0;
        for (int i = 0; i < 4; ++i) {
#pragma HLS UNROLL
            d(8 * i + 7, 8 * i) = blk[i];
        }
        for (int i = 0; i < 128; ++i) {
#pragma HLS UNROLL
            q0(8 * i + 7, 8 * i) = blk[4 + i];
            q1(8 * i + 7, 8 * i) = blk[132 + i];
        }
        act_d[b] = f32_from_bits(d);
        act_q[b][0] = q0;
        act_q[b][1] = q1;
        for (int i = 0; i < 16; ++i) {
#pragma HLS UNROLL
            act_s[b][i] = ap_int<16>((u16) blk[260 + 2 * i] | ((u16) blk[261 + 2 * i] << 8));
        }
    }
}

}  // namespace

//------------------------------------------------------------------------------------------
// 顶层
//------------------------------------------------------------------------------------------
void gemv_k(u32 type, u32 k, u32 rows, u32 seg_start, u32 seg_count, u32 exit_mode,
            u32 act_lo, u32 act_hi, u32 res_lo, u32 res_hi,
            u32 segments[GEMV_K_SEG_COUNT * 4], u128 result_ram[RESULT_WORDS],
            u128 *w0, u128 *w1, u128 *w2, u128 *w3, u128 *ring,
            u32 &id, u32 &err, u32 &ar_cnt, u32 &beat_cnt, u32 &mul_cnt, u32 &sync_cnt) {
#pragma HLS INTERFACE s_axilite port=type
#pragma HLS INTERFACE s_axilite port=k
#pragma HLS INTERFACE s_axilite port=rows
#pragma HLS INTERFACE s_axilite port=seg_start
#pragma HLS INTERFACE s_axilite port=seg_count
#pragma HLS INTERFACE s_axilite port=exit_mode
#pragma HLS INTERFACE s_axilite port=act_lo
#pragma HLS INTERFACE s_axilite port=act_hi
#pragma HLS INTERFACE s_axilite port=res_lo
#pragma HLS INTERFACE s_axilite port=res_hi
#pragma HLS INTERFACE s_axilite port=segments  offset=0x10000
#pragma HLS INTERFACE s_axilite port=result_ram offset=0x20000
#pragma HLS INTERFACE s_axilite port=id
#pragma HLS INTERFACE s_axilite port=err
#pragma HLS INTERFACE s_axilite port=ar_cnt
#pragma HLS INTERFACE s_axilite port=beat_cnt
#pragma HLS INTERFACE s_axilite port=mul_cnt
#pragma HLS INTERFACE s_axilite port=sync_cnt
#pragma HLS INTERFACE s_axilite port=return

#pragma HLS INTERFACE m_axi port=w0   offset=off depth=1048576 num_read_outstanding=8 max_read_burst_length=256
#pragma HLS INTERFACE m_axi port=w1   offset=off depth=1048576 num_read_outstanding=8 max_read_burst_length=256
#pragma HLS INTERFACE m_axi port=w2   offset=off depth=1048576 num_read_outstanding=8 max_read_burst_length=256
#pragma HLS INTERFACE m_axi port=w3   offset=off depth=1048576 num_read_outstanding=8 max_read_burst_length=256
#pragma HLS INTERFACE m_axi port=ring offset=off depth=1048576 num_read_outstanding=4 num_write_outstanding=4 max_read_burst_length=256 max_write_burst_length=256

    id = 0x474B5635u;   // "GKV5"

    const u32 nb        = k >> 8;
    const u32 act_base  = (act_lo & ~15u) >> 4;                                   // 激活环地址按 16 字节对齐用
    const u32 act_beats = (u32) (((u64) nb * GEMV_K_Q8K_BLOCK_BYTES + 15) >> 4);
    const u64 res_addr  = ((u64) res_hi << 32) | (u64) res_lo;
    const u32 unit_rows = (exit_mode == GEMV_K_EXIT_B) ? 1 : 4;
    const u32 nwords    = (rows + unit_rows - 1) / unit_rows;

    hls::stream<burst_t> bursts[NPORT];
    hls::stream<u128>    wq[NPORT];
    hls::stream<blk_t>   blkq[NPORT];
    hls::stream<stat_t>  stats[NPORT];
    hls::stream<cfg_t>   cfgs[NPORT];
    hls::stream<fcfg_t>  fcfgs[NPORT];
    hls::stream<resw_t>  resq[NPORT];
    hls::stream<u32>     err_s, done_s;
    hls::stream<u128>    act_w;
    hls::stream<blk_t>   act_b;
#pragma HLS STREAM variable=bursts depth=64
#pragma HLS STREAM variable=wq      depth=256
#pragma HLS STREAM variable=blkq    depth=2
#pragma HLS STREAM variable=stats   depth=2
#pragma HLS STREAM variable=cfgs    depth=2
#pragma HLS STREAM variable=fcfgs   depth=2
#pragma HLS STREAM variable=resq    depth=512
#pragma HLS STREAM variable=err_s   depth=2
#pragma HLS STREAM variable=done_s  depth=2
#pragma HLS STREAM variable=act_w   depth=64
#pragma HLS STREAM variable=act_b   depth=2

    float         act_d[MAX_NB];
    ap_uint<1024> act_q[MAX_NB][2];
    ap_int<16>    act_s[MAX_NB][16];
#pragma HLS ARRAY_PARTITION variable=act_s cyclic factor=16 dim=2
#pragma HLS ARRAY_PARTITION variable=act_d complete dim=1

#pragma HLS DATAFLOW
    plan(type, k, rows, seg_start, seg_count, exit_mode, segments, bursts, cfgs, fcfgs, err_s);
    read_port(bursts[0], w0, wq[0], stats[0]);
    read_port(bursts[1], w1, wq[1], stats[1]);
    read_port(bursts[2], w2, wq[2], stats[2]);
    read_port(bursts[3], w3, wq[3], stats[3]);
    fill_blocks(fcfgs[0], wq[0], blkq[0]);
    fill_blocks(fcfgs[1], wq[1], blkq[1]);
    fill_blocks(fcfgs[2], wq[2], blkq[2]);
    fill_blocks(fcfgs[3], wq[3], blkq[3]);
    read_act(ring, act_base, act_beats, act_w);
    fill_act(act_w, nb, act_b);
    pack_act(act_b, nb, act_d, act_q, act_s);
    process_port(cfgs[0], blkq[0], type, k, unit_rows, act_d, act_q, act_s, resq[0]);
    process_port(cfgs[1], blkq[1], type, k, unit_rows, act_d, act_q, act_s, resq[1]);
    process_port(cfgs[2], blkq[2], type, k, unit_rows, act_d, act_q, act_s, resq[2]);
    process_port(cfgs[3], blkq[3], type, k, unit_rows, act_d, act_q, act_s, resq[3]);
    write_results(resq, nwords, result_ram, done_s);
    copy_out(done_s, exit_mode, res_addr, nwords, result_ram, ring);

    err = err_s.read();
    u32 beats = 0, ars = 0;
    for (int p = 0; p < NPORT; ++p) {
#pragma HLS UNROLL
        const stat_t s = stats[p].read();
        beats += s.beats;
        ars   += s.ars;
    }
    beat_cnt = beats;
    ar_cnt   = ars;

    // 跨调用累计：static 只在上电复位时清零，所以这两个计数器描述符一个一个往上加
    static u32 s_mul_cnt = 0;
    static u32 s_sync_cnt = 0;
    if (err == GEMV_K_ERR_NONE && rows > 0) {
        ++s_mul_cnt;
        ++s_sync_cnt;
    }
    mul_cnt  = s_mul_cnt;
    sync_cnt = s_sync_cnt;
}
