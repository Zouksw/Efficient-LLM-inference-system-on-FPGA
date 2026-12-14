# Li et al., DATE 2025 精读笔记：LLaMA2-7B 在 KV260（4GB DDR）上的极限部署

> **补充笔记，不属于用户指定的五篇；尚未经独立核对。**
> 缘起：仓库文档 `docs/hummingbird-zcu102-llm-deployment.md:12` 称 Hummingbird「对标前作 DATE'25 LLaMA2-7B」。实读 Hummingbird arXiv 全文（2507.03308v2）后确认，它的参考文献 [11] 就是本篇；而工作流下发的题目（Lembda，APPT 2025）经核实是另一篇论文，笔记见同目录 `embda.md`。
> 读法：arXiv HTML 全文（v1，唯一版本）逐节读完；3 张表、5 张图另把 PDF（共 7 页）栅格化后目视核对。论文数字后括号内是出处（节号 / 表号 / 图号）；🟡 开头的是本笔记自己的换算或推断，附算式；「论文未说明 / 论文未涉及」表示原文没有这项内容。ZCU102 规格（XCZU9EG，4GB PS DDR4 + 512MB PL DDR，2520 个 DSP48E2，4 个 128-bit AXI HP 口）取自任务说明，不是论文内容。

## 1 书目信息

| 项 | 内容 |
|---|---|
| 题目 | Pushing up to the Limit of Memory Bandwidth and Capacity Utilization for Efficient LLM Decoding on Embedded FPGA |
| 作者 | Jindong Li、Tenglong Li、Guobin Shen、Dongcheng Zhao、Qian Zhang、Yi Zeng（通讯作者邮箱 q.zhang@ia.ac.cn、yi.zeng@ia.ac.cn） |
| 单位 | 中国科学院自动化研究所 Brain-inspired Cognitive Intelligence Lab；Center for Long-term Artificial Intelligence；School of Future Technology；中国科学院大学 School of Artificial Intelligence；中国科学院 Key Laboratory of Brain Cognition and Brain-inspired Intelligence Technology（按原文顺序列出，未逐人对应上标） |
| 出处 | arXiv:2502.10659v1 [cs.AR]，2025-02-15 提交，arXiv 页面上只有 v1。arXiv 备注自述「Accepted by DATE2025」，即 Design, Automation and Test in Europe (DATE) 2025。IEEE Xplore 正式条目本次没有核对，camera-ready 与 arXiv v1 有无差异未知 |
| 链接 | https://arxiv.org/abs/2502.10659 ｜ https://arxiv.org/html/2502.10659v1 |
| 代码 | 未见开源。全文（含参考文献）没有自研代码的仓库链接；出现的仓库地址只有上游工具 SpinalHDL [27] 和 llama.cpp [31] |
| 资助 | Chinese Academy of Sciences Foundation Frontier Scientific Research Program (ZDBS-LY-JSC013)；Institute of Automation, CAS (Grant No. E411230101)（第 IX 节） |

## 2 目标平台与资源

| 项 | 论文口径 | 出处 |
|---|---|---|
| 板卡 | KV260（原文称「Zynq-based KV260 platform」），Zynq UltraScale+ MPSoC | Abstract、第 VI-A 节 |
| 芯片型号 | 论文未说明（只写到 MPSoC 家族） | — |
| DDR | 4GB，64-bit，2400Mbps DDR4，挂在 PS 侧 | Abstract、第 VI-A 节 |
| DDR 带宽 | 19.2 GB/s | Abstract、第 VI-A 节 |
| PL 时钟 | 300 MHz（LUT 占用高达约 70% 的情况下） | 第 I 节贡献 3、第 VI-A 节、Table II |
| AXI | 4 个 128-bit AXI 端口访问 PS DDR；PS 经 AXI-Lite 送 token index。Fig.5A 画出 S_AXI_HP_0–3（各 128b）、M_AXI_HP、AXI Lite（载 TokenIndex、isPrefill） | 第 VI-A 节、Fig.5A |
| 功耗 | 6.57 W，出自 Vivado 报告（估算值） | 第 VII-A 节、第 VII-B 节、Table II |
| 软件环境 | bare-metal，无操作系统 | Abstract、第 VII-A 节、Fig.1 |

资源用量（Table I，「用量 / 占器件比例」）：

| 资源 | 合计 | MemCtrl | VPU | SPU |
|---|---|---|---|---|
| LUT | 78K / 67% | 14K / 12% | 34K / 30% | 29K / 25% |
| FF | 105K / 45% | 21K / 8% | 44K / 19% | 40K / 16% |
| CARRY | 3.8K / 26% | 0.6K / 4% | 2.1K / 14% | 1K / 6% |
| DSP | 291 / 24% | 1 / 0 | 266 / 21% | 24 / 2% |
| URAM | 10 / 16% | 7 / 11% | 0 / 0 | 3 / 4% |
| BRAM | 36.5 / 25% | 30 / 20% | 0 / 0 | 6.5 / 5% |

- VPU 占用 LUT 与 DSP 最多（FP16 稠密计算）；MemCtrl 占用 BRAM 与 URAM 最多，因为里面是 AXI Datamover IP，并缓存 AXI 口来的数据（第 VII-B 节）。
- 🟡 4 个口 × 128 bit × 300 MHz = 19.2 GB/s，正好等于 DDR 峰值。原文的理由是「To align with the available bandwidth of KV260, we utilize four AXI ports, with the system frequency set to 300 MHz」（第 VI-A 节）。
- 工具链：SpinalHDL 设计、cocotb 仿真、Xilinx Vivado 2022.2 综合实现，功耗取自 Vivado 报告（第 VII-A 节）。

## 3 模型与压缩

| 项 | 论文口径 | 出处 |
|---|---|---|
| 模型 | LLaMA2-7B（7B parameters） | Abstract、第 I 节、第 VII-A 节 |
| 权重量化 | W4A16，采用 AWQ；用 AutoAWQ 库量化 | 第 IV-A 节、第 VII-A 节 |
| 分组大小 | 128（原文措辞是「Assuming a quantization group size of 128」） | 第 V-B1 节 |
| scale / zero point | 16-bit scale、4-bit zero point，与权重交错存放 | 第 V-B1 节、Fig.4A |
| 对称 / 非对称 | 论文未说明（没有这两个词）；🟡 既然带 zero point，应是非对称量化 | 第 V-B1 节 |
| 校准集 | 论文未说明 | — |
| 激活精度 | FP16（「we adopt FP16 computation on FPGA」） | 第 VI-B 节 |
| KV cache | KV8 linear quantization：K/V 生成时在片上量化后写回外部存储，取回时反量化 | 第 IV-B 节 |
| 剪枝 / 低秩 | 论文未涉及（本文设计没有用） | — |
| 压缩后权重 | 3556MB（Fig.1 标注「LLaMA2-7B AWQ-4bit Model Weights 3556MB」）；正文另称约 3.5GB | Fig.1；Abstract、第 I 节 |

- 🟡 Fig.1 的数字自洽：3556 + 264 = 3820；3820 ÷ 4096 = 93.26%，约等于摘要的 93.3%。可见图里的 MB 按 2^20 计、4GB 按 4096MB 计，且 93.3% 只含「权重 + KV cache」两块——嵌入表若单独占空间，只能已经算在 3556MB 里。
- 🟡 按第 V-B1 节的排布算元数据开销：1 个 scale transaction 管辖 2,048 个权重，1 个 zero transaction 管辖 4 组共 8,192 个权重；合计 5 个元数据 transaction 对应 128 个权重 transaction，开销 5 ÷ 128 = 3.9%。
- KV 量化公式（第 VI-C 节 Quant，照抄原文）：s = (x_max − x_min) / 255，z = ⌈x_min / s⌉，第二遍写成 (x − z)·s。符号上的疑点见第 8 节。
- 选 KV8 而不是 KV4 的理由：论文引 [23]，称 ≤13B 的模型用 KV8 更能保住多步推理等能力（第 IV-B 节）。

## 4 内存层级与卸载

全部数据都在 PS DDR 里；没有 PL DDR，也没有运行时从 Flash 流式读权重的设计。

| 数据 | 位置 | 大小 | 出处 |
|---|---|---|---|
| 模型权重（W4） | PS DDR | 3556MB | Fig.1 |
| KV cache（KV8，按 1024 tokens 预留） | PS DDR | 264MB | Fig.1、第 VII-A 节 |
| 嵌入表 | PS DDR 高地址段 | 论文未说明 | 第 VII-A 节 |
| lm_head | 论文未说明（Fig.2 只画了一个「LM Head & Sample」方框） | 论文未说明 | Fig.2 |
| 隐状态 / 激活 | 片上，不下 DDR（「always kept on-chip and not offloaded to DDR」） | 论文未说明 | 第 VI-D 节 |
| 权重来源 | SD 卡 → C bare-metal 程序搬进 DDR | 灌入耗时论文未说明 | 第 VII-A 节 |

- 地址划分（第 VII-A 节）：4GB 分两半，低 2GB 为 0x00000000–0x7FF00000（编译器保留 1MB），高 2GB 为 0x80000000–0xFFFFFFFF；嵌入表、模型权重、**前 16 层**到 1024 tokens 的 KV cache 预留区放在高地址段，其余放低地址段。
- 为什么不用操作系统：权重已经占满 DDR，「impossible to load a Linux operating system with so little memory remaining」（第 VII-A 节）。
- 每生成一个 token 搬多少字节：
  - 论文的口径：利用率 = 实测 token/s ÷（带宽每秒可完成的模型权重传输次数）（第 VII-C 节）；由此得理论上限 5.8 token/s（Table II 脚注 1）。
  - 🟡 19.2 ÷ 5.8 = 3.31 GB/token；实测 4.9 × 3.31 = 16.2 GB/s，即 19.2 × 84.5%。
  - 🟡 这个 3.31 GB 小于 Fig.1 的 3556MB（按 2^20 计约 3.73 GB）。差值是因为嵌入表 / lm_head 不计入，还是 scale / zero 不计入，论文未说明。
  - 🟡 KV 流量：Fig.4B 标注 32 层、32 头；第 VI-C 节 RoPE 的频率下标到 4094，推得隐层 4096、每头 128。每 token 写入 32 × 32 × 128 × 2 = 262,144 B = 256 KiB，1024 tokens 共 256 MiB；再加 scale-zero pack 32 × 32 × 2 × 1024 × 4 B = 8 MiB，合计 264 MiB，与 Fig.1 的 264MB 吻合。读回历史 K/V 的流量论文没有给数字。

## 5 数据通路与 PS/PL 分工

| 环节 | 承担者 | 出处 |
|---|---|---|
| 分词、发 token index | PS CPU（经 AXI-Lite）；Fig.1 标注 PS 跑「Tokenizer & Decode Program」 | 第 VI-A 节、Fig.1 |
| 把命令拆成 4 份、每个 AXI 口一份 | PL 的 memory command generator | 第 VI-A 节 |
| 反量化（512-bit 权重 → 128 路 FP16） | PL（Fig.5B 标注 512b → 2048b） | 第 VI-B 节、Fig.5B |
| 全部线性投影（GEMV） | PL 的 VPU DOT engine | 第 VI-B 节 |
| 注意力（QK、按 softmax 权重求和 V） | PL，head-wise 流水 | 第 V-A 节、Fig.3 |
| RoPE | PL 的 SPU，on-the-fly | 第 V-A 节、第 VI-C 节 |
| RMSNorm | PL 的 SPU | 第 VI-C 节 |
| Softmax | PL 的 SPU | 第 VI-C 节 |
| SiLU | PL 的 SPU | 第 VI-C 节 |
| KV 量化 / 反量化 | PL | 第 IV-B 节、第 VI-C 节 |
| 残差加、post-attention LN 所需的平方和 | 在 W_O 投影产出结果的同时计算 | 第 V-A 节、Fig.3 |
| lm_head、采样 | 论文未说明 | — |

- 权重怎么流入（第 VI-A 节、Fig.5A）：4 路 128-bit AXI → 同步 → 拼成 512-bit → 解复用出 scales、zero points、quantized weights、token embeddings 四类。
- 权重怎么打包（第 V-B1 节、Fig.4A，Bus-width Aligned Data Arrangement）：zero point、scale、weight 交错排列，保证全是连续大突发。每个 transaction 装 64 个 4-bit 权重、或 64 个 4-bit zero point、或 16 个 16-bit scale；g128 下 1 个 scale transaction 覆盖 2,048 个权重（等于 32 个权重 transaction），1 个 zero transaction 覆盖 4 组「scale + 32 权重」。动机：逐组取 scale / zero 是小包传输，拖低带宽；整层的 scale / zero 一次载入片上又放不下。
- KV 的 scale-zero 打包（第 V-B2 节、Fig.4B）：每个 pack 32-bit（16-bit scale + 8-bit zero point + 8-bit 填充）；FIFO 的一个 512-bit 单元装 16 个 pack，即攒满 16 个 token 再整包写回 DDR。
- DOT engine 结构（第 VI-B 节、Fig.5B）：是向量点积引擎，不是矩阵引擎——128 个 FP16 乘法器（对齐反量化后的 128 路权重）→ 加法树 → scaling multiplier → accumulator；Len = 128；操作数走 DOT operand FIFO，由两个 in / out FSM 控制（第 VI-D 节）。原文明确是「牺牲 prefill 性能」来换 decode 的带宽—面积平衡。
- SPU 各模块（第 VI-C 节）：RoPE = rotator + sin/cos 查表（ROM 存 4096 点的四分之一周期正弦）+ 地址生成（存 10000.0^(−i/4096)，i = 0, 2, 4 … 4094）；RMSNorm 两遍（第一遍的均方值可由 DOT engine 代算）；Softmax 三遍（求最大值 m → 求 d = Σ e^(x_i − m) → 求 s_i = e^(x_i − m) / d）；SiLU 算 x / (1 + e^(−x))。
- 隐状态通路（第 VI-D 节）：RMSNorm、RoPE、softmax、MLP 门控输出的串行输出经串并转换后进 DOT operand FIFO，全程不出片。
- 注意力层的流水顺序（第 V-A 节、Fig.3，单个 head）：DOT 通道依次是 Linear W_Q → Linear W_K → DOT KCache → Linear W_V → Scaled DOT VCache → 下一个 head …… → 所有 head 做完后 Linear W_O；Q RoPE、K RoPE、QK Local、Softmax、K Quant、V Quant、Residual Add、Square Sum 分别藏在对应的稠密计算后面。

## 6 性能实测

| 指标 | 数值 | 测试条件 | 出处 |
|---|---|---|---|
| decode 吞吐 | 4.9 token/s（正文称「around 5 token/s」） | LLaMA2-7B W4A16，KV260；测量时的上下文长度论文未说明 | Table II、Table III、Abstract |
| 理论 decode 上限 | 5.8 token/s | 按 19.2 GB/s 折算 | Table II 脚注 1、Table III |
| 带宽利用率 | 84.5%（Abstract 与 Fig.1 称 85%） | 同上 | Table II、Table III、Fig.1 |
| 实测带宽 | 🟡 19.2 × 84.5% = 16.2 GB/s | 由 Table II 推算 | — |
| 容量占用 | 93.3%（权重 3556MB + KV cache 264MB） | 上下文最长 1024 tokens，bare-metal | Fig.1、第 I 节贡献 1 |
| 功耗 | 6.57 W @ 300 MHz | Vivado 报告估算，不是板级实测 | 第 VII-A 节、第 VII-B 节 |
| 能效 | 论文未说明；🟡 6.57 ÷ 4.9 = 1.34 J/token（只含片内估算功耗） | — | — |
| prefill 吞吐 | 论文未说明（只说牺牲了 prefill 性能） | — | 第 III 节、第 VI-B 节 |
| 量化后精度 | 论文未说明 | — | — |

与嵌入式 CPU / GPU 对比（Table III，全部是 4-bit LLaMA2-7B；他人数据取自已有文献或框架官网，第 VII-D 节）：

| 设备 | GB/s | 框架 | 理论 token/s | 实测 token/s | Util. |
|---|---|---|---|---|---|
| Pi-4B 8GB | 12.8 | llama.cpp | 3.9 | 0.11 [32] | 2.8% |
| Jetson AGX Orin | 204.8 | llama.cpp | 62.5 | 4.49 [32] | 7.2% |
| Jetson AGX Orin | 204.8 | TinyChat | 62.5 | 33 [34] | 52.8% |
| Jetson AGX Orin | 204.8 | NanoLLM | 62.5 | 47.1 [36] | 75.4% |
| Jetson Orin Nano | 68 | NanoLLM | 20.7 | 16.4 [36] | 79.2% |
| KV260（本文） | 19.2 | Ours | 5.8 | 4.9 | 84.5% |

- 这张表比的是带宽利用率，不是加速比；论文没有在同一块板上自测 CPU 软件基线。
- 与 FPGA 工作对比（Table II）里和本板有关的行：LlamaF 在 **ZCU102** 上跑 TinyLLaMA（1.1B）W8，164K LUT / 171K FF / 223 BRAM / 528 DSP / 205 MHz / 5.08 W，该行标的带宽是 **21.3 GB/s**，理论 19.3、实测 1.5 token/s，利用率 7.7%；SECDA 在 PYNQ 上 2.1 GB/s、W4、实测 0.58 token/s、15.2%。本文 KV260 行：78K LUT / 105K FF / 36.5 BRAM / 291 DSP / 300 MHz / 6.57 W / 19.2 GB/s。

## 7 可迁移技术清单

「可行性与前提」一列是本笔记的判断，不是论文内容；带数字的判断另加 🟡。Qwen3-8B 的结构取自官方 config（hidden 4096、intermediate 12288、36 层、32 个 Q 头 / 8 个 KV 头、head_dim 128、词表 151936、`tie_word_embeddings: false`）。

| # | 做法 | 论文里的收益 | 出处 | 搬到 ZCU102 + Qwen3-8B 的可行性与前提 |
|---|---|---|---|---|
| 1 | bare-metal 不装操作系统，DDR 全部留给权重与 KV cache | 容量占用做到 93.3%；代价是装不下 Linux | Abstract、第 VII-A 节、Fig.1 | 对 8B 是硬约束，建议采纳，内存账见下表。前提：自己解决分词、串口输入输出、SD 读文件 |
| 2 | 4 个 128-bit AXI 口 + 300 MHz，让 PL 口宽铺满 DDR 带宽 | PL 口理论上限等于 DDR 峰值 19.2 GB/s；没有单独的消融数字 | 第 VI-A 节 | ZCU102 的 4 个 HP 口齐全，形态一致。🟡 4 × 16 B × 300 MHz = 19.2 GB/s，高于仓库文档按 UG1182 写的 17.06 GB/s（`docs/hummingbird-zcu102-llm-deployment.md:31`），口数够用；要用满带宽需 4 口同开 |
| 3 | zero point / scale / weight 交错的权重排布，全程连续大突发 | 是 84.5% 利用率的组成部分；没有单独的消融数字 | 第 V-B1 节、Fig.4A | 可直接用：离线把 AWQ g128 的 Qwen3-8B 权重按同一格式重排成裸二进制，PL 侧解复用按同一格式对齐。transaction 位宽的疑点见第 8 节 |
| 4 | KV8 片上量化，scale / zero 攒进 FIFO 整包写回 | 1024 tokens 的 KV cache 只占 264MB；🟡 同条件 FP16 约 2 × 256 MiB = 512 MiB，省一半 | 第 IV-B 节、第 V-B2 节、Fig.1、Fig.4B | 可用。🟡 Qwen3-8B 是 GQA：每 token 36 × 8 × 128 × 2 = 73,728 B = 72 KiB，4096 ctx 约 288 MiB，另加 pack 约 9 MiB。前提：先验证 KV8 对 Qwen3 精度的影响 |
| 5 | head-wise 融合流水，把 RoPE / softmax / 量化 / 残差藏在稠密 DOT 后面 | 「no cycle penalties」；没有单独的消融数字 | 第 V-A 节、Fig.3 | 思路可用，但不能照搬：LLaMA2-7B 用的是 multi-head attention（第 III 节；Fig.4B 标 32 头），每个 head 各有一份 K/V；Qwen3-8B 是 GQA，K/V 要被 32 ÷ 8 = 4 个 Q 头复用，流水要重排。Hummingbird（arXiv 2507.03308v2 第 IV-E 节）专门改了这一点 |
| 6 | 隐状态全程留在片上，不写 DDR | DDR 带宽全给权重；没有单独的消融数字 | 第 VI-D 节 | 可直接用 |
| 7 | FP16 向量 DOT engine：128 个乘法器 + 加法树 + scaling multiplier + accumulator | VPU 用 34K LUT / 266 DSP，整个 IP 78K LUT / 291 DSP | 第 VI-B 节、Table I | 资源绰绰有余（任务给定 2520 个 DSP48E2）。🟡 128 路对得上 Qwen3-8B 各维：q_proj 输出 4096 = 32 × 128，k/v_proj 输出 1024 = 8 × 128，FFN 12288 = 96 × 128。前提：接受 prefill 慢；要提 prefill 得另做矩阵引擎，本文没做 |
| 8 | PS 只做分词和发 token index，命令在 PL 侧拆到 4 个口 | CPU 不在数据通路上；没有单独的消融数字 | 第 VI-A 节、Fig.5A | 可照搬。若不采用 bare-metal 而保留 Linux，需用 reserved-memory 把权重区与内核隔开 |
| 9 | 灌入流程：AutoAWQ 量化 → 转自定义格式 → 放 SD 卡 → bare-metal 程序搬进 DDR | 无数字，灌入耗时论文未说明 | 第 VII-A 节 | 流程可复用；SD 驱动与大文件搬运要自己写，论文未说明其实现 |
| 10 | 评价口径：利用率 = 实测 token/s ÷（带宽 ÷ 每 token 权重字节） | 84.5%，高于 Table III 里全部软件方案 | 第 VII-C 节、Table III | 建议作为 ZCU102 上的验收指标；每 token 权重字节要把 lm_head 算清楚（见第 8 节第 2 条） |

Qwen3-8B 在 ZCU102 上的内存账（🟡 全部是本笔记的估算。权重按 W4 + g128，每权重 4 + 16/128 + 4/128 = 4.15625 bit。36 层矩阵权重只算 q/k/v/o 投影与三层 MLP：36 × (2 × 4096 × 4096 + 2 × 4096 × 1024 + 3 × 4096 × 12288) = 6,945,767,424 个参数 → 3,608,543,232 B = 3441 MiB；各层 norm 参数未计，量级在 1 MiB 以内。lm_head 与嵌入表各 151936 × 4096 = 622.3M 个参数 → 各 308 MiB）：

| 方案 | PS DDR 占用 | 占 4096 MiB | 结论 |
|---|---|---|---|
| 权重、lm_head、嵌入表全进 PS DDR，ctx 2048 | 3441 + 308 + 308 + 148.5 = 4205.5 MiB | 102.7% | 放不下 |
| 嵌入表挪出 PS DDR，ctx 1024 | 3441 + 308 + 74.3 = 3823 MiB | 93.3% | 与本文同紧度，只能 bare-metal |
| 嵌入表挪出 PS DDR，ctx 2048 | 3441 + 308 + 148.5 = 3897.5 MiB | 95.2% | 比本文更紧，余量不到 200 MiB |

- KV8 + pack 的占用：ctx 1024 为 72 + 2.25 = 74.25 MiB，ctx 2048 为 144 + 4.5 = 148.5 MiB（算法同第 4 节）。
- 🟡 嵌入表（W4，308 MiB）可以放进 512MB PL DDR：decode 每 token 只取 1 行，4096 × 0.5 B = 2 KiB，对 PL DDR 的窄带宽不敏感。这是本笔记的设计建议，不是论文内容。
- 🟡 decode 速度预估：每 token 从 PS DDR 读 3441 + 308 = 3749 MiB = 3.93 GB；按本文的 84.5% 利用率，带宽取 17.06 GB/s 得 17.06 × 0.845 ÷ 3.93 = 3.7 token/s；若按 Table II 给 ZCU102 标的 21.3 GB/s，则为 21.3 × 0.845 ÷ 3.93 = 4.6 token/s。两个带宽哪个对，以本板实测为准。

## 8 存疑与未说明

1. **每 token 读多少权重，口径不清。** 理论上限 5.8 token/s 反推是 3.31 GB/token（🟡 19.2 ÷ 5.8），而 Fig.1 的权重是 3556MB（按 2^20 计约 3.73 GB）。嵌入表、scale / zero 开销是否计入，论文未说明。
2. **lm_head 与采样没有交代。** 全文没有讲 logits 怎么算、由谁采样（Fig.2 只有一个「LM Head & Sample」方框）。输出投影矩阵是否每 token 全读一遍、是什么格式，论文未说明，这直接影响带宽账。
3. **单位不统一。** 正文写「around 3.5GB」，Fig.1 写 3556MB；GB 与 GiB、MB 与 MiB 论文未说明（🟡 只有按 2^20 计才能对上 93.3%）。
4. **transaction 位宽对不上。** 原文说假设 512-bit 总线，但每个 transaction 只装 64 × 4 bit = 256 bit（权重）或 16 × 16 bit = 256 bit（scale），另一半装什么论文未说明；Fig.4A 画成成对的列，无法据此复原字节级布局。
5. **量化公式照抄有疑。** z = ⌈x_min / s⌉ 没有负号，第二遍写成 (x − z)·s，更像反量化公式；按字面无法复算出正确的 8-bit 定点结果。
6. **KV 量化的粒度与 FIFO 时序不清。** 每个 32-bit pack 对应多大一组 K / V 值，论文未说明；🟡 只有按「每层每头每 K 或 V 一个 pack」才能对上 264MB。「once we begin the inference process for the 16th token」与「攒 16 个 token」也差一位。
7. **Table I 的分项百分比加不平。** FF：8 + 19 + 16 = 43%，合计却写 45%；CARRY：4 + 14 + 6 = 24%，合计 26%；DSP：0 + 21 + 2 = 23%，合计 24%；URAM：11 + 0 + 4 = 15%，合计 16%。应是取整或有未列出的逻辑，论文未说明。
8. **Table II 脚注标错位。** SECDA 行的 TinyLLaMA 标了脚注 7，而「TinyLLaMA model is 1.1B」是脚注 8；LlamaF 行的 TinyLLaMA 没有标。
9. **「6% higher utilization」对不上表。** 第 VII-D 节称比 Jetson Orin Nano + NanoLLM 高 6%，Table III 里是 84.5% − 79.2% = 5.3 个百分点。
10. **功耗是估算值。** 6.57 W 出自 Vivado 报告（第 VII-A 节），不含 PS、DDR 与板级损耗；论文没有实测功耗，也没有能效数据。
11. **decode 测试条件不全。** 4.9 token/s 对应的上下文长度、prompt 长度论文未说明；也没有精度（perplexity 等）结果。
12. **芯片型号没写。** 全文只说 KV260 / Zynq UltraScale+ MPSoC。正文里这个模块叫 MCU，Table I 与 Fig.5 里叫 MemCtrl，是同一个东西。
13. **版本。** 本笔记读的是 arXiv v1；DATE 2025 正式版有没有改动，没有核对。
14. **ZCU102 带宽有两个口径。** Table II 给 LlamaF（ZCU102）一行标的是 21.3 GB/s，仓库文档 `docs/hummingbird-zcu102-llm-deployment.md:31` 按 UG1182 写的是 17.06 GB/s。前者不是本文的实测值，两者矛盾，需以本板实测为准。
