# 基于 FPGA 的高效大模型推理系统（ZCU102）

在 Xilinx ZCU102（Zynq UltraScale+ XCZU9EG：4×A53 + 4 GB PS DDR4 + 512 MB PL DDR4）
上跑大语言模型。当前路线是 **EdgeLLM 裸机**：PS 只做控制和数据搬运，PL 跑整网
数据流，不再经过 Linux / llama.cpp。

> 更新：2026-12-14 · 仓库：https://github.com/Zouksw/Efficient-LLM-inference-system-on-FPGA
> 当前：LLaMA EdgeLLM 已上板到 `Turn: 0`，token 仍为 `<unk>`；探针确认 logits 是
> fp16 qNaN，根因是 BD 里 datamover IP 地址位宽 32 截断 40 位模型地址，修复版重建中。
> Qwen3-8B fork 270 MHz 已上板到 `QWEN_RT_BOOT`；AXI-Lite 因 `softReset`
> 极性挂死，修复脚本已修正、待重跑（方案见
> [qwen/edgellm/docs/bringup-plan.md](qwen/edgellm/docs/bringup-plan.md)）。工作区改动已于 2026-12-14 分组提交到本地 `main`（未 push）。

## 现在在做什么

**主线：EdgeLLM LLaMA2-7B AWQ 4-bit 在 ZCU102 上的裸机部署**
（架构与构建见 [docs/edgellm-zcu102.md](docs/edgellm-zcu102.md)）

- **做法**：PS 侧的 `zcu102_sdk.c` 从 SD 卡读两份权重和 tokenizer，写 AXI-Lite
  控制寄存器启动 prefill/decode，轮询输出 token；PL 的 `DataPath_xN` 完成整网
  矩阵乘与注意力数据流。
- **为什么**：llama.cpp 路线里 PL 只能分到 decode GEMV，CPU 仍要搬约 3 GB
  权重/token，控制面和带宽双重受限；EdgeLLM 让 PL 接管整网，才可能把算力用满。
- **现在到哪**：LLaMA EdgeLLM 已上板到 `Turn: 0`；SD/模型布局/tokenizer/32 层执行
  已验证，但 argmax 恒 0（`<unk>`）。探针实测最终 tag-35 logits 是 fp16 qNaN
  （`7e00`），根因是 `AxiDatamover128b40` 重建时漏设 `c_addr_width`，32 位地址截断
  了 `0x8_0000_0000` 起的模型高段；脚本已改为 40 位并加校验，修复版比特流重建中。
  详见 [PROGRESS.md](PROGRESS.md)。
- **最大限制**：LLaMA RTL/应用仍按 LLaMA2-7B（32 层、32 头、32000 vocab、无 GQA）
  硬编码；Qwen3-8B 走独立 `qwen/edgellm` fork（270 MHz），不直接换 LLaMA 权重。

## 目录地图

| 目录 | 里面是什么 |
|---|---|
| `edgellm/zcu102_app/` | 主线裸机应用：PS 程序、链接脚本、Vitis 构建脚本、BIF |
| `docs/` | 主线文档：EdgeLLM 架构、上板手册、官方规格、历史；`docs/archive/` 是旧线存档 |
| `scripts/` | Vivado/Tcl（EdgeLLM BD、FP IP）与三套 AMD 环境脚本 |
| `hls/` | 自研 HLS 算子：`gemv_k/`（v5 K-quant GEMV + tiled GEMM 原型）、`gemv/`（M1 v4 历史） |
| `chipdoctor/` | 本地 GGUF 模型（`models/`，不入库）与工具框架（`agent/`） |
| `react/` | ReAct 智能体端侧复现（独立并行线） |
| `qwen/edgellm/` | Qwen3-8B EdgeLLM fork（270 MHz 比特流/PS 加载器/卡暂存；已上板到 `QWEN_RT_BOOT`，复位修复待重跑） |
| `qwen/baremetal/` | 旧 Q0 裸机探针支线（历史） |
| `tools/` | 主机小工具（串口、内存账、工具链检查、模型分析） |
| `bench/` | 测量结果（新结果统一 `RESULTS-<代号>.md`） |
| `build/` | 生成产物（不入库）：`export/` 比特流/XSA、`tmp/edgellm/` 构建工作区与模型包 |
| `hls4ml/`、`vitisai/` | 已归档实验，移出测试范围 |

## 快速开始

```powershell
# 先读当前状态和架构
Get-Content PROGRESS.md
Get-Content docs\edgellm-zcu102.md

# 上板：制卡、SW6、J83 串口、正常输出
Get-Content docs\board-guide.md

# 离线自测（不需要板卡）
uv run --frozen --no-sync --project hls4ml python chipdoctor/tests/test_offline.py
```

环境：Vivado + Vitis-for-HLS 2026.1 在 `E:\Vivado\2026.1`（`scripts\vivado_env.bat`）；
裸机应用用 Vitis Unified 2026.1.1 在 `G:\BaiduNetdiskDownload\2026.1.1`
（`scripts\vitis_app_env.bat`）。两套树不要在同一 cmd 会话混用。

板卡：SD 卡插 J100，SW6 仅 1 号 ON，串口 J83（CP2108 port0，115200 8N1）。
没有 Linux、没有网络登录。

## 文档

| 文档 | 内容 |
|---|---|
| [PROGRESS.md](PROGRESS.md) | 进度看板：里程碑、下一步、阻塞 |
| [docs/report/](docs/report/README.md) | 项目技术报告：实现细节、实验设计、ReAct case study、证据台账 |
| [docs/edgellm-zcu102.md](docs/edgellm-zcu102.md) | 当前主线：EdgeLLM 架构、寄存器、内存/SD 布局、构建、风险 |
| [docs/board-guide.md](docs/board-guide.md) | 上板手册：制卡、启动、串口输出、排障 |
| [docs/board-reference.md](docs/board-reference.md) | ZCU102 官方规格速查（带来源） |
| [docs/history.md](docs/history.md) | 历史路线：M0/M1、llama.cpp、ReAct、Hummingbird、hls4ml、DPU |
| [docs/archive/llama-backend/](docs/archive/llama-backend/) | 已停止的 llama.cpp 路线：删除清单与归档文档 |
| [docs/cleanup-2026-11-27.md](docs/cleanup-2026-11-27.md) | 2026-11-27 整理记录（历史） |
