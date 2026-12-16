# 基于 FPGA 的高效大模型推理系统（ZCU102）

在 Xilinx ZCU102（Zynq UltraScale+ XCZU9EG：4×A53 + 4 GB PS DDR4 + 512 MB PL DDR4）
上跑大语言模型。当前路线是 **EdgeLLM 裸机**：PS 只做控制和数据搬运，PL 跑整网
数据流，不再经过 Linux / llama.cpp。

> 更新：2026-12-16 · 仓库：https://github.com/Zouksw/Efficient-LLM-inference-system-on-FPGA
> 当前：**LLaMA EdgeLLM 已修复并板级验证通过**——根因是 BD 里 datamover IP 地址
> 位宽 32 截断 40 位模型地址（logits 成 fp16 qNaN）；修复版探针（40 位 datamover，
> WNS +0.013 / WHS +0.010）上板输出通顺英文、`argmax=74af`、`decodeTk=29871`，
> 串口 `tps ≈ 4.64`（探针版粗口径）。40 位生产版比特流已重建（WNS +0.015 /
> WHS +0.010，`1DCCEFA6…`），生产 BOOT `F370EEAC…` 已写 `LLAMA300` 卡并上板验证
> （两轮通顺英文对话、生成约 4.1–4.2 tok/s 粗口径）。app 已加 `[timing]` 分项计时
> （encode/prefill/decode），首轮实测纯 decode **4.454 tok/s**（prefill 4.867 s）；
> 上下文上限 1024 token；修复了 RTL 64 深 `tokenIndex` 队列导致的 >64 prefill token 卡死（app 流控，BOOT `8A64A523…` 已写 `LLAMA300` 卡）；E1 15 轮完成（纯 decode 4.299–4.468 tok/s 中位 4.436，prefill 5.309–105.709 s）；E2 主结果 60 轮完成（60/60 有效，decode 中位 4.458 tok/s、范围 4.341–4.485，四类中位 4.369–4.472，long_summary TTFT 中位 58.78 s）；E3 300 MHz 稳定性通过（四类各 15 轮 CV ≤0.60%）。实验设计/记录/工具见 `docs/report/experiments/`。
> 本轮聚焦 LLaMA2-7B 部署；仓库已整理并推送至 GitHub `main`（2026-12-16，含 E1/E2/E3 结果与报告 LaTeX 版源码）。

## 现在在做什么

**主线：EdgeLLM LLaMA2-7B AWQ 4-bit 在 ZCU102 上的裸机部署**
（架构与构建见 [docs/edgellm-zcu102.md](docs/edgellm-zcu102.md)）

- **做法**：PS 侧的 `zcu102_sdk.c` 从 SD 卡读两份权重和 tokenizer，写 AXI-Lite
  控制寄存器启动 prefill/decode，轮询输出 token；PL 的 `DataPath_xN` 完成整网
  矩阵乘与注意力数据流。
- **为什么**：llama.cpp 路线里 PL 只能分到 decode GEMV，CPU 仍要搬约 3 GB
  权重/token，控制面和带宽双重受限；EdgeLLM 让 PL 接管整网，才可能把算力用满。
- **现在到哪**：LLaMA EdgeLLM 已在 ZCU102 上跑通——修复前 argmax 恒 0（`<unk>`），
  探针实测最终 tag-35 logits 是 fp16 qNaN（`7e00`），根因是 `AxiDatamover128b40`
  重建时漏设 `c_addr_width`、32 位地址截断了 `0x8_0000_0000` 起的模型高段。
  脚本已改为 40 位并加 xci 校验；修复版探针上板输出通顺英文
  （`[dbg logits c407 c38f 444d c107 argmax=74af]`、`decodeTk=29871`、`tps ≈ 4.64`）。
  40 位生产版比特流已重建完成（`1DCCEFA6…`，WNS +0.015 / WHS +0.010），生产
  BOOT `F370EEAC…` 已写 `LLAMA300` 卡并上板验证：两轮中文 prompt 均得到通顺
  英文回答并正常以 `</s>` 结束，生成速率约 4.10 / 4.23 tok/s（含 prompt 计数
  的串口 tps 为 4.49 / 4.39）。随后 app 加了 `[timing]` 分项计时
  （`encode_us` / `prefill_us` / `decode_us` / `decode_tps`）：首轮实测
  `encode 363 µs / prefill 4.867 s / decode 54.786 s / decode_steps 244 /
  decode_tps 4.454`；同时确认 `maxToken=1024` 上下文上限（超限后输出退化）。
  正式实验设计见 [docs/report/experiments/DESIGN.md](docs/report/experiments/DESIGN.md)；
  修复 >64 prefill token 队列溢出（app 流控）后 BOOT `8A64A523…` 已写 `LLAMA300` 卡，
  E1 15 轮完成（decode 4.299–4.468 tok/s、prefill 5.309–105.709 s）；E2 主结果 60 轮完成（decode 中位 4.458 tok/s，四类 4.369–4.472）；E3 300 MHz 稳定（四类各 15 轮 CV ≤0.60%）。
  详见 [PROGRESS.md](PROGRESS.md)。
- **部署优化要点**：
  - PS 裸机 + 4 GiB PS DDR 全留给权重/KV，不做 Linux/llama.cpp 的层间搬运；
  - 4×128-bit HP AXI @300 MHz，对齐 19.2 GB/s PS DDR4 峰值（ZCU102 实测带宽另测）；
  - AWQ W4A16 g128 权重按 512-bit 总线交错打包（dense 2,128 B/行，sparse 2,176 B/行），
    8 KiB page 对齐 + 4 路 DMA 去交织，保证连续大突发；
  - KV8 片上量化/反量化，scale-zero 每 16 token 打包写回，1024 ctx 仅 264 MiB；
  - 128-lane FP16 DOT + head-wise 融合 attention，把 RoPE/softmax/KV 量化/残差藏进
    稠密计算；隐状态全程留在片上；prefill 逐 token 复用 decode 流水（牺牲 prefill 速度换面积）。
- **最大限制**：LLaMA RTL/应用仍按 LLaMA2-7B（32 层、32 头、32000 vocab、无 GQA）
  硬编码；本轮只部署 LLaMA2-7B，不直接换权重。

## 目录地图

| 目录 | 里面是什么 |
|---|---|
| `edgellm/zcu102_app/` | 主线裸机应用：PS 程序、链接脚本、Vitis 构建脚本、BIF |
| `docs/` | 主线文档：EdgeLLM 架构、上板手册、官方规格、历史；`docs/archive/` 是旧线存档 |
| `scripts/` | Vivado/Tcl（EdgeLLM BD、FP IP）与三套 AMD 环境脚本 |
| `hls/` | 自研 HLS 算子：`gemv_k/`（v5 K-quant GEMV + tiled GEMM 原型）、`gemv/`（M1 v4 历史） |
| `chipdoctor/` | 本地 GGUF 模型（`models/`，不入库）与工具框架（`agent/`） |
| `react/` | ReAct 智能体端侧复现（独立并行线） |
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

完整文档地图、按角色阅读路径、文档重要度分级与归档说明见 [docs/README.md](docs/README.md)。**评级：★★★ 核心精读｜★★ 支撑/复现｜★ 背景参考**。

| 重要度 | 分类 | 文档 | 内容 |
|---|---|---|---|
| ★★★ | 入口 | [PROGRESS.md](PROGRESS.md) | 进度看板：里程碑、下一步、阻塞 |
| ★★★ | 入口 | [docs/README.md](docs/README.md) | 文档总地图与重要度分级：当前主线、报告、历史与归档 |
| ★★★ | 技术报告 | [docs/report/REPORT.md](docs/report/REPORT.md) | 技术论文主稿（v1.1，学术论文体例）：中英文摘要、引言、相关工作、系统设计与实现、实验与结果、讨论与结论、参考文献与附录 A–D |
| ★★★ | 主线 | [docs/edgellm-zcu102.md](docs/edgellm-zcu102.md) | 当前主线：EdgeLLM 架构、寄存器、内存/SD 布局、构建、风险 |
| ★★ | 报告入口 | [docs/report/README.md](docs/report/README.md) | 报告状态、阅读导航、结构导航、飞书稿与更新规则 |
| ★★ | 评测设计 | [docs/report/experiments/DESIGN.md](docs/report/experiments/DESIGN.md) | 指标口径、E1–E3 设计、prompt 集、CSV schema、判据 |
| ★★ | 上板 | [docs/board-guide.md](docs/board-guide.md) | 上板手册：制卡、启动、串口输出、排障 |
| ★★ | 规格 | [docs/board-reference.md](docs/board-reference.md) | ZCU102 官方规格速查（带来源） |
| ★★ | 记录 | [docs/zcu104-pspl-to-zcu102.md](docs/zcu104-pspl-to-zcu102.md) | ZCU104→ZCU102 适配与复位极性/40 位地址排障 |
| ★ | 历史 | [docs/history.md](docs/history.md) | 历史路线：M0/M1、llama.cpp、ReAct、Hummingbird、hls4ml、DPU |
| ★ | 归档 | [docs/archive/README.md](docs/archive/README.md) | 只读归档：旧详细文档、llama-backend 与历史审计 |
