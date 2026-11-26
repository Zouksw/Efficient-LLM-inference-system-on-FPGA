// gemv_k_tb.cpp —— v5 K-quant GEMV 核 HLS 实现的测试平台：拿可移植 C 模型当黄金参考，逐位比对
//
// 覆盖：四种类型；K=256/768/1024/2048（含行字节数不是 16 的倍数的 Q3_K/Q6_K，考验口间起点的丢字节逻辑）；
// 单口（行数很少）与四口均分；段表 1 到 5 段、随机摆放、随机起始项；三个出口 A/B/C（A、C 从环里读结果，B 从结果 RAM 读）；
// 读回的拍数与规划算出的逐口拍数之和相等；出错码（类型、行数不对齐、总长不符）。
// Vitis HLS 的 C 仿真与 C/RTL 协同仿真都用这一个文件。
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

// 顶层（gemv_k_hls.cpp）
void gemv_k(u32 type, u32 k, u32 rows, u32 seg_start, u32 seg_count, u32 exit_mode,
            u32 act_lo, u32 act_hi, u32 res_lo, u32 res_hi,
            u32 segments[GEMV_K_SEG_COUNT * 4], u128 result_ram[RESULT_WORDS],
            u128 *w0, u128 *w1, u128 *w2, u128 *w3, u128 *ring,
            u32 &id, u32 &err, u32 &ar_cnt, u32 &beat_cnt, u32 &mul_cnt, u32 &sync_cnt);

// 一块「物理内存」：权重、激活、结果环都放这里，五个主口都指向它（板上它们看的是同一片 DDR）
static const size_t PM_WORDS = 1u << 16;        // 1 MiB
static u128 pmem[1u << 16];
static const uint32_t ACT_OFF = 0x80000;        // 激活环的字节偏移
static const uint32_t RES_OFF = 0x90000;        // 结果环的字节偏移

static uint32_t g_seed = 0x20261127u;
static uint32_t rnd() {
    g_seed = g_seed * 1664525u + 1013904223u;
    return g_seed;
}

// 一个正常的 fp16 位模式（指数 1..30，不产生 NaN/Inf/次正规数，免得浮点结果的位模式没法逐位比）
static uint16_t rnd_f16() {
    return (uint16_t) ((rnd() & 0x83FFu) | (((rnd() >> 11) % 30u + 1u) << 10));
}

static uint8_t  wbuf[1u << 20];
static float    xbuf[GEMV_K_MAX_K];
static float    y_ref[GEMV_K_RESULT_FLOATS];
static float    y_dut[GEMV_K_RESULT_FLOATS];
static u32      segments[GEMV_K_SEG_COUNT * 4];
static u128     result_ram[RESULT_WORDS];
static gemv_k_q8k q8buf[GEMV_K_MAX_K / GEMV_K_QK];

static int n_pass = 0;
static int n_fail = 0;
static bool g_break_len = false;   // 故意把末段长度写短 16 字节，造 GEMV_K_ERR_LEN

// 类型常量：gemv_k.hpp 里的 GEMV_K_Qx_K 与 GGML 的枚举值相同
static const u32 TQ2 = GEMV_K_Q2_K, TQ3 = GEMV_K_Q3_K, TQ4 = GEMV_K_Q4_K, TQ6 = GEMV_K_Q6_K;

// 跑一个用例；expect_err 非 0 时只核对出错码
static void run_case(const char *label, u32 type, int k, int rows, int exit_mode, int nsegs, u32 expect_err) {
    const int nb        = k / GEMV_K_QK;
    const int bs        = gemv_k_block_bytes((int) type);
    const int row_bytes = nb * bs;
    const size_t wbytes = (size_t) rows * row_bytes;

    // 权重：随机字节，再把 d/dmin 换成正常的 fp16
    for (size_t i = 0; i < wbytes; ++i) {
        wbuf[i] = (uint8_t) rnd();
    }
    for (int b = 0; b < rows * nb; ++b) {
        uint8_t * p = wbuf + (size_t) b * bs;
        const int d_at   = type == TQ2 ? 80 : type == TQ3 ? 108 : type == TQ4 ? 0 : 208;
        const int dm_at  = type == TQ2 ? 82 : type == TQ4 ? 2 : -1;
        const uint16_t d = rnd_f16();
        p[d_at]     = (uint8_t) d;
        p[d_at + 1] = (uint8_t) (d >> 8);
        if (dm_at >= 0) {
            const uint16_t dm = rnd_f16();
            p[dm_at]     = (uint8_t) dm;
            p[dm_at + 1] = (uint8_t) (dm >> 8);
        }
    }
    // 激活行与黄金结果
    for (int i = 0; i < k; ++i) {
        xbuf[i] = ((int) (rnd() >> 8) / 8388608.0f - 1.0f) * ((i % 7 == 0) ? 0.01f : 1.0f);
    }
    gemv_k_gemv_f32((int) type, rows, k, wbuf, xbuf, y_ref);

    // 段表：权重按 nsegs 段随机摆放（除末段外长度都是 16 的倍数）
    memset(segments, 0, sizeof(segments));
    const u32 seg_start = (u32) (rnd() % (GEMV_K_SEG_COUNT - nsegs - 1));
    size_t off    = 0;
    size_t cursor = ((rnd() % 0x7000u) + 1u) << 4;
    size_t expect_beats = 0;
    for (int s = 0; s < nsegs; ++s) {
        const size_t rest = wbytes - off;
        size_t len = (s == nsegs - 1) ? rest : (size_t) ((rnd() % 5u + 1u) * 16u);
        if (s < nsegs - 1 && rest - len < 16) {
            len = rest - 16;
        }
        memcpy((uint8_t *) pmem + cursor, wbuf + off, len);
        segments[(seg_start + s) * 4 + 0] = (u32) cursor;
        segments[(seg_start + s) * 4 + 1] = 0;
        segments[(seg_start + s) * 4 + 2] = (u32) (len - ((g_break_len && s == nsegs - 1) ? 16 : 0));
        off += len;
        cursor += len + ((size_t) (rnd() % 3u) << 4);
    }
    // 规划口径的逐口拍数之和（与 gemv_k_hls.cpp 的 plan 同式）
    {
        const u32 unit = (exit_mode == GEMV_K_EXIT_B) ? 1 : 4;
        const u32 nu   = (u32) rows / unit;
        u32 start = 0;
        for (u32 p = 0; p < 4; ++p) {
            const u32 np = (nu >> 2) + ((p < (nu & 3)) ? 1u : 0u);
            const uint64_t b0 = (uint64_t) start * unit * row_bytes;
            const uint64_t b1 = b0 + (uint64_t) np * unit * row_bytes;
            expect_beats += (size_t) (((b1 + 15) >> 4) - (b0 >> 4));
            start += np;
        }
    }

    // 激活环：Q8_K 行（与后端一样用可移植模型的量化函数，它与 quantize_row_q8_K_ref 逐句相同）
    gemv_k_quantize_row_q8k(xbuf, q8buf, k);
    memcpy((uint8_t *) pmem + ACT_OFF, q8buf, (size_t) nb * GEMV_K_Q8K_BLOCK_BYTES);
    memset((uint8_t *) pmem + RES_OFF, 0, GEMV_K_RESULT_FLOATS * 4);
    memset(result_ram, 0, sizeof(result_ram));

    u32 id = 0, err = 0, ar_cnt = 0, beat_cnt = 0, mul_cnt = 0, sync_cnt = 0;
    gemv_k(type, (u32) k, (u32) rows, seg_start, (u32) nsegs, exit_mode,
           ACT_OFF, 0, RES_OFF, 0, segments, result_ram,
           pmem, pmem, pmem, pmem, pmem, id, err, ar_cnt, beat_cnt, mul_cnt, sync_cnt);

    const bool ok_id  = id == GEMV_K_ID_VALUE;
    const bool ok_err = expect_err ? (err == expect_err) : (err == GEMV_K_ERR_NONE);
    bool same = ok_err && ok_id;
    if (ok_err && !expect_err) {
        if (exit_mode == GEMV_K_EXIT_B) {
            memcpy(y_dut, result_ram, (size_t) rows * 4);
        } else {
            memcpy(y_dut, (uint8_t *) pmem + RES_OFF, (size_t) rows * 4);
        }
        same = same && memcmp(y_dut, y_ref, (size_t) rows * 4) == 0;
        same = same && beat_cnt == (u32) expect_beats;
    }
    if (same) {
        ++n_pass;
        printf("[PASS] %-44s err=%u id=%s beats=%u ars=%u\n", label, (unsigned) err, ok_id ? "ok" : "BAD",
               (unsigned) beat_cnt, (unsigned) ar_cnt);
    } else {
        ++n_fail;
        printf("[FAIL] %-44s err=%u（期望 %u）id=%08x beats=%u（期望 %zu）\n", label, (unsigned) err, (unsigned) expect_err,
               (unsigned) id, (unsigned) beat_cnt, expect_beats);
        if (!expect_err) {
            for (int i = 0; i < rows && i < 8; ++i) {
                uint32_t a, b;
                memcpy(&a, &y_dut[i], 4);
                memcpy(&b, &y_ref[i], 4);
                printf("       y[%d] = %.7g (%08x)  黄金 %.7g (%08x) %s\n", i, (double) y_dut[i], a, (double) y_ref[i], b,
                       a == b ? "" : "<-- 不同");
            }
        }
    }
}

int main() {
    memset(pmem, 0, sizeof(pmem));
    run_case("Q2_K K=256  rows=8  exit A 3 段",   TQ2, 256,  8, GEMV_K_EXIT_A, 3, 0);
    run_case("Q2_K K=256  rows=8  exit B 3 段",   TQ2, 256,  8, GEMV_K_EXIT_B, 3, 0);
    run_case("Q2_K K=256  rows=8  exit C 3 段",   TQ2, 256,  8, GEMV_K_EXIT_C, 3, 0);
    run_case("Q3_K K=1024 rows=12 exit A 1 段",   TQ3, 1024, 12, GEMV_K_EXIT_A, 1, 0);
    run_case("Q3_K K=768  rows=9  exit B 4 段",   TQ3, 768,  9, GEMV_K_EXIT_B, 4, 0);
    run_case("Q4_K K=1024 rows=40 exit B 5 段",   TQ4, 1024, 40, GEMV_K_EXIT_B, 5, 0);
    run_case("Q4_K K=1024 rows=40 exit C 2 段",   TQ4, 1024, 40, GEMV_K_EXIT_C, 2, 0);
    run_case("Q4_K K=2048 rows=16 exit A 1 段",   TQ4, 2048, 16, GEMV_K_EXIT_A, 1, 0);
    run_case("Q6_K K=1024 rows=16 exit C 2 段",   TQ6, 1024, 16, GEMV_K_EXIT_C, 2, 0);
    run_case("Q6_K K=1024 rows=5  exit B 3 段",   TQ6, 1024, 5, GEMV_K_EXIT_B, 3, 0);
    run_case("Q6_K K=2048 rows=1  exit B 1 段",   TQ6, 2048, 1, GEMV_K_EXIT_B, 1, 0);

    // 出错码
    run_case("错误：类型不支持",                    5,   256,  8, GEMV_K_EXIT_A, 1, GEMV_K_ERR_TYPE);
    run_case("错误：K 不是 256 的倍数",             TQ4,  512 + 128, 8, GEMV_K_EXIT_A, 1, GEMV_K_ERR_K);
    run_case("错误：出口 A 行数不是 4 的倍数",      TQ4,  256,  6, GEMV_K_EXIT_A, 1, GEMV_K_ERR_ROWS);
    g_break_len = true;
    run_case("错误：段表总长与 M×每行字节不符",     TQ4, 256,  8, GEMV_K_EXIT_B, 1, GEMV_K_ERR_LEN);
    g_break_len = false;

    printf("CSIM %s: %d 个用例通过，%d 个失败\n", n_fail ? "FAILED" : "PASSED", n_pass, n_fail);
    return n_fail ? 1 : 0;
}
