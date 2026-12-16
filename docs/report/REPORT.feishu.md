> 飞书展示稿：由 `docs/report/REPORT.md` 生成；飞书不渲染 Mermaid，原 2 张图（系统架构、DataPath 数据流）已改写为对应表格。
## 摘要

在边缘 FPGA 上部署 7B 级大语言模型时，decode 阶段每生成一个 token 均需完整读取模型权重，系统性能主要受存储容量与有效带宽约束。本文面向 Xilinx ZCU102（XCZU9EG）平台，在无操作系统、4 GiB PS DDR4 的裸机环境中实现并评测了基于 EdgeLLM 整网数据流架构的 LLaMA2-7B AWQ W4A16 g128 + KV8 推理系统。系统由 PS 端的 SD 卡加载、分词、AXI-Lite 控制与串口输出，以及 PL 端 `DataPath_xN` 的权重解包、QKV/FFN 矩阵乘、注意力、RoPE、RMSNorm、Softmax、KV cache 管理与贪心采样构成。本文的主要工作包括：（1）完成 ZCU102 上的端到端系统实现与构建，定位并修复复位极性/合并逻辑错误以及 `AxiDatamover128b40` 的 32 位地址截断缺陷，使高 2 GiB 模型段被正确访问，修复后 logits 由 FP16 qNaN 恢复为有限值（`argmax=74af`、`decodeTk=29871`）；（2）基于 RTL 与打包器源码完成权重与存储布局的位级分析，阐明 AWQ dense 2,128 B/行、sparse 2,176 B/行、8 KiB 页四路 DMA 去交织、`AddressRemap`、KV8 量化及 32 位 scale-zero 打包机制，并给出全模型 4,024,909,824 B 布局与每 token 读流量模型 `W(n)=3,485,949,952+n×270,336 B`；（3）分析 `DataPath_xN` 的命令生成、DMA 分发、解包反量化、128-lane FP16 乘加树配合 FP32 scale/累加、head-wise 注意力与硬件贪心采样机制，并核对论文描述与当前 RTL 实现之间的对应关系；（4）实现 `[timing]` 分项计时与自动化评测流程，并针对 64 深度无背压 `tokenIndex` 队列溢出问题设计 PS 侧 prefill 写节流机制。实验结果表明：E1 上下文扫描（25–487 token）的纯 decode 吞吐为 4.299–4.468 tok/s（中位 4.436 tok/s），prefill 时间近似线性（约 217 ms/token，R²=0.99997）；E2 主结果（20 条 prompt ×3，60/60 有效）的纯 decode 吞吐中位为 4.458 tok/s（范围 4.341–4.485 tok/s），四类负载中位为 4.369–4.472 tok/s，长文摘要类（218–329 token）TTFT 中位为 58.78 s；E3 300 MHz 连续运行的四类各 15 轮测试中 decode 变异系数为 0.18–0.60%，未出现挂起或加载错误。按 `W(n)` 口径反推的有效带宽为 15.35–15.67 GB/s（中位 15.58 GB/s），与观测到的上下文相关吞吐衰减一致。290/280 MHz 降频运行与板级功耗尚未测试（`⬜`）。

**关键词**：FPGA；大语言模型推理；ZCU102；EdgeLLM；AWQ 权重量化；KV cache 量化；裸机系统；Roofline 模型；系统实现

## Abstract

Deploying 7B-scale large language models on edge FPGAs is primarily limited by memory capacity and effective bandwidth, because each autoregressive decode step must read the full model weights. This paper presents the implementation and evaluation of an EdgeLLM-style whole-network datapath system for LLaMA2-7B AWQ W4A16 g128 + KV8 inference on a Xilinx ZCU102 (XCZU9EG) board, operating in a bare-metal environment with 4 GiB PS DDR4 and no Linux. The processing system (PS) handles SD-card loading, tokenization, AXI-Lite control and UART output, while the programmable logic (PL) runs the single-core `DataPath_xN` datapath covering weight unpacking, QKV/FFN matrix multiplication, attention, RoPE, RMSNorm, softmax, KV-cache management and greedy sampling. We first implement the end-to-end build and resolve two critical defects: reset polarity/logic merging errors and the 32-bit address truncation in `AxiDatamover128b40`, which previously aliased the upper 2 GiB model segment and produced FP16 qNaN logits. We then provide a bit-level account of the weight and memory layout, including AWQ dense/sparse packing, 8 KiB page de-interleaving across four DMA channels, `AddressRemap`, KV8 quantization with 32-bit scale-zero packing, and the per-token traffic model `W(n)=3,485,949,952+n×270,336 B`. We further analyze the `DataPath_xN` microarchitecture and control protocol, and introduce a PS-side prefill throttling mechanism to eliminate the overflow of the 64-deep backpressure-free `tokenIndex` queues. Experimental results show that the pure decode throughput is 4.299–4.468 tok/s (median 4.436 tok/s) over 25–487-token contexts in E1, with near-linear prefill latency of about 217 ms/token (R²=0.99997), and 4.341–4.485 tok/s (median 4.458 tok/s) across 60 valid runs in E2; the four workload categories have medians of 4.369–4.472 tok/s, and long-summary prompts (218–329 tokens) achieve a median time-to-first-token of 58.78 s. The 300 MHz stability test (E3) shows decode coefficients of variation of 0.18–0.60% without hangs or load errors. The effective bandwidth inferred from `W(n)` is 15.35–15.67 GB/s (median 15.58 GB/s), consistent with the measured context-dependent throughput degradation. Down-clocked 290/280 MHz operation and board-level power consumption remain untested (⬜).

**Keywords**: FPGA; large language model inference; ZCU102; EdgeLLM; AWQ weight quantization; KV cache quantization; bare-metal system; roofline model; system implementation

*证据标注说明：为区分定量结论的来源，本文在相关陈述后标注 `[实测]`（本工作实验或产物核验）、`[文档]`（代码、厂商文档或运行日志）、`[论文]`（论文原文）、`[估算]`（基于公式或已知数据的推算）以及 `⬜`（尚未完成）。*

## 1 引言

### 1.1 研究背景与动机

自回归大语言模型在 decode 阶段逐 token 生成输出，每生成一个 token 均需从外部存储读取全部线性层权重及当前上下文对应的 KV cache。以 LLaMA2-7B 为例，即使权重被量化至 4-bit，单次 decode 仍需读取约 3.5 GB 权重，算术强度仅约 1–2 FLOP/byte，远低于现代计算设备的计算带宽比。因此，端侧 decode 的瓶颈在于存储容量与有效带宽，而非峰值算力。

Xilinx ZCU102（XCZU9EG）提供 4×Cortex-A53、4 GiB PS DDR4 与 512 MiB PL DDR4。其中 PL DDR 为 16-bit 接口、带宽约 4.8 GB/s，难以容纳 7B 模型 W4 权重；同时 ZU9EG 不含 URAM。上述约束决定了系统需将约 4 GB 的权重及 KV 预留空间置于 PS DDR4，由 PS 以裸机方式负责控制与分词，并由 PL 通过 4×128-bit HP 端口直接流式访问 DDR。

### 1.2 研究问题与研究目标

围绕上述约束，本文关注以下三个研究问题：

1. 在复用 `DataPath_xN` 整网数据流核心算法的前提下，如何在 ZCU102 上实现可靠的端到端裸机推理系统？
2. AWQ/KV8 权重打包与 `DataPath_xN` 微架构如何与 ZCU102 的 4 GiB 地址空间、40 位高地址访问以及 4 个 128-bit HP 端口相匹配？
3. 在 300 MHz、4×HP、PS-DDR-only 配置下，系统的带宽边界、正确性证据与实测吞吐如何相互印证？

本文的研究目标为：部署 LLaMA2-7B-chat AWQ W4A16 g128 + KV8 模型；权重全部存放于 PS DDR4；PS 不参与矩阵计算；构建链从 RTL/BD 到 `BOOT.bin` 可复现；支持 TTFT、decode 吞吐、带宽利用率、资源与时序测量。训练、多 batch、其他模型迁移以及缺乏实测依据的能效结论不属于本文研究范围。

### 1.3 主要贡献

本文的主要贡献如下：

- **系统实现与缺陷修复**：完成 ZCU102 的 BD、平台、BSP、ELF 与 `BOOT.bin` 构建；定位并修复复位极性/AND 合并错误与 DataMover 默认 32 位地址截断缺陷（高位模型别名导致 logits 全为 qNaN），并通过修复版探针与 40 位生产版完成板级验证。
- **权重与存储布局的位级分析**：核实 AWQ dense/sparse 布局、8 KiB 页四路去交织、按层 bank 切分、`AddressRemap` 边界、KV8 量化与 scale-zero 打包，给出全模型字节核算与每 token 流量模型，并纠正 KV8 量化除数应为 255。
- **微架构与运行时机制分析**：剖析 `DataPath_xN` 从命令/DMA、解包反量化、128-lane FP16 DOT/AXPY 到 FP32 scale/累加的精度分层，head-wise 注意力、RMSNorm/SiLU、硬件采样，以及 PS 寄存器协议、prefill 流控与 `[timing]` 分项计时方法。
- **可复现评测与稳定性验证**：构建 roofline 模型、实验矩阵与自动化解析工具，完成 E1 上下文扫描、E2 主结果（60 轮）与 E3 300 MHz 稳定性测试，并通过 `W(n)` 流量模型解释上下文相关的吞吐衰减；同时定位 64 深 `tokenIndex` 队列溢出问题并提出 PS 侧写节流方案。

### 1.4 论文组织结构

本文其余部分组织如下：第 2 节综述相关工作；第 3 节建立 decode 阶段的 roofline 模型并分析 ZCU102 平台约束；第 4 节介绍系统总体架构；第 5–8 节分别阐述权重表示与存储布局、`DataPath_xN` 微架构、PS 裸机运行时与控制协议、系统实现与构建过程；第 9–10 节给出实验方法、评测结果与性能分析；第 11–12 节讨论设计权衡、局限性与结论。

## 2 相关工作

### 2.1 端侧 LLM 的 FPGA 加速脉络

端侧 FPGA LLM 加速器按权重驻留位置分为片上存储受限型与外部 DDR 带宽型。文献[2]的 EdgeLLM 以权重驻留外部 DDR、裸机控制、head-wise 融合与 KV8 量化为核心，通过片上反量化与 FP32 累加缓解外部带宽瓶颈，其整网数据流架构是本文实现的直接基础。文献[3]的 Hummingbird 侧重 embedding 卸载与更长上下文支持；文献[4]的 LlamaF 讨论 LLaMA 系列在 FPGA 上的带宽受限特征。与这些工作不同，本文不提出新的矩阵阵列或量化算法，而聚焦在 ZCU102 上完成 EdgeLLM 整网数据流的工程实现、代码级机制核对、关键缺陷修复与系统化实测；RTL 与打包器基于 `llama-fpga`[1] 的 `DataPath_xN` 与 `model2bin.py`。

### 2.2 本文定位

**表 1**　相关工作关注点与本文定位。

| 工作 | 核心关注 | 本文关系 |
|---|---|---|
| EdgeLLM [2] | 外部 DDR 带宽型整网数据流、片上反量化、KV8、head-wise 融合 | 架构基础：采用其单核 `DataPath_xN` 数据流与 AWQ/KV8 格式 |
| Hummingbird [3] | embedding 卸载与长上下文支持 | 背景：不同设计侧重，仅作技术脉络 |
| LlamaF [4] | LLaMA 系列 FPGA 加速与带宽瓶颈 | 背景：说明外部带宽的主导性 |
| 本文系统 | ZCU102 裸机部署、4×HP/40 位寻址、缺陷修复、分项计时与上下文评测 | 聚焦自身实现机制与实测证据 |

## 3 问题建模与设计约束

### 3.1 Decode 阶段的 Roofline 模型

对于单流（batch size 为 1）的自回归 decode，每生成一个 token 的时间近似为：

```text
T_token ≈ max( W_bytes / B_eff , C_flops / P_eff )                     (1)
```

其中 `W_bytes` 为每 token 需从外部存储读取的权重与 KV 字节数，`B_eff` 为有效带宽，`C_flops` 为每 token 计算量，`P_eff` 为有效算力。对于 LLaMA2-7B W4，`W_bytes` 约为 3.3–3.8 GB，而算术强度仅约 1–2 FLOP/byte，第一项远大于第二项，故 decode 吞吐上限由 `B_eff / W_bytes` 决定。AWQ W4A16 g128 的有效位宽为：

```text
4 bit (weight) + 16/128 bit (scale) + 4/128 bit (zero)
= 4.15625 bit/weight
= 0.51953125 B/weight                                              (2)
```

依据本地 packed 文件逐项核算，decode 每 token 需读取的线性权重、final norm 与 lm_head 合计为 3,485,941,760 B（约 3.49 GB），另加 8 KiB 的 embedding 行与随上下文增长的 KV 读取；n-token 上下文的每 token 读流量为 `W(n)=3,485,949,952+n×270,336 B`（核算细节见 §5.5）。在 1024-token 上下文最坏情况下 `W(1024)≈3.76 GB`。后文的带宽利用率与上下文扩展分析均采用这一与本地打包文件逐字节一致的 `W(n)` 口径。

### 3.2 ZCU102 存储带宽约束

ZCU102 的 PS DDR4 为 64-bit 接口，表 2 给出两种工作频率口径及端口理论带宽。以 n=25 时的本地流量 W(25)=3.4927 GB/token 计，端口理论上限为：

```text
17.06 GB/s ÷ W(25) = 17.06 / 3.4927 ≈ 4.88 tok/s
19.20 GB/s ÷ W(25) = 19.20 / 3.4927 ≈ 5.50 tok/s              (3)
```

上述结果为端口理论吞吐上限；实际有效带宽需由实测吞吐与 `W(n)` 反推得到（§10.4）。ZCU102 的 4 GiB 容量可容纳 4.02 GB 模型布局与代码/BSS，但可用带宽受 64-bit PS DDR4 接口限制。

**表 2**　ZCU102 存储资源与带宽参数。

| 存储/端口口径 | 容量/带宽 | 说明 |
|---|---:|---|
| PS DDR4 2133 MT/s × 64-bit | 17.06 GB/s | 本工程静态配置 `[文档]` |
| PS DDR4 2400 MT/s × 64-bit | 19.2 GB/s | 1-rank SODIMM 现实上限 `[文档]` |
| 4×HP AXI @333 MHz × 128-bit | ~21.3 GB/s | 端口理论上限，高于 DDR `[文档]` |
| PL DDR4 16-bit | 512 MiB / 4.8 GB/s | 本设计不用于权重 `[文档]` |

### 3.3 目标平台规格

**表 3**　ZCU102 平台规格与启动接口（来源：`docs/board-reference.md` 与官方文档[7]）。

| 项目 | 规格 | 备注 |
|---|---|---|
| MPSoC | XCZU9EG-2FFVB1156E | 4×Cortex-A53 + 2×R5F + Mali-400 |
| PL 资源 | 274,080 LUT / 548,160 FF / 912 BRAM / 0 URAM / 2,520 DSP | DS891 |
| PS DDR4 | 4 GiB，64-bit，J1 SODIMM | 权重、KV、代码/BSS 所在 |
| PL DDR4 | 512 MiB，16-bit，4.8 GB/s | 本设计不用 |
| 启动卡 | J100，SD3.0，FAT32 单分区 | 根目录四件 |
| 启动拨码 | SW6[4:1] = `1110`（仅 1 号 ON） | 上电前设置 |
| 串口 | J83，CP2108 port0，115200 8N1 | 唯一控制台 |
| 电源 | J52，12 V | 开发板供电 |

上述平台特性共同决定了系统的设计约束：

1. **PS DDR4 独占**：PL DDR 容量仅为 7B W4 权重的约 12.5%，带宽约为 PS DDR 的 28%，且 ZU9EG 无 URAM 可补充容量；将热权重置于 PL DDR 会显著降低 decode 吞吐。因此，权重全部放入 PS DDR4，PL 通过 4 个 HP 端口直接读取；系统采用单核 `DataPath_xN` 结构，其 4 个 128-bit HP 端口直接对应 ZCU102 的 PS DDR4 读通路。
2. **裸机执行**：4 GiB 内存需优先留给约 3.75 GiB 的权重/KV 与 BSS（FSBL 需清零约 1.79 GiB `.bss`），不引入 Linux 与网络协议栈；控制面仅使用 UART 与 AXI-Lite 寄存器。
3. **存储带宽与端口并行**：decode 上限由 `B_eff / W(n)` 决定，要求 4 个 128-bit HP 端口同时工作，并将内部 512-bit 数据流拆分为 4 路 128-bit DMA 传输。
4. **时序余量约束**：300 MHz 下 WNS 仅为 +0.015 ns 量级；若板级运行不稳定，应优先测试 290/280 MHz 版本，而不采用超频方案。
5. **离线运行约束**：外部交互只能由主机侧代理经 `[timing]` 或串口完成，或使用预录数据；系统本身不提供网络栈与外部工具调用能力。

### 3.4 设计目标与范围

**表 4**　设计目标与范围。

| 类别 | 目标 | 验收口径/说明 |
|---|---|---|
| 模型 | LLaMA2-7B-chat AWQ W4A16 g128 + KV8 | 本地打包并经哈希与字节核算校验（§5） |
| 平台 | ZCU102，PS DDR4-only，不使用 PL DDR 放权重 | 高 2 GiB 放置 `llama0`，低 2 GiB 放置 `llama1` 与代码 |
| 控制 | PS 裸机，无 Linux/网络；UART 为唯一控制台 | FSBL/PMUFW/bitstream/ELF 组成 `BOOT.bin` |
| 加速 | PL 运行完整 `DataPath_xN`，PS 不参与矩阵计算 | PS 只负责加载、分词、写 token、轮询输出 |
| 可复现 | 从 RTL/BD 到 `BOOT.bin` 的命令、哈希与时序报告齐全 | 产物哈希与构建日志入附录 C |
| 可评测 | 支持 TTFT、decode tok/s、带宽利用率、资源/时序测量 | 未完成项统一记为 `⬜` |
| 范围外 | 训练/反向传播、多 batch、其他模型迁移、无测量依据的能效结论 | 不在本文研究范围内 |

## 4 系统架构

### 4.1 总体架构

图 1 给出 ZCU102 上 EdgeLLM 系统的总体架构。系统由 PS 侧裸机应用与 PL 侧 `DataPath_xN` 加速器组成，二者通过 AXI-Lite 控制通道和 4×128-bit HP 数据通道连接。PS 从 SD 卡加载模型和 tokenizer，将 prompt/生成 token 写入控制寄存器并轮询结果；PL 自主从 PS DDR4 读取权重与 KV cache，完成整网前向计算，最终把 greedy 采样得到的 token id 写回 AXI-Lite 寄存器。

| 路径 | 组件 | 说明 |
|---|---|---|
| SD 卡 J100 → PS | `BOOT.bin`、`llama0/1.bin`、`tkz.bin` | FAT32 单分区；PS 用 FATFS 读入 |
| PS 内部 | `zcu102_sdk.c`：FATFS / tokenizer / 控制循环 | 4×A53 裸机，无 Linux |
| PS ↔ PL | `M_AXI_HPM0_FPD` → `smartconnect_ctrl` → `DataPath_xN/S00_AXIL` | AXI-Lite，基址 `0x100_0000_0000` |
| PL ↔ PS DDR | `DataPath_xN` 4×128-bit HP → `smartconnect_hp0..3` | 权重 / KV / 激活走 HP0..3 |
| PS ↔ 主机 | J83 UART0，115200 8N1 | 打印 token / 状态 |
| PS DDR4 | 4 GiB：低 2 GiB + 高 2 GiB | 模型 / KV / 激活 |

*图 1：ZCU102 EdgeLLM 系统总体架构（PS 裸机控制 + PL 整网数据流）。*

### 4.2 PS 与 PL 的功能划分

系统把“控制/分词/串口”和“数值计算/权重搬运/采样”严格分离。PS 不接触 logits，也不参与任何矩阵乘法；PL 不读取 SD 卡、不做分词，也不处理网络协议。该划分使 PS 的 1.79 GiB `.bss` 与代码空间占据低 DDR 的一部分，而 PL 通过 HP 口直接读写权重与 KV 区域。

**表 5**　PS/PL 功能划分。

| 侧 | 负责 | 不负责 |
|---|---|---|
| PS（4×A53 裸机） | SD 卡 FATFS 读取、tokenizer 建表与编码/解码、写 token 到 AXI-Lite、轮询输出 token、UART 打印与计时 | 矩阵乘、attention、embedding 查表、读取 logits、网络 |
| PL（`DataPath_xN`） | 按 token id 取 embedding 行；QKV/FFN 矩阵乘、attention、RoPE、RMSNorm、Softmax、SiLU、KV cache、lm_head、greedy 采样 | 读 SD 卡、分词、网络、主机交互 |

### 4.3 地址空间与内存布局

**表 6**　ZCU102 地址空间与内存映射。

| 地址范围 | 用途 | 证据 |
|---|---|---|
| `0x0000_0000`–`0x7FFF_FFFF` | 低 2 GiB：向量、text/data、BSS（含 `region_0` 暂存数组）；`llama1.bin` 实际加载到 `0x36000`（`SECOND_BANK_BASE`），不是 `&region_0` 起始地址 | `lscript.ld:38-44`；`zcu102_sdk.c:72,91,196-203` `[实测]` |
| `0x8_0000_0000`–`0x8_7FFF_FFFF` | 高 2 GiB：`llama0.bin` 原始镜像（embedding + 第 0–15 层） | `zcu102_sdk.c:60`；`lscript.ld:44` |
| `0x100_0000_0000` + `0..0xFFFF` | EdgeLLM AXI-Lite：BD range 64 KiB；RTL 仅解码 `addr[9:0]`，有效寄存器窗口 1 KiB | `create_bd_edgellm_zcu102.tcl:213-217`；`AxiLiteCtrl.scala:35-37` |
| `0xFF5E00C0` | PL0 ref control（仅 `ENABLE_PL_CLK_TEST=1` 的调试构建改写，用于验证约 225 MHz） | `zcu102_sdk.c:54,57,174-189` |

链接脚本和运行时检查保证 `region_0` 覆盖 `0x36000` 起的 `llama1.bin` 目标区间；`llama0.bin` 必须整段落入高 2 GiB，因此 FSBL 必须保留 `PSU_DYNAMIC_DDR_CONFIG_EN=1`。应用在启动阶段遍历高 2 GiB 写入 64 个 64-bit 模式并读回，以确认高地址 DDR 可写。

### 4.4 AXI 互联、时钟与复位

- **控制通道**：`M_AXI_HPM0_FPD → smartconnect_ctrl → datapath_0/S00_AXIL`，基址 `0x100_0000_0000`。BD 的 AXI-Lite range 设为 64 KiB，RTL 只使用 `addr[9:0]`，因此有效寄存器窗口为 1 KiB。
- **权重数据通道**：`datapath_0/m_axi_hp_0_0..3 → smartconnect_hp0..3 → S_AXI_HP0..3_FPD`。每个 HP 口 128-bit；内部 512-bit 流由 4 个 `AxiDatamover128b40` 拆成 4×128-bit（40-bit 地址、burst=64、BTT 21-bit），4 个通道分别对应 HP0..3。
- **时钟**：PS `pl_clk0`（99.990005 MHz）经 `clk_wiz_0` 倍频到 299.970015 MHz；所有 PL AXI 口与 `DataPath_xN` core 共用同一时钟域。
- **复位**：`rst_axi_0` 由 `pl_resetn0` 驱动，复位 5 个 smartconnect；`proc_sys_reset_0` 的 `ext_reset_in = pl_resetn0 AND datapath_0/softReset`，只复位数据面。`DataPath_xN` 的 `resetOut = !resetDly`（空闲高、写 `0xC0` 时产生低脉冲），因此两个 `proc_sys_reset` 均配置为低有效（`C_EXT_RESET_HIGH=0`、`C_AUX_RESET_HIGH=0`），合并逻辑为 AND（缺陷与修复见 §8.2）。

证据：`scripts/create_bd_edgellm_zcu102.tcl:78-179`；`docs/zcu104-pspl-to-zcu102.md:120-149` `[实测]`。

### 4.5 启动链与 SD 卡布局

上电后的启动顺序为：

```text
BootROM → FSBL → PMUFW → bitstream → app ELF (EL3)
```

`BOOT.bin` 由 `bootgen` 按 BIF 生成，包含以下镜像：

```text
[bootloader, destination_cpu=a53-0] fsbl.elf
[pmufw_image] pmufw.elf
[destination_device=pl] edgellm_300mhz.bit
[destination_cpu=a53-0, exception_level=el-3] zcu102_edgellm_app.elf
```

SD 根目录包含四个文件（FAT32 单分区），其布局与校验和见表 7。需要说明的是，FSBL 会清零约 1.79 GiB `.bss`，因此 `Hello World` 前出现数十秒停顿属于正常现象，并非系统死机 `[文档]`（`docs/board-guide.md:44`）。

**表 7**　SD 卡根目录文件布局与校验和摘要。

| 文件 | 字节 | 哈希摘要 | 说明 |
|---|---:|---|---|
| `BOOT.bin` | 27,002,824 / 27,006,920 | clock-test `A56390D5…`；探针修复版 `4F825F4E…`；生产修复版 `F370EEAC…`；当前实验版 `8A64A523…` | 前三者 27,002,824 B；计时拆分+长 prompt+prefill 流控版 27,006,920 B 已写入 `LLAMA300` 开发板并通过 E1；本地 `sd/BOOT.bin` 仍是 225 MHz clock-test |
| `llama0.bin` | 2,109,472,768 | SHA256 `45BB125D…B5C2C093` | FP16 embedding + 第 0–15 层 |
| `llama1.bin` | 1,915,437,056 | SHA256 `7E947C15…AD294AFE` | 第 16–31 层 + final norm + lm_head |
| `tkz.bin` | 433,869 | SHA256 `50A52EF8…63ECE361` | llama2.c 风格词表 |

### 4.6 端到端推理流程

1. 上电后 BootROM 与 FSBL 读取 SD 卡中的 `BOOT.bin`，依次加载 PMUFW、PL 比特流和应用 ELF。
2. 应用初始化 UART 与 FATFS，打印地址与高 DDR 探针结果，然后通过 `testReg` 写读确认 AXI-Lite 可访问。
3. 将 `llama0.bin` 读入 `0x8_0000_0000`，将 `llama1.bin` 读入 `0x36000`；两者均读回求和做完整性检查。
4. 读取 `tkz.bin` 构建 tokenizer，按字符串排序词表以支持二分查找。
5. 每轮对话开始时写 `0xC0=1` 触发软复位，随后通过 `0x0C` 读回确认 AXI-Lite 存活；从 UART 读取 prompt，按 `[INST]…[/INST]` 模板编码后发送 prefill token。PS 每写一个 token 等待 `0x04[15:0]` tokenCnt 递增再写下一个，防止 RTL 64 深无背压 `tokenIndex` 队列溢出（§6.7、§7.5）。
6. 最后一个 prefill token 写完后轮询 `0x04[31]` 读取首个输出 token；随后每读到 token 就写回 `0x0009_0000|tok` 触发下一 token，并写 `0x80=1` 清除 sticky argMaxVld；遇到 EOS（token 2）或连续 20 个 `<unk>` 中止，每轮输出 `[timing]` 分项行（§7.6），经 UART 打印后进入下一轮（默认 `NUM_TURN=16`）。

## 5 权重表示、量化与存储布局

### 5.1 模型配置与混合精度策略

系统采用 LLaMA2-7B-chat[6] AWQ[5] 4-bit 权重包（`meta-llama/Llama-2-7b-chat-hf`），模型文件 `llama0.bin`/`llama1.bin` 由 `model2bin.py` 打包生成。表 8 汇总了模型结构与量化策略。该模型并非所有层均采用统一的量化方式：`mlp.down_proj` 在 AWQ 导出时被列入不转换列表，采用 min-max 伪量化并转置为稀疏 AXPY 行；`lm_head` 同样采用伪量化 dense 格式；embedding 保持 FP16 不量化。

**表 8**　LLaMA2-7B 模型配置与量化策略。

| 项目 | 值 | 证据 |
|---|---|---|
| 模型 | `meta-llama/Llama-2-7b-chat-hf` | `gen_bin.ipynb` cell 1 `[文档]` |
| 层数 / 头数 / head_dim | 32 / 32 / 128 | `LLaMA2_7B.scala:5` |
| hidden / FFN | 4096 / 11008 | 同上 |
| 词表 | 32000 | 同上 |
| 上下文长度 | 1024 token | `EdgeLLMInst.scala` 中 `maxToken=1024`；§10.1 实测 1024 回卷 |
| 主量化 | AutoAWQ `GEMV`，W4A16，g128，`zero_point=True`，`SCALE_UP=4` | `gen_bin.ipynb` cell 2–3 `[文档]` |
| `mlp.down_proj` | 不在 AWQ 转换列表；min-max 伪量化，转置成稀疏 AXPY 行 | `gen_bin.ipynb`；`model2bin.py:167-199,341-386,445-453` |
| `lm_head` | min-max 伪量化 dense，位于 `llama1.bin` 末尾 | `model2bin.py:487-513` |
| embedding | FP16，未量化（32000×4096），行内 4 路去交织 | `model2bin.py:487-513` |
| 格式总览 | Q/K/V/O/gate = AWQ W4 dense；`up_proj` = AWQ W4 sparse；`down_proj` = pseudo-quant sparse AXPY；`lm_head` = pseudo-quant dense | `model2bin.py:304-386,443-513` |

### 5.2 AWQ W4A16 g128 的权重打包

`python/model2bin.py` 的打包目标是让 PL 每个 512-bit beat 获得连续的权重与元数据，避免逐组读取 scale/zero 的小包。每个 128 权重 group 包含 4-bit weight、16-bit FP16 scale（离线乘 `SCALE_UP=4`）和 4-bit zero。AutoAWQ GEMV 权重按 `[out, in/8]` int32 存储，每 int32 的低 nibble 对应先出现的输入通道；`pack_uint4_array_fast()` 按下列规则打包（`model2bin.py:27-34,76-81`）：

```text
byte[k] = w[2k] | (w[2k+1] << 4)                                   (4)
```

#### 5.2.1 Dense 权重格式

`pack_weight_scale_zero_fast()` 用于 `q/k/v_proj`、`o_proj`、`gate_proj` 与 `lm_head`（`model2bin.py:105-130,238-301,423-484`）：

- 每次处理 4 个输出行：先写 4 行共 64 B zero（每行 16 B，即 32 个 4-bit zero），再依次写 4 组 `64 B scale + 2048 B weight`；
- 每 4 行大小为 `64 + 4 × (64 + 2048) = 8,512 B`，平均 **2,128 B/行**（16 B zero + 64 B scale + 2048 B weight）；
- 64 B scale 由 32 个 FP16 组成，对应 4096 个输入通道 / 128 group；
- 离线将 scale 乘 4，用于抵消 RTL 的 `Int4Int8FP16Conv` 在转换后执行的 `Fp16ScaleDown(...,2)` 除以 4（`convert/Int4Int8FP16Conv.scala:73`）；该乘法仅影响 FP16 动态范围，真正的 scale 乘法在引擎 FP32 域完成。

以 4096 输入通道的行为例：32 个 g128 组，每组 128 个 4-bit 权重占 64 B（恰好一个 512-bit beat），32 组共 2,048 B（32 beat）；32 个 FP16 scale 共 64 B（1 beat）；32 个 4-bit zero 共 16 B。4 行块实际按 `4×16 B zero → 4×(64 B scale → 2048 B weight)` 排列，因此平均每行 2,128 B；连续读入时可按 zero beat → scale beat → weight beat 的顺序送入分发器，无需逐组插入小包传输。

#### 5.2.2 Sparse 权重格式

`sparse_pack()` 用于 `up_proj` 的 AWQ 权重与 `down_proj` 的伪量化权重（`model2bin.py:141-156,304-386`）：

- 每行先写 128 B 元数据：每个 128 权重 group 对应一个 20-bit pack，
  `pack = (fp16_scale(×4) << 4) | zero4`，其中 bit[3:0] 为 4-bit zero，bit[19:4] 为 FP16 scale；
- 512-bit beat 最多容纳 `floor(512/20)=25` 个 pack；32 个 group 分 2 个 64 B little-endian beat：第 1 beat 装 25 个 pack，第 2 beat 装 7 个有效 pack、其余 18 槽补零，共 128 B 元数据（`model2bin.py:141-156`）；
- 后接 2048 B weight，因此每行 **2,176 B**；
- `down_proj` 不做 AWQ，导出时转置为“输入通道为行、输出通道按 128 分组”的布局，以匹配 sparse AXPY 数据流；这里的“sparse”是打包布局与 tag 分发格式，并非权重剪枝（§6.6）。

#### 5.2.3 8 KiB 页与四路 DMA 去交织

每个权重段按 `PAGE_SIZE=8192` 向上取整，末尾补零。对本设计的单核 4 路拆分配置（`bus_width=512`、`dma_split=4`），每页内的 512-bit 传输按 64 B beat 拆成 4 条 16 B 带并重排：

```text
[stripe0: 2048 B][stripe1: 2048 B][stripe2: 2048 B][stripe3: 2048 B]   (5)
```

设 8 KiB page 包含 128 个 64 B beat，`k` 为原 beat 序号、`s∈{0,1,2,3}` 为 stripe 序号；`model2bin.py:159-164` 的 `reshape([-1,4,16]).transpose([1,0,2])` 把原 beat `k` 的第 `s` 个 16 B 片段放到 `page_base + s×2048 + k×16`。于是 4 个 `AxiDatamover128b40` 各顺序读取一条连续 2 KiB 带，`SplitAxiDatamover` 在核内按 512-bit beat 重组 4 条带，既保持每路长突发，又避免 4 路通道争抢同一页内交错地址。

典型填充如下（`model2bin.py:159-164,202-220`）：

- 每个 Q/K/V head：272,384 B → 278,528 B（34 页，末页 2048 B 数据 + 6144 B 零）；
- `gate_proj`：23,425,024 B → 23,429,120 B；
- `lm_head`：68,096,000 B → 68,100,096 B。

`dma_split=[4,1]` 中的第二个 1 在 `num_core=1` 配置下未使用；旧函数 `pack_weight_scale_zero()`（`model2bin.py:55-73`）是死代码，实际路径调用 `_fast` 版本。

**表 9**　权重打包格式与对齐尺寸汇总。

| 类型 | 适用层 | 行/块粒度 | 元数据布局 | 尺寸 |
|---|---|---|---|---|
| Dense | Q/K/V/O/gate/lm_head | 4 行一块 | 4×16 B zero + 4×(64 B scale + 2048 B weight) | 8,512 B/4 行；平均 2,128 B/行 |
| Sparse | `up_proj`、`down_proj` | 每输出行 | 128 B（32×20-bit pack，分 2 个 beat） | 2,176 B/行 |
| Page | 所有线性权重段 | 8 KiB 页 | 页内 4 路 16 B 带重排 | 向上取整到 8,192 B |
| Embedding | 词表 embedding | 每 token 一行 | 无量化，行内 4 路去交织 | 8,192 B/行（4096×2 B） |

### 5.3 Bank 切分与地址重映射

`gen_bin.ipynb` 以 `LlamaModelFromAWQ(model.model, 128, 1, [4, 1], SCALE_UP=4)`（`num_core=1`、`dma_split=[4,1]`、`SCALE_UP=4`）生成权重包，按**层**将模型切分为两个文件，而非按张量并行切分（`model2bin.py:578-591`）：

```text
llama0.bin = embedding + layers 0..15
           = 262,144,000 + 16 × 115,458,048
           = 2,109,472,768 B = 0x7DBC0000                             (6)

llama1.bin = layers 16..31 + final norm + lm_head
           = 16 × 115,458,048 + 8,192 + 68,100,096
           = 1,915,437,056 B = 0x722B4000                             (7)

每层 = attn_norm 8,192
     + 32 × (Q 278,528 + K 278,528 + V 278,528 + KV 预留 270,336)
     + attnO 8,716,288 + mlp_norm 8,192
     + gate 23,429,120 + up 23,953,408 + down 23,953,408
     = 115,458,048 B = 0x6E1C000                                     (8)
```

其中 `Q/K/V` 每项是 32 个 head 合计后的字节数（每 head 278,528 B），`KV 预留` 为每 head 270,336 B × 32；embedding 为 32000×4096×2 = 262,144,000 B（`0x0FA00000`，未量化并带行内 4 路去交织）；final norm 为 8,192 B；lm_head 为 68,100,096 B。两文件合计 **4,024,909,824 B = 0xEFE74000**，包含每层 KV 预留（文件中为全零占位，运行时由 PL 填充）。权重中的 scale/zero 元数据与 KV 的 32-bit scale-zero pack 是两套独立格式，不可混用。

`DataPath_xN` 内的 `AddressRemap` 以逻辑偏移 `0x7DBC0000` 为界进行地址映射：

```text
addr <  0x7DBC0000 :  phys = 0x8_0000_0000 + addr                （高 DDR，llama0）
addr >= 0x7DBC0000 :  phys = 0x36000 + (addr - 0x7DBC0000)      （低 DDR，llama1）  (9)
```

例如 embedding 与第 0–15 层逻辑偏移 < `0x7DBC0000`，物理落在 `0x8_0000_0000` 起的高 2 GiB；第 16 层起点逻辑偏移 `0x7DBC0000` 映射到物理 `0x36000`，第 16–31 层、final norm 与 lm_head 顺序落在低 DDR。该映射同时作用于 MM2S 与 S2MM 通道（网表 `DataPath_xN.v:10715-10724` 的 `AddressRemap` 实例），并与 `zcu102_sdk.c` 的加载目标 `0x8_0000_0000` 和 `0x36000` 一致；PS 加载完模型后调用 `Xil_DCacheFlush()`，确保不经过 A53 D-cache 的 PL DMA 能看到 DDR 中的新数据（§7.1）。

**表 10**　模型文件与每层字节组成。

| 项 | 大小/公式 | 说明 |
|---|---:|---|
| `llama0.bin` | 2,109,472,768 B = `0x7DBC0000` | FP16 embedding（262,144,000 B）+ 16 层 |
| `llama1.bin` | 1,915,437,056 B = `0x722B4000` | 16 层 + final norm（8,192 B）+ lm_head（68,100,096 B） |
| 单层字节 | 115,458,048 B = `0x6E1C000` | 含 32 头 KV 预留 8,650,752 B |
| 两文件合计 | 4,024,909,824 B = `0xEFE74000` | 与 SHA256 校验文件一致 |

### 5.4 KV cache 与 KV8 量化

每层每头 KV cache 的容量与结构如下：

```text
K cache: headDim × maxToken = 128 × 1024 = 131,072 B
V cache: 128 × 1024 = 131,072 B
K/V scale-zero: 2 × (4 B × 1024) = 8,192 B（K、V 各 4,096 B）
每层每头合计: 131,072 + 131,072 + 8,192 = 270,336 B
全模型: 270,336 × 32 头 × 32 层 = 276,824,064 B = 264 MiB            (10)
```

KV8 量化的粒度为每个 token、每个 head 的 128 维 K 向量与 V 向量分别量化。具体过程为非对称仿射 int8 量化：

```text
scale = (max − min) / 255        （maxIntFP16Init=0x5bf8=255.0；GetScaleZero.scala:75）
zero  = round(−min / scale)      （clamp 到 [0, 255]）
q     = clamp(round(x / scale) + zero, 0, 255)                      (11)
```

（`quant/FindRange.scala:28-83`；`GetScaleZero.scala:29-75`；`LinearQuant.scala:30-49`。`0x5bf8` 的 FP16 值为 `1.9921875×2^7=255.0`，因此除数应为 255 而非 128；`GetScaleZero` 用 `fp16div12` 求 scale、用 `fp16toint9d4` 将 `−min/scale` 四舍五入后饱和到 8-bit，`LinearQuant` 再执行 `round(x/scale)+zero` 并 clamp 到 `[0,255]`。）

每个 K/V 向量的 scale-zero 对应一个 32-bit 打包字：`KvScaleZeroPacker` 先经 `Fp16ScaleUp(scale,2)` 将 FP16 scale 放大 4 倍，再拼接为 `[31:0] = {8'b0, zero8, fp16_scale×4}`（bits[31:24]=0、[23:16]=zero、[15:0]=放大后的 scale；`KvScaleZeroPacker.scala:32-60`）。512-bit 总线可容纳 16 个 pack，FIFO 攒满 16 个 token 后整包写回 DDR（`KvScaleZeroPacker.scala:62-107`）。对单个 token、单个 head，K/V 的 int8 数据各 128 B、scale-zero 各 4 B，因此每个上下文 token 的全模型 KV 读取量为 `(128+128+4+4) B × 32 头 × 32 层 = 270,336 B = 264 KiB`，n-token 上下文的 decode KV 流量为 `n × 270,336 B`（n=1024 时 264 MiB）。

- **写回/读取时序**：S2MM 每 token 写回 K/V int8 cache（每 head 128 B）；每 16 个 token 在 `s2mmTokenCntLow.andR` 时写回 K/V scale-zero（4 B/token，512-bit beat 装 16 token）；
- **片上 FIFO 旁路**：`token<16` 时 `noSzFromMem` 跳过外部 scale-zero 读取，改由片上 packer FIFO 提供；`token≥16` 才从 DDR 读回（`GenMemCmdLenAlign.scala:63-67,773-819`；`AxiBusDistributor.scala:354-460`）；
- KV8 使 KV cache 体积仅为 FP16 的一半，是 1024-token 上下文能够放入 4 GiB 的关键因素之一；
- 264 MiB 是最大上下文下的预留容量，并非每 token 全量读取：decode 仅读取当前前缀对应的 KV，短上下文时远小于该值；它也不是权重元数据中的 20-bit sparse pack。

**表 11**　KV8 量化与 scale-zero 打包参数。

| 参数 | 值/规则 | 来源/说明 |
|---|---|---|
| 量化对象 | 每 token、每 head、每 128 维 K/V 向量 | `FindRange.scala` / `LinearQuant.scala` |
| 量化公式 | `scale=(max−min)/255`，`zero=round(−min/scale)`，`q=clamp(round(x/scale)+zero,0,255)` | 非对称仿射 int8；`maxIntFP16Init=0x5bf8=255.0` |
| Pack 格式 | 32-bit：`{8'b零, zero8, fp16_scale×4}` | `KvScaleZeroPacker.scala` |
| 总线打包 | 16 个 pack / 512-bit beat | 16 token/次写回 |
| 每 token 写回 | K/V int8 cache：128 B/head | S2MM |
| 1024 ctx 预留总量 | 276,824,064 B（264 MiB） | 全模型 32 层×32 头 |

### 5.5 全模型字节核算与每 token 流量

**表 12**　全模型存储与每 token 读取字节核算。

| 项目 | 数值 | 说明 |
|---|---:|---|
| 线性权重有效位宽 | dense 4.15625 bit/weight；sparse 4.25 bit/weight | dense：4 + 16/128 + 4/128；sparse：2,176 B/行含 128 B beat 对齐（80 B 有效元数据 pad 到 128 B） |
| 每线性权重字节 | dense 0.51953125 B；sparse 0.53125 B | 分别对应 4.15625/8 与 4.25/8；仅在线性权重上成立 |
| embedding（FP16） | 262,144,000 B（6.51%） | 32000 × 4096 × 2 |
| 32 层 padded 权重（不含 KV） | 3,417,833,472 B（84.92%） | 32 × (115,458,048 − 8,650,752) |
| final norm + lm_head | 68,108,288 B（1.69%） | 8,192 + 68,100,096 |
| KV 预留（KV8，1024 ctx） | 276,824,064 B（6.88%） | 264 MiB |
| **两个模型文件合计** | **4,024,909,824 B = 0xEFE74000** | 与模型哈希清单一致 |
| 每 decode token 权重读取 | 3,485,941,760 B（约 3.49 GB） | padded 线性权重 + final norm + lm_head，不含 KV 与 embedding 行 |
| 每 token 附加读取 | embedding 行 8 KiB + KV 读取（最坏约 264 MiB） | 上下文 1024 时合计约 3.76 GB |

每 decode token 权重读取可复算为 `32 × (115,458,048 − 8,650,752) + 8,192 + 68,100,096 = 3,485,941,760 B`。若上下文长度为 n，KV 实际读取为 `n × 270,336 B`、embedding 行为 8,192 B，则每 token 外部读流量为 `W(n) = 3,485,949,952 + n × 270,336 B`；n=1024 时 W(1024)=3,762,774,016 B（约 3.76 GB）。该式是第 10.4 节解释 E1 上下文衰减的基础。

### 5.6 打包正确性验证

打包器的正确性通过三类证据交叉验证：

1. **字节级复算**：按 `GenMemCmdLenAlign` 的层长度公式复算得到 `denseLayer_len=0x6E1C000`，前半 `0x7DBC0000`、后半 `0x722B4000`，与 `llama0.bin`/`llama1.bin` 实际字节数逐字节相等 `[实测]`；
2. **哈希校验**：模型包 `llama0.bin`/`llama1.bin`/`tkz.bin` 已在主机侧与卡上核对 SHA256/MD5（见附录 C），板级 `LOAD0/1` 读回字节数与 `BANK0/1_SUM` 与主机一致；
3. **打包参数一致性**：权重包由 notebook 使用 `num_core=1`、`dma_split=[4,1]`、`SCALE_UP=4` 生成，与本设计采用的单核 4 路 DMA 参数一致 `[文档]`（`model2bin.py:578-591`；`sources.md`）。

## 6 `DataPath_xN` 微架构设计与分析

> 本节以本设计采用的 `DataPath_xN.v` 网表配置（`numOfCore=1`、`DMA_SPLIT=[4]`、`cmdAddrWidth=40`、4×128-bit HP）为准。`EdgeLLMInst.scala:11-17` 中对应参数为 `DMA_SPLIT=List(4)`、`cmdAddrWidth=List(40)`、`splitBaseAddr=List((0x800000000L, 0x36000))`、`numOfCore=1`、`sync=true`、`resetLowPolarity=true`。

### 6.1 顶层参数化与单核实例化

`DataPath_xN` 是一个参数化的多核外壳（`top/DataPath_xN.scala:10-140`）：

- 例化 `numOfCore` 个 `DataPath` 核；每核按 `DMA_SPLIT(i)` 选择单口 `m_axi` 或多口 `m_axi_hp`；
- 内部核 `resetActiveLevel = LOW`；`sync=true` 时各核共用 `S00_ACLK/S00_ARESETN`，不同步时才使用每核 `core_clk/core_rstn`；
- 多核通过 `c2c` 环完成 AllGather/AllReduce；token 流由 `tokenIndex` FIFO 分发到各核；
- `cmdSel` 仅在 `numOfCore==1 && DMA_SPLIT=1` 或 `numOfCore==4` 时接入核心，当前单核配置下无效（`DataPath_xN.scala:215-219`）。

本设计网表仅有一个计算核 `coreArea_0_core`（`DataPath_xN.v:337`），但具有 4 个 `m_axi_hp_0_0..3` 端口，每个端口为 128-bit 数据 + 40-bit 地址。内部 512-bit 数据流由 `SplitAxiDatamover` 拆成 4 个 `AxiDatamover128b40`（128-bit MM2S/S2MM、40-bit 地址、BTT 21-bit，`DataPath_xN.v:11202,11273,11344,11415`；`DataPath.scala:275-283`）。因此，**4 个 HP 口是同一计算核的 DMA 通道，并非 4 个计算核**；`numOfCore=1` 的性能上限由 4 路聚合带宽而非 4 核并行度决定，核内 512-bit 流拆成 4×128-bit 是与外部 HP 端口匹配的带宽路径。ZCU102 BD 将 4 个端口映射到 `S_AXI_HP0..3_FPD`（`scripts/create_bd_edgellm_zcu102.tcl:198-210`）。`DataPath_xN.v` 网表大小为 2,087,775 B（43,267 行），`AddressRemap` 实例同时作用于 MM2S 与 S2MM 通道（`DataPath_xN.v:1321,1331`）。

| 阶段 | 模块 | 作用 |
|---|---|---|
| 命令 | `GenMemCmdLenAlign` | 生成层 / 权重 / KV 的读命令 |
| 搬运 | `SplitAxiDatamover`（4×`AxiDatamover128b40`） | 从 4×HP 读权重 / 激活 |
| 分发/解包 | `AxiBusDistributor` + `BusInSubModNew` | tag 分发 / 解包 / 反量化 |
| 矩阵乘 | `MulAddSGNew` + `Fp32AccEngine` | 128-lane FP16 DOT/AXPY + FP32 累加 |
| 注意力 | `AttnSubMod` | RoPE / QK / Softmax / KV8 |
| 归一化/MLP | `NormSubModNew`（`RMSNormFp32`）/ MLP / 残差 | 层内后处理 |
| 采样 | `LmHead` + `GreedySampler` | argmax → token → AXI-Lite → PS |

*图 2：`DataPath_xN` 单核数据流与关键子模块（简化的单向视图；实际还包含 KV 回写、残差注入、head-wise 循环与多轮状态机）。*

### 6.2 命令生成与数据搬运

`GenMemCmdLenAlign`（取代旧版 `GenMemCmd`；`DataPath.scala:163-176`）依据 token tag（prefill/last/decode）与 head/layer 状态生成 MM2S/S2MM 命令：

- **层内顺序**：每层依次处理 attn LN scale、Q/K/V 权重与 KV cache、attnO、MLP LN scale、gate/up/down；最后一层后追加 final norm 与 lm_head；
- **embedding 读取**：输入 token 的 embedding 行地址由 `token * tokenIn + vocabTable_addr` 计算（`tokenIn=8192 B`），PL 自行 DMA 读取，PS 只写 token id（`GenMemCmdLenAlign.scala:127-138`）；
- **page 与分片**：权重段按 8 KiB 页拆分，每页含 4 条 2 KiB 连续 stripe（§5.2.3）；`SplitAxiDatamoverCmd` 将每条命令按 `splitLen=len/4`、`offsetBase*i` 分到 4 个 datamover，使每个通道顺序读自己的 stripe、核内再按 512-bit beat 重组；KV cache/scale-zero 使用 `offsetTable` 特殊分片（`model2bin.py:159-164,202-220`；`SplitAxiDatamoverCmd.scala:17-45`；`DataPath.scala:275-283`）；
- **地址重映射**：命令经侧路 `AddressRemap` 完成 `addr < 0x7DBC0000 → 0x8_0000_0000+addr`、`addr ≥ 0x7DBC0000 → 0x36000+(addr−0x7DBC0000)` 映射后进入 `AxiDatamover128b40`；
- **prefill 专用分支**：首个 token 与 `prefill & layerCntOvf` 条件走 `attnKV`（生成 `K_NO_ATTN`/`V_NO_ATTN` 数据）；`token<16` 时 `noSzFromMem` 跳过外部 KV scale-zero 读取，改用片上 packer FIFO；last-prefill tag 清除 prefill 标志并在最后一层产生首个 logits（`GenMemCmdLenAlign.scala:63-67,626-629,661-714`）。

证据：`GenMemCmdLenAlign.scala:594-624`（tag FIFO）；`GenAxiDataMoverCmd.scala`；`util/GenSplitAlignTransfer.scala:15-87`；`DataPath.scala:163-176,254-329`。

### 6.3 数据分发、解包与反量化

- **`AxiBusDistributor`** 按 6-bit `dest/tuser` 分流 dense 权重、sparse 权重、KV 与 LN scale，并把 dense 权重流拆成 zero beat、16-bit scale beat 和权重 beat（`AxiBusDistributor.scala:87-158,181-470,525-540`；`DenseCase.scala:20-58`）。
- **`BusInSubModNew`** 接收 512-bit 数据流并缓存激活；`kvHit` 选择 int8（KV）或 int4（权重）通路；embedding token 行走 `selExtTokenSqr` 旁路进入 `Serial2Parallel`，**不进行反量化**（`BusInSubModNew.scala:57-67,106-119`）。
- **`Int4Int8FP16Conv`** 没有 scale 输入：对每个 lane 依次执行 `q − zero`、9-bit signed fixed、转 FP16、再经 `Fp16ScaleDown(...,2)` **除以 4**；int8 KV 路径每两个 512-bit beat 拼出 128 个 int8 lane（`convert/Int4Int8FP16Conv.scala:14-19,31-73`）。该除以 4 用于补偿离线的 `SCALE_UP=4`，并非“激活按维度缩放”，该模块也不执行 scale 乘法。
- **scale 在引擎侧应用**：dense 的 16-bit scale 进入 `postScale`，V/sparse 的 scale 进入 `preScale`，在 `Fp32AccEngine` / `AddEngineNew` 的 FP32 域乘入（`AxiBusDistributor.scala:423-460,525-585`；`Fp32AccEngine.scala:29-66`）。因此离线 `×4` 与 RTL `/4` 的配合只调节 FP16 动态范围；真正的反量化乘加发生在 FP32 累加之前。

将 dense 路径按数值写开（`q` 为 4-bit 权重，`z` 为 4-bit zero，`s` 为离线 FP16 scale，存储值 `s'=4s`）：

```text
y   = Fp16ScaleDown(fp16_fixed(q − z), 2) = fp16((q − z) / 4)
out = fp32(y) × fp32(s') = ((q − z) × 4s) / 4 = (q − z) × s        (12)
```

其中 `fp16int9d4` 将 9-bit 有符号差值转换为 FP16，`Fp16ScaleDown(...,2)` 执行除以 4；`/4` 与离线 `×4` 在数值上抵消，但 `/4` 发生在 FP16 转换之后、`×4s` 发生在 `Fp32AccEngine` 的 FP32 乘法中，所以 scale 的真实乘法与跨 128-weight group 的累加都在 FP32 域完成。

### 6.4 DOT/AXPY 引擎与浮点精度分层

`MulAddSGNew` 是 128-lane FP16 点积/AXPY 引擎（`top/MulAddSGNew.scala:39-133`）：

- `parallelBit = 16 × 128 = 2048`，即 128 个 FP16 lane；按 `sgSplit=4` 拆成 4 个 32-lane `MulAddEngineNew`（`MulEngine` + `AddEngineNew`）；
- **dot 模式**：`MulEngine` 先将激活拍存入分布式 RAM，32 lane 使用 `fp16mul6` 做乘加，`AddEngineNew` 用 `fp16add6` 加法树归约成每个 bank 1 个 FP16 部分和；
- **跨 bank / 跨 group 精度**：4 个 bank 的 FP16 部分和进入 `Fp32AccEngine`，经 FP16→FP32 平衡加法树求和后乘 **FP32 `postScale`**，再用 `fp32acc22` 做 **FP32 累加**（跨 128 权重 group），最后 `fp32toFp16` 输出（`core/Fp32AccEngine.scala:29-66`；`core/AddEngineNew.scala:101-150,188-258`）。主 GEMV 链**不使用 `fp16acc16`**；该 IP 只出现在 `QKMul` 与 `SerialSafeSoftmax`（`DataPath_xN.v:25207,25440`）。据此可明确各计算阶段的精度职责：128-lane 内乘加/加法树在 FP16 域（`fp16mul6`/`fp16add6`，AXPY 为 `fp16mul7s`），scale 乘法与跨 32 组累加在 FP32 域，`fp32toFp16` 是最终回舍入点；
- **AXPY 模式**：使用 `fp16mul7s` 块乘加，并可通过 `enResAdd` 注入残差（MLP down 路径）。`Config` 只有 dot 与 AXPY（full/partial AXPY）两类算术配置；**dense/sparse 属于权重打包与总线 tag 分发路径，并不是独立的稀疏计算引擎模式**（`AddEngineNew.scala:29-43,76-79,327-330`；`AxiBusDistributor.scala:95-129`）；
- AWQ 每 128 权重 group 的 scale 恰好对应一个 512-bit beat 的 `postScale`，在 FP32 域乘入后再跨组累加，最后才转换回 FP16。

本设计综合使用 304 DSP（12.06%），与 128-lane FP16 乘加树及 FP32 累加/控制逻辑的资源需求一致 `[实测]`（`edgellm_utilization.rpt`）。

### 6.5 注意力流水与 Head-wise 融合

本设计按 head 做细粒度融合，而不是先完成全部 Q/K/V 投影后再做 attention：

1. 对单个 head 依次执行：W_Q 投影 → W_K 投影（DOT 逐元素输出，Q/K 生成时**立即**做 RoPE）→ 当前 Q·K（local QK）→ Q 与历史 K cache 的 DOT（QK cache）→ W_V 投影 → 用 softmax 概率对历史 V cache 加权求和；
2. RoPE、QK、softmax、K/V 量化与 scale/zero FIFO 写回被隐藏在后续稠密 DOT 之后：W_K 之后启动的 softmax 在 W_V 与加权求和之前已有足够处理时间；
3. K/V 在生成时于片上完成 KV8 量化后写回外部存储；所有 head 完成后拼接做 W_O；
4. post-attention RMSNorm 不在 W_O 产出时合并完成：本设计 `DataPath_xN.v` 网表中**不存在** `SquareSum` / `RMSLayerNorm` 实例，实际由 `NormSubModNew → RMSNormFp32` 在后续流式完成（见 §6.6）；
5. prefill 没有独立矩阵阵列，仍逐 token 复用 decode 流水（包含 §6.2 的 first-token/attnKV/noSzFromMem 分支），这是长 prompt 初始化较慢的主要来源。

其 RTL 实现细节包括：

- `AttnSubMod` 组合了 `SerialRoPE`、`QKMul`、`SerialSafeSoftmax`、`QuantWrapper` 与 `KvScaleZeroPacker`（`top/AttnSubMod.scala:48-175`）。
- `SerialRoPE`：`headDim=128`、`ropePoint=16384`；频率 ROM 与索引生成使用 FP32，旋转乘加使用 FP16（`fp16mul6`/`fp16add8`）（`rope/SerialRoPE.scala:48-101`；`rope/InvFreqRom.scala:14-20`）。
- `sqrtHeadDim=0x2da8` 实际表示 **1/√128 ≈ 0.08839**（不是 √128）；`VecOutSubMod` 的 `ropeOut` 缩放（`ATTN_Q_ROTATE` 路径）与 `QKMul` 的 `qIn` 缩放均使用 `0x2da8`（`LLaMA2_7B.scala:14`；`VecOutSubMod.scala:95-106`；`QKMul.scala:43-48`）。
- `SerialSafeSoftmax` 为 **FP16 三遍实现**：max 扫描（初值 `-inf=0xfc00`）→ 减 max 后 exp 求和（输入低于 −16 时截断到 `0xcc00`）→ 除以 sum；`seqLen=status.token`，FIFO 深度 `maxSeqLen=1024`（`attn/SerialSafeSoftmax.scala:24-25,50-113,143-170`；`AttnSubMod.scala:162-168`）。
- `QKMul` 使用 `fp16acc16` 对 128 维 Q/K 点积累加并输出 1 个 scalar；QK cache 的 engine `dotOut` 经 64 拍延迟与 local QK 对齐后进入 softmax（`attn/QKMul.scala:78-107`；`AttnSubMod.scala:148-168`）。

### 6.6 RMSNorm、MLP、残差与 KV 打包

- **RMSNorm 为 FP32 实现**：`NormSubModNew` 例化 `RMSNormFp32`，流程为 FP16→FP32、平方和 `fp32acc22`、`Fp32ScaleDown(log2(dim)=12)` 求均值、`fp32rsqrt32` 求 rsqrt、输入 LN scale（FP16→FP32）乘归一化因子、最后转回 FP16（`norm/RMSNormFp32.scala:30-125`；`NormSubModNew.scala:70-82`）。`DataPath_xN.v` 网表中不存在 `SquareSum`、`RMSLayerNorm`、`ReduceFilter` 实例；单核路径不使用 `NormBuffer`，仅多核路径走 `AllGatherSubModNew` + `c2c/AllReduce`（`DataPath.scala:503-513,614-615`；`NormBuffer.scala:8-102`）。
- **SiLU 与 MLP**：`SiluFp32` 执行 FP16→FP32、`exp(−x)`（`fp32exp20`）、`1+exp`（`fp32add11`）、`x/(1+exp)`（`fp32div28`）再转回 FP16（`mlp/SiluFp32.scala:31-46`）；`UGMul` 将 SiLU(gate) 与 up 相乘，其内部 `URAM16x16384Fifo` 标注 `ram_style="ultra"`。ZU9EG 没有 URAM，综合时映射为 BRAM/分布式 RAM（资源表 URAM=0），这是设计在 ZU9EG 上需要注意的隐式资源风险（`util/URAM16x16384Fifo.scala:15-16`；`UGMul.scala:46,142`）。
- **predictor/sparse MLP 在当前配置下关闭**：当 `sparseSupportCond` 为 false 时，`GenCfg.mlpSparse` 被禁用，`StateGen.enPredictor` 与 `DataPath.enFatRelu` 清零（`GenMemCmdLenAlign.scala:197-207`；`GenCfg.scala:99-117`；`StateGen.scala:53-54`；`DataPath.scala:723-732`）。但 `up_proj`/`down_proj` 的权重仍采用第 5.2 节的 20-bit sparse **数据布局**；这是打包格式，不是权重剪枝。
- **残差**：`ResidualBuffer` 用 `LargeBankFifo` 存储 32×2048-bit 并行字（4096 个 FP16）；attn 残差由 `SerialResAdd` 通过 `fp16add6` 完成；MLP down 残差在 `AddEngineNew` 的 AXPY 路径经 `enResAdd` 注入（`residual/ResidualBuffer.scala:17-19,74-88`；`SerialResAdd.scala:35-52`；`AddEngineNew.scala:327-330`）。
- **KV8 量化**：每个 token、每 head、每 128 维向量独立量化，公式与 pack 见第 5.4 节；K/V 的 scale-zero 为 32-bit `{8'b0, zero8, fp16_scale×4}`（bits[31:24]=0、[23:16]=zero、[15:0]=scale×4），16 个 token 拼成 512-bit beat；K/V int8 每 token 写回，scale-zero 每 16 token 写回（`KvScaleZeroPacker.scala:32-60,62-107,260-288`；`GenMemCmdLenAlign.scala:773-819`）。前 16 token 的 scale-zero 不走 DDR，而由片上 packer FIFO 提供；`token≥16` 后才从 DRAM 读回（`AxiBusDistributor.scala:354-460`）。

### 6.7 硬件贪心采样与层调度

`GreedySampler` 是完全由硬件实现的 argmax（`mlp/GreedySampler.scala:25-82`；`DataPath.scala:680-681,718-719`）：

- 只接收 tag 为 `LOGITS_PROJ_OUT=35` 的 FP16 logits 流；
- 当前最大值初值为 `-inf=0xfc00`，仅当严格满足 `max < logit` 时更新（相等时保留较小 index）；
- 遍历 `vocabSize=32000` 个 logits，`cntOvf` 下一拍输出 valid；
- 输出 16-bit argmax（实际有效 15 bit）与单拍 valid；`endOfDecode` 硬连 0，EOS 由 PS 判断 token==2。

`StateGen`/`GenCfg` 负责层状态推进与协议语义：

- **prefill**：RTL 对 `0x00` 写入不按 `tokenCnt` 反压，`AxiLiteCtrl` 每写触发一拍无背压 `tokenIndex` Flow；`DataPath` 内 `tokenIndexFifo`（64 深，`DataPath.scala:204`）以及 `StateGen.scala:60/122`、`GenCfg.scala:198`、`KvScaleZeroPacker.scala:76/171`、`VecOutBuf.scala:113/264` 的 64 深队列每个 token pass（约 212 ms）才弹出。连续写入 >64 个 prefill token 会静默丢令牌并挂起（2026-12-15 n=127 复现）；当前 PS 每写一个 token 等待 `reg04[15:0]` tokenCnt 递增，属于 PS 侧流控而非 RTL 修复（§7.5）。最后一个 token 用 `0x0005_0000` 标记；last-prefill 清除 prefill 标志后，最后一个 token 的最后一层产生首个 logits（`StateGen.scala:95-115,117-205`；`GenMemCmdLenAlign.scala:626-629`）；
- **decode**：每生成一个 token 后写 `0x0009_0000|tok` 触发下一个 token；读取 `0x04` 后写 `0x80=1`，该操作**只清除 `argMaxVldLock`/`argMaxIndexLock`**，并非启动 strobe；
- **状态寄存器**：`0x04[15:0]` 为 2 拍延迟的 `StateGen.status.token`（10-bit token 位置/计数，1024 回绕，不是 token id）；`0x04[31]` 为 sticky `argMaxVldLock`，必须写 `0x80=1` 清除；`0x04[30:16]` 为 15-bit argmax index（`AxiLiteCtrl.scala:83-110`）；
- **软复位**：`0xC0=1` 经约 4 周期自清脉冲和 64 周期延迟后产生 active-low `softReset`（`resetOut=!resetDly`），由外部 `proc_sys_reset_0` 复位数据面逻辑与计数器；**不会擦除 DRAM 中的 KV cache**，有效范围由 token/seqLen 屏蔽；
- 层计数 `0x20` 可读（0..31 回绕）。

关键 tensor tag 与 param tag 完整列表见附录 A；两套编号不可混用，修改模型结构时必须同步更新两张映射表。

### 6.8 资源占用与时序结果

**表 13**　生产版 40 位构建的资源利用率（`build/llama2-7b/vivado/edgellm_rst_bd/edgellm_utilization.rpt`，2026-12-15 `[实测]`）。

| 资源 | 用量 | 占比 |
|---|---:|---:|
| CLB LUT | 86,517 | 31.57% |
| LUT as Logic | 69,344 | 25.30% |
| LUT as Memory | 17,173 | 11.93% |
| CLB Registers | 123,691 | 22.56% |
| CARRY8 | 4,109 | 11.99% |
| Block RAM Tile | 112.5 | 12.34% |
| RAMB36 / FIFO | 103 | 11.29% |
| RAMB18 | 19 | 1.04% |
| DSP48E2 | 304 | 12.06% |
| URAM | 0 | ZU9EG 无 URAM |
| MMCM | 1 | 25.00% |

**表 14**　关键构建版本的时序结果（routed timing summary，`[实测]`）。

| 构建 | Datamover 地址位宽 | WNS (ns) | WHS (ns) | WPWS (ns) | 失败端点 | 结论 |
|---|---:|---:|---:|---:|---:|---|
| 2026-12-15 生产版（40 位） | 40 | **+0.015** | **+0.010** | +0.167 | 0 / 432,026 | `All user specified timing constraints are met.` |
| 2026-12-14 修复版探针（40 位） | 40 | +0.013 | +0.010 | — | — | `All user specified timing constraints are met.` |
| 2026-12-11 生产版（历史） | 32 | +0.014 | +0.009 | +0.167 | 0 / 430,318 | 已弃用并归档 |
| 2026-12-14 修复前探针（历史） | 32 | +0.020 | +0.004 | — | — | 已归档 |

300 MHz 下建立/保持时间余量极小（WNS +0.015 ns、WHS +0.010 ns）。若板级运行出现不稳定或挂起，应优先重出 290/280 MHz 比特流进行验证，而不采用超频或放宽约束的做法。构建日志 `vivado.log` 记录 `EDGELLM_WNS=0.015`、`EDGELLM_RESULT=OK`、`DRC finished with 0 Errors`，退出时间为 2026-12-15 16:48:35 `[实测]`。

### 6.9 关键设计机制的实现核对

**表 15**　关键设计机制在本设计中的实现与证据。

| 机制 | RTL/软件证据 | 本设计实现与验证 |
|---|---|---|
| 裸机独占 4 GiB DDR | `zcu102_sdk.c:117-149`；无 OS | `llama0/1` 组成 4.02 GB 级布局，FSBL 清零约 1.79 GiB BSS |
| 4×128-bit HP @300 MHz 对齐 DDR 带宽 | 4×`AxiDatamover128b40`，40-bit 地址（`AxiDatamover128b40.xci:15-45`） | ZCU102 使用 HP0..3 + `clk_wiz_0` 299.970 MHz；DDR 带宽口径 17.06–19.2 GB/s |
| AWQ W4A16 g128 总线对齐打包 | `model2bin.py:105-156`；dense 2,128 B/行、sparse 2,176 B/行；8 KiB page 去交织 | 权重包与打包公式、文件字节数逐字节核对（§5.6） |
| KV8 片上量化 + 16-token sz 打包 | `FindRange`/`GetScaleZero`/`LinearQuant`；`KvScaleZeroPacker` 32-bit pack，16 token/512-bit | 264 MiB 预留；前 16 token 的 sz 走片上 FIFO，`token<16` 读路径特殊 |
| head-wise 融合 attention，隐藏杂项 | `AttnSubMod` + `VecOutSubMod` | predictor/sparse MLP 在当前配置关闭，prefill 有专用分支 |
| 128-lane FP16 DOT + FP32 累加/scale | `MulAddSGNew`/`Fp32AccEngine`/`fp32acc22`；`fp16mul6`/`fp16add6`/`fp16mul7s` | 综合 304 DSP；`fp16acc16` 只用于 QKMul/Softmax，不在 GEMV 主链 |
| FP16 embedding 全表 + PL 按 token 取行 | `GenMemCmdLenAlign.scala:127-138`；`BusInSubModNew` token 旁路 | 262 MB 位于高 DDR 起始；PS 不读 embedding |
| 硬件 greedy sampler，logits 不出 PL | `GreedySampler.scala:25-82`；`AxiLiteCtrl.scala:83-110` | 15-bit argmax 经 `0x04` sticky 读出，`0x80` 清除 |
| prefill 复用 decode 流水 | PS 每 token 等待 tokenCnt 递增后写入；`StateGen`/`GenMemCmdLenAlign` 分支 | 长 prompt 线性耗时 ~212–217 ms/token（§10.4） |

## 7 PS 裸机运行时设计与控制协议

### 7.1 初始化与启动流程

`main()` 的执行顺序如下（`zcu102_sdk.c:169-435`）：

1. 调用 `init_platform()` 初始化平台与 UART；
2. 可选降频实验：仅当 `ENABLE_PL_CLK_TEST=1`（默认 0）时，改写 `PL0_REF_CTRL` 将 PL0 参考时钟从 100 MHz 调到 75 MHz（`clk_wiz_0` 输出随之降至约 225 MHz），用于判断是否由 300 MHz 时序导致挂起；默认路径保持 300 MHz；
3. 检查 `region_0` 是否覆盖 `0x36000..0x36000+second_bank`；
4. 打印 `Hello World`、地址映射与高 DDR 探针结果；
5. 向 `0x0C` 写 77 并读回，确认 AXI-Lite 可访问；
6. 挂载 FATFS，读取 `llama0.bin` 到高 DDR 并读回求和；
7. 读取 `llama1.bin` 到 `0x36000` 并读回求和；
8. 调用 `Xil_DCacheFlush()`；
9. 读取 `tkz.bin` 构建 tokenizer 并对词表排序；
10. 进入 16 轮 prompt/decode 循环。

### 7.2 内存布局与链接脚本

**表 16**　内存段与链接布局。

| 段 | 位置 | 说明 |
|---|---|---|
| `.text`/`.data` | 低 DDR 起始 | 代码、常量与 BSP |
| `.bss` + `region_0` | 低 DDR，覆盖 `0x36000` 起的 netlist bank | `region_0[second_bank+0x2000]`；运行时检查确认覆盖 |
| heap / stack | 低 DDR，`.bss` 之后 | `_HEAP_SIZE=0x2000`、`_STACK_SIZE=0x2000` |
| `llama0.bin` | `0x8_0000_0000` | 高 2 GiB，运行时通过 `f_read` 加载 |
| AXI-Lite | `0x100_0000_0000` | Device 映射，non-cacheable |

低 DDR 的 `.bss` 约 1.79 GiB（ELF bss 1,916,590,768 B），其中 `region_0` 被放大到覆盖 `0x36000..0x36000+second_bank`，因此 FSBL 清零 `.bss` 会顺带清零 `llama1` 的目标区间，也造成 `Hello World` 前数十秒停顿。模型由 PS 通过 FATFS 读入后执行 `Xil_DCacheFlush()`：PL 的 DMA 不经过 A53 D-cache，必须先把 PS 写入 DDR 的权重数据刷到内存可见。链接脚本见 `lscript.ld:38-47`；BSP 的 `translation_table.S` 将 `0x1000000000` 映射为 Device 属性 `[文档]`（`docs/zcu104-pspl-to-zcu102.md:77-88`）。

### 7.3 Tokenizer 与分词流程

- `tkz.bin` 采用 llama2.c 风格词表：文件头为 `int32 max_token_length`（实测 27），随后是 32000 条 `float32 score + int32 len + len 字节字符串`（字符串无 `\0`，由 C 代码读入后补齐）。头部 256,004 B + 字符串 177,865 B = **433,869 B**（`zcu102_sdk.c:512-540`）；
- token 0 为 `<unk>`，1 为 `\n<s>\n`，2 为 `\n</s>\n`，3..258 为单字节回退 token `<0x00>…`；`build_tokenizer()` 将整个文件读入 `vocab_space`，`sort_vocab()` 按字符串排序，`str_lookup()` 二分查找；
- `encode()` 为 llama2.c 风格 BPE：BOS=1，非空输入添加 dummy prefix `" "`，逐 UTF-8 codepoint 查表，未命中回退为 `byte+3`，再按 `vocab_scores` 贪心合并最高分相邻 pair 直至无法合并；`decode()` 将 `<0xXX>` 转回单字节并处理 BOS 后的前导空格（`zcu102_sdk.c:577-680`）；
- `VOCAB_SIZE=32000`，与 LLaMA2-7B 词表一致。

### 7.4 寄存器接口与语义

**表 17**　EdgeLLM AXI-Lite 寄存器接口（`AxiLiteCtrl.scala:50-130`；综合网表 `DataPath_xN.v:2343-2392`；本地 docs/edgellm-zcu102.md）。

| 偏移 | 访问 | 位域 | 含义 |
|---|---|---|---|
| `0x00` | W | bits 15..0 | token id |
| `0x00` | W | bit 16 | token valid |
| `0x00` | W | bit 17 | prefill token |
| `0x00` | W | bit 18 | last prefill token |
| `0x00` | W | bit 19 | decode token |
| `0x04` | R | bits 15..0 | tokenCnt（延迟后的 `status_tokenCnt`，非通用“已输出 token 数”） |
| `0x04` | R | bits 30..16 | argmax index（15-bit legacy） |
| `0x04` | R | bit 31 | argmax valid（sticky） |
| `0x08` | R | bit 0 | prefill active |
| `0x0C` | RW | 31..0 | testReg（写 77 读回验证） |
| `0x10` | W/R | 15..0 / 31..0 | W：`destTokenCnt`（timer 比较）；R：`timer` |
| `0x20` | R | bits 7..0 | layer count（0..31 回绕） |
| `0x24` | W | bits 1..0 | `cmdSel`（供其它分支使用；LLaMA2 单核配置固定无效） |
| `0x28–0x38` | R | 31..0 | 本地调试探针扩展：前 4 个 tag-35 logits 与 sampled argmax |
| `0x44` | R | 31..0 | `magicNum=0x4d`（77） |
| `0x80` | W | bit 0 | `argMaxVldClr`（只清 `argMaxVldLock/argMaxIndexLock`，不启动 decode） |
| `0xC0` | W | bit 0 | `softReset`（低有效脉冲，经 `proc_sys_reset_0` 复位数据面） |

写 `0x00` 时 bit16（`tokenVld`）形成一拍 `tokenIndex` Flow，bit17/18/19 经优先级编码成 `tuser` tag（0=prefill、1=last prefill、2=decode），与 16-bit token id 一起进入 PL 的状态/分发队列（`AxiLiteCtrl.scala:50-54,130-138`）；因此 bit16 必须与对应的 tag 位同时写入。SDK 的典型写序列如下：

```c
Xil_Out32(BASE+0x00, 0x00030000 + tok);  // prefill token
Xil_Out32(BASE+0x00, 0x00050000 + tok);  // last prefill token
Xil_Out32(BASE+0x00, 0x00090000 + tok);  // decode token (starts next token)
Xil_Out32(BASE+0x80, 1);                 // clear latched argMaxVld/argMaxIndex
```

### 7.5 Prefill 与 decode 控制循环

- **prefill 写节流**：对 prompt 每个 token 写 `0x00`（非最后 `0x0003_0000|tok`，最后 `0x0005_0000|tok`），写前记录 `before = reg04 & 0xffff`，写后轮询直到 `reg04[15:0]` tokenCnt 变化（自旋上限 `2×10^8`，超时打印 `[warn] prefill token i timeout`）。依据：RTL `tokenIndex` 为无背压 Flow，核内多个 64 深队列每完成一个 token pass 才弹出（§6.7）；不加节流地连续写入时，>64 prompt token 会溢出（2026-12-15 n=127 挂起复现）。节流后同一时刻最多 1 个 token 在途，E1 的 127/235/487 token prompt 全部通过；等待发生在写 token 阶段，其硬件处理时间计入 `prefill_us`；
- **首个输出**：最后一个 prefill token 写入后，PS 轮询 `0x04[31]` 直到置位，取 `(reg>>16)&0x7fff` 作为首个 token；该时间点记 `tFirst`，用于拆分 `prefill_us`/`decode_us`；
- **decode 循环**：把当前 token 写回 `0x00`（`0x0009_0000|tok`）触发下一 token，写 `0x80=1` 清 `argMaxVldLock/argMaxIndexLock`，再轮询 `0x04[31]`；
- **终止条件**：token==2（EOS）或连续 20 个 `<unk>`（token 0）主动中止；每轮结束打印 `Elapsed PS ... tps ... total token ...` 与 `[timing]` 行（§7.6）。

### 7.6 测量口径与计时仪器化

本文在 `zcu102_sdk.c` 中实现了分项计时：在 `i == 0` 的首个生成 token 就绪处记录 `tFirst`（`currTk` bit31 首次置位，位于 `[dbg]` 打印之前），并在结束时输出：

```text
[timing] encode_us=363 prefill_us=4867148 decode_us=54786275 prompt_tokens=23 gen_tokens=245 decode_steps=244 prefill_tps=4.726 decode_tps=4.454
```

- `encode_us`：tokenizer（`encode()`）耗时，单列；
- `prefill_us`：从开始写 prompt token 到首 token 就绪（AXI-Lite 写 token 为 µs 级，≈ 表 23 的 TTFT）；
- `decode_us`：首 token 到结束（`Elapsed PS = prefill_us + decode_us` 已在板级核对一致）；
- `gen_tokens = total token − prompt_tokens`（含 EOS），`decode_steps = gen_tokens − 1`；
- `prefill_tps = prompt_tokens / prefill_us`，`decode_tps = decode_steps / decode_us`（纯 decode）。

计时口径上，`tCur` 在 `encode()` 后、写第一个 prompt token 前取，`tFirst` 在 `currTk` bit31 首次置位且 debug 打印之前取，`tEnd` 在 decode 结束后取；因此 `prefill_us + decode_us` 与 `Elapsed PS` 一致（首测 4,867,148 + 54,786,275 = 59,653,423 µs），`encode_us` 单列。`gen_tokens = total token − prompt_tokens` 包含 EOS，`decode_steps = gen_tokens − 1` 是因为首个 token 由 prefill 末尾产生、后续每个 decode 步产生一个 token；`decode_us` 仍包含 UART 打印（约 1–3 ms/token <2%），解释结果时需保留该误差边界。

为支持 E1/E2 的长 prompt 输入，本文将 `MAX_PROMPT_LEN` 从 64 字符提高至 2048 字符（`rendered_prompt[4096]`、`prompt_tokens[4096]`），比特流保持不变。对应的 ELF 与 BOOT 版本演进为：计时拆分首版 ELF `840E9D4B…` / BOOT `31B7E2B8…`；扩大 prompt 缓冲后的 ELF `CBCA4822…` / BOOT `302C6699…`；加入 prefill 流控后的 ELF `D1B12617…` / BOOT `8A64A523…`（27,006,920 B，已部署至 `LLAMA300` 开发板，四件 MD5 均匹配，并通过 E1 15 轮复测）。§10.1 首测日志取自 `31B7E2B8…` 版本。

**表 18**　整轮粗粒度口径与分项计时口径对比。

| 项目 | 早期整轮计时版 | 分项计时版 |
|---|---|---|
| 计时区间 | `tCur` 在 encode 之后、prefill 之前取；`tEnd` 在 decode 之后取；`tUsed` 覆盖 prefill+decode，不含 encode | `encode_us` / `prefill_us` / `decode_us` 三项分开打印；`tUsed` 保留作对比 |
| token 计数 | `token_cnt` 在 prefill 循环中自增，包含 prompt token | `prompt_tokens` 与 `gen_tokens` 分开；`decode_steps = gen_tokens − 1` |
| 串口影响 | 循环内包含 `decode()`/`safe_printf()` 的 UART 打印时间 | 仍在 decode 循环内（115200 baud，约 1–3 ms/token，相对 ~224 ms/token <2%），报告时注明 |
| 整轮粗粒度吞吐 | `tps ≈ 4.64`（探针）/ 4.49、4.39（生产版串口 tps） | 保留 `Elapsed PS … tps … total token` 行以便对照，不作为正式结论 |
| 输出方式 | 每 token 打印与调试日志 | 每轮输出 `[timing]` 行；主机用 `tools/parse_timing_log.py` 解析为 CSV；`tools/tkz_tokenize.py` 离线校准 prompt token 数（已与 4 条板级日志完全一致） |
| 已知约束 | — | `maxToken = 1024`（prompt+生成）；超出会 KV 回卷（见 10.1 Turn 1）；`MAX_DECODE_LEN = 1000` 未改 |

正式实验设计（prompt 集、E1–E3 流程、CSV schema、回填位置）见 `docs/report/experiments/DESIGN.md`；已有实测记录见 `docs/report/experiments/E-2026-12-15-timing-split.md`。

## 8 系统实现与构建

### 8.1 工具链与工程组织

**表 19**　构建工具链与环境。

| 用途 | 工具/版本 | 路径 |
|---|---|---|
| Vivado / HLS / 综合实现 | Vivado 2026.1 | `E:\Vivado\2026.1` |
| 裸机平台/BSP/应用与 bootgen | Vitis Unified 2026.1.1 | `G:\BaiduNetdiskDownload\2026.1.1` |
| 主机脚本 | `uv` + Python | `C:\Users\86187\.local\bin\uv.exe` |

两套 AMD 工具树不可混用：Vivado 树不含 `aarch64-none-elf-gcc`，裸机应用必须使用 Vitis Unified 环境（`scripts\vitis_app_env.bat`）。Vitis 工作区默认与平台共用 `edgellm/zcu102_app/ws`；应用构建需独占工作区，残留的 Java 进程或 `ws\_ide\.wsdata\.lock` 会导致 workspace in use。主机内存约 13.7 GB，单次实现峰值约 5.5 GB，构建期间不应并行启动第二个 Vivado 任务。

### 8.2 BD 构建与关键缺陷修复

`scripts/create_bd_edgellm_zcu102.tcl` 的构建内容如下：

- 目标器件 `xczu9eg-ffvb1156-2-e`，board part `xilinx.com:zcu102:part0:3.4`；
- 引入 `DataPath_xN.v` 网表；
- 重建 `AxiDatamover128b40` 与全部浮点 IP（原 `.xci` 锁定在 `xck26/2022.2`，与 XCZU9EG 及 Vivado 2026.1 不兼容，无法直接复用）；
- 实例化 PS `zynq_ultra_ps_e:3.5`，启用 `M_AXI_HPM0_FPD` 与 `S_AXI_HP0..3_FPD`；
- `clk_wiz_0` 将 99.990005 MHz 的 `pl_clk0` 倍频到 300 MHz；
- 两个 `proc_sys_reset` 均配置为低有效，合并逻辑 `util_vector_logic_0` 为 AND；
- AXI-Lite 基址 `0x1000000000`，BD range 64 KiB（RTL 仅解码 1 KiB 窗口）；
- 两个 BD 脚本（`create_bd_edgellm_zcu102.tcl` 与 `create_bd_edgellm_debug.tcl`）均设置 `CONFIG.c_addr_width {40}`，并在生成后校验 `.xci` 中 `C_M_AXI_MM2S_ADDR_WIDTH`/`C_M_AXI_S2MM_ADDR_WIDTH` 的生成值为 40。

#### 8.2.1 复位极性与合并逻辑缺陷及修复

2026-12-08 首次板级运行时，串口输出至 `High DDR probe OK` 后，首次 AXI-Lite 写操作发生挂起。经排查，问题源于两处 BD 配置错误（`docs/zcu104-pspl-to-zcu102.md:120-222`）：

1. `proc_sys_reset` 的 `C_EXT_RESET_HIGH` 默认为 1（高有效），而 `DataPath_xN` RTL 中 `softReset = !resetDly`（空闲高、写 `0xC0` 时产生低脉冲），`pl_resetn0` 空闲也为 1；接到高有效复位输入端等效于将数据面永久置于复位状态；
2. 合并 `pl_resetn0` 与 `softReset` 的 `util_vector_logic` 被写成 OR，而本设计 RTL 要求 AND；OR 逻辑会使软复位脉冲失效。

修复后两个 `proc_sys_reset` 均为 `C_EXT_RESET_HIGH=0`、`C_AUX_RESET_HIGH=0`，`util_vector_logic_0` 为 AND；修正结果通过生成后的 `.xci` 值确认（`value_src=propagated`），而不可仅凭 `[BD 41-737] read-only` 之类的 BD 警告判断。

#### 8.2.2 DataMover 地址位宽截断缺陷及修复

2026-12-14 修复前，系统能够正常加载模型、完成 32 层执行，但每个 token 的 argmax 恒为 0，输出 20 个 `<unk>` 后中止。调试探针读出的 tag-35 logits 为 `7e00 7e00 7e00 7e00`，即 fp16 qNaN。

根因是 BD 重建 `AxiDatamover128b40` 时未显式指定 `CONFIG.c_addr_width`，IP 5.1 默认使用 32 位地址，生成的 `.xci` 中 `C_M_AXI_MM2S_ADDR_WIDTH` 与 `C_M_AXI_S2MM_ADDR_WIDTH` 均为 32。然而网表与模型布局均按 40 位地址设计：`m_axi_mm2s_araddr[39:0]` 为 40 位，命令地址段位于 `[71:32]`，第一段模型（embedding + 前 16 层，2,109,472,768 B）位于 `0x8_0000_0000`。32 位地址将 `[39:32]` 截断后，高 2 GiB 访问全部按低 32 位别名回低 2 GiB。例如逻辑偏移使映射后物理地址为 `0x8_0FA00000`（embedding 行）时，40 位地址的 bits[39:32]=`0x08`、bits[31:0]=`0x0FA00000`；32 位 DataMover 丢弃高 8 位后实际访问低 DDR 的 `0x0FA00000`，读到的是 `.bss`/代码/`llama1` 等无关字节，而高地址的模型权重未被读取；这些字节按 FP16 解释后产生大量 NaN，最终 logits 全为 NaN。该解释同时符合以下现象：

- PS 侧加载与校验全部通过（`LOAD0/1` 读满、`BANK0/1_SUM` 与主机一致）—— PS 侧寻址没有问题；
- `maxLayer=31`，32 层全部执行 —— 流水本身仍在运行，只是数据错误；
- 降频到约 225 MHz 后 argmax 仍为 0 —— 根因不是 300 MHz 时序；
- 修复版 `.xci` 的 `c_addr_width` 生成值校验为 40/40。

修复方案是在两个 BD 脚本中设置 `CONFIG.c_addr_width {40}` 并校验生成的 `.xci`。修复版探针（2026-12-14 22:49 生成）于 2026-12-15 在 `LLAMA300` 开发板级输出通顺英文，`argmax=74af`、`decodeTk=29871`（第 10 节）。随后 40 位生产版于 2026-12-15 16:48 重建完成。

### 8.3 综合、实现与时序收敛

构建流程包含 35 个 OOC 综合模块与顶层综合/实现。生产版（2026-12-15 16:48）的构建日志记录如下：

- `EDGELLM_RESULT=OK`；
- DRC `finished with 0 Errors`；
- xci 生成值 `C_M_AXI_MM2S/S2MM_ADDR_WIDTH=40/40`；
- routed timing：WNS **+0.015 ns**、WHS **+0.010 ns**、WPWS +0.167 ns，失败端点 0，`All user specified timing constraints are met.`；
- 资源利用率见表 13。

修复版探针（2026-12-14）时序为 WNS +0.013 / WHS +0.010；历史 12-11 生产版（32 位 datamover）为 WNS +0.014 / WHS +0.009，已归档至 `edgellm_rst_bd/archive_20261214_pre_fix/`。相关报告路径：`build/llama2-7b/vivado/edgellm_rst_bd/proj_edgellm/edgellm_zcu102.runs/impl_1/edgellm_bd_wrapper_timing_summary_routed.rpt`、`edgellm_utilization.rpt` 与 `vivado.log`。

### 8.4 Vitis 平台、BSP 与应用 ELF

```bat
call F:\FPGA\scripts\vitis_app_env.bat
vitis -s F:\FPGA\edgellm\zcu102_app\scripts\create_platform.py
vitis -s F:\FPGA\edgellm\zcu102_app\scripts\create_app.py
```

- 平台 `zcu102_edgellm` 来自 `build/export/edgellm_bd.xsa`（1,081,664 B）；含比特流的 routed XSA 为 `build/export/edgellm_300mhz.xsa`（4,641,969 B，MD5 `4B3E2BF49B4FF7AF45ECF5AB67AECAE5`）；
- UART0 作为 stdout/stdin；`xilffs.fs_interface=SD`；
- 探针基线 ELF 为 674,280 B（18:03 重编，默认 300 MHz），MD5 `39F52C36D49AFEF7E894D2EBB8DBE6E3`，text 192,544 B / data 3,408 B / bss 1,916,590,768 B，包含 `0x28–0x38` 探针读取代码；当前实验 ELF 为 678,880 B，MD5 `D1B126177FC6ADB8A5FF78FF370BD7F4`（加入 `[timing]`、`MAX_PROMPT_LEN=2048` 与 prefill 流控）。

### 8.5 `BOOT.bin` 组装与可复现性

`BOOT.bin` 由 `bootgen` 按 BIF 组装，FSBL/PMUFW 默认取自同一平台导出件，确保与 EdgeLLM XSA 同源：

```powershell
pwsh -File F:\FPGA\edgellm\zcu102_app\scripts\make_boot_bin.ps1 `
  -Elf F:\FPGA\edgellm\zcu102_app\ws\zcu102_edgellm_app\build\zcu102_edgellm_app.elf `
  -Bit F:\FPGA\build\export\edgellm_300mhz.bit
```

构建过程中涉及多种 `BOOT.bin` 版本，分别用于调试、正确性验证与性能实验：

- **clock-test 镜像**（`edgellm/zcu102_app/sd/BOOT.bin`）：27,002,824 B，MD5 `A56390D57282B342F07AF7D6F7B4A8A7`，17:14 生成，PL 约 225 MHz，不用于正式测试；
- **修复版探针 BOOT**（`build/llama2-7b/baremetal/out_dbg/BOOT.bin`）：27,002,824 B，MD5 `4F825F4E2E4531035315A5520EADBC5F`，与探针 ELF 同源，仅比特流为 40 位修复版；已于 2026-12-15 在 `LLAMA300` 开发板完成板级验证；
- **40 位生产版 BOOT**（历史生产包，已由后续实验版替换）：27,002,824 B，MD5 `F370EEAC49A95C679B40F077692F96EC`，16:49 组装，使用探针基线 ELF `39F52C36…` 与生产版 40 位比特流 `1DCCEFA6…`；已于 2026-12-15 写入 `LLAMA300` 开发板并完成两轮板级验证（通顺英文、正常 `</s>`，按生成 token 折算约 4.10/4.23 tok/s，整轮粗粒度口径）`[实测]`。
- **实验 BOOT**（`edgellm/zcu102_app/out/BOOT.bin` 当前内容）：27,006,920 B，MD5 `8A64A523B75E9BDC0F209BCE2DCF95AD`，使用同源 40 位比特流 `1DCCEFA6…` 与实验 ELF `D1B12617…`（`[timing]` 分项计时 + `MAX_PROMPT_LEN=2048` + prefill 写节流）；已于 2026-12-15 写入 `LLAMA300` 开发板并完成 E1 15 轮复测（15/15 有效、`eos=1`）。生产正确性基线仍由 `F370EEAC…` 两轮对话与分项计时首测共同覆盖；E1（15 轮）与 E2（60 轮）主结果均在该实验 BOOT 上完成（全部有效、`eos=1`）。

BOOT 组装的可重复性已经过验证：使用探针 bit 重新组装可精确复现 `4F825F4E…`，使用生产 bit 可精确复现 `F370EEAC…`，说明组装结果可重复，且差异仅来自比特流段（修复前探针 BOOT 为 `242DD8E9…`）。

**表 20**　构建产物与校验和摘要（2026-12-15）。

| 产物 | 字节 | MD5 | 状态 |
|---|---:|---|---|
| 生产版 40 位 bit `build/export/edgellm_300mhz.bit` | 26,510,998 | `1DCCEFA65092BE4E8746F5E0302423EE` | 2026-12-15 16:44 生产构建 |
| 生产版 40 位 XSA `build/export/edgellm_300mhz.xsa` | 4,641,969 | `4B3E2BF49B4FF7AF45ECF5AB67AECAE5` | 2026-12-15 16:48 |
| 生产版 40 位 BOOT `edgellm/zcu102_app/out/BOOT.bin` | 27,002,824 | `F370EEAC49A95C679B40F077692F96EC` | 已写入 `LLAMA300` 开发板并完成板级验证（Turn 0/1 通顺英文） |
| 修复版探针 bit（`edgellm_dbg_bd`） | 26,510,998 | `5FDAEA4AEBB7A26DEA6408CECF8B2F17` | 已板级验证 |
| 修复版探针 XSA | 4,611,810 | `004F762A593EB241A7E842D98F994D92` | — |
| 修复版探针 BOOT（`out_dbg/BOOT.bin`） | 27,002,824 | `4F825F4E2E4531035315A5520EADBC5F` | 2026-12-15 板级验证通过 |
| 本地 clock-test BOOT（`sd/BOOT.bin`） | 27,002,824 | `A56390D57282B342F07AF7D6F7B4A8A7` | 225 MHz 调试镜像，勿用于正式测试 |
| 探针基线 ELF | 674,280 | `39F52C36D49AFEF7E894D2EBB8DBE6E3` | 18:03 重编，默认 300 MHz |
| 当前实验 ELF | 678,880 | `D1B126177FC6ADB8A5FF78FF370BD7F4` | `[timing]` + `MAX_PROMPT_LEN=2048` + prefill 流控 |
| 当前实验 BOOT | 27,006,920 | `8A64A523B75E9BDC0F209BCE2DCF95AD` | 同上 ELF + 40 位 bit `1DCCEFA6…`；已写入 `LLAMA300` 开发板，E1 15/15 与 E2 60/60 通过 |
| 历史 12-11 生产版 bit | 26,510,998 | `36F244B5E6D07EE92FD407B133AC5473` | 32 位地址，已弃用并归档 |

### 8.6 构建复现流程

```powershell
# 1) BD + 比特流（约 2.5 h）
call E:\Vivado\2026.1\Vivado\settings64.bat
vivado -mode batch -source scripts\create_bd_edgellm_zcu102.tcl `
  -tclargs F:/FPGA/build/llama2-7b/vivado/edgellm_rst_bd bit

# 2) 平台/BSP/ELF
call G:\BaiduNetdiskDownload\2026.1.1\Vitis\settings64.bat
vitis -s edgellm\zcu102_app\scripts\create_platform.py
vitis -s edgellm\zcu102_app\scripts\create_app.py

# 3) BOOT.bin
pwsh -File edgellm\zcu102_app\scripts\make_boot_bin.ps1 `
  -Elf edgellm\zcu102_app\ws\zcu102_edgellm_app\build\zcu102_edgellm_app.elf `
  -Bit build\export\edgellm_300mhz.bit
```

构建复现的前置条件包括：`build/tmp/repos/llama-fpga` 位于 commit `bdd9020`；`build/export/edgellm_300mhz.bit` 存在；Vitis 工作区未被残留进程或锁文件占用。复现完成后需重新核对 bit/XSA/BOOT 的 MD5 是否与表 20 一致。

## 9 实验方法与评测设计

### 9.1 研究问题

**表 21**　研究问题与验证结果。

| 编号 | 研究问题 | 预期/验证目标 | 验证结果 |
|---|---|---|---|
| RQ1 | ZCU102 上 LLaMA2-7B AWQ 4-bit 的纯 decode 吞吐是多少？ | 吞吐应处于带宽模型预期的量级（n=25 端口理论上限约 4.88–5.50 tok/s `[估算]`） | E1 15 轮 **4.299–4.468 tok/s**（中位 4.436）；E2 主结果 60 轮 **4.341–4.485 tok/s**（中位 4.458，四类中位 4.369–4.472），均 100% 有效 `[实测]` |
| RQ2 | 实测吞吐与 roofline 模型的差距如何？ | 有效带宽利用率应达到端口带宽的约 80% 以上 | E1/E2 按 `W(n)` 局部流量口径反推有效带宽 **15.35–15.67 GB/s**（中位 15.58；约为 17.06/19.2 GB/s 的 90–92%/80–82%，§10.4，`[估算]`） |
| RQ3 | 300 MHz 连续运行的稳定性与系统边界如何？ | 四类各连续 15 轮无挂起、无 LOAD 错误；量化上下文与长 prompt 边界 | E3 300 MHz 四类各连续 15 轮 CV 0.18–0.60%、无挂起 `[实测]`；1024 token 上下文与长 prompt prefill 成本已量化；290/280 MHz 与功耗 `⬜` |

### 9.2 分析参照与评测口径

**表 22**　性能分析参照。

| 编号 | 定义 | 作用 | 说明 |
|---|---|---|---|
| R0 | 解析 roofline：本地 packed 流量 `W(n)` 与 DDR 端口带宽 | 为吞吐上限与有效带宽解释提供基准 | 计算值，非实测 |
| R1 | E1 上下文扩展自洽检验（表 28b） | 用 `W(n)` 与有效带宽预测各档吞吐，并与实测对照 | 以 n=25 实测为基准，`[估算]` |
| R2 | E2 类别与输出长度分布 | 分析长文摘要、代码等负载对 TTFT 与 decode 的影响 | 同一模型、量化与 prompt 集，非跨方案对比 |
| B2 | ZCU102 A53 CPU 小模型参考（llama.cpp `b1-f5027fb`，2025-05-29 历史日志） | 提供同板 CPU 端小模型的量级参照，不参与严格加速比计算 | Qwen2.5/Qwen3 0.5B–4B GGUF（Q4_K_M/Q5_K_M/Q8_0）：prefill 1.1–8.5 t/s、decode 0.9–5.2 t/s；模型/量化不同、单次短 prompt，见 §10.4 表 28e |

本文不进行跨平台性能排名或加速比计算；主要结论均来自相同模型、相同比特流与相同测量口径下的 E1/E2/E3 实验。外部数据仅用于解析模型与误差边界，不作为本文结论依据。另附 2025-05-29 用户历史日志记录的同板 A53 CPU 小模型参考（表 22 B2，§10.4 表 28e），其模型/量化不同且为单次短 prompt，无重复测量，仅作同板 CPU 量级参照，未纳入严格加速比计算。

### 9.3 指标定义

**表 23**　评测指标定义。

| 指标 | 定义 |
|---|---|
| TTFT | 自开始写入 prompt token 至首个输出 token 就绪（`0x04[31]` 置位）的时间；PS 端近似为 `encode_us + prefill_us` |
| Decode tok/s | `decode_steps / decode_us`，其中 `decode_steps = gen_tokens − 1`，不含 prompt 与 encode；UART 打印仍在区间内（<2%） |
| 端到端延迟 | 自接收到 prompt 至编码、prefill、decode 与输出打印完成的墙钟时间 |
| 带宽利用率 | 每 token 读取字节数 × decode tok/s ÷ 有效带宽 |
| 资源/时序 | LUT/FF/BRAM/DSP/URAM、WNS/WHS、Fmax |
| 功耗 | 板级功率计或 PMBus 测量；本文未测，记为 `⬜` |

### 9.4 实验设计

**表 24**　实验设计矩阵。

| 组别 | 变量 | 负载 | 测量内容 | 产出 |
|---|---|---|---|---|
| E1 | 上下文 25/55/127/235/487 token | 每档 3 次，自然 EOS | prefill_us、decode_tps、带宽核算 | 吞吐–上下文曲线（已完成） |
| E2 | 20 条固定 prompt × 3 次（4 类各 5 条） | 短问答/长文摘要/代码/推理 | 端到端 P50/P95、decode_tps、`[timing]` 全字段 | 主结果表 `results_e2.csv`（已完成，60/60） |
| E3 | 300 MHz 连续运行（290/280 MHz 待重建比特流） | 300 MHz 按 E2 四类各连续 15 轮；290/280 `⬜` | decode_tps 漂移、错误/挂起 | 300 MHz 完成（CV ≤0.60%）；290/280 `⬜` |

### 9.5 测量流程

1. 固定并记录比特流/`BOOT.bin` MD5、SW6 位置、开发板版本、室温与散热条件；
2. 每组重复 3 次并保留原始日志，报告中位数与范围；
3. 采用贪心解码（temperature=0）与固定 prompt，记录实际 `prompt_tokens` 与 `gen_tokens`；
4. PS 端使用 `XTime_GetTime` 输出 `[timing]` 行；主机端使用 `tools/parse_timing_log.py` 转换为 CSV，并使用 `tools/tkz_tokenize.py` 离线校准 prompt token 数，串口日志附主机时间戳；
5. 数据有效性过滤：要求 `prompt_tokens + gen_tokens ≤ 1024`、`eos=1`、`flag=ok`；`gen_tokens=1000` 或发生回卷的轮次作废；
6. 更换开发板或比特流后重新采集数据，不跨版本拼接；若 300 MHz 出现不稳定，则依次测试 290/280 MHz，不采用超频方案。

### 9.6 计时仪器化与有效性威胁

本文在 `zcu102_sdk.c` 中通过 `tCur`、`tFirst` 与 `tEnd` 实现分项计时：

```c
XTime_GetTime(&tCur); encode(...); XTime_GetTime(&tEnd);      // encode_us
XTime_GetTime(&tCur);                                         // 开始写 prompt
// ... 写 prompt tokens（每 token 等 tokenCnt 递增），等首个 token bit31=1
XTime_GetTime(&tFirst);                                       // prefill_us = tFirst - tCur
// ... decode 循环
XTime_GetTime(&tEnd);                                         // decode_us = tEnd - tFirst
printf("[timing] encode_us=.. prefill_us=.. decode_us=.. prompt_tokens=.. gen_tokens=.. decode_steps=.. prefill_tps=.. decode_tps=..\n");
```

主机端解析得到的 CSV 字段为 `turn,prompt,prompt_tokens,gen_tokens,decode_steps,encode_us,prefill_us,decode_us,prefill_tps,decode_tps,total_us,coarse_tps,eos,flag`。实验的主要有效性威胁包括：DDR 工作在 2133 或 2400 MT/s 的口径未经板级实测确认；UART `safe_printf` 位于 decode 循环内（115200 baud，约 1–3 ms/token，相对约 224 ms/token 低于 2%）；`maxToken=1024` 限制 prompt 与生成 token 总量，且 `MAX_DECODE_LEN=1000` 未按剩余窗口截断，超限时 KV cache 发生回卷；单板、单模型、无功耗计以及存储介质可靠性可疑的开发板限制了结论的外推范围，详见 §11.2。

## 10 实验结果与分析

### 10.1 板级正确性验证

在 `LLAMA300` 开发板级使用 BOOT `4F825F4E…`（修复版 40 位探针比特流）运行，获得的串口输出如下 `[实测]`：

```text
[dbg first reg04=0xf4af000b layerCnt=0 maxLayer=31 prefill=0 decodeTk=29871]
[dbg logits c407 c38f 444d c107 argmax=74af]
LLM Response:
  Hello! *smiling* It's nice to meet you. everyone! How are you today?
  Is there something I can help you with or would you like to chat?
</s>
Elapsed PS 10569693 us, tps 4.635896, total token: 49
```

该输出表明：

- `argmax=0x74af` 等于 29871，即 `▁Hello`，与 `decodeTk=29871` 一致；
- 前四个 logits `c407 c38f 444d c107` 均为有限 FP16 值（约 −4.03 / −3.78 / +4.30 / −2.51），不再是 `7e00`（NaN）；
- 输出为通顺英文，而非全为 `<unk>`；
- `tps ≈ 4.64` 由 `49 tokens / 10,569,693 µs` 得到，属于探针版整轮粗粒度口径（含调试打印、prefill 与 decode，并计入 prompt token），仅作调试参考，**不作为正式纯 decode 性能结论**。

**生产版板级验证。** 在相同开发板级使用生产 BOOT `F370EEAC…` 进行两轮对话验证 `[实测]`：

- Turn 0（prompt `你好，介绍一下你自己`，n=23）：`reg04=0xf4af0017`、`decodeTk=29871`；输出 “Hello! I'm LLaMA, an AI assistant developed by Meta AI …” 通顺英文并在 `</s>` 正常结束；`Elapsed PS 59741533 us, tps 4.485991, total token: 268`；
- Turn 1（prompt `在网上搜集有关deepseek的信息`，n=24）：`reg04=0xf4af0018`、`decodeTk=29871`；输出多段英文列表回答，存在 4-bit 模型常见的重复生成现象，但不构成功能错误，并以 `</s>` 正常结束；`Elapsed PS 146211818 us, tps 4.390890, total token: 642`；
- 生产网表中 `[dbg logits 0000 0000 0000 0000 argmax=0000]` 的读回属于正常现象：生产 `DataPath_xN.v` 不含 `0x28..0x38` 调试探针寄存器，未映射地址读返回 0；正确性由通顺英文输出与 `reg04[30:16]=0x74af=29871`（即 `▁Hello`）共同验证；
- `total token` 为 prompt token 与生成 token（含 EOS）之和。按生成 token 折算：Turn 0 为 245 tokens / 59.74 s ≈ **4.10 tok/s**，Turn 1 为 618 tokens / 146.21 s ≈ **4.23 tok/s**；串口 `tps` = `(n+gen)/elapsed` 分别为 4.49/4.39，包含 prompt 计数与 prefill，且未拆分 TTFT、prefill 与 decode，属于整轮粗粒度口径，不构成正式纯 decode 性能结论。

**分项计时验证。** 在 `LLAMA300` 开发板级使用 BOOT `31B7E2B8…`（ELF `840E9D4B…`，比特流 `1DCCEFA6…`）进行分项计时测试：

```text
Turn 0, User Prompt: 你好，介绍一下你自己
Encoding Process Elapsed 363 us
[dbg prompt n=23] 1 518 25580 29962 29871 30919 31076 30214 31633 234 190 144 30287 30557 30919 30688
[dbg first reg04=0xf4af0017 layerCnt=0 maxLayer=31 prefill=0 decodeTk=29871]
LLM Response: Hello! I'm LLaMA, an AI assistant developed by Meta AI ... </s>
Elapsed PS 59653423 us, tps 4.492617, total token: 268
[timing] encode_us=363 prefill_us=4867148 decode_us=54786275 prompt_tokens=23 gen_tokens=245 decode_steps=244 prefill_tps=4.726 decode_tps=4.454
Finish Decoding!
```

- 分项计时满足 `prefill_us + decode_us = 59,653,423`，与 `Elapsed PS` 完全一致；加上 `encode_us` 后为 59,653,786 µs；
- **单轮纯 decode 实测 4.454 tok/s**（244 步 / 54.786 s），prefill 4.867 s（23-token prompt），TTFT（encode+prefill）4.868 s；按生成 token 的端到端速率 4.108 tok/s；
- 按 4.454 tok/s 与 §5.5 的 `W(n)` 口径（n=23，W=3.4922 GB/token）反推 `[估算]`：有效带宽约 15.56 GB/s（对 17.06/19.2 GB/s 分别约 91.2%/81.0%）；
- **上下文上限验证（Turn 1）**：prompt `你认为deepseek openai claude哪家公司你更喜欢`（n=31，`reg04=0xf4af001f`）生成至约 993 token 后开始持续输出 `\t`（重复字节 token），直至 `MAX_DECODE_LEN=1000` 结束。原因在于网表 `maxToken=1024`，`31 + 993 = 1024`，第 994 个生成 token 的位置计数回卷并覆盖 KV[0]，使注意力读取到错位缓存；该现象与比特流及数据通路无关。后续实验须满足 `prompt_tokens + gen_tokens ≤ 1024`（`experiments/DESIGN.md`）。本文未修改应用层的 1000 步截断逻辑；
- 为支持 E1/E2 的长 prompt，本文将 `MAX_PROMPT_LEN` 提高至 2048 字符并重新生成 ELF/BOOT（`CBCA4822…` / `302C6699…`，使用同一比特流 `1DCCEFA6…`）；分项计时首版记录见 `experiments/E-2026-12-15-timing-split.md`。
**E1/E2/E3 实验执行概述。** E1 首轮测试（2026-12-15，BOOT `302C6699…`）中，T24（n=25）与 T55（n=55）的 decode 吞吐分别为 4.474 与 4.470 tok/s；T128（n=127）在输出 `[dbg prompt n=127]` 后挂起。根因在于 `AxiLiteCtrl` 每次对 `0x00` 的写操作触发一拍无背压 `tokenIndex` Flow，而 RTL 中 `DataPath.scala:204` 的 `tokenIndexFifo` 及相关模块的 `queue(64)` 深度仅为 64，且每个 token pass（约 212 ms）仅弹出一项；PS 连续写入 127 个 prefill token 使队列溢出并丢失令牌。为此，PS 端在 prefill 写循环中每写入一个 token 后等待 `reg04[15:0]` tokenCnt 递增，再写入下一个 token（`StateGen.scala:171` 中每个 token pass 递增 1）。采用该流量控制机制的 ELF `D1B12617…` / BOOT `8A64A523…` 被部署至 `LLAMA300` 开发板，四件文件的 MD5 均校验通过。在该版本上，使用 `tools/zcu102_bench.ps1` 完成 E1 5 档 ×3=15 轮（日志 `logs/serial-bench-20261215-182202.log`，解析结果 `experiments/results_e1.csv`）与 E2 四类共 60 轮（日志 `logs/serial-bench-20261215-{192920,194358,200454,201618}.log`，解析结果 `experiments/results_e2.csv`）实验。全部 75 轮均为 `flag=ok`、`eos=1`，无 `[warn] prefill token timeout`，`prompt+gen` 最大为 526（≤1024）；T128/T256/T512 均正常完成，64 深队列挂起问题得到解决。详细结果见 §10.4 表 28a–28d 与附录 C。

**表 25**　板级验证检查点（2026-12-14/15）。

| 检查点 | 结果 | 证据 |
|---|---|---|
| `llama0.bin` 读入 | 读满 2,109,472,768 B | `LOAD0 fr=0 br=2109472768` |
| `llama1.bin` 读入 | 读满 1,915,437,056 B | `LOAD1 fr=0 br=1915437056` |
| bank 校验和 | `e0700c3c` / `3237cba3` | 与主机端一致 |
| 首 16 B | 与源文件一致 | `BANK0_HEAD`/`BANK1_HEAD` |
| prompt 编码 | `1 518 25580 29962 ...` | 合法 LLaMA2 `[INST]` 编码 |
| 层执行 | `maxLayer=31` | 32 层全部执行；`layerCnt=0` 为计数器回卷 |
| logits / argmax（修复版探针） | 有限 FP16，`argmax=74af` | `[dbg logits c407 c38f 444d c107 argmax=74af]` |
| token 输出（修复版探针） | 通顺英文 | `decodeTk=29871`，`Hello! *smiling* ...` |
| 修复版探针板级运行 | 通过 | `LLAMA300` 开发板，BOOT `4F825F4E…`，2026-12-15 |
| 生产版板级运行（Turn 0） | 通过：通顺英文、正常 `</s>` | `LLAMA300` 开发板，BOOT `F370EEAC…`；`Elapsed PS 59741533 us, tps 4.485991, total token: 268` |
| 生产版板级运行（Turn 1） | 通过：多段英文列表回答、正常 `</s>`（存在小模型重复） | `Elapsed PS 146211818 us, tps 4.390890, total token: 642` |
| 生产版生成速率（整轮粗粒度） | 约 4.10 / 4.23 tok/s | Turn 0 245 tokens / 59.74 s；Turn 1 618 tokens / 146.21 s；含 prompt/prefill 口径，未拆分 |
| 修复前记录（历史） | 失败（已修复） | argmax 恒 0 / `<unk>`；logits 全 `7e00`（FP16 qNaN） |
| 历史 225 MHz 试验 | 未通过（已排除） | 已确认 `PL0_REF_CTRL` 降频生效，argmax 仍为 0 |
| 计时拆分首轮（Turn 0） | 通过：decode 4.454 tok/s、prefill 4.867 s | BOOT `31B7E2B8…`；`[timing] encode_us=363 prefill_us=4867148 decode_us=54786275 prompt_tokens=23 gen_tokens=245 decode_steps=244 prefill_tps=4.726 decode_tps=4.454` |
| 上下文上限（Turn 1） | 复现：n=31 生成约 993 token 后持续 `\t` | `maxToken=1024`（`EdgeLLMInst.scala:79`）；31+993=1024 回卷；`experiments/E-2026-12-15-timing-split.md` |
| 正式 decode tok/s（E1 15 轮） | 4.299–4.468 tok/s（中位 4.436）`[实测]` | BOOT `8A64A523…`；`results_e1.csv`；`experiments/E-2026-12-15-timing-split.md` §6 |
| E2 主结果（60 轮） | 4.341–4.485 tok/s（中位 4.458）`[实测]` | BOOT `8A64A523…`；4 类各 15 轮；`results_e2.csv`；全部 `flag=ok`/`eos=1` |
| E3 300 MHz 稳定性 | 4 类各连续 15 轮 CV ≤0.60%，无挂起/LOAD 错误 `[实测]` | E2 四类运行即 E3 负载；290/280 MHz `⬜` |

### 10.2 缺陷根因分析与修复前后对照

修复前调试探针（2026-12-14 19:49）的输出为 `[dbg logits 7e00 7e00 7e00 7e00 argmax=0000]`，表明最终 tag-35 logits 本身即为 FP16 qNaN，而非 `GreedySampler` 索引路径出错。通过对以下替代假设的排查，进一步缩小了根因范围：

- **数据或打包错误**：按层长度公式复算得到 `denseLayer_len=0x6E1C000`、前半 `0x7DBC0000`、后半 `0x722B4000`，与 `llama0.bin`/`llama1.bin` 字节数逐字节一致；
- **PS 加载错误**：PS 侧读回字节数、bank 校验和与首 16 B 均正确；
- **时序错误**：将 PL 时钟降至约 225 MHz 后 argmax 仍为 0；
- **采样器错误**：调试探针显示原因为 logits NaN，采样器只是读到 NaN。

最终将根因定位为 §8.2.2 所述的 DataMover 32 位地址截断。修复版探针与生产版的地址位宽均设为 40，xci 生成值校验为 40/40；二者均在板级输出有效结果（§10.1），验证了上述根因判断。

**表 26**　修复前后各构建版本对照。

| 阶段 | 地址位宽 | Bit/XSA MD5 | WNS / WHS (ns) | BOOT MD5 | 板级状态 |
|---|---:|---|---|---|---|
| 修复前探针（12-14 19:49） | 32 | `7298DFCA…` / `3F31171B…` | +0.020 / +0.004 | `242DD8E9…` | 失败：logits 全 qNaN，argmax=0000 |
| 修复版探针（12-14 22:49） | 40 | `5FDAEA4A…` / `004F762A…` | +0.013 / +0.010 | `4F825F4E…` | 通过：通顺英文，`argmax=74af`、`decodeTk=29871` |
| 生产版（12-15 16:48） | 40 | `1DCCEFA6…` / `4B3E2BF4…` | +0.015 / +0.010 | `F370EEAC…` | 通过：两轮通顺英文、正常 `</s>`；整轮粗粒度 4.10/4.23 tok/s |
| 历史 12-11 生产版 | 32 | `36F244B5…` / `6E5A1B23…` | +0.014 / +0.009 | — | 已弃用并归档 |

### 10.3 实验产物与验证状态

**表 27**　实验产物与验证状态汇总（2026-12-15）。

| 项目 | 证据/产物 | 状态 |
|---|---|---|
| 40 位生产版比特流/XSA | `build/export/edgellm_300mhz.bit`（1DCCEFA6…，26,510,998 B）；`.xsa`（4B3E2BF4…，4,641,969 B） | 已重建完成 `[实测]` |
| 生产版时序/DRC | WNS +0.015 / WHS +0.010；DRC 0 Error；`EDGELLM_RESULT=OK` | 满足约束 `[实测]` |
| 生产版 BOOT | `edgellm/zcu102_app/out/BOOT.bin`（当前 `8A64A523…` 计时拆分+长 prompt+prefill 流控，27,006,920 B；历史 `F370EEAC…`、`31B7E2B8…`、`302C6699…`） | `8A64A523…` 已写入 `LLAMA300` 开发板并完成 E1 15 轮与 E2 60 轮 `[实测]`；`F370EEAC…`/`31B7E2B8…` 均已板级验证；`302C6699…` 存在 >64 token 挂起 |
| 生产版板级输出 | Turn 0/1 通顺英文、正常 `</s>`；`reg04[30:16]=0x74af`；整轮粗粒度吞吐约 4.10/4.23 tok/s；分项计时 Turn 0 纯 decode 4.454 tok/s（n=1）；E1 15 轮纯 decode 4.299–4.468 tok/s（中位 4.436）；E2 60 轮 4.341–4.485 tok/s（中位 4.458），E3 300 MHz 稳定 | 验证通过 `[实测]` |
| 本地 `sd/BOOT.bin` | `A56390D5…`，17:14 的 225 MHz clock-test 镜像 | 非生产版本，不用于正式测试 |
| 修复版探针板级验证 | `LLAMA300` 开发板，BOOT `4F825F4E…`，2026-12-15 | 验证通过 `[实测]` |
| `[timing]` 分项计时 | ELF `D1B12617…` / BOOT `8A64A523…`（当前，含 prefill 流控）；历史 ELF `840E9D4B…` / BOOT `31B7E2B8…`、`CBCA4822…` / `302C6699…` | 已实现；E1 15 轮、E2 60 轮 + 首测 2 轮均正常 `[实测]` |
| 实验设计/记录 | `experiments/DESIGN.md`、`prompts_e1.csv`、`prompts_e2.csv`、`E-2026-12-15-timing-split.md`、`results_e1.csv`、`results_e2.csv`、`tools/tkz_tokenize.py`、`tools/parse_timing_log.py`、`tools/zcu102_bench.ps1` | **E1（15/15）、E2（60/60）、E3 300 MHz 完成**；290/280 MHz 与功耗 `⬜` |
| 正式 decode/TTFT、带宽与功耗测量 | E1 15 轮与 E2 60 轮完成；E3 300 MHz 完成；290/280 MHz 与功耗 `⬜` | 主要板级实验已完成 |

### 10.4 性能分析：Roofline、上下文扩展与稳定性

**表 28**　本系统主要实测结果汇总（BOOT `8A64A523…`，300 MHz，`LLAMA300` 开发板）。

| 指标 | 结果 | 证据/口径 |
|---|---|---|
| E2 主结果（20 条 ×3，60/60 有效） | 纯 decode 中位 **4.458 tok/s**（范围 4.341–4.485），四类中位 4.369–4.472 tok/s | `results_e2.csv`；`decode_steps/decode_us` `[实测]` |
| E1 上下文扫描（5 档 ×3，15/15 有效） | 纯 decode 4.299–4.468 tok/s（中位 4.436） | `results_e1.csv`；表 28a `[实测]` |
| 长文摘要类 TTFT | 中位 **58.78 s**（范围 47.57–72.58 s；prefill 中位 57.67 s） | E2 long_summary（n=218–329），表 28c `[实测]` |
| Prefill 线性度 | `prefill_us ≈ 217,401.5·n − 337,035`（R²=0.99997），约 212–217 ms/token | E1 表 28a `[实测]` |
| 有效带宽（反推） | 15.35–15.67 GB/s（中位 15.58，按 `W(n)` 口径） | E1/E2 表 28b/28c `[估算]` |
| E3 300 MHz 稳定性 | 四类各连续 15 轮，decode CV 0.18–0.60%，无挂起/LOAD 错误 | 表 28d `[实测]` |
| 运行边界 | 1024-token 上下文上限；`prompt_tokens+gen_tokens ≤1024` | §10.1 Turn 1 `[实测]` |

**表 28a**　E1 上下文扫描结果（BOOT `8A64A523…`，每档 3 次，`experiments/results_e1.csv`）。

| prompt_tokens | gen_tokens | decode_steps | encode_us | prefill_us | decode_us | prefill_tps | decode_tps |
|---:|---:|---:|---:|---:|---:|---:|---:|
| 25 | 124 | 123 | 3,589 ± 1 | 5,308,595 ± 6,851 | 27,562,939 ± 27,856 | 4.709 ± 0.006 | 4.4627 ± 0.0047 |
| 55 | 59 | 58 | 29,712 ± 7 | 11,705,729 ± 9,447 | 12,996,692 ± 10,675 | 4.699 ± 0.004 | 4.4627 ± 0.0035 |
| 127 | 37 | 36 | 167,290 ± 3 | 27,120,008 ± 17,499 | 8,115,710 ± 4,081 | 4.683 ± 0.003 | 4.4357 ± 0.0025 |
| 235 | 38 | 37 | 583,308 ± 13 | 50,437,872 ± 27,655 | 8,419,209 ± 3,143 | 4.659 ± 0.003 | 4.3947 ± 0.0015 |
| 487 | 39 | 38 | 2,532,359 ± 85 | 105,708,658 ± 27,098 | 8,840,139 ± 1,799 | 4.607 ± 0.001 | 4.2987 ± 0.0006 |

（每档 n=3，均值 ± 标准差；15/15 轮 `flag=ok`、`eos=1`，`prompt+gen` 最大 526 ≤ 1024；`prefill_us ≈ 217,401.5·n − 337,035`，R²=0.99997。）

生产版在 `LLAMA300` 开发板级完成了两轮板级对话验证；其整轮粗粒度生成速率约 4.10/4.23 tok/s，因未拆分计时，仅作调试参考。分项计时首轮（BOOT `31B7E2B8…`，Turn 0）得到 `prefill_us=4,867,148`、`decode_us=54,786,275`、`decode_tps=4.454`（n=1）。随后在包含 prefill 写节流的 BOOT `8A64A523…` 上完成 E1 上下文扫描 15 轮（表 28a）与 E2 主结果 60 轮（4 类 ×5 条 ×3，表 28c）：

- E1 各档 `decode_tps` 由 4.4627（n=25）缓降至 4.2987（n=487），下降 3.67%；E2 总体中位 **4.458 tok/s**（4.341–4.485），四类中位 4.369–4.472 tok/s；
- 以本地 `W(n)` 流量口径反推的等效带宽为 15.35–15.67 GB/s（中位 15.58，`[估算]`），相当于 17.06 GB/s 端口口径的约 90–92%、19.2 GB/s 口径的约 80–82%；n=25 时按 17.06/19.2 GB/s 的端口上限理论吞吐约 4.88/5.50 tok/s，实测 4.46 tok/s 处于其 81–91% 区间；
- 长上下文 prefill 近似线性（约 212–217 ms/token）；E2 长文摘要类（218–329 token）TTFT 中位 58.78 s，这是 1024-token 上下文内可容纳长输入、但交互延迟显著增加的直接原因；
- E1 的 3.67% 衰减与 E2 long_summary 相对 short_qa 的 2.30% 差异，均与 KV 读取随上下文增长（`n×270,336 B`）一致，说明系统级吞吐由外部带宽主导；UART 打印计入 `decode_us`（<2%），为已知误差项；
- 探针版 `tps ≈ 4.64` 与生产版串口 `tps`（4.49/4.39）均包含 prefill、prompt token 计数与调试/UART 打印开销，不作为正式纯 decode 结果。

**上下文扩展的带宽模型验证（`[估算]`）**：按第 5.5 节，n-token 上下文每 decode token 的外部读流量为 `W(n)=3,485,949,952+n×270,336 B`（权重+final norm+lm_head+embedding 行+n 个上下文 token 的 KV 数据与 scale-zero）。以 n=25 的 4.4627 tok/s 为基准、假定有效带宽不变，预测吞吐为 `4.4627×W(25)/W(n)`；由表 28a 观测值反推 `W(n)×decode_tps` 在 5 档均为 15.55–15.62 GB/s，基本不随上下文变化。n=487 时 W(n) 比 n=25 增加 3.58%，预测 4.3086 tok/s、实测 4.2987 tok/s（其余档误差 ≤0.23%），说明 E1 的 3.7% 衰减主要由 KV 读取增长解释，而非软件/UART 计时漂移。

**表 28b**　E1 上下文扩展的流量与有效带宽核对（`[估算]`，基准 n=25；W(n) 见上式）。

| prompt_tokens n | W(n) (GB) | 预测 decode (tok/s) | 实测 decode (tok/s) | 反推有效带宽 (GB/s) |
|---:|---:|---:|---:|---:|
| 25 | 3.4927 | 4.4627（基准） | 4.4627 | 15.59 |
| 55 | 3.5008 | 4.4524 | 4.4627 | 15.62 |
| 127 | 3.5203 | 4.4277 | 4.4357 | 15.61 |
| 235 | 3.5495 | 4.3913 | 4.3947 | 15.60 |
| 487 | 3.6176 | 4.3086 | 4.2987 | 15.55 |

该验证依赖 `W(n)` 口径与 `decode_us` 含 UART 打印（<2%）的假设；将 B≈15.6 GB/s 代入任意 n 可预测纯 decode 吞吐，也解释了增大上下文仅轻微降低 decode 吞吐、但按 `n×270,336 B` 显著增加 prefill 时间的原因（表 28a）。

**表 28c**　E2 主结果按类别汇总（BOOT `8A64A523…`，每类 5 条 ×3=15 轮，`experiments/results_e2.csv`）。

| 类别 | 有效轮次 | decode_tps 中位 | decode_tps 范围 | prefill 中位（范围）s | TTFT 中位 s | gen 范围（中位） | total P50 / P95 s | 反推带宽 GB/s |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| short_qa | 15/15 | 4.4720 | 4.4210–4.4850 | 3.609（3.171–6.167） | 3.611 | 9–327（57） | 16.13 / 78.62 | 15.44–15.67 |
| code | 15/15 | 4.4440 | 4.3960–4.4700 | 4.246（4.029–6.596） | 4.250 | 107–455（238） | 57.57 / 108.32 | 15.35–15.61 |
| reasoning | 15/15 | 4.4650 | 4.4530–4.4750 | 7.232（5.736–12.141） | 7.235 | 30–123（57） | 24.69 / 36.97 | 15.58–15.64 |
| long_summary | 15/15 | 4.3690 | 4.3410–4.3940 | 57.665（46.793–70.974） | 58.780 | 57–118（90） | 79.86 / 97.92 | 15.52–15.58 |

（60/60 轮 `flag=ok`、`eos=1`、无 prefill 超时，`prompt+gen` 最大 479≤1024；TTFT = `encode_us` + `prefill_us`；反推带宽 = `W(n)·decode_tps`，n 取 `prompt_tokens`。逐 prompt 20 条表见 `experiments/E-2026-12-15-timing-split.md` §7。）

**表 28d**　E3 300 MHz 连续稳定性（E2 四类各连续 15 轮、4 次上电，`experiments/results_e2.csv`）。

| 类别 | 连续轮次 | decode_tps 最小 | decode_tps 最大 | 变异系数 CV | 前 3 轮均值 → 末 3 轮均值（漂移） |
|---|---:|---:|---:|---:|---|
| short_qa | 15 | 4.4210 | 4.4850 | 0.49% | 4.4813 → 4.4530（−0.63%） |
| code | 15 | 4.3960 | 4.4700 | 0.60% | 4.4397 → 4.4467（+0.16%） |
| reasoning | 15 | 4.4530 | 4.4750 | 0.18% | 4.4653 → 4.4680（+0.06%） |
| long_summary | 15 | 4.3410 | 4.3940 | 0.45% | 4.3600 → 4.3837（+0.54%） |

（4 次上电、共 60 轮、累计约 50 min；全部 `flag=ok`、`eos=1`、无挂起；4 次上电均核对 `LOAD0/1` 读满与 `BANK0/1_SUM` 一致。判据：15 轮内 `decode_tps` 波动 <5%、无挂起、无 `LOAD` 错。）

**同板 A53 CPU 小模型参考（B2，2025-05-29 历史日志 `[文档]`）**：用户提供的 2025-05-29 日志（`logs/cpu-qwen-sweep-20250529-191040.log`，整理表 `experiments/results_cpu_qwen.csv`）记录了在 ZCU102 A53 CPU 上以 llama.cpp `b1-f5027fb` 运行 8 个 Qwen2.5/Qwen3 模型（0.5B–4B）的单次终端实测：每次运行前 `MemAvailable ≈ 3.6 GB`，负载为单轮中文 prompt `请用一句话介绍你自己`，`-n 128 -c 2048 -t 4`（Qwen3-4B 另加 `-b 256 -ub 128`），终端打印 `[Prompt: x t/s | Generation: y t/s]`。该组结果模型/量化与主结果不同、prompt 很短且为单次无重复（部分 thinking 模型输出被 `-n 128` 截断），只作同板 CPU 参考，不计算加速比；它给出量级对照：A53 CPU 连 0.5B–0.6B 模型 decode 也仅 4.8–5.2 t/s，4B 模型降到 0.9 t/s，而 PL 上 7B LLaMA2-7B 达 4.3–4.5 tok/s。4 GiB DDR 上运行 7B GGUF 同模型基线不具可行性，故未重跑同模型 A53 对照。

**表 28e**　同板 A53 CPU 的 llama.cpp 小模型参考（2025-05-29 历史日志，`logs/cpu-qwen-sweep-20250529-191040.log`，模型/量化不同仅作参考）。

| 模型文件 | ftype | Prefill t/s | Decode t/s | 备注 |
|---|---|---:|---:|---|
| `Qwen3-0.6B-Q4_K_M.gguf` | Q4_K_M | 8.5 | 4.8 | `[Start thinking]` 过程，输出被 `-n 128` 截断 |
| `qwen2.5-0.5b-instruct-q4_k_m.gguf` | Q4_K_M | 7.8 | 5.2 | 短答中文 |
| `qwen2.5-1.5b-instruct-q4_k_m.gguf` | Q4_K_M | 3.0 | 2.1 | 短答中文 |
| `Qwen3-1.7B-Q4_K_M.gguf` | Q4_K_M | 2.8 | 1.9 | `[Start thinking]`，截断 |
| `Qwen3-0.6B-Q5_K_M.gguf` | Q5_K_M | 6.8 | 4.2 | `[Start thinking]`，截断 |
| `Qwen3-0.6B-Q8_0.gguf` | Q8_0 | 7.7 | 4.9 | `[Start thinking]`，截断 |
| `qwen2.5-3b-instruct-q4_k_m.gguf` | Q4_K_M | 1.4 | 1.1 | 短答中文 |
| `Qwen3-4B-Instruct-2507-Q4_K_M.gguf` | Q4_K_M | 1.1 | 0.9 | 另加 `-b 256 -ub 128`；短答中文 |

（全部为 llama.cpp `b1-f5027fb`、`-n 128 -c 2048 -t 4`、单轮 `请用一句话介绍你自己`，每模型单次运行；`MemAvailable ≈ 3.6 GB`。`Prompt t/s` 来自很短的 chat prompt，噪声大，不等同 E1/E2 的 `prefill_us` 口径；逐模型元数据见 `experiments/results_cpu_qwen.csv`。）

### 10.5 结果有效性与证据边界

综合上述实验，已由实测验证的主要结果包括：

- 模型文件布局、字节数、校验和与打包公式一致；
- 复位极性/AND 合并修复后系统可启动、加载、校验并完成 32 层执行；
- DataMover 40 位地址修复后，修复版探针输出有限 logits、正确 argmax 与通顺英文；
- 40 位生产版已完成综合实现与时序收敛（WNS +0.015 / WHS +0.010，DRC 0 Error），生产版 BOOT 已组装、写入 SD 卡并完成两轮板级对话验证（通顺英文、正常 `</s>`、整轮粗粒度生成速率约 4.10/4.23 tok/s）；
- `[timing]` 分项计时可用且自洽：首轮实测 `encode_us=363`、`prefill_us=4,867,148`、`decode_us=54,786,275`、`gen_tokens=245`、`decode_steps=244`、`decode_tps=4.454`（n=1，`[实测]`）；`prefill_us + decode_us = Elapsed PS`；
- 上下文上限 `maxToken=1024`：prompt n=31 的 Turn 1 在第 994 个生成 token 处回卷并退化为重复 `\t`；`tools/tkz_tokenize.py --check` 与 4 条板级 prompt token 数完全一致；
- prefill 流控修复 `[实测]`：`tokenIndex` 为无背压 Flow，RTL `queue(64)` 在连写 127 个 prefill token 时溢出挂起（BOOT `302C6699…`）；PS 应用层每写入一个 token 后等待 `reg04[15:0]` tokenCnt 递增，BOOT `8A64A523…` 上 E1 的 T128/T256/T512 全部通过，15/15 轮 `flag=ok`、`eos=1`、无超时；
- E1 上下文扫描（表 28a）：decode 4.4627→4.2987 tok/s（n=25→487，中位 4.436），prefill 线性 `217,401.5·n − 337,035` µs（R²=0.99997）；
- E2 主结果（表 28c）：60/60 轮 `flag=ok`、`eos=1`、无 prefill 超时；纯 decode 总体中位 4.458 tok/s（4.341–4.485），四类中位 short_qa 4.472 / code 4.444 / reasoning 4.465 / long_summary 4.369；长文摘要类 TTFT 中位 58.78 s；全部 `prompt+gen ≤479≤1024`；
- E3 300 MHz 稳定性：E2 四类各连续 15 轮（共 4 次上电、60 轮）decode 变异系数 0.18–0.60%，首 3 轮 vs 末 3 轮漂移 −0.63%~+0.54%，无挂起、无 `LOAD` 错误；
- 实验设计、prompt 集（`prompts_e1.csv` 5 档 25–487 token、`prompts_e2.csv` 20 条 15–329 token）、解析器（`tools/parse_timing_log.py --selftest` 通过）与自动串口测试脚本（`tools/zcu102_bench.ps1`）均已构建；`results_e1.csv`（15 行）与 `results_e2.csv`（60 行）已生成，E1/E2/E3 均已完成。

另有用户历史日志（`[文档]`，2025-05-29）记录同板 A53 CPU 上 llama.cpp 运行 Qwen2.5/Qwen3 0.5B–4B 的 prefill 1.1–8.5 t/s、decode 0.9–5.2 t/s（§10.4 表 28e）；模型不同、单次无重复，仅作 B2 参考，未纳入主结果加速比。

尚未完成或需要补充实验的内容包括：

- 功耗（无功率计，`⬜`）；
- 290/280 MHz 降频版本输出（`⬜`）。

## 11 讨论

### 11.1 设计权衡

**表 29**　主要设计决策及其收益与代价。

| 决策 | 选择 | 收益 | 代价/限制 |
|---|---|---|---|
| 存储架构 | PS-DDR-only | 容量满足 4.02 GB 模型布局，带宽 17.06–19.2 GB/s | 无法利用 PL DDR 分担；单通道访问 |
| 端口配置 | 4×128-bit HP | 端口上限约 21.3 GB/s | 布线与时序压力较大；300 MHz 时序余量有限 |
| 器件资源 | 无 URAM | 降低资源假设 | KV/激活仅能使用 BRAM/分布式 RAM，容量受限 |
| 上下文长度 | 1024 token | 容量可控，KV 预留 264 MiB | 长 prompt 与长上下文多轮对话受限 |
| 推理模式 | 单轮（每轮 softReset） | 控制逻辑简单 | 多轮对话需重新 prefill |
| Prefill | 复用 decode 数据通路 | 无需独立矩阵阵列 | 实测约 212–217 ms/token，长 prompt 的 TTFT 较长 |
| 设计策略 | 采用 EdgeLLM 单核整网数据流 RTL 与 AWQ/KV8 权重包 | 复用成熟数据流与量化格式，集中验证 ZCU102 适配、缺陷与计时 | 受量化与结构硬编码限制，仅支持 LLaMA2-7B |

### 11.2 有效性与工程风险

- **性能结论的证据边界**：E1 在 25–487 token 上下文下的纯 decode 吞吐为 4.299–4.468 tok/s（中位 4.436 tok/s），E2 60 轮主结果中位为 4.458 tok/s（4.341–4.485 tok/s），E3 300 MHz 连续 15 轮的变异系数不超过 0.60%；但 290/280 MHz 降频运行与功耗仍为 `⬜`。生产版整轮粗粒度吞吐（4.10/4.23 tok/s）与串口 `tps` 包含 prompt 与 prefill 计数，不作为正式纯 decode 结论；E1/E2 的 `decode_us` 仍包含低于 2% 的 UART 打印开销。
- **构建版本与可复现性**：生产版 40 位 bit/XSA 为 `1DCCEFA6…`/`4B3E2BF4…`；当前实验 BOOT 为 `8A64A523…`（27,006,920 B，包含分项计时、长 prompt 支持与 prefill 写节流，已通过 E1/E2/E3），历史生产 BOOT `F370EEAC…` 已完成板级验证；调试探针为 `5FDAEA4A…`/`004F762A…`/`4F825F4E…`；本地 `sd/BOOT.bin` 仍为 225 MHz clock-test `A56390D5…`；12-11 的 32 位旧比特流已弃用并归档。
- **时序余量约束**：WNS 为 +0.015 ns、WHS 为 +0.010 ns；若板级运行不稳定，应优先重出 290/280 MHz 版本，不采用超频或放宽约束的做法。
- **模型硬编码**：网络固定为 32 层、32 头与 32000 词表，且不支持 GQA；更换模型需重新生成权重包，并同步更新 `tensor/param tag` 与长度映射。
- **URAM 隐式依赖**：`UGMul` 的 `URAM16x16384Fifo` 标注 `ram_style="ultra"`，而 ZU9EG 不含 URAM，当前综合将其映射为 BRAM/分布式 RAM（URAM 利用率为 0）；更换器件或工具版本时需重新检查资源映射。
- **功耗与能效未测**：本文未配置板级功率计，不给出能效结论，记为 `⬜`。
- **单板结果与构建环境的外推限制**：结论不自动外推至其他开发板或模型；`LLAMA300` 开发板曾出现存储介质可靠性问题，若 `LOAD1` 短读或 `BANK1_SUM` 不一致需更换介质或重新写入模型文件；主机内存约 13.7 GB，并行 Vivado 任务可能导致内存不足，Vitis 工作区锁会阻断构建。

### 11.3 局限性与后续工作

1. 重建并测试 290/280 MHz 比特流版本（需重新生成 bit/BOOT），补全 E3 降频稳定性对照，并保存原始串口日志与主机时间戳；
2. 使用 PMBus 或墙插功率计测量板级功耗，明确 DDR 实际工作频率（2133 或 2400 MT/s）与开发板版本；必要时提供关闭调试打印的正式版 BOOT 并复核 E2 结果是否受影响；
3. 若后续扩展模型或优化 prefill，需要重新评估 `DataPath_xN` 参数化配置、权重打包格式、KV 容量预算与 64 深队列流控，并同步更新证据记录与产物哈希。

## 12 结论

本文在 ZCU102 平台上实现并评测了基于 EdgeLLM 整网数据流的 LLaMA2-7B 端侧推理系统。系统采用 PS 裸机控制与 PL 单核 `DataPath_xN` 架构，使用 AWQ W4A16 g128 + KV8 模型包，将 4,024,909,824 B 的权重与 KV 预留空间映射到高/低两个 2 GiB DDR 区域，并在 4×128-bit HP、40 位寻址与 300 MHz 时钟下运行。通过代码级分析，本文明确了 dense 2,128 B/行、sparse 2,176 B/行、8 KiB 页去交织、`AddressRemap`、KV8 量化（`scale=(max−min)/255`、32-bit `{0, zero8, fp16_scale×4}` 与 16-token pack）以及 128-lane FP16 乘加配合 FP32 scale/累加等关键机制，并核对了论文描述与当前 RTL 实现之间的对应关系。

在工程实现方面，本文定位并修复了复位极性/AND 合并错误与 DataMover 32 位地址截断缺陷；修复版探针与 40 位生产版均通过板级正确性验证（`argmax=74af`、`decodeTk=29871`、通顺英文输出与正常 `</s>` 结束）。在分项计时与 64 深 `tokenIndex` 队列溢出修复的基础上，单轮纯 decode 吞吐为 4.454 tok/s；E1 上下文扫描 15/15 有效，纯 decode 吞吐为 4.299–4.468 tok/s（中位 4.436 tok/s），prefill 时间随上下文近似线性增长（约 217 ms/token），由权重与 KV 流量模型反推的有效带宽约 15.6 GB/s，与观测到的 3.67% 上下文吞吐衰减一致 `[估算]`。E2 主结果（20 条 prompt ×3，60/60 有效）给出纯 decode 吞吐中位 4.458 tok/s（范围 4.341–4.485 tok/s）、四类负载中位 4.369–4.472 tok/s，长文摘要类 TTFT 中位 58.78 s；E3 300 MHz 稳定性测试中四类各连续 15 轮的 decode 变异系数为 0.18–0.60%，无挂起或 LOAD 错误。

本文研究的局限在于：290/280 MHz 降频运行与板级功耗尚未测试（`⬜`）；1024-token 上下文限制与逐 token prefill（约 212–217 ms/token）是长上下文应用的主要性能瓶颈。

## 参考文献

[1] A. Gallas, et al. `llama-fpga`: FPGA LLM inference implementation (EdgeLLM). GitHub repository, `https://github.com/adamgallas/llama-fpga`, commit `bdd9020`, 2026-07-30.

[2] J. Li, et al. Pushing up to the Limit of Memory Bandwidth and Capacity Utilization for Efficient LLM Decoding on Embedded FPGA. DATE 2025. arXiv:2502.10659v1.

[3] J. Li, et al. Hummingbird: A Smaller and Faster Large Language Model Accelerator on Embedded FPGA. ICCAD 2025. arXiv:2507.03308v2.

[4] LlamaF: FPGA acceleration for LLaMA-family models. arXiv:2409.11424v1.

[5] J. Lin, et al. AWQ: Activation-aware Weight Quantization for LLM Compression and Acceleration. arXiv:2306.00978.

[6] H. Touvron, et al. Llama 2: Open Foundation and Fine-Tuned Chat Models. arXiv:2307.09288.

[7] AMD/Xilinx. UG1182 ZCU102 Evaluation Board User Guide v1.6; UG1085 Zynq UltraScale+ MPSoC TRM v2.2; DS891 v1.9; DS925 v1.20; PG150.

## 附录 A：Tensor Tag 与 Param Tag 映射

**表 A-1**　Tensor tag 定义（`LLaMA2_7B.scala:62-105`）。

| tensor tag | 含义 |
|---:|---|
| 0 / 1 / 2 | prefill token / last prefill token / decode token |
| 3 / 4 | attention LN 平方和 / LN 输出 |
| 5 / 6 / 7 | Q / K / V 投影 |
| 8 / 9 | Q RoPE / K RoPE |
| 10 / 11 | K 量化 / V 量化 |
| 12 / 13 | QK local / QK cache |
| 14 / 15 | softmax 输出 / QKV 合并 |
| 16 | attention 输出投影（attnO） |
| 17 / 18 / 19 | K no-attn / K no-attn RoPE / V no-attn |
| 20 / 21 | MLP LN 平方和 / LN 输出 |
| 22 / 23 | gate 投影 / gate filter |
| 24 / 25 / 26 | up 投影 / SiLU(gate)×up / UG filter |
| 27 / 28 / 29 / 30 | predictor U/D 投影与 filter（当前配置关闭） |
| 31 | MLP 输出（down + 残差） |
| 32 / 34 / 35 | logits LN 平方和 / LN 输出 / logits 输出 |

**表 A-2**　Param tag 定义（`LLaMA2_7B.scala:30-60`）。

| param tag | 含义 |
|---:|---|
| 3 | attention LN scale |
| 4 / 5 | Q / K 权重 |
| 6 | K cache |
| 7 | V 权重 |
| 8 | V cache |
| 9 / 10 | KV scale / KV zero |
| 11 | attnO 权重 |
| 12 | MLP LN scale |
| 13 / 14 | predictor U / D 权重 |
| 15 / 16 / 17 | gate / up / down 权重 |
| 18 / 19 | final LN / lm_head 权重 |

Tensor tag 与 Param tag 使用两套独立编号，不可混用；修改模型结构时必须同步维护两套映射。

## 附录 B：缩略语与术语

**表 B-1**　缩略语与术语。

| 术语 | 含义 |
|---|---|
| prefill | 将 prompt 的各 token 依次送入网络，建立 KV cache |
| decode | 自回归生成阶段，每步读取权重与 KV cache 并输出一个 token |
| TTFT | Time To First Token，首 token 延迟 |
| W4A16 | 权重 4-bit、激活 16-bit 的量化格式 |
| g128 | 每 128 个权重共享一组 scale/zero |
| KV8 | K/V cache 量化到 8-bit |
| HP | ZynqMP PS 高性能 AXI 从口（S_AXI_HP） |
| OOC | Out-of-Context 综合 |
| WNS/WHS | 最差建立/保持时间裕量 |

## 附录 C：实验产物与复现证据

**表 C-1**　构建产物、板级实验与设计记录。

| 证据 | 路径/命令 | 结果 |
|---|---|---|
| 生产版 40 位比特流 | `build/export/edgellm_300mhz.bit` | 26,510,998 B，MD5 `1DCCEFA65092BE4E8746F5E0302423EE`；WNS +0.015 / WHS +0.010；xci 40/40；DRC 0 Error |
| 生产版 40 位 XSA | `build/export/edgellm_300mhz.xsa` | 4,641,969 B，MD5 `4B3E2BF49B4FF7AF45ECF5AB67AECAE5` |
| 生产版 40 位 BOOT | `edgellm/zcu102_app/out/BOOT.bin` | `8A64A523…` 27,006,920 B（计时拆分+长 prompt+prefill 流控，当前，已写入 `LLAMA300` 开发板并完成 E1 15 轮与 E2 60 轮）；`F370EEAC…` 27,002,824 B（已写入 `LLAMA300` 并两轮板级验证）；`31B7E2B8…` 27,006,920 B（计时拆分首版，已板级验证）；`302C6699…` 27,006,920 B（计时拆分 + `MAX_PROMPT_LEN=2048`，历史：>64 token 挂起） |
| 修复版探针比特流 | `build/llama2-7b/vivado/edgellm_dbg_bd/edgellm_dbg_300mhz.bit` | 26,510,998 B，MD5 `5FDAEA4AEBB7A26DEA6408CECF8B2F17`；WNS +0.013 / WHS +0.010 |
| 修复版探针 XSA | `build/llama2-7b/vivado/edgellm_dbg_bd` | 4,611,810 B，MD5 `004F762A593EB241A7E842D98F994D92` |
| 修复版探针 BOOT | `build/llama2-7b/baremetal/out_dbg/BOOT.bin` | 27,002,824 B，MD5 `4F825F4E2E4531035315A5520EADBC5F`；2026-12-15 板级验证通过 |
| 应用 ELF | `edgellm/zcu102_app/ws/zcu102_edgellm_app/build/zcu102_edgellm_app.elf` | `39F52C36…` 674,280 B（探针读取版）；`840E9D4B…` 678,776 B（`[timing]`）；`CBCA4822…` 678,776 B（+`MAX_PROMPT_LEN=2048`）；`D1B12617…` 678,880 B（+prefill 流控，当前） |
| 实验设计/记录/工具 | `docs/report/experiments/`、`tools/` | `DESIGN.md`、`E-2026-12-15-timing-split.md`、`prompts_e1.csv`、`prompts_e2.csv`、`results_e1.csv`、`results_e2.csv`；`tkz_tokenize.py --check` PASSED、`parse_timing_log.py --selftest` PASSED、`zcu102_bench.ps1`；E1 15 轮、E2 60 轮、E3 300 MHz 完成 |
| 本地 clock-test BOOT | `edgellm/zcu102_app/sd/BOOT.bin` | 27,002,824 B，MD5 `A56390D57282B342F07AF7D6F7B4A8A7`；225 MHz 调试镜像 |
| 历史 12-11 生产版 bit/XSA | `build/export/` 旧产物（归档） | bit 26,510,998 B，MD5 `36F244B5E6D07EE92FD407B133AC5473`；XSA 4,625,037 B，MD5 `6E5A1B23CFC9DA5157F5B634FE24A97B`；32 位地址已弃用 |
| 修复前探针（历史） | `PROGRESS.md` / 调试网表 | bit `7298DFCA…`，WNS +0.020 / WHS +0.004；板级 logits 全 `7e00`（FP16 qNaN） |
| 板级启动（2026-12-14） | `PROGRESS.md`；串口 | `Turn: 0`；`LOAD0/1` 读满；`BANK_SUM` 一致；`maxLayer=31` |
| 板级输出（修复版探针，2026-12-15） | `PROGRESS.md`；`LLAMA300` 开发板串口 | `[dbg logits c407 c38f 444d c107 argmax=74af]`、`decodeTk=29871`、通顺英文；`tps≈4.64`（整轮粗粒度） |
| 板级输出（生产版，2026-12-15） | `PROGRESS.md`；`LLAMA300` 开发板串口 | Turn 0/1 通顺英文、正常 `</s>`；`Elapsed PS` 59,741,533 / 146,211,818 µs；`total token` 268 / 642；生成约 4.10 / 4.23 tok/s（整轮粗粒度，含 prompt/prefill）；生产网表 `0x28–0x38` 读 0 属正常 |
| 分项计时（计时拆分版，2026-12-15 晚） | `experiments/E-2026-12-15-timing-split.md`；`LLAMA300` 开发板串口 | BOOT `31B7E2B8…`；Turn 0 `[timing] encode_us=363 prefill_us=4867148 decode_us=54786275 prompt_tokens=23 gen_tokens=245 decode_steps=244 prefill_tps=4.726 decode_tps=4.454`；Turn 1（n=31）在约 993 token 后触 1024 上下文上限输出 `\t` |
| E1 首轮与 64 深队列挂起（2026-12-15 17:52–18:05，BOOT `302C6699…`） | `experiments/E-2026-12-15-timing-split.md` §5；`logs/serial-bench-20261215-175200.log` | T24/T55 正常（decode 4.474/4.470 tok/s）；T128（n=127）在 `[dbg prompt n=127]` 后挂起；修复前 ELF/BOOT 为 `CBCA4822…`/`302C6699…`，根因与 PS 侧 prefill 流控修复见 §7.5、§10.1 |
| E1 上下文扫描（2026-12-15 18:22–18:36，流控版 BOOT `8A64A523…`） | `experiments/E-2026-12-15-timing-split.md` §6；`experiments/results_e1.csv`；`logs/serial-bench-20261215-182202.log` | 5 档 ×3=15 轮全部 `flag=ok`、`eos=1`、无 prefill 超时；decode 4.299–4.468 tok/s（中位 4.436）；prefill 5.309–105.709 s；T128/T256/T512 挂起已修复 |
| E2 主结果 / E3 稳定性（2026-12-15 19:29–20:36，BOOT `8A64A523…`） | `experiments/E-2026-12-15-timing-split.md` §7–§8；`experiments/results_e2.csv`；`logs/serial-bench-20261215-{192920,194358,200454,201618}.log` | 4 类 ×5 条 ×3=60 轮全部 `flag=ok`、`eos=1`、无 prefill 超时；decode 中位 4.458 tok/s（4.341–4.485），四类中位 4.369–4.472；long_summary TTFT 中位 58.780 s；E3 300 MHz 四类各连续 15 轮 CV ≤0.60%、无挂起 |
| A53 CPU 小模型参考（B2，2025-05-29 用户历史日志） | `experiments/results_cpu_qwen.csv`；`logs/cpu-qwen-sweep-20250529-191040.log` | llama.cpp `b1-f5027fb`，Qwen2.5/Qwen3 0.5B–4B 共 8 模型，prefill 1.1–8.5 t/s、decode 0.9–5.2 t/s；单次、无重复、模型不同仅参考（§10.4 表 28e） |

**表 C-2**　模型文件校验和。

| 文件 | 字节 | MD5 | SHA256 |
|---|---:|---|---|
| `llama0.bin` | 2,109,472,768 | `D79DA1E385CD161EBE546D4C2483175A` | `45BB125D50787BADCC6DF85FD99CE499EA3A43E160DCEE4D736F6FA1B5C2C093` |
| `llama1.bin` | 1,915,437,056 | `7FC8F0AC489B80B131268889A531D677` | `7E947C152EF71DE1128248C25A5BDA18C652E9356A3ED00C0953EA17AD294AFE` |
| `tkz.bin` | 433,869 | `C5A4F2F24B728689A3C4F9E4F79D5112` | `50A52EF822EE9E83DE5CE9D0BE0A025A773D019437F58B5FF9DCAFB063ECE361` |

## 附录 D：实验平台部署与运行检查

**实验平台配置与部署要点**：使用容量不小于 16 GB 的 SD 卡，MBR 单分区 FAT32；根目录存放 `BOOT.bin`、`llama0.bin`、`llama1.bin`、`tkz.bin`；卡插入 J100 卡槽；SW6[4:1] 置为 `1110`（仅 1 号 ON）；串口接 J83 CP2108 port0（115200 8N1）；电源接 J52（12 V）。上电后等待 FSBL 清零 `.bss`（约数十秒），直至出现 `Hello World` 与 `Turn: 0`；实验前核对 `BOOT.bin`/比特流 MD5、SW6 位置与开发板版本。

**表 D-1**　常见现象与检查顺序。

| 现象 | 检查项 |
|---|---|
| 串口无输出 | J83 port0、115200 8N1、SW6 拨码、J100 卡槽 |
| 有 FSBL 输出但未出现 `Hello World` | ELF 是否在 BOOT 中、BSS 清零是否仍在运行 |
| 输出 `High DDR probe OK` 后停止运行 | 复位极性与 AND/OR 配置、`S00_ACLK`、比特流是否为 300 MHz 修复版 |
| `77` 读回值不正确 | AXI-Lite 基址、地址译码、BD range 设置 |
| 写入 `77` 后挂起 | FATFS 挂载、模型文件名与大小写、SD 分区 |
| 停留在 `Loading...` | 模型四件是否在根目录、是否为 FAT32 单分区 |
| `Turn: 0` 后输出大量 `<unk>` 或 argmax 恒为 0 | 确认未使用 32 位地址旧比特流或 225 MHz clock-test 镜像；应使用 40 位修复版（实验 `8A64A523…`、生产 `F370EEAC…` 或探针 `4F825F4E…`） |
| 运行一段时间后挂起 | 300 MHz 时序余量、散热与供电；先测试降频版本，不超频 |
| `LOAD1` 短读或 `BANK1_SUM` 不一致 | SD 卡介质可靠性；更换卡或重新写入四件后复核 MD5 |
