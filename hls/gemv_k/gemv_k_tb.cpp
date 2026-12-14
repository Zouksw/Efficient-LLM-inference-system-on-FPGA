// gemv_k_tb.cpp —— v5 K-quant GEMV 核 HLS 实现的测试平台：拿可移植 C 模型当黄金参考，逐位比对
//
// 覆盖：四种类型；K=256/768/1024/2048/12288（含行字节数不是 16 的倍数的 Q3_K/Q6_K，考验组块时车道逐块漂移的逻辑）；
// 单口（行数很少）与四口均分；段表 1 到 5 段、随机摆放、随机起始项、一个口的范围从字中间开始；
// 三个出口 A/B/C（A、C 从结果环读，B 从结果 RAM 读）；权重跨 4 KiB 边界时突发被拆开；
// 多个描述符一次入队（描述符环回绕：first=15、count=4）、中途出错停机、count=0；
// 读回的拍数与规划口径的逐口拍数之和相等；MUL_CNT / SYNC_CNT / DONE_CNT 的累计口径；
// 出错码（类型、K、行数、地址对齐、段地址对齐、段表总长不符）。
// Vitis HLS 的 C 仿真与 C/RTL 协同仿真都用这一个文件。通过时最后一行是 CSIM PASSED。
#ifndef AP_INT_MAX_W
#define AP_INT_MAX_W 2048                    // 与 gemv_k_hls.cpp 一致（那里有 1792 位的寄存器）；两个编译单元要取同一个值
#endif
#include <ap_int.h>

#include <cinttypes>
#include <cstdint>
#include <cstdio>
#include <cstring>

#include "gemv_k.hpp"
#include "gemv_k_abi.h"

typedef ap_uint<128> u128;
typedef ap_uint<32>  u32;

static const int RESULT_WORDS = GEMV_K_RESULT_FLOATS / 4;
static const int NDESC        = GEMV_K_DESC_RING_SIZE;
static const int DESC_W       = GEMV_K_DESC_BYTES / 4;
static const int MAX_ROWS_CASE = 64;

// 顶层（gemv_k_hls.cpp）。输出按引用传参、只在末尾各写一次：HLS 给只写的引用形参各生成一个输出寄存器
void gemv_k(u32 first, u32 count, u32 exit_mode, u32 descs[NDESC * DESC_W], u32 segments[GEMV_K_SEG_COUNT * 4],
            u128 result_ram[RESULT_WORDS], u128 *w0, u128 *w1, u128 *w2, u128 *w3, u128 *ring, u128 *rout,
            u32 &id, u32 &err, u32 &ar_cnt, u32 &beat_cnt, u32 &mul_cnt, u32 &sync_cnt, u32 &done_cnt);

// 一块「物理内存」：权重、激活、结果环都放这里，六个主口都指向它（板上它们看的是同一片 DDR）。
// 布局：[0, 0x80000) 是 8 个算子各 64 KiB 的权重区（最大的用例 Q6_K K=12288 rows=4 有 40 KiB 权重），
//       [0x80000, 0x90000) 是每个算子一块的激活环（间隔 4 KiB），0x90000 起是结果环（间隔 4 KiB）
static const size_t   PM_WORDS = 1u << 16;       // 1 MiB
static u128           pmem[1u << 16];
static const uint32_t W_BASE   = 0x00000;        // 每个算子的权重摆在自己那 128 KiB 里（下标 × OP_WSPAN）
static const uint32_t OP_WSPAN = 0x10000;        // 8 个算子共 512 KiB，在激活环、结果环之前
static const uint32_t ACT_OFF  = 0x80000;        // 激活环的字节偏移（每个算子一块，间隔 4 KiB）
static const uint32_t RES_OFF  = 0x90000;        // 结果环的字节偏移（每个算子一块，间隔 4 KiB）
static const int      MAX_OPS  = 8;

static uint32_t g_seed = 0x20261127u;
static uint32_t rnd() {
    g_seed = g_seed * 1664525u + 1013904223u;
    return g_seed;
}

// 一个正常的 fp16 位模式（指数 1..30，不产生 NaN/Inf/次正规数，免得浮点结果的位模式没法逐位比）
static uint16_t rnd_f16() {
    return (uint16_t) ((rnd() & 0x83FFu) | (((rnd() >> 11) % 30u + 1u) << 10));
}

static uint8_t     wbuf[1u << 20];
static float       xbuf[GEMV_K_MAX_K];
static gemv_k_q8k  q8buf[GEMV_K_MAX_K / GEMV_K_QK];
static u32         segments[GEMV_K_SEG_COUNT * 4];
static u32         descs[NDESC * DESC_W];
static u128        result_ram[RESULT_WORDS];

static int  n_pass = 0;
static int  n_fail = 0;
static u32  g_mul_expect  = 0;     // mul_cnt / sync_cnt 是跨调用累计的，测试平台自己记期望值
static u32  g_sync_expect = 0;

// 故意造错的开关
static int g_break_len    = 0;     // 把末段长度写短 16 字节 → GEMV_K_ERR_LEN
static int g_misalign_seg = 0;     // 首段地址只 8 字节对齐 → GEMV_K_ERR_LEN
static int g_misalign_act = 0;     // 激活环地址只 4 字节对齐 → GEMV_K_ERR_ADDR
static int g_cross_4k     = 0;     // 权重摆在跨 4 KiB 边界的地方 → 一条突发要拆成两条

// 类型常量：gemv_k.hpp 里的 GEMV_K_Qx_K 与 GGML 的枚举值相同
static const u32 TQ2 = GEMV_K_Q2_K, TQ3 = GEMV_K_Q3_K, TQ4 = GEMV_K_Q4_K, TQ6 = GEMV_K_Q6_K;

// 一个算子的全部输入与期望
struct op_t {
    const char * label;
    u32      type;
    int      k;
    int      rows;
    u32      exit_mode;
    int      nsegs;
    u32      seg_slot;               // 段表起始项
    uint32_t act_off;                // 激活环的字节偏移
    uint32_t res_off;                // 结果环的字节偏移
    float    y_ref[MAX_ROWS_CASE];
    size_t   expect_beats;
};

// 规划口径的逐口拍数之和（与 gemv_k_hls.cpp 的 plan 同式）
static size_t expect_beats_of(u32 type, int k, int rows, u32 exit_mode) {
    const int nb        = k / GEMV_K_QK;
    const int row_bytes = nb * gemv_k_block_bytes((int) type);
    const u32 unit      = 4u;                        // 三个出口的结果都是 4 行凑一个字
    const u32 nu        = (u32) rows / unit;
    u32 start = 0;
    size_t beats = 0;
    for (u32 p = 0; p < 4; ++p) {
        u32 np = nu >> 2;
        if (p < (nu & 3)) {
            np = np + 1;
        }
        if (np > 0) {
            const uint64_t b0 = (uint64_t) start * unit * (uint64_t) row_bytes;
            const uint64_t b1 = b0 + (uint64_t) np * unit * (uint64_t) row_bytes;
            beats += (size_t) (((b1 + 15) >> 4) - (b0 >> 4));
        }
        start += np;
    }
    return beats;
}

// 备好一个算子：权重（在 wbuf 里）、激活（进 pmem）、黄金结果、期望拍数。下标 op_index 决定它用哪几块区域
static void prep(op_t & o, const char *label, u32 type, int k, int rows, u32 exit_mode, int op_index) {
    memset(&o, 0, sizeof(o));
    o.label        = label;
    o.type         = type;
    o.k            = k;
    o.rows         = rows;
    o.exit_mode    = exit_mode;
    o.seg_slot     = (u32) op_index * 64 + 3;                 // 故意不从 0 项开始
    o.act_off      = ACT_OFF + (uint32_t) op_index * 0x1000 + (g_misalign_act ? 4u : 0u);
    o.res_off      = RES_OFF + (uint32_t) op_index * 0x1000;
    o.expect_beats = expect_beats_of(type, k, rows, exit_mode);

    const int nb        = k / GEMV_K_QK;
    const int bs        = gemv_k_block_bytes((int) type);
    const size_t wbytes = (size_t) rows * nb * (size_t) bs;

    // 权重：随机字节，再把 d/dmin 换成正常的 fp16
    for (size_t i = 0; i < wbytes; ++i) {
        wbuf[i] = (uint8_t) rnd();
    }
    for (int b = 0; b < rows * nb; ++b) {
        uint8_t * p      = wbuf + (size_t) b * bs;
        const int d_at   = type == TQ2 ? 80 : type == TQ3 ? 108 : type == TQ4 ? 0 : 208;
        const int dm_at  = type == TQ2 ? 82 : type == TQ4 ? 2 : -1;
        const uint16_t d = rnd_f16();
        p[d_at]           = (uint8_t) d;
        p[d_at + 1]       = (uint8_t) (d >> 8);
        if (dm_at >= 0) {
            const uint16_t dm = rnd_f16();
            p[dm_at]          = (uint8_t) dm;
            p[dm_at + 1]      = (uint8_t) (dm >> 8);
        }
    }
    // 激活行与黄金结果（可移植模型的量化函数与 quantize_row_q8_K_ref 逐句相同，后端在板上也是这样写激活环的）
    for (int i = 0; i < k; ++i) {
        xbuf[i] = ((int) (rnd() >> 8) / 8388608.0f - 1.0f) * ((i % 7 == 0) ? 0.01f : 1.0f);
    }
    if (k % GEMV_K_QK == 0 && k <= GEMV_K_MAX_K) {        // K 不合法的用例核会拒掉，不算黄金结果（缓冲区也装不下）
        gemv_k_gemv_f32((int) type, rows, k, wbuf, xbuf, o.y_ref);
        gemv_k_quantize_row_q8k(xbuf, q8buf, k);
        // 激活环：每块占 19 个字（304 字节，16 字节对齐），后 12 字节不写（核不读；板上后端也不清）
        for (int b = 0; b < nb; ++b) {
            memcpy((uint8_t *) pmem + ACT_OFF + (uint32_t) op_index * 0x1000 + (uint32_t) b * GEMV_K_ACT_BLOCK_BYTES,
                   q8buf + b, GEMV_K_Q8K_BLOCK_BYTES);
        }
    }
    memset((uint8_t *) pmem + o.res_off, 0, 4096);
}

// 把 wbuf 里的权重按 nsegs 段随机摆进这个算子的区域，写段表（除末段外长度都是 16 的倍数、地址 16 字节对齐）
static void place(op_t & o, int nsegs) {
    const int nb        = o.k / GEMV_K_QK;
    const int bs        = gemv_k_block_bytes((int) o.type);
    const size_t wbytes = (size_t) o.rows * nb * (size_t) bs;
    o.nsegs = nsegs;                                 // 只写自己的条目（一批里有好几个算子时不能清整张表）
    size_t off    = 0;
    size_t cursor = 0;
    for (int s = 0; s < nsegs; ++s) {
        const size_t rest = wbytes - off;
        size_t len = (s == nsegs - 1) ? rest : (size_t) ((rnd() % 5u + 1u) * 16u);
        if (s < nsegs - 1 && rest - len < 16) {
            len = rest - 16;
        }
        if (s == 0 && g_cross_4k) {
            cursor = 0x1000 - 0x40;                               // 头 64 字节在 4 KiB 页的这一边
        } else if (s == 0) {
            const size_t room = OP_WSPAN - wbytes - 0x100;        // 留出段间空隙的余量，保证不出这个算子的区域
            cursor = ((rnd() % (room / 16u)) + 1u) << 4;
        } else {
            cursor += ((size_t) (rnd() % 3u) << 4);
        }
        memcpy((uint8_t *) pmem + W_BASE + (size_t) ((o.seg_slot / 64u) * OP_WSPAN) + cursor, wbuf + off, len);
        u32 * e = segments + (o.seg_slot + s) * 4;
        const u32 region = (o.seg_slot / 64) * OP_WSPAN;                  // 这个算子的权重区起点（物理地址里要带上）
        e[GEMV_K_S_ADDR_LO] = region + ((s == 0 && g_misalign_seg) ? cursor + 8 : cursor);
        e[GEMV_K_S_ADDR_HI] = 0;
        e[GEMV_K_S_LEN]     = (uint32_t) len - ((g_break_len && s == nsegs - 1) ? 16u : 0u);
        e[GEMV_K_S_RSVD]    = 0;
        off += len;
        cursor += len;
    }
}

static void put_desc(u32 seq, const op_t & o) {
    const u32 slot = (seq & (u32) (NDESC - 1)) * DESC_W;
    descs[slot + GEMV_K_D_TYPE]    = o.type;
    descs[slot + GEMV_K_D_K]       = (u32) o.k;
    descs[slot + GEMV_K_D_ROWS]    = (u32) o.rows;
    descs[slot + GEMV_K_D_SEGS]    = ((u32) o.nsegs << 16) | o.seg_slot;
    descs[slot + GEMV_K_D_ACT_LO]  = o.act_off;
    descs[slot + GEMV_K_D_ACT_HI]  = 0;
    descs[slot + GEMV_K_D_RES_LO]  = o.res_off;
    descs[slot + GEMV_K_D_RES_HI]  = 0;
}

// 核对一个算子的结果；check_data 为 0 时只数拍数（出错停机后面没跑的算子）
static bool check_op(const op_t & o, bool check_data) {
    float y_dut[MAX_ROWS_CASE];
    bool same = true;
    if (o.exit_mode == GEMV_K_EXIT_B) {
        for (int i = 0; i < o.rows; ++i) {
            const uint32_t b = result_ram[i >> 2](32 * (i & 3) + 31, 32 * (i & 3)).to_uint();   // 4 行占一个字
            memcpy(&y_dut[i], &b, 4);
        }
    } else {
        memcpy(y_dut, (uint8_t *) pmem + o.res_off, (size_t) o.rows * 4);
    }
    if (check_data) {
        same = memcmp(y_dut, o.y_ref, (size_t) o.rows * 4) == 0;
        if (!same) {
            for (int i = 0; i < o.rows && i < 8; ++i) {
                uint32_t a, b;
                memcpy(&a, &y_dut[i], 4);
                memcpy(&b, &o.y_ref[i], 4);
                printf("       %s: y[%d] = %.7g (%08x)  黄金 %.7g (%08x) %s\n", o.label, i, (double) y_dut[i], a,
                       (double) o.y_ref[i], b, a == b ? "" : "<-- 不同");
            }
        }
    }
    return same;
}

// 跑一批：first/count 怎么填由调用者定；n_ok 是这批里应正常完成的个数（出错停机时后面的不跑），
// expect_err 是这批结束时应有的出错码（0 表示整批正常）
static void run_batch(const char *label, op_t * ops, int nops, u32 first, int n_ok, u32 expect_err) {
    memset(descs, 0, sizeof(descs));
    memset(result_ram, 0, sizeof(result_ram));
    for (int i = 0; i < nops; ++i) {
        put_desc(first + (u32) i, ops[i]);
    }
    u32 exit_mode = GEMV_K_EXIT_A;
    if (nops > 0) {
        exit_mode = ops[0].exit_mode;
    }
    size_t expect_beats = 0;
    for (int i = 0; i < n_ok; ++i) {
        expect_beats += ops[i].expect_beats;
    }
    u32 id = 0, err = 0, ar_cnt = 0, beat_cnt = 0, mul_cnt = 0, sync_cnt = 0, done_cnt = 0;
    gemv_k(first, (u32) nops, exit_mode, descs, segments, result_ram, pmem, pmem, pmem, pmem, pmem, pmem,
           id, err, ar_cnt, beat_cnt, mul_cnt, sync_cnt, done_cnt);

    bool same = true;
    if (id != GEMV_K_ID_VALUE) {
        printf("       id = %08x，应为 %08x\n", (unsigned) id, (unsigned) GEMV_K_ID_VALUE);
        same = false;
    }
    if (err != expect_err) {
        printf("       err = %u，应为 %u\n", (unsigned) err, (unsigned) expect_err);
#ifdef GEMV_K_TB_TRACE                 // 调试：出错时把描述符与段表条目打出来（-DGEMV_K_TB_TRACE）
        for (int i = 0; i < nops; ++i) {
            const op_t &o = ops[i];
            const int nb = o.k / GEMV_K_QK;
            const int bs = gemv_k_block_bytes((int) o.type);
            printf("       [trace] op %d: slot %u nsegs %d rows %d nb %d bs %d need %u\n", i, (unsigned) o.seg_slot, o.nsegs,
                   o.rows, nb, bs, (unsigned) ((size_t) o.rows * nb * bs));
            const u32 dslot = ((first + (u32) i) & (u32) (NDESC - 1)) * DESC_W;
            printf("       [trace]   desc:");
            for (int w = 0; w < DESC_W; ++w) {
                printf(" %08x", (unsigned) descs[dslot + w].to_uint());
            }
            printf("\n");
            for (int s = 0; s < o.nsegs + 1; ++s) {
                const u32 *e = segments + (o.seg_slot + s) * 4;
                printf("       [trace]   seg %d: addr %08x len %u\n", s, (unsigned) e[0].to_uint(), (unsigned) e[2].to_uint());
            }
        }
#endif
        same = false;
    }
    if (done_cnt != (u32) n_ok) {
        printf("       done_cnt = %u，应为 %d\n", (unsigned) done_cnt, n_ok);
        same = false;
    }
    if (beat_cnt != (u32) expect_beats) {
        printf("       beat_cnt = %u，应为 %zu\n", (unsigned) beat_cnt, expect_beats);
        same = false;
    }
    if (expect_err == GEMV_K_ERR_NONE && beat_cnt > 0 && ar_cnt == 0) {
        printf("       ar_cnt = 0\n");
        same = false;
    }
    for (int i = 0; i < n_ok; ++i) {
        same = check_op(ops[i], true) && same;
    }
    if (n_ok < nops && expect_err == GEMV_K_ERR_NONE) {
        same = false;
    }
    g_mul_expect  += (u32) n_ok;
    g_sync_expect += 1;
    if (mul_cnt != g_mul_expect) {
        printf("       mul_cnt = %u，应为 %u\n", (unsigned) mul_cnt, (unsigned) g_mul_expect);
        same = false;
    }
    if (sync_cnt != g_sync_expect) {
        printf("       sync_cnt = %u，应为 %u\n", (unsigned) sync_cnt, (unsigned) g_sync_expect);
        same = false;
    }
    if (same) {
        ++n_pass;
        printf("[PASS] %-46s err=%u done=%u beats=%u ars=%u mul=%u sync=%u\n", label, (unsigned) err, (unsigned) done_cnt,
               (unsigned) beat_cnt, (unsigned) ar_cnt, (unsigned) mul_cnt, (unsigned) sync_cnt);
    } else {
        ++n_fail;
        printf("[FAIL] %-46s err=%u（期望 %u）done=%u（期望 %d）beats=%u（期望 %zu）id=%08x mul=%u（期望 %u）sync=%u（期望 %u）\n",
               label, (unsigned) err, (unsigned) expect_err, (unsigned) done_cnt, n_ok, (unsigned) beat_cnt, expect_beats,
               (unsigned) id, (unsigned) mul_cnt, (unsigned) g_mul_expect, (unsigned) sync_cnt, (unsigned) g_sync_expect);
    }
}

static void run_case(const char *label, u32 type, int k, int rows, u32 exit_mode, int nsegs, u32 expect_err) {
    static int idx = 0;
    op_t o;
    idx = (idx + 1) % MAX_OPS;
    prep(o, label, type, k, rows, exit_mode, idx);
    place(o, nsegs);
    run_batch(label, &o, 1, (u32) idx * 3u, expect_err == GEMV_K_ERR_NONE ? 1 : 0, expect_err);
}

int main() {
    setvbuf(stdout, NULL, _IONBF, 0);
    memset(pmem, 0, sizeof(pmem));
    run_case("Q2_K K=256  rows=8  exit A 3 段",   TQ2, 256,   8, GEMV_K_EXIT_A, 3, 0);
    run_case("Q2_K K=256  rows=8  exit B 3 段",   TQ2, 256,   8, GEMV_K_EXIT_B, 3, 0);
    run_case("Q2_K K=256  rows=8  exit C 3 段",   TQ2, 256,   8, GEMV_K_EXIT_C, 3, 0);
    run_case("Q3_K K=1024 rows=12 exit A 1 段",   TQ3, 1024, 12, GEMV_K_EXIT_A, 1, 0);
    run_case("Q3_K K=768  rows=8  exit B 4 段",   TQ3, 768,   8, GEMV_K_EXIT_B, 4, 0);
    run_case("Q4_K K=1024 rows=40 exit B 5 段",   TQ4, 1024, 40, GEMV_K_EXIT_B, 5, 0);
    run_case("Q4_K K=1024 rows=40 exit C 2 段",   TQ4, 1024, 40, GEMV_K_EXIT_C, 2, 0);
    run_case("Q4_K K=2048 rows=16 exit A 1 段",   TQ4, 2048, 16, GEMV_K_EXIT_A, 1, 0);
    run_case("Q6_K K=1024 rows=16 exit C 2 段",   TQ6, 1024, 16, GEMV_K_EXIT_C, 2, 0);
    run_case("Q6_K K=1024 rows=8  exit B 3 段",   TQ6, 1024,  8, GEMV_K_EXIT_B, 3, 0);
    run_case("Q6_K K=2048 rows=4  exit B 1 段",   TQ6, 2048,  4, GEMV_K_EXIT_B, 1, 0);
    run_case("Q6_K K=12288 rows=4 exit B 2 段",   TQ6, 12288, 4, GEMV_K_EXIT_B, 2, 0);
    run_case("Q3_K K=256  rows=32 exit A 5 段",   TQ3, 256,  32, GEMV_K_EXIT_A, 5, 0);
    g_cross_4k = 1;
    run_case("Q4_K K=2048 rows=16 exit A 跨 4 KiB", TQ4, 2048, 16, GEMV_K_EXIT_A, 1, 0);
    g_cross_4k = 0;

    // 多个描述符一次入队：描述符环回绕（first=15，占 15、0、1、2 槽），四个算子类型、段数各不相同
    {
        static op_t ops[4];
        const char *names[4] = {"Q2_K K=1024", "Q4_K K=1024", "Q6_K K=1024", "Q3_K K=768"};
        const u32   types[4] = {TQ2, TQ4, TQ6, TQ3};
        const int   ks[4]    = {1024, 1024, 1024, 768};
        const int   ns[4]    = {3, 1, 4, 2};
        for (int i = 0; i < 4; ++i) {
            prep(ops[i], names[i], types[i], ks[i], 16, GEMV_K_EXIT_A, 1 + i);
            place(ops[i], ns[i]);
        }
        run_batch("四个描述符一次入队（环回绕 first=15）", ops, 4, 15, 4, 0);
    }
    // 中途出错停机：第 2 个描述符的 K 不合法，第 1 个照常完成，第 3 个不跑
    {
        static op_t ops[3];
        prep(ops[0], "好的 Q4_K", TQ4, 1024, 16, GEMV_K_EXIT_A, 1);
        place(ops[0], 2);
        prep(ops[1], "K 不对", TQ4, 512 + 128, 16, GEMV_K_EXIT_A, 2);
        place(ops[1], 1);
        prep(ops[2], "不该跑", TQ4, 1024, 16, GEMV_K_EXIT_A, 3);
        place(ops[2], 1);
        run_batch("中途出错停机：第 1 个完成，后面不跑", ops, 3, 5, 1, GEMV_K_ERR_K);
    }
    // count=0：什么都不做，计数器不动
    {
        u32 id = 0, err = 1, ar_cnt = 0, beat_cnt = 0, mul_cnt = 0, sync_cnt = 0, done_cnt = 9;
        memset(descs, 0, sizeof(descs));
        gemv_k(0, 0, GEMV_K_EXIT_A, descs, segments, result_ram, pmem, pmem, pmem, pmem, pmem, pmem,
               id, err, ar_cnt, beat_cnt, mul_cnt, sync_cnt, done_cnt);
        if (err == GEMV_K_ERR_NONE && done_cnt == 0 && mul_cnt == g_mul_expect && sync_cnt == g_sync_expect) {
            ++n_pass;
            printf("[PASS] count=0：不做事，计数器不动\n");
        } else {
            ++n_fail;
            printf("[FAIL] count=0：err=%u done=%u mul=%u（期望 %u）sync=%u（期望 %u）\n", (unsigned) err, (unsigned) done_cnt,
                   (unsigned) mul_cnt, (unsigned) g_mul_expect, (unsigned) sync_cnt, (unsigned) g_sync_expect);
        }
    }

    // 出错码
    run_case("错误：类型不支持",                    5,   256,  8, GEMV_K_EXIT_A, 1, GEMV_K_ERR_TYPE);
    run_case("错误：K 不是 256 的倍数",             TQ4, 512 + 128, 8, GEMV_K_EXIT_A, 1, GEMV_K_ERR_K);
    run_case("错误：K 超过上限",                    TQ4, 12288 + 256, 8, GEMV_K_EXIT_A, 1, GEMV_K_ERR_K);
    run_case("错误：出口 A 行数不是 4 的倍数",      TQ4, 256,  6, GEMV_K_EXIT_A, 1, GEMV_K_ERR_ROWS);
    run_case("错误：出口 B 行数不是 4 的倍数",      TQ4, 256,  6, GEMV_K_EXIT_B, 1, GEMV_K_ERR_ROWS);
    g_break_len = 1;
    run_case("错误：段表总长与 M×每行字节不符",     TQ4, 256,  8, GEMV_K_EXIT_B, 1, GEMV_K_ERR_LEN);
    g_break_len = 0;
    g_misalign_seg = 1;
    run_case("错误：段地址不是 16 字节对齐",        TQ4, 256,  8, GEMV_K_EXIT_B, 1, GEMV_K_ERR_LEN);
    g_misalign_seg = 0;
    g_misalign_act = 1;
    run_case("错误：激活环地址不是 16 字节对齐",    TQ4, 256,  8, GEMV_K_EXIT_A, 1, GEMV_K_ERR_ADDR);
    g_misalign_act = 0;

    printf("CSIM %s: %d 个用例通过，%d 个失败\n", n_fail ? "FAILED" : "PASSED", n_pass, n_fail);
    return n_fail ? 1 : 0;
}
