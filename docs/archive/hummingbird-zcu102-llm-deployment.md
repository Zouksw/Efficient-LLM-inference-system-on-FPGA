# Hummingbird（arXiv:2507.03308）ZCU102 复现——大模型部署方案

> 日期：2026-10-24。论文：Li et al., *Hummingbird: A Smaller and Faster Large Language Model Accelerator on Embedded FPGA*, ICCAD 2025（ICLR 无关；ICCAD'25）。信息源：arXiv HTML 全文实读（部署相关章节逐条提取）；本仓库硬件口径＝`docs/archive/zcu102-edge-inference-test-plan-2026.md` §2.1（下称「基线方案」）＋ `hls/gemv/RESULTS.md`。
> **本文只回答一个问题：复现这项工作，大模型（LLaMA3-8B）在 ZCU102 上怎样部署**——模型资产、量化、内存布局、卸载机制、运行时分工。加速器 RTL 本身的复现路线只在 §4 关联（它是 M2 立项级话题，另行展开）。

---

## 1. 论文的模型部署方案还原（复现的对齐基准）

| 项 | 论文口径（一手提取） |
|---|---|
| 模型 | **LLaMA3-8B**（对标前作 DATE'25 LLaMA2-7B；未注明 Instruct/Base 与版本号 3.0/3.1——复现需自定并登记） |
| 权重 | **GPTQ 对称 INT4**（论文未给 group size 与校准集——复现缺口 G1，需自定如 w4-g128 并做敏感性对照） |
| 嵌入表 | **FP16 保留**，整表卸载到 **SD 卡 Flash**（128,256 词表 × 4096 维 × 2B ≈ **1.05GB** 裸二进制）；解码每步只需 1 个向量，用「SD 簇链快速寻址＋SD→PL 直通 FIFO（绕开 PS DDR 与 DMA）」取数，单向量 152ms→**1.5ms** |
| KV cache | **INT8 线性量化**；上下文 **4096**（前作仅 1024；Llama3 原生 8K 仍装不下）。每 token 8 KV 头×128 维×32 层×2(K+V)＝**64KiB**，4096 ctx ≈ **256MiB** |
| DDR 内存量 | 论文 Table II：单次推理 **3690MB**（与推算一致：非嵌入参数 6.98B×0.5B≈3.49GB＋KV/缓冲）；lm_head（Llama3 不绑定嵌入，另有 1.05GB）论文**未说明去向**——复现缺口 G2，见 §3.3 |
| 硬件数据面 | 4×128-bit **AXI HP 口**直连 PS DDR；URAM 缓存注意力 K/V（4096 ctx 下 K、V 各 16 块）＋softmax 2 块；DSP48E2 INT24 链式 GEMV（DOT/AXPY 双模式）；300MHz；SpinalHDL 编写、Verilator 验证、Vivado 出比特流 |
| 标量层 | LayerNorm/RoPE/softmax/SiLU/量化由硬件 SPU/DCU 单元承担（不全靠 CPU） |
| 实测 | KV260 4.8 tok/s（DDR 19.2GB/s、带宽利用率 94%、3.81W）；ZCU104 双核张量并行 8.6 tok/s（34.1GB/s、7.09W）；IP 资源 26K LUT/179 DSP/133 BRAM/18 URAM |
| 代码 | **未开源**（全文无仓库链接）——复现＝按论文自研 |

**带宽模型自校验**：decode 每 token 需读全部权重 3.49GB → 4.8 tok/s × 3.49GB ≈ 16.8GB/s ≈ 19.2×94% ✅ 账目自洽——该工作是典型的**权重带宽受限** GEMV 设计，与 M1 GEMV 的立项假设同源（`hls/gemv/RESULTS.md:44-52`）。

---

## 2. ZCU102 适配账（资源与带宽对照，判定「装得下、跑得动」）

| 维度 | KV260（论文板） | ZCU104（论文板） | **ZCU102（本板）** | 结论 |
|---|---|---|---|---|
| 器件 | XCZU5EV | XCZU7EV | XCZU9EG | 逻辑资源约 KV260 的 2 倍量级，**论文 IP（26K LUT/179 DSP/18 URAM）轻松放下**（本板 LUT 274,080/DSP 2,520/URAM 27.6Mb） |
| PS DDR | 4GB @19.2GB/s | 2GB（不足，靠双存储） | **4GB @17.06GB/s**（PC4-2133，UG1182 p24 口径，以 WP0-2 实测为准） | 4GB 预算与 KV260 同；带宽低 ~11% |
| PL DDR | 无 | DIMM（双口张量并行用） | **512MB 16-bit（Micron MT40A256M16）**，带宽窄（~4.8GB/s 量级，估） | 可复刻 ZCU104 双存储形态，但 16-bit 口窄——**更适合放嵌入/lm_head 或 KV，不宜承担权重主流** |
| AXI HP | 4×128-bit | 同 | **HP0–HP3 全可用**；M1 已实测双 128-bit 口 7.95GB/s（`hls/gemv/RESULTS.md:14`） | 四口形态与论文一致，带宽路径已验证 |
| 预期 8B decode | 4.8 tok/s | 8.6 tok/s（双核） | **≈4.5 tok/s**（17.06×93%÷3.49，估算）；双存储形态可上探 ~8 tok/s | 单存储略低于 KV260（DDR 代差），双存储看齐 ZCU104 |

**内存预算表（ZCU102 单存储形态，PS DDR 4GB）**：

| 区段 | 内容 | 大小 |
|---|---|---|
| PS DDR | INT4 权重（非嵌入 6.98B×0.5B） | 3.49GB |
| PS DDR | KV cache INT8 @4096 ctx | 0.25GB |
| PS DDR | 激活/乒乓缓冲＋运行时 | ~0.15GB |
| 合计 | | **≈3.9GB ≤ 3.9GB MemTotal 临界**——须用 devicetree `reserved-memory` 给数据面留出（PetaLinux 工程自控，R4 修复阶梯同思路） |
| SD 卡 | 嵌入表 FP16 裸二进制 | 1.05GB（＋lm_head 1.05GB，视 G2 决策） |
| 片上 | URAM：K/V 各 16 块＋softmax 2 块；BRAM：BTT/缓冲 | 需求 18 URAM/133 BRAM ≪ 本板 96 URAM(27.6Mb)/32.1Mb BRAM ✅ |

SD 卡容量：LLM 镜像盘建议 16GB+（嵌入表 1–2GB＋镜像＋工具，沿基线方案 §2.5 口径）。

---

## 3. 大模型部署的分层操作定义

### 3.1 资产层（主机侧，等板期可做）

1. **取权重**：Meta-Llama-3-8B（HF gated；走 `docs/…test-plan §2.5` 网络口径：代理 `127.0.0.1:7897` 或 hf-mirror；官方仓 gated 时备选镜像仓需甄别哈希）。同时取 **tokenizer.json**（BPE，板上运行时要用）。
2. **量化**：论文口径 GPTQ 对称 INT4。实操：GPTQModel/AutoGPTQ 主机量化（自定 w4 对称＋group size——**G1 缺口**：跑 g64/g128/无分组三档精度损失对照，选定后登记为「本复现口径」）。
3. **打包导出**：量化权重按加速器访存布局（BTT 段×DSP 链映射）重排为裸 bin——导出器属加速器工程的一部分（§4），但**文件形态先行定义**：`weights_int4.bin`（PS DDR 镜像）、`embed_fp16.bin`（SD 裸文件，按 token id 定长偏移 8192B/向量，支持 O(1) seek）、`lm_head.*`（视 G2）。
4. **精度锚点**：主机端用同权重跑 llama.cpp/GPTQ 参考实现，留存 20 条固定 prompt 输出与 PPL——板上复现的**功能等价性判据**（FPGA 定点数据面 vs 参考实现的输出一致率）。

### 3.2 板上内存布局层（D-day 操作）

- PetaLinux 设备树预留权重区（如 0x40000000 起 3.5GB CMA/reserved）→ 上电后 `weights_int4.bin` 由 SD 一次性灌入（SD 顺序读 ~20–90MB/s，灌入约 1–3 分钟，接受；论文未提灌入耗时，非热路径）。
- `embed_fp16.bin` 常驻 SD 卡**不进 DDR**——复刻论文直通路径（SD→PL FIFO）。首版可先做简化路径（PS 读 SD→DDR→PL，论文数据：152ms/向量，decode 掉到 ~6 tok/h 量级**不可接受**，只作调试态）——正式版必须实现簇链寻址直通（论文关键创新，1.5ms/向量）。
- KV cache 区 256MB（INT8）＋双缓冲。

### 3.3 部署决策缺口（复现时必须裁决并写进偏差表）

| # | 缺口 | 论文状态 | 本复现建议 |
|---|---|---|---|
| G1 | GPTQ group size/校准集 | 未说明 | 自定 w4-sym-g128 ＋ g64/g128 对照，登记口径 |
| G2 | lm_head（1.05GB，untied）去向 | 未说明 | 优先同嵌入表一样 SD 卸载（每步只需 1 列点积？不——需全词表 logits，**每 token 读全表 1.05GB 不可行**！实际应为：lm_head 权重 INT4 化（525MB，或仍超）或驻留 DDR（INT4 525MB 装得下→计入 §2 预算）——**待 RTL 设计时与论文作者确认/自行决策**，这是内存账 3690MB 与 3.49GB 差额的疑点，复现第一周必须闭合 |
| G3 | 采样/tokenizer 在 PS 的实现 | 未描述 | A53 跑 BPE tokenizer＋greedy/top-p（C++，复用 llama.cpp 词法代码）；INT4 logits 反量化在 PS |
| G4 | 8B 版本（3.0 vs 3.1）与 Instruct/Base | 未注明 | Llama-3.1-8B-Instruct（现获取性最好），登记偏差 |

> G2 的展开：若 lm_head 驻 DDR INT4（525MB）→ DDR 总账 3.49+0.25+0.15+0.53 ≈ 4.4GB **超 4GB**；若 FP16 驻 DDR 再 +1.05GB 更超。可能解释：论文将 lm_head 与嵌入表同卸载 SD（每 token 流式读 1.05GB FP16 经 PL 做矩阵-向量积？SD 顺序读 ~90MB/s → 11.6s/token 不可行；除非 lm_head 也 INT4 且仅读… 不成立）。**另一解释：Table II 的 3690MB 只计「驻 DDR」部分而 logits 计算走别的方式**。复现时以「INT4 lm_head 驻 DDR＋KV 降到 2048 ctx（128MB）」为可行折中：3.49+0.53+0.13+0.15 ≈ 4.3GB 仍超——**结论：8B 单 4GB 板全功能 4096 ctx 本就贴极限，ZCU102 复现建议默认走双存储形态（lm_head/嵌入进 PL DDR 512MB：INT4 lm_head 525MB 恰好贴线放 PL DDR）**。此账必须在 RTL 动工前算死，列为本方案第一优先验证项。

### 3.4 运行时层（板上软件分工）

| 角色 | 承担者 | 说明 |
|---|---|---|
| tokenizer / 采样 / 自回归主循环 | PS 4×A53（PetaLinux 用户态） | 复用 `chipdoctor/` regio 白名单寄存器框架做控制面（M1 控制面设计直接平移） |
| 嵌入取数 | SD 直通路径（论文机制） | PS 发 token id→PL FIFO 回向量 |
| 32 层 transformer 数据面 | PL 加速器 | GEMV（DOT/AXPY）＋SPU/DCU 标量单元 |
| KV 读写 | PL 经 HP 口 ↔ PS DDR | URAM 缓冲拼段 |
| logits/lm_head | 见 G2 决策 | — |

---

## 4. 与既有路线的衔接（部署之外的复现路径）

论文无开源代码 → 全栈复现＝自研 RTL，与本仓库 **M1→M2 GEMV 路线完全同构**：M1 已实测双 HP 口 7.95GB/s（II=1，端口理论上限 99.4%）＝ Hummingbird 四口形态的一半。复现阶梯建议：

1. **H0 功能基线（1 天）**：llama.cpp CPU 在 ZCU102 跑 Llama-3.2-3B/Qwen3-4B（已入库）验证端到端链路——8B Q4_K_M≈4.9GB **超出 CPU 路线 3.5GB 预算装不下**（基线方案 G1），CPU 形态只做小模型功能对照，8B 必须走论文式卸载。
2. **H1 GEMV 扩容**：M1 v4 GEMV → INT4 权重布局 + 四 HP 口（目标 ≥14GB/s 实测）。
3. **H2 标量单元**：LayerNorm/RoPE/softmax/SiLU 上 PL（或先 A53 软件版打通，再硬化）。
4. **H3 嵌入直通路径**：SD 簇链寻址＋直通 FIFO。
5. **H4 全链 8B 上板**：对照论文 4.8 tok/s（KV260 口径）/本板预期 ≈4.5 tok/s。

---

## 5. 资产与工具清单（等板期可完成）

| 项 | 内容 | 状态 |
|---|---|---|
| Llama-3.1-8B-Instruct 权重＋tokenizer（~16GB，HF gated） | 主机下载，代理口径 | ⬜ |
| GPTQModel/AutoGPTW 环境（主机，uv 管理） | w4-sym 量化＋分组对照 | ⬜ |
| 导出器 v0（safetensors→定长裸 bin：weights/embed） | 布局格式先行冻结 | ⬜ |
| llama.cpp 参考输出锚点（20 条 prompt＋PPL） | 功能等价判据 | ⬜ |
| SD 卡 16GB+（LLM 镜像盘，嵌基线方案备卡计划） | embed 1–2GB 常驻 | ⬜ |

---

*引用口径沿用基线方案 §4.2 第 6 条三色标注：本文 tok/s 预期值均为带宽模型估算（待 WP0-2 实测带宽校准）；论文数字为 ICCA D'25 原文值；G1–G4 为论文未载明的复现决策缺口。*
