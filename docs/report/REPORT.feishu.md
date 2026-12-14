## EdgeLLM 在 ZCU102 上的移植、验证与实验设计

> 版本：v0.2 · 2026-12-14  
> 状态：已上板到 `Turn: 0`，argmax 恒 0 / 输出无效；性能与 ReAct 正式实验待完成。  
> 证据标记：`[实测]` 本仓库本机核验｜`[文档]` 仓库/厂商文档｜`[论文]` 论文原文｜`[估算]` 有算式的推导｜`⬜` 未实现/未实测。
> 飞书展示稿：由 `docs/report/REPORT.md` 生成；飞书不渲染 Mermaid，原 3 张流程图已改为表格，7 列对比表已拆成两张窄表。

---

## 摘要

本项目在 Xilinx ZCU102（XCZU9EG：4×Cortex-A53 + 4 GiB PS DDR4 + 512 MiB PL DDR4）上部署 LLaMA2-7B AWQ 4-bit 推理。与 Linux + llama.cpp 的路线不同，本设计采用 **PS 裸机控制 + PL 整网数据流**：PS 只负责从 SD 卡加载权重、分词、写 AXI-Lite 寄存器和通过 UART 输出 token；PL 的 `DataPath_xN` 完成 QKV/FFN 矩阵乘、注意力、RoPE、RMSNorm、Softmax、SiLU、KV cache 和 greedy 采样。

当前实现已构建出可启动镜像：300 MHz 比特流 26,510,998 B（MD5 `36F244B5…`）、XSA 4,625,037 B、应用 ELF 674,280 B（18:03 重编，默认 300 MHz）、`BOOT.bin` 27,002,824 B（MD5 `A56390D5…`，17:14 的 225 MHz clock-test 镜像，尚未用新 ELF 重出），routed 时序 WNS **+0.014 ns**、WHS **+0.009 ns**，资源 LUT 31.55%、FF 22.46%、BRAM 12.34%、DSP 12.06%。**2026-12-14 已上板到 `Turn: 0`**：`LOAD0/1` 读满、`BANK_SUM` 与主机一致、prompt 编码合法、`maxLayer=31`（32 层全跑）；**但硬件 argmax 恒 0（token 0 = `<unk>`），225 MHz 降频试验仍为 0**。探针已确认 tag-35 logits 全为 fp16 qNaN（`7e00`），根因是 BD 的 datamover IP 只有 32 位地址，截断 `0x8_0000_0000` 起的高 2 GiB 模型段；`c_addr_width=40` 的修复版比特流重建中。因此**没有有效 tok/s**；串口打印的 `tps 4.2–4.7` 是坏输出下的循环速度，不能当性能结论。按 roofline 与上游同模型数据估计，正常输出后 decode 应在 **4–5 tok/s** 量级 `[估算]`，必须以实测替换。

本文档的贡献是把这个系统拆成可核对的技术单元：平台约束、权重格式、`DataPath_xN` 微架构、PS 运行时、构建与复位排障、实验方案，以及 ReAct 在端侧的两级 case study 设计。所有未完成部分保留为 `⬜`，不把估算写成实测。

### 当前状态一览

| 项 | 状态 | 证据/缺口 |
|---|---|---|
| 300 MHz 比特流 | ✅ | 26,510,998 B，MD5 `36F244B5…` |
| XSA / 平台 / BSP | ✅ | 4,625,037 B；FSBL/PMUFW 已出 |
| 应用 ELF | ✅ | 674,280 B（18:03；`ENABLE_PL_CLK_TEST=0`，默认 300 MHz） |
| `BOOT.bin` | ⚠️ | 27,002,824 B，MD5 `A56390D5…`；17:14 的 225 MHz 调试镜像，未用 18:03 ELF 重出 |
| 板上启动到 `Turn: 0` | ✅ | 2026-12-14；clock-test BOOT `A56390D5`；`LOAD0/1` 读满、`BANK_SUM` 一致、`maxLayer=31` |
| token 输出 / argmax | ❌ | argmax 恒 0 → `<unk>`；连续 20 个后软件主动中止 |
| 300 MHz decode tok/s | ⬜ | 输出无效；串口 `tps 4.2–4.7` 是坏输出循环速度，**不作性能** |
| 225 MHz 降频试验 | ❌ | PL0 75 MHz 已确认，argmax 仍 0；排除 300 MHz 时序为唯一原因 |
| 调试探针 bitstream | ✅ | 19:49 出 bit：26,510,998 B，MD5 `7298DFCA…`；WNS +0.020 / WHS +0.004 |
| 探针 logits | ❌ | `[dbg logits 7e00 7e00 7e00 7e00 argmax=0000]`：fp16 qNaN |
| qNaN 根因 | 🔧 | BD datamover 32 位地址截断高 2 GiB（`0x8_0000_0000`）；`c_addr_width=40` 修复版重建中 |
| 带宽利用率 / 功耗 | ⬜ | 无有效输出，暂不测 |
| ReAct T1 正式 100+100 | ⬜ | 旧 PetaLinux 卡/缓存未确认 |
| ReAct T2（EdgeLLM） | ⬜ | 需改 prompt 长度/stop/多轮 |
| Qwen3-8B 双核上板 | 🟡 | 已上板到 `QWEN_RT_BOOT`；AXI-Lite 因 `softReset` 复位极性挂死；修复脚本已修正，待重跑（`qwen/edgellm/docs/bringup-plan.md`） |

### 目录

1. 问题定义与目标  
2. 背景：decode 的 roofline  
3. ZCU102 平台约束  
4. 相关工作与方案选型  
5. 系统架构  
6. 权重格式与量化  
7. `DataPath_xN` 微架构  
8. PS 运行时与寄存器协议  
9. 构建与时序收敛  
10. 上板与 bring-up  
11. 实验设计  
12. 实验结果（占位）  
13. ReAct case study  
14. 讨论与限制  
15. 复现指南  
附录 A–E

---

## 1. 问题定义与目标

### 1.1 为什么端侧 LLM 推理难

自回归 decode 每生成一个 token，都要把模型权重完整读一遍。对 7B 模型，即使压到 4-bit，权重仍有约 3.3–3.5 GB；每 token 的算术量只有约 2×参数量 FLOP，算术强度约 1–2 FLOP/byte，远低于现代处理器的计算/带宽比。因此 decode 的瓶颈不是 DSP，而是 **内存带宽**：

```text
T_token ≈ max( W_bytes / B_eff , C_flops / P_eff )
```

其中 `W_bytes` 是每 token 需要读的权重与 KV 字节，`B_eff` 是有效带宽，`C_flops` 是每 token 计算量，`P_eff` 是有效算力。对 7B W4，第一项通常大一个数量级，所以设计目标是“让权重流得动”，而不是“堆更多 MAC”。

### 1.2 设计目标

| 目标 | 具体要求 |
|---|---|
| 模型 | LLaMA2-7B-chat，AWQ W4A16，group size 128，KV8 |
| 平台 | ZCU102，PS DDR4-only；不使用 PL DDR 放权重 |
| 控制 | PS 裸机，无 Linux、无网络；UART 作为唯一控制台 |
| 加速 | PL 跑完整 `DataPath_xN`，PS 不参与矩阵计算 |
| 可复现 | 从 RTL/BD 到 `BOOT.bin` 的命令、哈希、时序报告齐全 |
| 可评测 | 能测 TTFT、decode tok/s、带宽利用率、资源/时序；能扩展到 ReAct |

### 1.3 非目标

- 不做训练、不做反向传播。
- 不做多 batch / 多请求 serving；当前是单流、单轮（应用有 16 个 turn，但每轮 softReset，等价于独立单轮）。
- 不在本轮完成 Qwen3-8B 的板级部署；Qwen 双核只作为扩展章。
- 不在没有功率计时声称能效；Vivado 估算必须标注 `[估算]`。

---

## 2. 背景：decode 的 roofline

### 2.1 每 token 的字节账

LLaMA2-7B 的结构：32 层、32 个注意力头、head_dim 128、hidden 4096、FFN 11008、vocab 32000、无 GQA。AWQ W4A16 g128 的有效位宽为：

```text
4 bit (weight) + 16/128 bit (scale) + 4/128 bit (zero)
= 4.15625 bit/weight
= 0.51953125 B/weight
```

按 6.7B 参数估算，线性层权重约 3.3–3.5 GB；再加 lm_head、embedding 一行和 KV cache，每 token 的读取量在 **3.3–3.8 GB** 之间，取决于是否把 embedding/lm_head/KV 计入。DATE'25 论文用 3.31 GB/token 反推出 5.8 tok/s 的理论上限（19.2 GB/s ÷ 3.31 GB），这是本文采用的下界口径 `[论文]`。

### 2.2 ZCU102 的带宽上限

| 口径 | 带宽 | 说明 |
|---|---:|---|
| PS DDR4 2133 MT/s × 64-bit | **17.06 GB/s** | 当前工程静态配置 `[文档]` |
| PS DDR4 2400 MT/s × 64-bit | **19.2 GB/s** | 1-rank SODIMM 的现实上限 `[文档]` |
| 4×HP AXI @333 MHz ×128-bit | ~21.3 GB/s | 端口上限，高于 DDR，不是瓶颈 `[文档]` |
| PL DDR4 16-bit | 4.8 GB/s | 容量 512 MiB，本设计不用 `[文档]` |

因此 ZCU102 的 decode 上限大致是：

```text
17.06 GB/s × 0.85 ÷ 3.31 GB/token ≈ 4.38 tok/s
19.20 GB/s × 0.845 ÷ 3.31 GB/token ≈ 4.90 tok/s
```

若按本地权重文件上界 3.75 GB/token，则降到约 3.9–4.3 tok/s。**结论：预期 4–5 tok/s，和上游 KV260 的 4.9 tok/s 同量级；ZCU102 的 4 GiB 容量刚好够（高 2 GiB 放 2.109 GB 的 `llama0`，低 2 GiB 放 1.915 GB 的 `llama1` + 代码/BSS），但带宽略低。** `[估算]`

---

## 3. ZCU102 平台约束

### 3.1 器件与板卡

| 项 | 值 | 来源 |
|---|---|---|
| MPSoC | XCZU9EG-2FFVB1156E | `docs/board-reference.md:21-25` `[文档]` |
| PS | 4×Cortex-A53 + 2×R5F + Mali-400 | 同上 |
| PL | 274,080 LUT / 548,160 FF / 912 BRAM / **0 URAM** / 2,520 DSP | 同上 |
| PS DDR4 | 4 GiB，64-bit，J1 SODIMM | 同上 |
| PL DDR4 | 512 MiB，16-bit，4.8 GB/s | `docs/board-reference.md:47-56` `[文档]` |
| 启动卡 | J100，SD3.0 | `docs/board-reference.md:64` |
| 启动拨码 | SW6[4:1]=`1110`（仅 1 号 ON） | `docs/board-reference.md:70-79` |
| 串口 | J83，CP2108 port0，115200 8N1 | `docs/board-reference.md:83-91` |
| 电源 | J52，12 V | `docs/board-reference.md:101-104` |

### 3.2 为什么不用 PL DDR

ZCU104 的 `ps_pl` 变体把 7B 权重拆成 PS 2 GiB + PL 2 GiB，靠两份 GEMV 引擎并行做到 8–9 tok/s。ZCU102 的 PL DDR 只有 **512 MiB、16-bit、4.8 GB/s**：

- 容量只够 7B W4 权重的约 12.5%，放不下；
- 带宽只有 PS DDR 的约 28%，把热权重放过去会把 decode 拖慢；
- ZU9EG 没有 URAM，不能用片上 URAM 补容量。

因此 ZCU102 唯一合理目标是 **PS-DDR-only 的 kv260 变体**：权重全部在 PS 4 GiB DDR，PL 通过 4 个 HP 口直读。`[文档]`（`docs/zcu104-pspl-to-zcu102.md:39-51`）

### 3.3 平台约束对设计的直接影响

| 约束 | 设计后果 |
|---|---|
| 4 GiB PS DDR | 权重约 3.75 GiB + KV 264 MiB + 代码/BSS，必须裸机、必须精打细算 |
| 17.06–19.2 GB/s | decode 上限 4–5 tok/s；4 个 HP 口必须全开 |
| 0 URAM | KV/激活只能放 BRAM/分布式 RAM，容量紧 |
| 512 MiB PL DDR | 不参与权重池；只适合 KV/暂存（本设计未用） |
| 无 Linux/网络 | 只能 UART 控制；ReAct 的 Wikipedia 环境必须预录或放主机 |
| 300 MHz 余量薄 | WNS +0.014 ns；上板不稳先降频，不超频 |

---

## 4. 相关工作与方案选型

### 4.1 llama-fpga / DATE'25

上游 `llama-fpga`（`adamgallas/llama-fpga@bdd9020`）提供四个硬件变体：

| 变体 | 权重位置 | 上游实测 | 说明 |
|---|---|---:|---|
| `kv260/` | PS 4 GB RAM | ~5 tok/s | 与本文同模型、同量化；PS-DDR-only |
| `zcu104_pl/` | PL 4 GB DDR4 | ~4 tok/s | PL DDR 带宽/容量受限 |
| `zcu104_ps_pl/` | PS 2 GB + PL 2 GB | 8–9 tok/s | 双核/双通道并行 |
| `alveo_u250/` | 4 路 DDR4 | 18–19 tok/s | 数据中心板 |

DATE'25 论文（arXiv:2502.10659v1）报告 KV260 上 LLaMA2-7B AWQ W4/KV8：**4.9 tok/s、理论 5.8 tok/s、84.5% 带宽利用率、6.57 W（Vivado 估算）**；上下文 1024，单轮，prefill 不加速，只做 decode `[论文]`。

### 4.2 Hummingbird、LlamaF 与 llama.cpp

- **Hummingbird**（arXiv:2507.03308v2）：据其对比表，8B W4 在 19.2 GB/s 的 KV260 上约 4.8 tok/s；带宽翻倍到 34.1 GB/s 的 ZCU104 约 8.6，76.8 GB/s 的 U250 约 19.4。tok/s 几乎随带宽线性增长，说明 7–8B 的瓶颈就是权重流 `[论文]`（数字转引自仓库笔记，引用前需回原文核对）。
- **LlamaF**（arXiv:2409.11424v1）：ZCU102 上 TinyLlama-1.1B W8，205 MHz，1.5 tok/s；只用一个 HP 口，带宽利用率约 8%。教训是 **必须 4 个 HP 口全开**，单口会浪费板卡 `[论文]`。
- **llama.cpp 路线**（已归档）：ZCU102 PetaLinux + Qwen3-0.6B Q4_K_M 约 8.5/4.8 t/s（prompt/decode），Qwen3-4B 约 1.1/0.9 t/s；这是调试路径，不是同模型基线 `[文档]`（`bench/README.md:5-9`）。

### 4.3 选型结论

| 决策 | 选择 | 理由 |
|---|---|---|
| 权重位置 | PS DDR only | PL DDR 容量/带宽都不够 |
| RTL 变体 | kv260 `DataPath_xN.v` | 单核、4×128-bit HP，与 ZCU102 的 4 HP 对齐 |
| 控制面 | PS 裸机 | 4 GiB 内存要留给权重；无 Linux 依赖 |
| 量化 | AWQ W4A16 g128 + KV8 | 上游权重包现成；容量/带宽平衡 |
| 评测 | 同模型跨板 + 同板 CPU/GPU 参考 + roofline | 避免“不同模型/量化”的假加速比 |

---

## 5. 系统架构

### 5.1 总体框图

| 路径 | 组件 | 说明 |
|---|---|---|
| SD 卡 J100 → PS | `BOOT.bin`、`llama0/1.bin`、`tkz.bin` | FAT32 单分区；PS 用 FATFS 读入 |
| PS 内部 | `zcu102_sdk.c`：FATFS / tokenizer / 控制循环 | 4×A53 裸机，无 Linux |
| PS ↔ PL | `M_AXI_HPM0_FPD` → `smartconnect_ctrl` → `DataPath_xN/S00_AXIL` | AXI-Lite，基址 `0x100_0000_0000` |
| PL ↔ PS DDR | `DataPath_xN` 4×128-bit HP → `smartconnect_hp0..3` | 权重 / KV / 激活走 HP0..3 |
| PS ↔ 主机 | J83 UART0，115200 8N1 | 打印 token / 状态 |
| PS DDR4 | 4 GiB：低 2 GiB + 高 2 GiB | 模型 / KV / 激活 |

### 5.2 PS/PL 分工

| 侧 | 做什么 | 不做什么 |
|---|---|---|
| PS | 读 SD 权重、tokenizer、写 AXI-Lite、轮询 token、UART 打印、计时 | 不做矩阵乘、不做 attention |
| PL | QKV/FFN GEMV、attention、RoPE、RMSNorm、Softmax、SiLU、KV cache、greedy 采样 | 不读 SD、不做分词、不做网络 |

### 5.3 地址空间

| 范围 | 用途 | 证据 |
|---|---|---|
| `0x0000_0000 - 0x7FFF_FFFF` | 低 2 GiB：vectors/text/data/BSS（含 `region_0` = `llama1.bin` 暂存区） | `lscript.ld:38-44` |
| `0x8_0000_0000 - 0x8_7FFF_FFFF` | 高 2 GiB：`llama0.bin` 原始镜像 | `zcu102_sdk.c:60`、`lscript.ld:44` |
| `0x100_0000_0000 + 0..0xFFFF` | EdgeLLM AXI-Lite（64 KiB） | `create_bd_edgellm_zcu102.tcl:182-189` |
| `0xFF5E00C0` | PL0 ref control（仅 `ENABLE_PL_CLK_TEST=1` 时改） | `zcu102_sdk.c:54,57` |

`llama0.bin` 必须整段落进高 2 GiB；`llama1.bin` 落在低 DDR 的 `0x36000`（`SECOND_BANK_BASE`），不是 `&region_0` 的起始地址。`region_0` 数组只是覆盖该窗口的暂存区，链接脚本用 `ASSERT`/运行时检查保证覆盖。`[实测]`（`zcu102_sdk.c:72,91,196-203`）

### 5.4 AXI 拓扑

- **控制**：`M_AXI_HPM0_FPD → smartconnect_ctrl → datapath_0/S00_AXIL`，地址 `0x100_0000_0000`，range 64 KiB。
- **权重**：`datapath_0/m_axi_hp_0_0..3 → smartconnect_hp0..3 → S_AXI_HP0..3_FPD`，每口 128-bit。
- **时钟**：PS `pl_clk0` 99.990005 MHz → `clk_wiz_0` → 299.970015 MHz；所有 PL AXI 口与 core 同一时钟域。
- **复位**：`rst_axi_0` 由 `pl_resetn0` 驱动，复位 5 个 smartconnect；`proc_sys_reset_0` 的 `ext_reset_in = pl_resetn0 AND datapath_0/softReset`，只复位数据面。两个 `proc_sys_reset` 都是 **低有效**（`C_EXT_RESET_HIGH=0`、`C_AUX_RESET_HIGH=0`）。

证据：`scripts/create_bd_edgellm_zcu102.tcl:78-179`；`docs/zcu104-pspl-to-zcu102.md:120-149`。

### 5.5 启动链与 SD 布局

```text
BootROM → FSBL → PMUFW → bitstream → app ELF (EL3)
```

`BOOT.bin` 由 `bootgen` 按 BIF 生成：

```text
[bootloader, destination_cpu=a53-0] fsbl.elf
[pmufw_image] pmufw.elf
[destination_device=pl] edgellm_300mhz.bit
[destination_cpu=a53-0, exception_level=el-3] zcu102_edgellm_app.elf
```

SD 根目录四件（FAT32 单分区）：

| 文件 | 字节 | SHA256 |
|---|---:|---|
| `BOOT.bin` | 27,002,824 | `D5C9E5FA…DCF47B4B` |
| `llama0.bin` | 2,109,472,768 | `45BB125D…B5C2C093` |
| `llama1.bin` | 1,915,437,056 | `7E947C15…AD294AFE` |
| `tkz.bin` | 433,869 | `50A52EF8…63ECE361` |

FSBL 会清零 1.79 GiB `.bss`，所以 `Hello World` 前有数十秒停顿，不是死机。`[文档]`（`docs/board-guide.md:44`）

### 5.6 端到端工作流

1. 上电，FSBL 读 SD 的 `BOOT.bin`，加载 PMUFW、比特流、ELF。
2. 应用初始化 UART/FATFS，检查高 DDR 可写（64 个 64-bit 模式）。
3. 把 `llama0.bin` 读入 `0x8_0000_0000`，把 `llama1.bin` 读入 `0x36000`；读回求和做完整性检查。
4. 读 `tkz.bin` 构建 tokenizer，排序 vocab。
5. 每轮：写 `0xC0=1` 软复位 → 读回 `0x0C` 确认 AXI-Lite 活着 → 从 UART 读 prompt → 加 `[INST]…[/INST]` → 编码 → 逐 token 写 `0x00` 做 prefill → 写 `0x80=1` 启动 decode → 轮询 `0x04` 读 token → UART 打印。
6. 重复 `NUM_TURN=16` 轮。

---

## 6. 权重格式与量化

### 6.1 模型配置

| 项 | 值 | 来源 |
|---|---|---|
| 模型 | `meta-llama/Llama-2-7b-chat-hf` | `gen_bin.ipynb` cell 1 `[文档]` |
| 层数 | 32 | `LLaMA2_7B.scala:5` |
| 头数 / head_dim | 32 / 128 | 同上 |
| hidden / FFN | 4096 / 11008 | 同上 |
| vocab | 32000 | 同上 |
| 上下文 | 1024 token | `EdgeLLMInst.scala` `maxToken=1024`；上游 README 限制 |
| 量化 | AWQ GEMV，W4A16，g128，zero_point=True，SCALE_UP=4 | `gen_bin.ipynb` cell 1 |
| 特殊路径 | `mlp.down_proj` 不做 AWQ 校准，走 pseudo-quantize / 稀疏 AXPY | `gen_bin.ipynb` `modules_to_not_convert`；`model2bin.py:167-199` |

### 6.2 4-bit 权重怎么打包

`model2bin.py` 的打包目标是让 PL 侧每拍都能拿到连续的 512-bit 数据，避免逐组读 scale/zero 的小包：

- 每个 group 128 个权重；
- 权重 4-bit，scale 16-bit，zero 4-bit；
- `pack_weight_scale_zero_fast()` 按 `bankLen=128` 把 zero、scale、weight 交错排列：每 64 B zero，后跟 4 组（64 B scale + 2048 B weight）；
- zero/scale 各 64 B = 512 bit，正好是一个 AXI 事务；weight 2048 B 拆成 32 个 512-bit 事务；
- 权重文件按 8 KiB page 对齐（`PAGE_SIZE=8192`），便于 DataMover 大突发。

证据：`model2bin.py:55-130,202-232`；`GenMemCmdLenAlign.scala:24,79`（`pageSize=8192`）；`GenMemCmdLen.scala:19-46`（各段字节数）。

### 6.3 两个 bank 怎么切

`gen_bin.ipynb` 对 kv260 变体调用：

```python
quant_model = LlamaModelFromAWQ(model.model, 128, 1, [4, 1], SCALE_UP=4)
first_pack  = quant_model.gen_model_bin_first_half(1024, 0)
second_pack = quant_model.gen_model_bin_second_half(1024, 0)
```

- `llama0.bin` = embedding + 第 0–15 层；
- `llama1.bin` = 第 16–31 层 + final norm + lm_head；
- 两个文件都包含每层的 KV cache 预留区和 scale-zero pack；
- `llama0` 放高 2 GiB，`llama1` 放低 DDR 的 `0x36000`，对应 RTL 的 `AddressRemap`。

### 6.4 KV cache 与 KV8

每层每头：

```text
K cache: headDim × maxToken = 128 × 1024 = 131,072 B
V cache: 131,072 B
K/V scale+zero: 4 × maxToken × 2 = 8,192 B
合计: 270,336 B/层/头
× 32 头 × 32 层 = 276,824,064 B = 264 MiB
```

这与 DATE'25 论文的 264 MB KV cache 口径一致 `[论文]`。KV8 让 KV 只占 FP16 的一半，是 1024 ctx 能塞进 4 GiB 的关键之一。

### 6.5 比特账

| 项 | 值 | 说明 |
|---|---:|---|
| 权重有效位宽 | 4.15625 bit | 4 + 16/128 + 4/128 |
| 每权重字节 | 0.51953125 B | 4.15625/8 |
| 7B 线性权重 | ~3.3–3.5 GB | 取决于是否含 embedding/lm_head |
| KV cache | 264 MiB | 1024 ctx，KV8 |
| 两个模型文件合计 | 4,024,909,824 B | `llama0` + `llama1`，含 KV 预留 |
| 预期每 token 读取 | 3.31–3.75 GB | 论文口径 3.31；本地文件上界 3.75 |

---

## 7. `DataPath_xN` 微架构

> 本节以 **kv260 生成的 `DataPath_xN.v`**（单核、4×128-bit HP）为准。上游 `EdgeLLMInst.scala` 当前活动配置是 `numOfCore=2`、`DMA_SPLIT=[1,1]` 的另一变体，不能把它的顶层参数直接套到 ZCU102 构建。

### 7.1 顶层与多核

`DataPath_xN` 是一个参数化的多核外壳：

- `numOfCore` 个 `DataPath` 核；
- 每核可选 `m_axi`（单口）或 `m_axi_hp`（多口）；
- `sync` 决定多核是否同钟；不同步时每核有独立 `core_clk/core_rstn`；
- 多核通过 `c2c` 环做 AllGather/AllReduce；
- AXI-Lite 控制口 `S00_AXIL` 和 token 流由外壳分发到各核。

ZCU102 使用 kv260 的 **单核 + 4 HP** 配置：`m_axi_hp_0_0..3` 四个 128-bit 主口，对应 PS 的 `S_AXI_HP0..3_FPD`。本仓库引入的 `kv260_vivado.srcs/.../DataPath_xN.v` 为 2,087,775 B（43,267 行）。`[文档]`（`DataPath_xN.scala:143-247`；`docs/zcu104-pspl-to-zcu102.md:26-33`；BD TCL）

| 阶段 | 模块 | 作用 |
|---|---|---|
| 命令 | `GenMemCmd` | 生成层 / 权重 / KV 的读命令 |
| 搬运 | AXI DataMover | 从 4×HP 读权重 / 激活 |
| 解包 | `BusIn` | 4-bit 解包 + scale/zero 反量化 |
| 矩阵乘 | DOT 引擎 | 128-lane FP16 点积 |
| 注意力 | Attention | RoPE / QK / Softmax / KV8 |
| 归一化 | RMSNorm / MLP / 残差 | 层内后处理 |
| 输出 | LM Head + GreedySampler | argmax → token 回 PS |

这是简化后的单向视图；实际还有 KV cache 回写、残差和多层循环。

### 7.2 命令生成与数据搬运

`GenMemCmdLenAlign` 是“权重读取命令生成器”：

- 输入 token（prefill/decode）和层状态；
- 输出 MM2S/S2MM 命令：读权重、读 KV、写 KV、写 scale/zero；
- 命令按 512-bit 总线、8 KiB page 对齐；
- 每层覆盖：attn LN scale → Q/K/V 权重 → K/V cache → attnO → MLP LN scale → gate/up/down；最后一层之后再加 final norm 与 lm_head。

`AXIDataMoverWrapper` / `SplitAxiDatamover` 负责把命令变成 AXI 突发；kv260 变体把 512-bit 内部流拆成 4×128-bit HP。`[文档]`（`GenMemCmd.scala`、`DataPath.scala:163-176,254-329`）

### 7.3 BusIn：权重解包与反量化

`BusInSubModNew` 是权重进入计算阵列的入口：

- 接收 512-bit AXI 流；
- 按 `tuser` 标签区分：token、KV、dense 权重、sparse 权重、LN scale；
- `Int4Int8FP16Conv` 把 4-bit 权重 + 4-bit zero + 16-bit scale 反量化成 FP16；
- 对 KV 走 int8 反量化；
- 预缩放（`Fp16ScaleDown`）把激活按维度缩放，避免后续累加溢出；
- 输出 `wkv` 流给 DOT 引擎。

`[文档]`（`BusInSubModNew.scala:10-230`；旧版 `BusInSubMod.scala:12-240`；`convert/Int4Int8FP16Conv.scala`）

### 7.4 DOT / GEMV 引擎

`MulAddSGNew` 是 128-lane 的 FP16 点积/矩阵乘引擎：

- `parallelBit = 16 × 128 = 2048`，即每拍 128 个 FP16；
- 按 `sgSplit=4` 拆成 4 个 bank（每 bank 32 lane），由 `Fp32AccEngine` 汇总；
- 权重从 `wkv` FIFO 流入，激活从 `vecIn` 流入；
- 通过 `XilinxFloatIPCollection` 例化 `fp16mul6`、`fp16add6`、`fp16acc16` 等 IP；
- 支持 dense dot、sparse dot、AXPY 三种模式。

上游 DATE'25 的 VPU 是 128 个 FP16 MAC、266 DSP；本设计综合出 304 DSP（12.06%），量级一致 `[论文]` + `[实测]`（`edgellm_utilization.rpt:124`）。

### 7.5 Attention 流水

`AttnSubMod` 把注意力的串行链路拼起来：

```text
dotOut → RoPE → QK^T → softmax → (V) → quant → 输出
```

- `SerialRoPE`：按 `headDim=128`、`ropePoint=16384` 生成 cos/sin，旋转 Q/K；
- `QKMul`：Q·K^T，除以 `sqrt(headDim)`；
- `SerialSafeSoftmax`：三遍（max → sum exp → normalize），支持 1024 序列；
- `QuantWrapper`：K/V 量化成 int8，写回 KV cache；
- 输出 `softmaxOut`、`quantZero`、`quantScale`、`afterQuant`。

`[文档]`（`AttnSubMod.scala:12-178`；`rope/SerialRoPE.scala`；`attn/SerialSafeSoftmax.scala`）

### 7.6 Norm / MLP / 残差

- `NormSubModNew`：`SquareSum` 算平方和，`RMSLayerNorm` 做归一化；多核时用 `ReduceFilter` 合并；
- `SiluFp32`：SiLU 激活；
- `ResidualBuffer` / `SerialResAdd`：残差加；
- `VecOutSubMod`：把 DOT 输出、norm 输出、残差、KV 等按 tag 分流到下一级；
- `KvScaleZeroPacker`：把 KV 的 scale/zero 按 512-bit 打包写回。

`[文档]`（`NormSubModNew.scala`；旧版 `NormSubMod.scala:10-103`；`VecOutSubMod.scala`；`residual/SerialResAdd.scala`）

### 7.7 采样

`GreedySampler` 是纯硬件 argmax：

- 输入 logits 流（FP16）；
- 维护当前最大值和 index；
- 遍历 `vocabSize=32000` 个 logits；
- 输出 `argmax`（16-bit）和 valid；
- `endOfDecode` 目前固定为 0，EOS 由 PS 侧判断 token==2。

`[文档]`（`mlp/GreedySampler.scala:9-83`；`DataPath.scala:519-525`）

### 7.8 层调度与 tag

`StateGen` / `GenCfg` 负责每层的状态推进：

- prefill：逐 token 写入，最后一 token 用 `0x0005_0000` 标记；
- decode：每生成一个 token，写 `0x0009_0000`，再写 `0x80=1`；
- 层计数 `0x20` 可读，用于确认当前跑到第几层；
- `softReset` 清空 KV/状态，开始新一轮。

关键 **tensor tag**（`LLaMA2_7B.scala:60-100`）：

| tensor tag | 含义 |
|---:|---|
| 0/1/2 | prefill / last prefill / decode token |
| 3/4 | attention LN 平方和 / LN 输出 |
| 5/6/7 | Q / K / V 投影 |
| 8/9 | Q RoPE / K RoPE |
| 10/11 | K 量化 / V 量化 |
| 12/13 | QK local / QK cache |
| 14/15 | softmax 输出 / QKV 合并 |
| 16 | attention 输出投影（attnO） |
| 20/21 | MLP LN 平方和 / LN 输出 |
| 22/24/25 | gate 投影 / up 投影 / SiLU(gate)×up |
| 31 | MLP 输出（down + 残差） |
| 32/34/35 | logits LN 平方和 / LN 输出 / logits |

注意：`param` tag 是**另一套编号**（3=attn LN scale，4=Q，5=K，6=K cache，7=V，8=V cache，9/10=KV scale/zero，11=attnO，12=MLP LN，15/16/17=gate/up/down，18/19=final LN/lm_head）。tensor tag 与 param tag 不能混用；改模型结构时必须同步改两套 tag map，不能只换权重。

### 7.9 资源与时序（修正版）

来自 `build/llama2-7b/vivado/edgellm_rst_bd/edgellm_utilization.rpt` 与 routed timing summary `[实测]`：

| 资源 | 用量 | 占比 |
|---|---:|---:|
| CLB LUT | 86,476 | 31.55% |
| LUT as Logic | 69,331 | 25.30% |
| LUT as Memory | 17,145 | 11.91% |
| CLB Registers | 123,127 | 22.46% |
| CARRY8 | 4,103 | 11.98% |
| Block RAM Tile | 112.5 | 12.34% |
| RAMB36 | 103 | 11.29% |
| RAMB18 | 19 | 1.04% |
| DSP48E2 | 304 | 12.06% |
| URAM | 0 | ZU9EG 无 URAM |
| MMCM | 1 | 25.00% |

时序：

| 指标 | 值 |
|---|---:|
| WNS | **+0.014 ns** |
| WHS | **+0.009 ns** |
| WPWS | +0.167 ns |
| TNS / THS | 0.000 / 0.000 |
| 失败端点 | 0 |
| 总端点 | 430,318 |
| 结论 | `All user specified timing constraints are met.` |

300 MHz 余量非常薄。上板若不稳定，先降 290/280 MHz 重出，不要超频。

---

## 8. PS 运行时与寄存器协议

### 8.1 启动流程

`main()` 的顺序（`zcu102_sdk.c:169-435`）：

1. `init_platform()`；
2. **可选降频实验**：`ENABLE_PL_CLK_TEST`（默认 0）置 1 时，代码把 `PL0_REF_CTRL` 从 100 MHz 降到 75 MHz（PL ~225 MHz），用于判断 300 MHz 时序是否导致挂死；默认路径保持 300 MHz；
3. 检查 `region_0` 是否覆盖 `0x36000..0x36000+second_bank`；
4. 打印 `Hello World`、地址、高 DDR 探针；
5. `Xil_Out32(0x0C,77)` 读回，确认 AXI-Lite 活着；
6. 挂载 FATFS，读 `llama0.bin` 到高 DDR，读回求和；
7. 读 `llama1.bin` 到 `0x36000`，读回求和；
8. `Xil_DCacheFlush()`；
9. 读 `tkz.bin` 构建 tokenizer，排序 vocab；
10. 进入 16 轮 prompt/decode 循环。

### 8.2 内存布局与链接脚本

| 段 | 位置 | 说明 |
|---|---|---|
| `.text/.data` | 低 DDR 起始 | 代码、常量、BSP |
| `.bss` + `region_0` | 低 DDR，覆盖 `0x36000` 起的 netlist bank | `region_0[second_bank+0x2000]`；数组起点由链接器决定，运行时检查覆盖 |
| heap/stack | 低 DDR，`.bss` 之后 | `_HEAP_SIZE=0x2000`、`_STACK_SIZE=0x2000` |
| `llama0.bin` | `0x8_0000_0000` | 高 2 GiB，运行时 `f_read` |
| AXI-Lite | `0x100_0000_0000` | Device 映射，non-cacheable |

`lscript.ld:38-47`；BSP 的 `translation_table.S` 把 `0x1000000000` 映射为 Device `[文档]`（`docs/zcu104-pspl-to-zcu102.md:77-88`）。

### 8.3 Tokenizer

- `tkz.bin` 是 llama2.c 风格的 vocab：`max_token_length`、`vocab_scores`、每个 token 的长度和字符串；
- `build_tokenizer()` 把整个文件读进 `vocab_space`；
- `sort_vocab()` 按字符串排序，`str_lookup()` 二分查找；
- `encode()` 做 BPE 合并，`decode()` 把 token 转成字节；
- `VOCAB_SIZE=32000`，与 LLaMA2-7B 一致。

### 8.4 寄存器协议

| 偏移 | 访问 | 位 | 含义 |
|---|---|---|---|
| `0x00` | W | bits 15..0 | token id |
| `0x00` | W | bit 16 | token valid |
| `0x00` | W | bit 17 | prefill token |
| `0x00` | W | bit 18 | last prefill token |
| `0x00` | W | bit 19 | decode token |
| `0x04` | R | bits 15..0 | token count |
| `0x04` | R | bits 30..16 | argmax index (15-bit legacy) |
| `0x04` | R | bit 31 | argmax valid |
| `0x08` | R | bit 0 | prefill active |
| `0x0C` | RW | 32 | testReg（写 77 读回） |
| `0x20` | R | bits 7..0 | layer count |
| `0x80` | W | bit 0 | argMaxVldClr |
| `0xC0` | W | bit 0 | softReset |

证据：`AxiLiteCtrl.scala:50-116`；`docs/edgellm-zcu102.md:21-29`。

另有未在 SDK 主循环使用的寄存器：`0x10`（写 `destTokenCnt` / 读 `timer`，`AxiLiteCtrl.scala:127-128`）、`0x24`（`cmdSel`，`:55`）、`0x44`（`magicNum=77`，`:117`）；当前 SDK 还读 `0x28–0x38` 做 logits 调试打印，这不属于稳定协议。

SDK 的写法是：

```c
Xil_Out32(BASE+0x00, 0x00030000 + tok);  // prefill
Xil_Out32(BASE+0x00, 0x00050000 + tok);  // last prefill
Xil_Out32(BASE+0x00, 0x00090000 + tok);  // decode
Xil_Out32(BASE+0x80, 1);                 // start decode
```

### 8.5 prefill / decode 循环

- prefill：对 prompt 的每个 token 写 `0x00`，最后一个用 `0x0005`；
- decode：轮询 `0x04` 直到 bit31=1，取 `(reg>>16)&0x7fff` 作为 token；
- 把 token 写回 `0x00`（`0x0009`），写 `0x80=1`，继续；
- 遇到 token==2（EOS）或连续 20 个 `<unk>`（token 0）中止；
- 每轮结束打印 `Elapsed PS ... tps ... total token ...`。

### 8.6 当前调试改动与测量口径问题

截至 2026-12-14 18:02 的 `zcu102_sdk.c` 是 **bring-up 调试版**：保留可选降频宏（默认关闭）、调试打印和不够精确的 tps 口径。源码默认 `ENABLE_PL_CLK_TEST=0`，即 300 MHz；但当前卡上的 `BOOT.bin` 是 17:14 的 225 MHz 调试镜像。

构建时间线：

| 时间 | 产物 | 说明 |
|---|---|---|
| 16:51 | `zcu102_sdk.c` | 降频块无条件执行 |
| 17:14 | ELF + `BOOT.bin` | 225 MHz 调试镜像（`make_boot_clk225.log`） |
| 18:02 | `zcu102_sdk.c` | 加 `ENABLE_PL_CLK_TEST=0`，源码默认 300 MHz |
| 18:03 | ELF | 300 MHz 默认，674,280 B |
| — | `BOOT.bin` | ⬜ 未用 18:03 ELF 重出 |

1. **可选 PL0 降频**：`ENABLE_PL_CLK_TEST`（`:57`，默认 **0**）置 1 时，`PL0_REF_CTRL=0xFF5E00C0`，`(v & ~0x3F00) | (20<<8)`，按代码注释换算 PL 约 225 MHz（`:174-189`）。默认 0 时保持 300 MHz；只有置 1 的调试构建才是 ~225 MHz。`[文档]`
2. **`MAX_PROMPT_LEN=64`**：prompt 最多 63 字符，ReAct 的长轨迹放不下。`[实测]`（`:129`）
3. **`MAX_DECODE_LEN=1000`**：每轮最多 1000 token，ReAct 需要更早停止。`[实测]`（`:130`）
4. **`tps` 口径不对**：`tCur` 在 encode 之后、prefill 之前重新取（`:364`），`tEnd` 在 decode 之后（`:423`），所以 `tUsed` 覆盖 **prefill + decode**，不含 encode；`token_cnt` 在 prefill 循环里也自增，**包含 prompt token**。打印的是“总 token / (prefill+decode)”，不是 decode tok/s。`[实测]`（`:350-354,364-427`）
5. **调试打印**：`[dbg first reg04=...]`、`[dbg logits ...]` 读 `0x28–0x38`，仅 bring-up 用，不属于稳定寄存器协议。

正式性能测试前必须：
- 确认 `ENABLE_PL_CLK_TEST=0`（或移除该宏与代码块）；
- 拆分 `t_encode / t_prefill / t_decode / t_first_token`；
- 只统计生成的 token 数；
- 记录每 token 时间戳（可选 CSV）。

---

## 9. 构建与时序收敛

### 9.1 工具链

| 用途 | 工具 | 路径 |
|---|---|---|
| Vivado / HLS | Vivado 2026.1 | `E:\Vivado\2026.1` |
| 裸机平台/应用 | Vitis Unified 2026.1.1 | `G:\BaiduNetdiskDownload\2026.1.1` |
| bootgen | 2026.1.1 | 同上 |
| 主机 Python | `uv` | `C:\Users\86187\.local\bin\uv.exe` |

两套 AMD 树不要混用：Vivado 树没有 `aarch64-none-elf-gcc`；Vitis Unified 才有。

### 9.2 BD 构建

`scripts/create_bd_edgellm_zcu102.tcl`：

- 器件 `xczu9eg-ffvb1156-2-e`，board part `xilinx.com:zcu102:part0:3.4`；
- 引入上游 `DataPath_xN.v`；
- 重建 `AxiDatamover128b40` 与 FP IP（KV260 的 `.xci` 锁在 `xck26/2022.2`，不能复用）；
- PS `zynq_ultra_ps_e:3.5`，开 `M_AXI_HPM0_FPD` + `S_AXI_HP0..3_FPD`；
- `clk_wiz_0`：99.990005 MHz → 300 MHz；
- 两个 `proc_sys_reset` 低有效；`util_vector_logic_0` 为 `and`；
- AXI-Lite 地址 `0x1000000000`，range 64 KiB。

### 9.3 综合与实现

- 35 个 OOC 综合 + 顶层综合；0 ERROR / 0 CRITICAL WARNING（BD 的 `[BD 41-737]` 是参数只读警告，不是失败）；
- `EDGELLM_RESULT=OK`；
- WNS +0.014、WHS +0.009，`All user specified timing constraints are met.`；
- 资源见 §7.9。

构建日志：`build/llama2-7b/vivado/edgellm_rst_bd/build.log:3601-3613`；利用率：`edgellm_utilization.rpt`；时序：`impl_1/edgellm_bd_wrapper_timing_summary_routed.rpt:143-152`。

### 9.4 Vitis 平台/BSP/ELF

```bat
call F:\FPGA\scripts\vitis_app_env.bat
vitis -s F:\FPGA\edgellm\zcu102_app\scripts\create_platform.py
vitis -s F:\FPGA\edgellm\zcu102_app\scripts\create_app.py
```

- 平台 `zcu102_edgellm` 来自 `build/export/edgellm_bd.xsa`（1,081,664 B）；`build/export/edgellm_300mhz.xsa`（4,625,037 B）是含比特流的 routed XSA；
- UART0 作 stdout/stdin；
- `xilffs.fs_interface=SD`；
- ELF 674,280 B（18:03 重编），text 192,544 / data 3,408 / bss 1,916,590,768。

### 9.5 `BOOT.bin`

```powershell
pwsh -File F:\FPGA\edgellm\zcu102_app\scripts\make_boot_bin.ps1 `
  -Elf F:\FPGA\edgellm\zcu102_app\ws\zcu102_edgellm_app\build\zcu102_edgellm_app.elf `
  -Bit F:\FPGA\build\export\edgellm_300mhz.bit
```

FSBL/PMUFW 默认取平台导出件，必须与 EdgeLLM XSA 同源。当前 `BOOT.bin` 27,002,824 B，MD5 `A56390D5…`，是 17:14 的 **225 MHz 调试镜像**，包含旧 ELF 与 300 MHz 比特流。18:03 重编的 ELF 已默认 300 MHz，但**尚未重出 BOOT**；重出后哈希会变，必须重新记录（§8.6）。`[实测]`（文件哈希/时间戳）`[文档]`（`make_boot_clk225.log`）

### 9.6 复现命令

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

当前 `sd/BOOT.bin` 是 17:14 的 225 MHz 调试镜像；用 18:03 的 300 MHz ELF 重出后，`BOOT.bin` 的 MD5 会变，必须重新记录并更新本文档。

---

## 10. 上板与 bring-up

### 10.1 制卡与启动

| 项 | 设置 |
|---|---|
| SD 卡 | ≥16 GB，MBR，单分区 FAT32 |
| 根目录 | `BOOT.bin`、`llama0.bin`、`llama1.bin`、`tkz.bin` |
| 卡槽 | J100 |
| 拨码 | SW6[4:1]=`1110`（仅 1 号 ON） |
| 串口 | J83 CP2108 port0，115200 8N1 |
| 电源 | J52 12 V |

### 10.2 预期串口

```text
Hello World
Successfully ran Hello World application
EdgeLLM ZCU102: EDGELLM_BASE_ADDR = 0x1000000000
region_0: 0x..., 1915437056 B
region_0 stage: 0x36000, 1915437056 B (netlist bank base)
region_1: 0x800000000, 2109472768 B
High DDR probe OK
77
77
77
Loading LLama2-7B...
...
Load Finish!
Init tokenizer...
Init Finish!
Sort Finish!
Turn: 0, User Prompt:
```

`77 / 77 / 77` 的来历：第一次写 `0x0C=77` 并读回；第二次是写 `0xC0=1` 软复位后读回 `0x0C`（未重写，验证 softReset 没清 testReg）；第三次再写读。出现即说明 `S00_ACLK/S00_ARESETN` 活着、AXI-Lite 可读写。`[文档]`（`docs/board-guide.md:46-65`；`zcu102_sdk.c:228-238`）

2026-12-14 实测还打印：`LOAD0 fr=0 br=2109472768`、`BANK0_SUM=e0700c3c`、`LOAD1 fr=0 br=1915437056`、`BANK1_SUM=3237cba3`、`maxLayer=31`；但 `reg04[30:16]=0`，输出 20 个 `<unk>` 后中止。`[实测]`（`PROGRESS.md:10-24`）

### 10.3 复位极性 bug（已修正）

2026-12-08 上板时，串口到 `High DDR probe OK` 后第一次 AXI-Lite 写挂死。根因是两处 BD 配置：

1. `proc_sys_reset` 的 `C_EXT_RESET_HIGH` 默认 1（高有效），而 `pl_resetn0` 空闲为 1、`softReset` 低有效；接进高有效 `ext_reset_in` 等于永久复位。
2. 合并 `pl_resetn0` 与 `softReset` 的 `util_vector_logic` 写成了 `or`，参考设计是 `and`；OR 会让软复位脉冲静默失效。

修正后：两个 `proc_sys_reset` 都 `C_EXT_RESET_HIGH=0`、`C_AUX_RESET_HIGH=0`；`util_vector_logic_0` 为 `and`。生成后的 xci 落盘值已验证（`value_src=propagated`），不能只看 `[BD 41-737]` 警告。`[文档]`（`docs/zcu104-pspl-to-zcu102.md:120-222`）

### 10.4 高 DDR 探针

`region1_probe()` 在 `0x8_0000_0000` 写 64 个 64-bit 模式并读回，确认高 2 GiB 可写。失败时不要改应用，先查：

- FSBL 是否保留 `PSU_DYNAMIC_DDR_CONFIG_EN=1`；
- SODIMM 是否 4 GiB、是否被正确训练；
- `lscript.ld` 的 `psu_ddr_1_MEM_0` 是否覆盖 `0x8_0000_0000`。

### 10.5 当前状态（2026-12-14 实跑）

**已通过：**

- `LOAD0 fr=0 br=2109472768`、`LOAD1 fr=0 br=1915437056`，两段权重都读满；
- `BANK0_SUM=e0700c3c`、`BANK1_SUM=3237cba3`，与主机端一致；`BANK0_HEAD`/`BANK1_HEAD` 与源文件首 16 B 一致；
- prompt token `1 518 25580 29962 ...` 是合法 LLaMA2 `[INST]` 编码；
- `maxLayer=31`，32 层全部执行；`layerCnt=0` 是计数器回卷，正常；
- 串口到 `Turn: 0`，PL 确实在跑。

**未通过：**

- 每个 token 的 `reg04[30:16]`（argmax）都是 0，`decodeTk=0`，输出 20 个 `<unk>` 后软件主动中止；
- 串口 `tps ≈ 4.2–4.7` 是**坏输出下的循环速度**，不是有效 decode 性能；
- 225 MHz 降时钟试验已确认生效（`PL0_REF_CTRL before=0x01010f00`、`after=0x01011400`），argmax 仍为 0，因此 300 MHz `szPacker` +0.014 ns 路径不是唯一原因；
- 长 prompt 测试被串口回显污染；即使 `n=50` 仍为 0，短 prompt 的 K/V scale 窗口暂不作为主因。

**根因已确认（2026-12-14 19:49 探针）：** tag-35 logits 读出 `7e00 7e00 7e00 7e00`，即 **fp16 qNaN**；`argmax=0000`。这不是 `GreedySampler` 的 index 路径问题，而是 final logits 本身为 NaN。根因是 BD 里 datamover IP 的地址位宽只有 **32 位**，模型高 2 GiB（PS `0x8_0000_0000` 起）被截断成 `0x0`，读到错误数据；修复脚本把 `c_addr_width` 改为 **40** 并加 xci 校验，修复版比特流重建中。探针网表 `DataPath_xN_debug.v` 在 `DataPath` 内抓前 4 个 tag-35 `node_allReduceOut` 和 `sample_argmax`，经 AXI-Lite `0x28–0x38` 读出；19:49 出 `edgellm_dbg_300mhz.bit` 26,510,998 B，MD5 `7298DFCAD427FD05981CD366E8C7F40F`，WNS **+0.020** / WHS **+0.004**；探针 BOOT `242DD8E9…` 已写 `LLAMA300` 卡。

**当前卡：** `BOOT.bin` 27,002,824 B，MD5 `A56390D5…`，是 17:14 的 225 MHz clock-test 镜像；18:03 的 300 MHz ELF 已重编但**未重出 BOOT**。**没有有效 tok/s、带宽、功耗数据。**

---

## 11. 实验设计

### 11.1 研究问题

| RQ | 问题 | 假设 |
|---|---|---|
| RQ1 | ZCU102 上 LLaMA2-7B AWQ 4-bit 的 decode 吞吐是多少？ | 4–5 tok/s `[估算]` |
| RQ2 | 离 roofline 有多远？ | 带宽利用率 ≥80% 才算把 4 HP 用起来 |
| RQ3 | 与 CPU/GPU/上游 FPGA 比是什么水平？ | 同模型接近 KV260 4.9；GPU 绝对更快但功耗高 |
| RQ4 | ReAct agent 闭环在板上是否可行？ | T1 可行；T2 受 1024 ctx/prefill 限制，可能只能短程 |

> 当前板上 argmax 恒 0、输出 `<unk>`；RQ1/RQ2/RQ3 的吞吐对比必须等 logits/sampler 修复后才有意义。RQ4 的框架级 T1 可独立进行。

### 11.2 基线矩阵

| 基线 | 平台 | 模型/量化 | 作用 | 注意 |
|---|---|---|---|---|
| B0 | 解析 roofline | LLaMA2-7B W4 | 理论上限 | 不是实测 |
| B1 | KV260（论文/上游） | LLaMA2-7B AWQ 4-bit | 同模型跨板 | 4.9 tok/s，19.2 GB/s |
| B2 | ZCU102 A53 CPU | llama.cpp + Q4_K_M/Q4_0 | 同板软件基线 | 若 PetaLinux 卡可用；4 GiB 很紧 |
| B3 | 主机 i9-13900HX | llama.cpp + LLaMA2-7B Q4_K_M | CPU 参考 | 不同板，标注 |
| B4 | 主机 RTX 4060 Laptop 8GB | llama.cpp CUDA + 同模型 | GPU 参考 | 功耗/散热不同 |
| B5 | LlamaF / Hummingbird | 各自模型 | 相关工作定位 | 模型/量化不同，只定性 |

**公平性**：只有“同模型 + 同量化 + 同 prompt/output 长度 + batch=1 + greedy”才算加速比；否则只写“参考”。

主机基线准备（`⬜` 待跑）：

```bash
# 记录 llama.cpp commit / 编译选项；模型用 LLaMA2-7B-chat Q4_K_M GGUF
llama-bench -m Llama-2-7b-chat.Q4_K_M.gguf -p 512 -n 128 -t 8
llama-bench -m Llama-2-7b-chat.Q4_K_M.gguf -p 512 -n 128 -ngl 99   # GPU
```

模型文件、llama.cpp commit、编译选项、GPU 驱动版本都要记录；否则 B3/B4 不可复现。

**E2 的 20 条固定 prompt**（每类 5 条，输出长度固定 128 token）：

| 类别 | 目的 | 备注 |
|---|---|---|
| 短问答 | 测 TTFT / 短上下文 decode | prompt 32–64 token |
| 长文摘要 | 测 prefill 与 512–1024 ctx | prompt 512–1024 token |
| 代码补全 | 测较长输出稳定性 | 输出 128 token |
| 多步推理 | 测上下文增长下的 tok/s | 固定 greedy |

### 11.3 指标定义

| 指标 | 定义 |
|---|---|
| TTFT | 从最后一个 prompt token 写入 PL，到第一个输出 token 的 `0x04` bit31 置位 |
| Decode tok/s | 生成 token 数 ÷（最后 token 时间 − 第一个 token 时间），不含 prompt/编码 |
| 端到端延迟 | UART 收 prompt → 编码 → prefill → decode → 打印结束 |
| 带宽利用率 | 每 token 读取字节 × decode tok/s ÷ 有效带宽 |
| 资源/时序 | LUT/FF/BRAM/DSP/URAM、WNS/WHS、Fmax |
| 功耗 | 板级功率计/PMBus；没有就 Vivado 估算并标注 |
| ReAct | EM/F1、步数、调用数、badcall、prompt/completion token、墙钟、每步延迟、格式合规率 |

### 11.4 实验矩阵

| 组 | 变量 | 负载 | 测量 | 产出 |
|---|---|---|---|---|
| E1 | 上下文 128/512/1024 | 固定 prompt，输出 128 token | TTFT、decode tok/s、利用率 | 吞吐-上下文曲线 |
| E2 | 20 条固定 prompt × 3 次 | 短问答/长文/代码/推理 | 端到端 P50/P95、tok/s | 主结果表 |
| E3 | 300/290/280 MHz（290/280 需重出比特流） | 同 E2 | tok/s、错误/挂死 | 频率-稳定性表 |
| E4 | 4 HP vs 更少端口（若有比特流） | 同 E2 | tok/s、利用率 | 端口消融 |
| E5 | 主机 CPU/GPU | 同模型 Q4_K_M | tok/s、功耗 | 软件基线 |
| E6 | 上游 KV260/ZCU104/U250 | 论文/README | tok/s、利用率 | 跨板对比 |
| E7 | ReAct T1（PetaLinux） | HotpotQA 100 + FEVER 100 | EM/F1、步数、延迟 | 框架级 case study |
| E8 | ReAct T2（EdgeLLM） | FEVER 20–50 或单步 | 格式合规、EM/F1、延迟 | 加速器级 case study |

### 11.5 测量协议

1. 固定比特流、`BOOT.bin`、SW6、板卡 rev、室温/散热；记录 MD5。
2. 每组 ≥5 次，丢弃第 1 次 warmup，报告中位数 + 最小/最大。
3. greedy（temperature=0）、固定 prompt、固定输出长度；记录实际 token 数。
4. 串口日志带主机时间戳；PS 侧 `XTime_GetTime` 记录 `t_encode/t_prefill/t_decode/t_first_token`。
5. 先测 300 MHz 稳定性；不稳先降 290/280 MHz，不超频。
6. 每次换卡/换比特流重测，不跨版本拼数据。
7. 原始串口日志放 `docs/report/experiments/raw/`（大文件不入库），汇总 CSV 入库；正文只放中位数和图表。

### 11.6 仪器化改动（必须先做）

当前 `tps` 不能直接用于论文/报告。需要改 `zcu102_sdk.c`：

```c
u64 t0, t1, t2, t3;
XTime_GetTime(&t0);          // prompt 开始
encode(...);
XTime_GetTime(&t1);          // 编码结束
// prefill 写 token
XTime_GetTime(&t2);          // 最后一个 prefill 写入
// 等第一个 token
XTime_GetTime(&t3);          // 第一个 token valid
// decode 循环，记录每个 token 的 tick
```

输出一行 CSV：

```text
turn,prompt_tokens,gen_tokens,encode_us,prefill_us,ttft_us,decode_us,decode_tps
```

同时保留原始串口日志；主机侧用 `pyserial` 或 PowerShell 读 COM 口并打时间戳，交叉校验。

### 11.7 统计与有效性威胁

- 模型/量化不同（AWQ vs GGUF Q4_K_M）→ 只做参考，不做严格加速比。
- DDR 2133 vs 2400、rev1.0/1.1 → 分层报告。
- 300 MHz 余量 +0.014 ns → 先跑稳定性，再谈性能。
- UART 115200 可能成为端到端瓶颈 → 分项计时，不把 UART 算进 decode。
- 单板、单模型、无功耗计 → 结论限定“本板本模型”，不外推。

---

## 12. 实验结果

> 2026-12-14 已上板到 `Turn: 0`；但 argmax 恒 0，输出全是 `<unk>`。本章区分“已验证的启动/加载/执行”和“尚未验证的性能”，不把坏输出的 `tps` 当结果。

### 12.0 板上状态（实测）

| 检查点 | 结果 | 证据 |
|---|---|---|
| `llama0.bin` 读入 | ✅ 2,109,472,768 B | `LOAD0 fr=0 br=2109472768` |
| `llama1.bin` 读入 | ✅ 1,915,437,056 B | `LOAD1 fr=0 br=1915437056` |
| bank 校验和 | ✅ `e0700c3c` / `3237cba3` | 与主机端一致 |
| 首 16 B | ✅ 与源文件一致 | `BANK0_HEAD`/`BANK1_HEAD` |
| prompt 编码 | ✅ `1 518 25580 29962 ...` | 合法 LLaMA2 `[INST]` |
| 层执行 | ✅ `maxLayer=31` | 32 层全部执行；`layerCnt=0` 是回卷 |
| argmax | ❌ 恒 0 | `reg04[30:16]=0`，`decodeTk=0` |
| token 输出 | ❌ `<unk>` | 连续 20 个后软件中止 |
| 225 MHz 试验 | ❌ 仍为 0 | `PL0_REF_CTRL` before/after 已确认 |
| 有效 tok/s | ⬜ | 串口 `tps 4.2–4.7` 是坏输出循环速度 |

### 12.1 性能基线（待输出修复后填）

| 指标 | 300 MHz（需重出 BOOT） | 290 MHz | 280 MHz | 225 MHz（当前 BOOT） |
|---|---:|---:|---:|---:|
| Decode tok/s | ⬜ | ⬜ | ⬜ | ⬜ |
| TTFT (ms) | ⬜ | ⬜ | ⬜ | ⬜ |
| Prefill (ms/token) | ⬜ | ⬜ | ⬜ | ⬜ |
| 带宽利用率 | ⬜ | ⬜ | ⬜ | ⬜ |
| 连续运行稳定性 | ⬜ | ⬜ | ⬜ | ⬜ |

### 12.2 对比表

| 平台 | 模型/量化 | Decode tok/s | 来源 |
|---|---|---:|---|
| ZCU102 EdgeLLM | LLaMA2-7B W4/KV8 | 输出无效，无有效 tok/s | 本文 `[实测]` |
| KV260（DATE'25） | LLaMA2-7B W4/KV8 | 4.9 | `[论文]` |
| ZCU104 PL | LLaMA2-7B W4 | ~4 | 上游 README `[文档]` |
| ZCU104 PS+PL | LLaMA2-7B W4 | 8–9 | 上游 README `[文档]` |
| Alveo U250 | LLaMA2-7B W4 | 18–19 | 上游 README `[文档]` |
| 主机 CPU i9-13900HX | LLaMA2-7B Q4_K_M | ⬜ | 待测 |
| 主机 GPU RTX 4060 | LLaMA2-7B Q4_K_M | ⬜ | 待测 |
| ZCU102 A53 CPU | Qwen3-0.6B Q4 | 4.8 | 旧线调试 `[文档]` |

带宽 / 利用率 / 功耗单列：

| 平台 | 带宽 | 利用率 | 功耗 |
|---|---|---|---|
| ZCU102 EdgeLLM | 17.06–19.2 GB/s | — | — |
| KV260（DATE'25） | 19.2 GB/s | 84.5% | 6.57 W 估算 |
| ZCU104 PL | 4 GB DDR4 | — | — |
| ZCU104 PS+PL | 双通道 | — | — |
| Alveo U250 | 4 通道 | — | — |
| 主机 CPU i9-13900HX | — | — | — |
| 主机 GPU RTX 4060 | — | — | — |
| ZCU102 A53 CPU | — | — | — |

### 12.3 消融（待输出修复后做）

| 变量 | 配置 | Decode tok/s | 结论 |
|---|---|---:|---|
| 频率 | 300 / 290 / 280 MHz | ⬜ | 是否线性、是否稳定 |
| 端口 | 4 HP / 2 HP / 1 HP | ⬜ | 4 HP 是否是必需 |
| 上下文 | 128 / 512 / 1024 | ⬜ | KV 增长对 tok/s 的影响 |
| 量化 | W4 g128 / W4 g64（模拟） | ⬜ | 仅离线精度/带宽账 |
| KV | KV8 / FP16（模拟） | ⬜ | 容量/带宽权衡 |

### 12.4 当前失败分析（实测）

- `tps 4.2–4.7` 是 **20 个 `<unk>` 循环**的速度，不能作为 decode 性能；有效 tok/s 仍为 `⬜`。
- 225 MHz 试验仍为 0 → 300 MHz `szPacker` +0.014 ns 路径不是唯一原因；时序可以继续作为风险，但不能解释全部现象。
- 长 prompt 测试被串口回显污染；`n=50` 仍为 0，短 prompt 的 K/V scale 窗口暂不作为主因。
- 探针结果：tag-35 logits 读出 `7e00 7e00 7e00 7e00`（fp16 qNaN），`argmax=0000`；`GreedySampler` 不是主因。
- 根因：BD 的 datamover IP 只有 32 位地址，`0x8_0000_0000` 起的高 2 GiB 模型段被截断，读到错误数据，最终 logits 变 NaN。
- 修复：脚本改为 `c_addr_width=40` 并加 xci 校验；修复版比特流重建中。出来后先用探针确认高段读回不是 qNaN，再重出正常 `BOOT.bin` 复测。

---

## 13. ReAct case study

### 13.1 为什么选 ReAct

ReAct（arXiv:2210.03629）把“推理”和“行动”交替起来：模型输出 `Thought/Action`，环境返回 `Observation`，循环到 `Finish`。

| 步骤 | 角色 | 动作 |
|---|---|---|
| 1 | 问题 Q | 输入问题 / 任务 |
| 2 | Prompt | 拼上历史轨迹 |
| 3 | LLM | 生成 `Thought` / `Action` |
| 4 | 环境 | 执行 `Action`（Wikipedia replay 或 live），返回 `Observation` |
| 5 | 循环 | 把 `Observation` 追加到 Prompt，回到第 3 步 |
| 6 | 结束 | 输出 `Finish`，计算 Answer / EM·F1 |

它比单轮问答更能体现端侧 LLM 的系统价值：

- 一次任务需要 8–16 次 LLM 调用，decode 延迟直接决定 agent 是否可用；
- 上下文随轨迹增长，考验 1024 ctx 和 KV cache；
- 需要 stop 序列、动作解析、多轮状态，能暴露“只会跑单轮 demo”的系统短板。

### 13.2 协议与数据

复用 `react/zcu102/` 的官方移植：

| 项 | 值 | 来源 |
|---|---|---|
| 任务 | HotpotQA / FEVER | `react/zcu102/README.md` |
| 采样 | `range(7405)` + `Random(233)` 洗牌，前 500 | `prepare_data.py:151-162` |
| 题量 | 正式 100/任务；冒烟 3 | `react/zcu102/README.md:135-137` |
| temperature | 0 | 官方 notebook |
| max_tokens | 100 | 官方 notebook |
| 步数上限 | 7 | 官方 notebook |
| 主 stop | `["\nObservation {i}:"]` | 官方 notebook |
| badcall stop | `["\n"]` | 官方 notebook |
| 指标 | EM/F1（HotpotQA）；标签全等（FEVER） | `run_react.py:107-163` |
| 缓存 | `live/replay/auto`；板上 replay | `env.py` |
| 离线测试 | 105 例，0 失败 | `react/zcu102/README.md:68-71` `[实测]` |

### 13.3 三条路线

**T1：PetaLinux + llama.cpp + Qwen3-0.6B（框架级）**

- 板上 llama-server，agent 循环可在板上或主机；
- `--cache-mode replay`，Wiki 页面预录；
- 已有 pilot：HotpotQA 5 题，EM=0；pilot 暴露了 Qwen3 thinking/raw 模式与格式问题，修复后仍 EM=0，说明 0.6B 模型的任务能力也有限（`PORT_NOTES.md:136-141`；`react/runs/pilot2-raw-hotpot-n5/results.md`）；
- 正式跑前要修 prompt/模板、预录 wiki_cache；
- 产出：EM/F1、步数、调用数、端到端延迟；
- 状态：`⬜` 正式 100+100 未跑；旧 PetaLinux 卡是否还在需确认。

**T2：EdgeLLM + LLaMA2-7B-chat（加速器级）**

- host 侧跑 Wikipedia replay 环境，通过 UART 把完整轨迹发给 PS，PS 生成一个 action 后回传；
- 硬约束：`MAX_PROMPT_LEN=64`、`MAX_DECODE_LEN=1000`、上下文 1024、prefill 未加速；
- 需要改固件：
  - `MAX_PROMPT_LEN` → 2048，`rendered_prompt` → 4096；注意 `prompt_tokens[1024]` 仍受 1024 token 上限，2048 只是字节缓冲；
  - decode 遇到换行/`Observation` 停止；
  - 每步打印 `t_encode/t_prefill/t_decode`；
  - 可选：从 SD 读 prompt 文件，避免 UART 长行。
- Token 预算：官方 HotpotQA 6-shot 在 1024 ctx 下大概率放不下；**先做 FEVER 3-shot 或 1-shot**，observation 截断到 1–2 句，最多 2–3 步。若仍放不下，退化为“单步 ReAct”（只生成 Thought/Action，环境在 host），并把这个负结果写进文档。
- 前置：先修好 EdgeLLM 的 argmax/logits；否则 T2 无法产生有效 action。
- 状态：`⬜` 未实现。

**T3：主机 CPU/GPU 对照**

- 主机 i9-13900HX / RTX 4060 Laptop 跑同一套 ReAct 数据与 prompt；
- 作为“无 FPGA 加速”的参考；不同模型单独成行，不混算加速比；
- 状态：`⬜` 待测。

### 13.4 Token 预算

| 组成 | 估算 token | 说明 |
|---|---:|---|
| LLaMA2 chat 模板 | ~20 | `[INST]…[/INST]` |
| ReAct instruction + 6-shot HotpotQA | 1500–2500 | 官方 `webthink_simple6`，1024 放不下 `[估算]` |
| ReAct instruction + 3-shot FEVER | 700–1000 | 更可行，但仍紧 |
| 每步 Observation | 50–150 | 前 5 句；可截断到 1–2 句 |
| 每步生成 | 30–100 | `Thought/Action` |

结论：**T2 先做 FEVER 3-shot/1-shot，不要硬塞 HotpotQA 6-shot。** 1024 ctx 是硬上限，不是调参能解决的。

### 13.5 指标

| 指标 | 说明 |
|---|---|
| EM / F1 | 官方 `normalize_answer` / `f1_score` 逐字复制 |
| 步数 | 平均/分布；是否强制 finish |
| 调用数 | 主调用 + badcall |
| badcall 率 | 解析失败比例 |
| prompt/completion token | 每步与整题 |
| 墙钟 | 端到端；分 encode/prefill/decode/环境 |
| 格式合规 | 输出是否含合法 `Thought/Action` |
| 缓存命中 | replay 命中率；缺缓存题记 0 分 |

### 13.6 当前状态与留白

| 项 | 状态 | 需要什么 |
|---|---|---|
| T1 正式 100+100 | ⬜ | PetaLinux 卡/llama-server、wiki_cache 预录 |
| T2 固件改造 | ⬜ | 先修 argmax/logits；再改 prompt 长度、stop、计时 |
| T2 FEVER 20–50 | ⬜ | 固件 + host harness |
| T3 主机对照 | ⬜ | llama.cpp + LLaMA2-7B Q4_K_M |
| 结果表 | ⬜ | 原始 `episodes.jsonl`/`trajectories.jsonl`/串口日志 |

---

## 14. 讨论与限制

### 14.1 预期性能的解释

当前 argmax 恒 0、输出 `<unk>`，**先不比较 tok/s**；下面的 roofline 只在输出修复后才有意义。

按 3.31 GB/token、17.06 GB/s、85% 利用率，ZCU102 应约 4.38 tok/s；按 19.2 GB/s、84.5%，约 4.9 tok/s。若修复后实测明显低于 4，优先查：

1. 当前卡是否是 225 MHz 旧 BOOT（17:14）；要测 300 MHz 先用 18:03 ELF 重出 BOOT；
2. DDR 实际是 2133 还是 2400；
3. 4 个 HP 口是否都在工作；
4. prefill 是否被算进 decode；
5. UART 是否成为端到端瓶颈；
6. 300 MHz 是否热降频/挂死。

### 14.2 设计取舍

| 取舍 | 选择 | 代价 |
|---|---|---|
| PS-DDR-only | 容量够、带宽 17–19 GB/s | 不能用 PL DDR 分担；单通道 |
| 4 HP 口 | 端口上限 21.3 GB/s | 布线/时序压力；300 MHz 余量薄 |
| 无 URAM | 只能 BRAM/分布式 RAM | KV/激活容量紧 |
| 1024 ctx | 容量可控 | ReAct 长轨迹放不下 |
| 单轮 | 实现简单 | 多轮对话要重新 prefill |
| prefill 不加速 | 复用 decode 引擎 | 长 prompt 的 TTFT 慢 |

### 14.3 限制

- **已到 `Turn: 0`，但输出无效**：argmax 恒 0、token 恒 `<unk>`；没有有效 tok/s、带宽利用率、能效。
- **当前卡是 225 MHz clock-test 镜像**：17:14 BOOT 含旧 ELF；18:03 ELF 已默认 300 MHz，但未重出 BOOT；`tps` 口径也不对。
- **argmax/logits 根因已定**：探针读出 tag-35 logits 为 fp16 qNaN；BD 的 datamover 32 位地址截断高 2 GiB（`0x8_0000_0000`），修复版（`c_addr_width=40`）重建中。
- **模型硬编码**：32 层/32 头/32000 vocab/无 GQA；Qwen3-8B 不能直接换权重。
- **ReAct T2 未实现**：prompt 长度、stop、多轮都要改。
- **功耗未测**：只有 Vivado 估算（如果引用 6.57 W，必须标注论文估算）。
- **单板单模型**：结论不外推到其他板卡/模型。

### 14.4 未来工作

1. 等 `c_addr_width=40` 的修复版比特流，先用探针读 `0x28–0x38` 确认高段 logits 不再是 `7e00`；再重出正常 `BOOT.bin` 复测。
2. 若 logits 正常但 argmax 仍错，查 `GreedySampler`/`fp16lt0`/index；若仍 NaN，沿 residual → final RMSNorm → lm_head 查。
3. 用不回声终端和自然 ≥32 token prompt 复测，排除 UART 回显与短 K/V scale 窗口。
4. 修好输出后，确认 `ENABLE_PL_CLK_TEST=0`，重测 300 MHz；不稳定则 290/280 MHz。
5. 拆 TTFT/prefill/decode 计时，建立正式基线；跑主机 CPU/GPU 与上游 KV260 对比。
6. 完成 ReAct T1/T2；若 1024 ctx 不够，明确记录负结果。
7. Qwen3-8B 双核：已上板到 `QWEN_RT_BOOT`，AXI-Lite 因 `softReset` 复位极性挂死；修复脚本已修正、待重跑；重跑后再测 36 层。
8. 加功耗测量（PMBus/墙表），补能效。

### 14.5 结论

实现层面，ZCU102 上的 EdgeLLM 已经完成到“可启动镜像”：比特流、XSA、ELF、`BOOT.bin`、时序和资源都有可核对证据；复位极性/AND-OR 这个会让 AXI-Lite 永久挂死的坑已经定位并修正。2026-12-14 已上板到 `Turn: 0`，数据加载、bank 校验、tokenizer 和 32 层执行全部通过；但 argmax 恒 0、token 恒 `<unk>`，225 MHz 试验仍为 0。探针随后确认 tag-35 logits 全为 fp16 qNaN（`7e00`），根因是 BD 的 datamover IP 只有 32 位地址，截断 `0x8_0000_0000` 起的高 2 GiB 模型段；修复版（`c_addr_width=40`）正在重建。性能层面没有有效 tok/s；串口 `tps 4.2–4.7` 是坏输出循环速度，不能写成性能结论。当前卡还是 17:14 的 225 MHz clock-test BOOT，18:03 ELF 已默认 300 MHz 但尚未重出 BOOT；下一步是等修复版比特流，先用探针确认 logits 不再是 NaN。

按 roofline 和上游同模型数据，300 MHz、4 HP、PS-DDR-only 的合理预期是 **4–5 tok/s**；如果实测明显低于 4，优先查是否误开了降频宏、DDR 实际频率、4 HP 是否全开和 prefill 计时。ReAct 方面，T1（PetaLinux + Qwen3-0.6B）是框架级验证，T2（EdgeLLM + LLaMA2-7B）受 1024 ctx 和 64 字符 prompt 限制，必须先改固件、先做 FEVER 短程，不能直接承诺 HotpotQA 6-shot。

---

## 15. 复现指南

### 15.1 环境

```bat
call F:\FPGA\scripts\vitis_app_env.bat
```

只用 G: 的 Vitis Unified 2026.1.1；Vivado/HLS 用 E: 的 2026.1。不要混用。

### 15.2 构建

见 §9.6。构建前确认：

- `build/tmp/repos/llama-fpga` 在 `bdd9020`；
- `build/export/edgellm_300mhz.bit` 存在；
- Vitis 工作区没有被残留 `java`/`.wsdata.lock` 占用。

### 15.3 制卡

FAT32 单分区，根目录四件；`Write-VolumeCache` 后安全弹出；卡插 J100；SW6 仅 1 号 ON；J83 115200 8N1。

### 15.4 运行

上电后等 FSBL 清 `.bss`；看到 `Turn: 0, User Prompt:` 后输入一句话；记录：

- `BOOT.bin` MD5、比特流 MD5、SW6、板卡 rev；
- `Hello World` 到 `Turn: 0` 的时间；
- `LOAD0/1`、`BANK0/1_SUM`、`maxLayer`、`reg04`（argmax）；
- 每 token 输出与 `Elapsed PS` 行；
- 是否挂死、是否热、是否降频。

**当前已知现象**：会到 `Turn: 0`，但 argmax 恒 0、输出 20 个 `<unk>` 后中止；`tps` 是坏输出循环速度，不要当性能。详见 §10.5、§12.4。

### 15.5 常见问题

| 现象 | 先查 |
|---|---|
| 串口无输出 | J83 port0、115200、SW6、J100 |
| 有 FSBL 无 `Hello World` | ELF 是否在 BOOT、BSS 清零是否还在跑 |
| 停在 `High DDR probe OK` | 复位极性/AND、`S00_ACLK`、比特流是否 300 MHz |
| `77` 读回不对 | AXI-Lite 基址/译码 |
| `77` 后卡住 | FATFS/模型文件名/大小写 |
| 卡在 `Loading...` | 模型是否在根目录、FAT32 单分区 |
| `Turn: 0` 后 20 个 `<unk>` / argmax 0 | 探针已确认 tag-35 logits 为 fp16 qNaN；等 datamover 40 位修复版，见 §10.5/§12.4 |
| 跑一会挂死 | 300 MHz 余量、散热；先降频 |

---

## 附录 A：寄存器表

| 偏移 | 访问 | 位 | 含义 | RTL |
|---|---|---|---|---|
| `0x00` | W | 15..0 | token | `AxiLiteCtrl.scala:50` |
| `0x00` | W | 16 | tokenVld | `:51` |
| `0x00` | W | 17 | isPrefillToken | `:52` |
| `0x00` | W | 18 | isPrefillLastToken | `:53` |
| `0x00` | W | 19 | isDecodeToken | `:54` |
| `0x04` | R | 15..0 | tokenCnt | `:108` |
| `0x04` | R | 30..16 | argMaxIndex | `:109` |
| `0x04` | R | 31 | argMaxVld | `:110` |
| `0x08` | R | 0 | prefill | `:112` |
| `0x0C` | RW | 31..0 | testReg | `:115-116` |
| `0x20` | R | 7..0 | layerCnt | `:113` |
| `0x80` | W | 0 | argMaxVldClr | `:90` |
| `0xC0` | W | 0 | softReset | `:56` |

## 附录 B：术语表

| 术语 | 含义 |
|---|---|
| prefill | 把 prompt 的 token 逐个送入，建立 KV cache |
| decode | 自回归生成，每步读权重 + KV，输出一个 token |
| TTFT | Time To First Token，首 token 延迟 |
| W4A16 | 权重 4-bit，激活 16-bit |
| g128 | 每 128 个权重共享一组 scale/zero |
| KV8 | K/V cache 量化到 8-bit |
| HP | ZynqMP PS 的高性能 AXI 从口（S_AXI_HP） |
| OOC | Out-of-Context 综合 |
| WNS/WHS | 最差建立/保持裕量 |
| EM/F1 | 精确匹配 / F1 |

## 附录 C：证据与哈希

| 证据 | 路径/命令 | 结果 |
|---|---|---|
| 比特流 | `build/export/edgellm_300mhz.bit` | 26,510,998 B，MD5 `36F244B5…` |
| XSA | `build/export/edgellm_300mhz.xsa` | 4,625,037 B，MD5 `6E5A1B23…` |
| ELF | `.../zcu102_edgellm_app.elf` | 674,280 B（18:03），MD5 `39F52C36…` |
| BOOT | `edgellm/zcu102_app/sd/BOOT.bin` | 27,002,824 B，MD5 `A56390D5…`；17:14 的 225 MHz 调试镜像 |
| 时序 | `impl_1/edgellm_bd_wrapper_timing_summary_routed.rpt:143-152` | WNS +0.014 / WHS +0.009 |
| 资源 | `edgellm_utilization.rpt` | LUT 31.55% / FF 22.46% / BRAM 12.34% / DSP 12.06% |
| 模型 | `llama0/1.bin`、`tkz.bin` | SHA256/MD5 见 `sources.md`；卡上 MD5 与源文件一致 |
| ReAct 测试 | `uv run ... react/zcu102/run_tests.py` | 105 例，0 失败（文档记录） |
| 板上启动 | `PROGRESS.md:10-24`；串口 | `Turn: 0`；`LOAD0/1` 读满、`BANK_SUM` 一致、`maxLayer=31` |
| 板上输出 | 同上 | argmax 恒 0 → `<unk>`；20 个后中止 |
| 225 MHz 试验 | 同上 | `PL0_REF_CTRL` before/after 已确认；argmax 仍 0 |
| 调试探针 | `PROGRESS.md`；`build/llama2-7b/vivado/edgellm_dbg_bd` | 19:49 出 bit 26,510,998 B，MD5 `7298DFCA…`，WNS +0.020 / WHS +0.004；板上 `[dbg logits 7e00 7e00 7e00 7e00 argmax=0000]` |
| Qwen 270 MHz | `PROGRESS.md:87-128` | bit 26,510,995 B MD5 `A9EB73BF…`；WNS +0.186；300 MHz WNS −0.167 禁用；已上板到 `QWEN_RT_BOOT`，复位修复待重跑 |

## 附录 D：参考来源

1. llama-fpga, `https://github.com/adamgallas/llama-fpga`, commit `bdd9020`.
2. J. Li et al., “Pushing up to the Limit of Memory Bandwidth and Capacity Utilization for Efficient LLM Decoding on Embedded FPGA,” DATE 2025, arXiv:2502.10659v1.
3. J. Li et al., “Hummingbird: A Smaller and Faster Large Language Model Accelerator on Embedded FPGA,” ICCAD 2025, arXiv:2507.03308v2.
4. LlamaF, arXiv:2409.11424v1.
5. AWQ, arXiv:2306.00978.
6. LLaMA 2, arXiv:2307.09288.
7. ReAct, arXiv:2210.03629.
8. HotpotQA, arXiv:1809.09600.
9. FEVER, arXiv:1803.05355.
10. AMD UG1182 v1.6, UG1085 v2.2, DS891 v1.9, DS925 v1.20, PG150.

## 附录 E：Qwen3-8B 双核扩展（进行中）

> 状态：RTL 审计、DDR map、270 MHz 比特流与卡暂存已完成；2026-12-14 已上板到 `QWEN_RT_BOOT`，但 AXI-Lite 因 `softReset` 复位极性挂死，修复脚本已修正、待重跑（按用户要求暂停）；无性能/精度数据。以下内容来自 `qwen/edgellm/docs/bringup-plan.md`、`qwen/edgellm/docs/cross-core-reduction.md`、`qwen/baremetal/docs/ddr-map.md` 与 `PROGRESS.md`，标注 `[文档]`。

### E.1 为什么不能直接换权重

LLaMA2-7B 是 32 层、32 头、hidden 4096、FFN 11008、vocab 32000、无 GQA；Qwen3-8B 是 36 层、32 Q 头 / 8 KV 头（GQA）、hidden 4096、FFN 12288、vocab 151936，并带 QK-Norm 与 RoPE θ=1e6。RTL 的层数、头数、vocab、KV 布局都硬编码，不能只换 `llama0/1.bin`。

### E.2 双核拆分语义

Qwen 分支用 `numOfCore=2`，每个 core 负责一半：

| 张量 | 拆分 | 是否 AllReduce |
|---|---|---|
| `attnQKV` / `attnKV` | head-split：每核 16 Q 头 + 4 KV 头，输入列全 4096 | 否（头独立） |
| `attnO` | column-split：每核全部 out row，一半输入列 | **是** |
| `mlpDenseG` | column-split | **是** |
| `mlpDenseU`（sparse） | column-split | **是** |
| `mlpDenseD` | out-split：行是输入列索引，列是 core 的 out 半 | 否 |
| `lgDenseHead` | column-split | **是** |

`c2c/AllReduce.scala` 按 `tuser` 过滤、用 `fp16acc16` 累加，每 `numOfCore` 个匹配 beat 输出一个；**只求和，不除**。`AllGatherNode` 把两核的 beat 交错，保证连续匹配 beat 是同一逻辑元素。

### E.3 全维 RMSNorm

4096 维 norm 拆到两核后，不能各算 2048 维平方和（会差 √2）。`NormSubModNew.scala` 保留 `allReduceOut` 的 tag 16，拼成 4096 beat，`RMSNormFp32` 累加全部 4096 个平方和再除 `log2Up(4096)`。这是双核正确性的关键审计点。

### E.4 DDR map 与 argmax

- `qwen_core0.bin` / `qwen_core1.bin` 各 **2,032,594,944 B = 0x7926_F000**；
- core0 PS 物理 `0x0_0000_0000`，core1 `0x8_0000_0000`；PL 40 位地址同为 `0x0_0000_0000` / `0x8_0000_0000`；
- 总模型 4,065,189,888 B，横跨 2 GiB + 2 GiB；
- PL 用 **40 位命令地址**，每核 `AddressRemap` 加 bank base（core0 `+0`，core1 `+0x8_0000_0000`）；BD 把 M00/M01 恒等映射到 `HP0_DDR_LOW` / `HP2_DDR_HIGH`，SmartConnect 只做 512→128 位宽转换，不做地址翻译；
- **logits 不写 DDR**：`GreedySampler` 直接输出 argmax；PS 从 `0x88` bits 17..0 读 18-bit index，`0x04` 只保留 15-bit legacy；
- 读 token 前先 `0x80=1` 清 argmax valid，否则 bit31 会保持上一拍。

### E.5 当前证据与留白

| 项 | 状态 |
|---|---|
| RTL 静态审计（2026-12-12） | ✅ 未发现错误连线；AllReduce tag 逐项核对 |
| Qwen DDR map | ✅ 文档/打包 manifest |
| `qwen/edgellm/scala/DataPath_xN.v` | 4,253,230 B，SHA256 `698D5BA41841CF5015066D2BDCCD226B99111026B9916F986514A4AC2B1B90A7` |
| 270 MHz 比特流 | 26,510,995 B，MD5 `A9EB73BFE50FC57292B625ED1DDAE2E9`；WNS +0.186 / WHS +0.010 |
| 300 MHz 版 | WNS −0.167，**禁止使用** |
| 270 MHz XSA | 7,468,798 B，MD5 `E83C4A662D16CB6BE4E58ACCC3EC4D58` |
| 卡暂存/写卡 | `build/sd_candidate/qwen_dp` 5 件、5,341,074,841 B；2026-12-14 20:1x 已写入 `ZCU102` 16 GB 卡，卡上 5 个 MD5 与 `bootgen -read` 分区复核通过；已上板到 `QWEN_RT_BOOT`，AXI-Lite 因 `softReset` 复位极性挂死 |
| 复位修复版 | ⬜ BD 已加 `util_vector_logic_1`（NOT）+ AND；`rebuild_reset_fix_qwen.tcl` 已修正 `disconnect_bd_net` 参数，尚未重跑；`qwen_270mhz_resetfix.bit/.xsa` 未产出 |
| 主机侧 | `QWEN_PACK_NUMERIC_OK`；单层 RTL smoke（phases 6/13，KV 写回 32/32 stray=0） |
| 36 层端到端 | ⬜ 未跑 |
| 板上启动 | 🟡 到 `QWEN_RT_BOOT`；`axi_base=0x1000000000` 后 AXI-Lite 挂死（`softReset` 极性） |
| 8B 吞吐/精度 | ⬜ |
| GQA/QK-Norm 流水正确性 | ⬜ 需仿真/上板 |

Qwen 扩展的价值是证明同一套 `DataPath_xN` 外壳可以通过多核/多 bank 扩展到 8B；但在没有板级 token/吞吐数据前，不能把它写成“已部署”。
