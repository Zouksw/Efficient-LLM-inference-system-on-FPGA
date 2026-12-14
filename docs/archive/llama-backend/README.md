# 归档：llama.cpp 后端路线（2026-12-10 停止）

## 为什么停

2026-12-10 决定放弃「Linux + llama.cpp + PL GEMV」这条路线，主线改为
EdgeLLM 的 PS 裸机 + PL 整网数据流。原因不是实现失败，而是结构上限：
llama.cpp 把注意力、KV cache、采样、调度都留在 PS，PL 只能分到 decode 的
GEMV；每次 token 仍要由 CPU 搬运约 3 GB 权重，控制面与 DDR 带宽双重受限。
继续优化只能逼近单流 3–4 tok/s，无法把 PL 的算力用满。

## 已删除（可再生或可从上游重新获取）

| 路径 | 内容 |
|---|---|
| `chipdoctor/ggml-fpga/` | llama.cpp FPGA 后端补丁、仿真/板上 glue、构建与验收脚本（14 个文件） |
| `chipdoctor/deploy/` | llama.cpp 源码树、`out/aarch64-master/` 静态四件、WSL 构建脚本（约 277 MB） |
| `build/qwen3-8b/host/`、`build/qwen3-8b/aarch64/` | 主机与 aarch64 llama.cpp 构建产物（约 246 MB） |
| `build/sdcard/` | 14 件 `pl` 档 SD 包（约 169 MB）；`image.ub` 已另存 `build/os/image.ub` |

`chipdoctor/tests/test_offline.py` 与 `chipdoctor/agent/` 是独立于 llama 的
工具框架，**未删除**。

## 已归档（本目录）

| 路径 | 内容 |
|---|---|
| `board-guide.md` | 旧上板手册：静态四件、smoke/q8b/pl 档、llama-cli 命令 |
| `plan-qwen3-8b.md` | Qwen3-8B + llama.cpp + v5 GEMV 主线方案 |
| `plan-qwen3-8b-hybrid.md` | decode GEMV + prefill tiled GEMM 混合方案（P0–P3） |
| `repro/` | 论文复现与 10 tok/s 分析等 15 篇文档 |
| `scripts/` | `board_qwen3_8b.sh`、`make_sd.sh`、`bench_sweep_board.sh`、`qwen3_8b_bringup.sh` |
| `hw-v5/` | v5 GEMV BD 构建脚本：`create_bd_llm_k.tcl`、`check_bd_llm_k.sh`、`rebuild_137_from_125.tcl` 等 |
| `bench/board/` | 2026-10-27 板端 llama-bench 试跑日志 |

## 保留但不在主线

- `hls/gemv_k/`：v5 K-quant GEMV 与 tiled Q2_K GEMM 的 HLS 源码、黄金模型和
  主机检查。它们是可复用的算子资产，但**没有**接进 EdgeLLM 数据流。
- `chipdoctor/models/`：14 件 GGUF（约 14.6 GB，不入库），留作对照/量化研究。
- `build/os/image.ub`：旧 PetaLinux 镜像，仅为需要时恢复 Linux 环境保留。
- `qwen/baremetal/`：无 llama 的 Q0 裸机探针，独立支线。

## 使用规则

本目录中的文档只作历史记录，**不要当作当前事实**。当前状态看
[PROGRESS.md](../../../PROGRESS.md)，EdgeLLM 主线看
[docs/edgellm-zcu102.md](../../edgellm-zcu102.md)。恢复 llama.cpp 路线需要
用户明确决定，并且要重新获取上游源码与权重。
