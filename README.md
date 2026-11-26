# 基于 FPGA 的高效大模型推理系统（ZCU102）

在 Xilinx ZCU102 开发板（Zynq UltraScale+ XCZU9EG：4 核 ARM A53 + 4 GB PS DDR4 + 512 MB PL DDR4 + FPGA）上跑大语言模型，
用 FPGA 分担最吃内存带宽的那部分计算，让 decode 比纯 CPU 快几倍。

> 更新：2026-11-27 · 仓库：https://github.com/Zouksw/Efficient-LLM-inference-system-on-FPGA
> 本次整理：删除约 19 GB 可再生的构建产物/缓存/临时文件，文档重写为简版，原始详细文档归档到
> `docs/archive/`。删除清单与保留理由见 [docs/cleanup-2026-11-27.md](docs/cleanup-2026-11-27.md)。
> 2026-11-27 补：按 AMD 官方文档核对板卡规格，新增 [docs/board-reference.md](docs/board-reference.md)（内存/启动/接口/版本差异，带出处）。

## 现在在做什么

**主线：Qwen3-8B 在 ZCU102 上的部署**（完整说明见 [docs/plan-qwen3-8b.md](docs/plan-qwen3-8b.md)）

- **做法**：llama.cpp 当运行时（调度、分词、注意力、采样都跑在 PS 的 4 个 A53 核上）；PL（FPGA）只做
  decode 阶段占带宽最大的矩阵-向量乘（GEMV），权重按 GGUF 现成的 K-quant 压缩格式从 PS DDR 流进 PL。
- **为什么**：板子的瓶颈是 DDR 带宽（约 17 GB/s）。decode 每生成一个 token 都要把约 3.07 GB 权重读一遍，
  纯 CPU 估计 0.5–1 tok/s；FPGA 分担后目标约 3.5–4 tok/s（估算，板上还没测）。
- **两处硬风险**：Q2_K 量化质量还没正式验收（小样本探针比 Q8_0 差 16%）；内存余量只有几十到几百 MB。
- **现在到哪**：主机侧准备中——工具链、v5 GEMV 核、FPGA 后端（仿真）、带宽探针比特流已有；
  最终比特流、新 BOOT.BIN 和板上实测还没做。

## 目录地图

| 目录 | 里面是什么 |
|---|---|
| `docs/` | 精简文档：当前计划、上板手册、官方规格速查、历史；`docs/archive/` 是原始详细文档（不再维护） |
| `hls/` | 自研 HLS 算子：`gemv/`（M1 INT8 GEMV v4）、`gemv_k/`（8B 用的 K-quant GEMV v5） |
| `chipdoctor/` | 板端部署：llama.cpp 静态二进制、FPGA 后端（`ggml-fpga/`）、寄存器工具、本地模型（`models/`，不入库） |
| `react/` | ReAct 智能体端侧复现（并行线，主机侧代码与离线测试完成） |
| `scripts/` | Vivado/Tcl、SD 卡制作、板卡测量脚本 |
| `tools/` | 主机小工具（串口/ssh、内存账、工具链检查） |
| `bench/` | 测量结果（目前只有一次 2026-10-27 板端试跑日志） |
| `build/` | 生成产物（不入库，可再生成）：SD 卡启动件、XSA/比特流、编译好的二进制 |
| `hls4ml/` | 已归档的 hls4ml Jet-Tagger 实验（移出测试范围，只留材料） |
| `vitisai/` | 已归档的 Vitis AI DPU 材料 + 官方板卡镜像 |
| `专业实践文件/` | 课程材料（本地保留，不入库） |

## 快速开始

```bat
:: 先读当前计划
type docs\plan-qwen3-8b.md

:: 上板：制卡、开机、登录、测基线
type docs\board-guide.md

:: 离线自测（不需要板卡）
cd chipdoctor && python3 tests/test_offline.py
```

环境：Vivado / Vitis / Vitis HLS 2026.1（装在 `E:\Vivado\2026.1`，许可用 `scripts\vivado_env.bat` 加载）。
板卡：串口 J83（115200 8N1；CP210x 驱动 ≥6.7.0），root 空密码，静态 IP `192.168.137.50`，ssh 22 端口；板卡版本与 SODIMM 见 [docs/board-reference.md](docs/board-reference.md)。

## 文档

| 文档 | 内容 |
|---|---|
| [docs/plan-qwen3-8b.md](docs/plan-qwen3-8b.md) | 当前主线：Qwen3-8B 部署方案（简版） |
| [docs/board-guide.md](docs/board-guide.md) | 上板手册（简版）：制卡、启动、登录、测基线、排障 |
| [docs/board-reference.md](docs/board-reference.md) | ZCU102 官方规格速查：内存/启动/接口/版本差异（带来源） |
| [docs/history.md](docs/history.md) | 历史路线：M0/M1、ReAct、Hummingbird、hls4ml、DPU 各做到哪了 |
| [PROGRESS.md](PROGRESS.md) | 进度看板：里程碑状态与下一步 |
| [docs/cleanup-2026-11-27.md](docs/cleanup-2026-11-27.md) | 本次整理记录：删了什么、归档了什么、为什么 |
| `docs/archive/` | 原始详细文档（旧版计划/调研/论文笔记），仅作历史存档 |
