/* ggml-fpga.h —— ggml-fpga 后端对外的唯一接口
 *
 * ggml-fpga 是 llama.cpp 的一个 ACCEL 型后端（设备类型与 BLAS 相同）：decode 阶段里「权重是 K-quant、
 * 激活只有一行」的 MUL_MAT 由它接走，交给 PL 里的 v5 K-quant GEMV 核算；其余算子照旧留在 CPU。
 * 设计出处：docs/archive/qwen3-8b/deployment-plan.md §3.2（算子归属）、§3.3（后端怎么挂进 llama.cpp）。
 *
 * 构建胶水：本目录的 0001-ggml-fpga-backend.patch 打在构建用的 llama.cpp 源码拷贝上
 * （commit f5027fb），加 GGML_FPGA 开关并在 ggml/src/ggml-backend-reg.cpp 里注册 ggml_backend_fpga_reg()。
 */
#pragma once

#include "ggml.h"
#include "ggml-backend.h"

#ifdef __cplusplus
extern "C" {
#endif

/* 注册入口。返回的后端恒非空：拿不到硬件时也注册成功，只是 supports_op 恒假并打一行警告
 * （llama-context.cpp 对初始化失败的 ACCEL 后端直接抛异常，所以不能靠初始化失败来表达「没有硬件」）。 */
GGML_BACKEND_API ggml_backend_reg_t ggml_backend_fpga_reg(void);

#ifdef __cplusplus
}
#endif
