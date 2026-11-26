/* fpga_emulate.cpp —— ggml-fpga 的仿真执行路径：在进程内调用 v5 核的可移植 C 模型
 *
 * 数值上这就是「PL 按设计应该算出的结果」：gemv_k.cpp 的整数部分和与浮点合成顺序都照 llama.cpp 的通用内核写，
 * 主机对拍（hls/gemv_k/run_host_check.sh）要求逐位相同。不碰任何硬件。
 * 设计出处：docs/archive/qwen3-8b/deployment-plan.md §3.3 的「仿真模式」一条。
 */
#include "fpga_engine.h"
#include "gemv_k.hpp"

#include <vector>

class fpga_engine_emulate : public fpga_engine {
    std::string        why_;
    fpga_quantize_fn   quantize_ = nullptr;
    std::vector<float> act_;   // 存 Q8_K 块数组：按 float 对齐分配，字节数够 GEMV_K_MAX_K 的行

public:
    const char * name() const override { return "emulate"; }

    const std::string & why_unavailable() const override { return why_; }

    void set_quantizer(fpga_quantize_fn q) override { quantize_ = q; }

    bool run(const fpga_job & job) override {
        const int k  = (int) job.k;
        const int nb = k / GEMV_K_QK;
        // 一块 Q8_K 是 292 字节，不是 4 的倍数：块之间按字节排，不能当 float 数组下标
        act_.resize((size_t) nb * (sizeof(gemv_k_q8k) / sizeof(float) + 1));
        gemv_k_q8k * q8 = (gemv_k_q8k *) act_.data();

        // 激活行用 llama.cpp 自己的量化函数（给了就用），这样两路看到的 Q8_K 行逐位相同
        if (quantize_) {
            quantize_(job.x, q8, job.k);
        } else {
            gemv_k_quantize_row_q8k(job.x, q8, k);
        }

        const int    wtype     = fpga_gemv_type(job.wtype);
        const size_t row_bytes = (size_t) nb * gemv_k_block_bytes(wtype);
        const uint8_t * wp     = (const uint8_t *) job.w;
        for (int64_t i = 0; i < job.m; ++i) {
            job.y[i] = gemv_k_dot_row(wtype, k, wp + (size_t) i * row_bytes, q8);
        }
        return true;
    }
};

fpga_engine * fpga_make_engine_emulate() {
    return new fpga_engine_emulate();
}
