/* qwen3_8b_single.cpp —— 方案 S15 的单算子对拍（板上）：拿真实张量切片驱动 v5 核，与可移植模型逐位比
 *
 * 切片由 tools/qwen3_8b_slices.py 在主机上从 GGUF 里切出来（格式见那边），随 SD 卡带上板。四种权重类型各一个：
 * 读进锁住的内存 → 经 ggml-fpga 的板上路径（chipdoctor/ggml-fpga/fpga_board.cpp，与 llama.cpp 后端用的是同一段驱动代码）
 * 下发给 PL → 读回 M 行 → 与可移植模型（hls/gemv_k/gemv_k.cpp）的结果逐位比。
 *
 * 用法（板上，root）：
 *     qwen3_8b_single [--exit A|B|C] [--repeat N] [--types Q2_K,Q3_K,Q4_K,Q6_K] <slices 目录>
 *       --exit    控制面出口，不给就看环境变量 GGML_FPGA_EXIT，再没有就是 C（自己分配一块可缓存内存当环，
 *                 不需要给 Linux 留内存；出口 A、B 要用 GGML_FPGA_RING_PHYS 给出环的物理基址）
 *       --repeat  每个切片连跑几次（看 MUL_CNT 是不是每次加一、结果稳不稳）
 * 环境变量与后端相同：GGML_FPGA_AXI_BASE、GGML_FPGA_RING_PHYS、GGML_FPGA_RING_BYTES、GGML_FPGA_STATS。
 * 每个类型打印一行 SINGLE，最后是 QWEN3_8B_SINGLE PASSED 或 FAILED；退出码 0 表示全部逐位相同。
 * 交叉编译见 scripts/qwen3_8b_bringup.sh 的 pack 子命令。
 */
#include "fpga_engine.h"
#include "gemv_k.hpp"

#include <chrono>
#include <cerrno>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

#if defined(__linux__) && defined(__aarch64__)
#include <sys/mman.h>
#define SINGLE_BOARD 1
#else
#define SINGLE_BOARD 0
#endif

namespace {

struct slice_t {
    int                 wtype = 0;
    int                 k     = 0;
    int                 rows  = 0;
    std::vector<uint8_t> w;
    std::vector<float>  x;
};

bool read_exact(FILE * fh, void * p, size_t n) {
    return fread(p, 1, n, fh) == n;
}

bool load_slice(const std::string & path, slice_t & s) {
    FILE * fh = fopen(path.c_str(), "rb");
    if (!fh) {
        return false;
    }
    bool ok = true;
    char magic[4];
    uint32_t head[4] = { 0, 0, 0, 0 };
    ok = read_exact(fh, magic, 4) && memcmp(magic, "Q8BS", 4) == 0 && read_exact(fh, head, 16);
    fclose(fh);
    if (!ok || head[0] != 1) {
        return false;
    }
    s.wtype = (int) head[1];
    s.k     = (int) head[2];
    s.rows  = (int) head[3];
    const int    nb        = s.k / GEMV_K_QK;
    const size_t row_bytes = (size_t) nb * gemv_k_block_bytes(fpga_gemv_type(s.wtype));
    const size_t total     = 16 + row_bytes * (size_t) s.rows + (size_t) s.k * sizeof(float);
    std::vector<uint8_t> buf;
    fh = fopen(path.c_str(), "rb");
    if (!fh) {
        return false;
    }
    buf.resize(total);
    ok = read_exact(fh, buf.data(), total);
    fclose(fh);
    if (!ok) {
        return false;
    }
    s.w.assign(buf.begin() + 16, buf.begin() + 16 + row_bytes * (size_t) s.rows);
    s.x.resize((size_t) s.k);
    memcpy(s.x.data(), buf.data() + 16 + row_bytes * (size_t) s.rows, (size_t) s.k * sizeof(float));
    return fpga_gemv_type(s.wtype) != 0 && row_bytes * (size_t) s.rows == s.w.size();
}

uint32_t bits_of(float f) {
    uint32_t b;
    memcpy(&b, &f, 4);
    return b;
}

}  // namespace

int main(int argc, char ** argv) {
    const char * types_arg = "Q2_K,Q3_K,Q4_K,Q6_K";
    int          repeat     = 1;
    std::vector<std::string> pos;
    for (int i = 1; i < argc; ++i) {
        if (!strcmp(argv[i], "--exit") && i + 1 < argc) {
            setenv("GGML_FPGA_EXIT", argv[++i], 1);
        } else if (!strcmp(argv[i], "--repeat") && i + 1 < argc) {
            repeat = atoi(argv[++i]);
        } else if (!strcmp(argv[i], "--types") && i + 1 < argc) {
            types_arg = argv[++i];
        } else if (argv[i][0] == '-') {
            fprintf(stderr, "用法：qwen3_8b_single [--exit A|B|C] [--repeat N] [--types Q2_K,Q3_K,Q4_K,Q6_K] <slices 目录>\n");
            return 2;
        } else {
            pos.push_back(argv[i]);
        }
    }
    if (pos.size() != 1) {
        fprintf(stderr, "用法：qwen3_8b_single [--exit A|B|C] [--repeat N] [--types Q2_K,Q3_K,Q4_K,Q6_K] <slices 目录>\n");
        return 2;
    }
    if (!getenv("GGML_FPGA_EXIT")) {
        setenv("GGML_FPGA_EXIT", "C", 1);       // 出口 C 不用给 Linux 留内存，上板第一次先用它
    }
    if (repeat < 1) {
        repeat = 1;
    }
    setvbuf(stdout, nullptr, _IONBF, 0);

    const char * names[4] = { "Q2_K", "Q3_K", "Q4_K", "Q6_K" };
    const std::string want(types_arg);

#if SINGLE_BOARD
    fpga_engine * engine = fpga_make_engine_board();
    if (!engine->why_unavailable().empty()) {
        fprintf(stderr, "板上路径不可用：%s\n", engine->why_unavailable().c_str());
        return 2;
    }
    int fail_n = 0;
    for (int t = 0; t < 4; ++t) {
        if (want.find(names[t]) == std::string::npos) {
            continue;
        }
        slice_t s;
        if (!load_slice(pos[0] + "/" + names[t] + ".bin", s)) {
            printf("SINGLE %s status=no_slice（%s/%s.bin 读不了或格式不对）\n", names[t], pos[0].c_str(), names[t]);
            ++fail_n;
            continue;
        }
        // 权重页要在位、地址要对得上页帧：锁住
        if (mlock(s.w.data(), s.w.size()) != 0) {
            printf("SINGLE %s status=mlock_failed errno=%d（要 root，或者 ulimit -l 不够）\n", names[t], errno);
            ++fail_n;
            continue;
        }
        std::vector<float> y_ref((size_t) s.rows), y((size_t) s.rows);
        gemv_k_gemv_f32(fpga_gemv_type(s.wtype), s.rows, s.k, s.w.data(), s.x.data(), y_ref.data());

        fpga_job job;
        job.wtype = s.wtype;
        job.m     = s.rows;
        job.k     = s.k;
        job.w     = s.w.data();
        job.x     = s.x.data();
        job.y     = y.data();
        job.name  = names[t];
        int      same_all = 1;
        double   max_rel  = 0.0;
        uint64_t total_us = 0;
        for (int r = 0; r < repeat; ++r) {
            std::fill(y.begin(), y.end(), 0.0f);
            const auto t0 = std::chrono::steady_clock::now();
            if (!engine->run(job)) {
                printf("SINGLE %s status=run_failed why=%s\n", names[t], engine->why_unavailable().c_str());
                same_all = 0;
                break;
            }
            total_us += (uint64_t) std::chrono::duration_cast<std::chrono::microseconds>(std::chrono::steady_clock::now() - t0).count();
            for (int i = 0; i < s.rows; ++i) {
                const double ref = (double) y_ref[i];
                const double rel = ref != 0.0 ? ((double) y[i] - ref) / (ref < 0 ? -ref : ref) : ((double) y[i] != 0.0 ? 1.0 : 0.0);
                if (rel > max_rel) {
                    max_rel = rel;
                }
                if (bits_of(y[i]) != bits_of(y_ref[i])) {
                    same_all = 0;
                    if (r == 0 && i < 4) {
                        printf("       %s y[%d] = %.9g (%08x)  模型 %.9g (%08x)\n", names[t], i, (double) y[i], bits_of(y[i]),
                               ref, bits_of(y_ref[i]));
                    }
                }
            }
        }
        printf("SINGLE %s exit=%s rows=%d k=%d repeat=%d bits=%s max_rel=%.3e avg_us=%llu\n", names[t],
               getenv("GGML_FPGA_EXIT"), s.rows, s.k, repeat, same_all ? "same" : "DIFF", max_rel,
               (unsigned long long) (total_us / (unsigned) repeat));
        if (!same_all) {
            ++fail_n;
        }
    }
    const char * verdict = fail_n ? "QWEN3_8B_SINGLE FAILED" : "QWEN3_8B_SINGLE PASSED";
    printf("%s: %d 个类型不过\n", verdict, fail_n);
    delete engine;
    return fail_n ? 1 : 0;
#else
    (void) names;
    fprintf(stderr, "本平台没有板上路径（只有 Linux/aarch64 编了它）\n");
    return 2;
#endif
}
