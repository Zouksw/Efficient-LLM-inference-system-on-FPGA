/* fpga_engine.h —— ggml-fpga 的执行路径接口（后端内部用）
 *
 * 两条实现：
 *   fpga_emulate.cpp  仿真模式：在进程内调用 v5 核的可移植 C 模型（hls/gemv_k/gemv_k.cpp），不碰硬件。
 *                     数值上就是「PL 按设计应该算出的结果」，主机上用它做 Q-G3。
 *   fpga_board.cpp    板上路径：按 hls/gemv_k/gemv_k_abi.h 的寄存器 ABI 经 /dev/mem 下发描述符、读回结果。
 *                     🟡 这条路径到写成为止没有在真板上执行过（板卡 ping 不通），只做过编译检查。
 * 后端本体（ggml-fpga.cpp）只认这个接口：选路、算 supports_op、累加执行计数与逐算子计时。
 */
#pragma once

#include <cstddef>
#include <cstdint>
#include <string>

// 一次 GEMV：y[0..m) = W(m×k) · x(k)。W 是 GGUF 的行优先连续块数组（每行 k/256 个块）。
struct fpga_job {
    int          wtype;    // GGML 类型：Q2_K / Q3_K / Q4_K / Q6_K
    int64_t      m;        // 行数
    int64_t      k;        // 收缩维，256 的倍数
    const void * w;        // 权重首地址
    const float *x;        // F32 激活行（k 个）
    float *      y;        // 结果（m 个 float）
    const char * name;     // 张量名，计时汇总用
};

// 把 F32 行量化成 Q8_K 块数组的函数，类型与 ggml_type_traits_cpu::from_float 相同。
// 量化必须用 llama.cpp 自己的函数：CPU 内核算同一个 MUL_MAT 时就是这么量化的，两边看到的 Q8_K 行才会逐位相同。
using fpga_quantize_fn = void (*)(const float * x, void * y, int64_t k);

class fpga_engine {
public:
    virtual ~fpga_engine() = default;

    // 路径名："emulate" 或 "board"
    virtual const char * name() const = 0;

    // 空串表示可用；否则是不能用的原因（后端把它打进警告，supports_op 恒假）
    virtual const std::string & why_unavailable() const = 0;

    // 设量化函数。传空指针表示用可移植模型自带的（与 quantize_row_q8_K_ref 逐句相同的那份）
    virtual void set_quantizer(fpga_quantize_fn q) = 0;

    // 一步解码开始时的复核：板上路径在这里复核权重的物理段表有没有变（方案 §3.6「每 token 复核」）。
    // 返回 false 表示这一步不能走 PL，后端在下一步之前 supports_op 恒假，由调度器落回 CPU。
    virtual bool begin_step() { return true; }

    // 执行一次 GEMV。失败时返回 false 并把原因写进 why_unavailable()。
    virtual bool run(const fpga_job & job) = 0;
};

// 两条路径的构造函数（各自文件里定义）
fpga_engine * fpga_make_engine_emulate();
fpga_engine * fpga_make_engine_board();

// 从 GGML 类型值到可移植模型的类型值（Q2_K/Q3_K/Q4_K/Q6_K 之外返回 0）
int fpga_gemv_type(int ggml_type);

// 可移植模型的一个 Q8_K 块的字节数（292）
size_t fpga_q8k_block_bytes();
