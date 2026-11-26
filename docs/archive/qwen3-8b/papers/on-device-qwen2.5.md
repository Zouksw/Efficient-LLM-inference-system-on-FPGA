# On-Device Qwen2.5 精读笔记

> 读法：论文数字后括号内是出处（节号/表号/图号），全部读自 arXiv v1：先通读 arXiv HTML 全文页，再把 PDF（共 5 页）逐页渲染成图核对版面、4 张图的图内标注和参考文献。🟡 开头的是本笔记自己的换算或推断，附算式。「论文未说明 / 论文未涉及」表示原文没有这项内容。ZCU102 规格（XCZU9EG，4GB PS DDR4 + 512MB PL DDR，2520 个 DSP48E2，4 个 128-bit AXI HP 口）取自任务说明；Qwen2.5-0.5B 与 Qwen3-8B 的层维度取自 Hugging Face 上的 `config.json`（链接见第 3、7 节），都不是论文内容；第 2 节的 K26 器件总量取自 AMD DS987 数据手册，也不是论文内容。
>
> 修订记录：2026-11-24 经独立核对后，更正了通道与宏的对应关系、KV cache 算式、Fig. 3 的读图和三处出处标注，并补入 PE 算式与端口位宽、是否上板的口径、19.2 GB/s 的性质、论文提到的 ZCU102 先例。

## 1 书目信息

- 题目：On-Device Qwen2.5: Efficient LLM Inference with Model Compression and Hardware Acceleration（与任务给出的题目逐字一致）
- 作者/单位：Maoyang Xiang\*、Ramesh Fernando\*、Bo Wang，Singapore University of Technology and Design（SUTD）；\* 为 Equal contribution（PDF 第 1 页）。
- 出处：arXiv:2504.17376v1 [cs.AR]（交叉列出 cs.LG），2025-04-24 提交，只有 v1，许可证 CC BY 4.0。**目前只查到预印本，没有查到会议/期刊版本。**
  - 核实方式：arXiv 摘要页实读，页面没有 Comments / Journal-ref 字段；OpenAlex API 记录为 `type: preprint`、`is_published: false`；Crossref 按标题查询，返回的前 6 条里没有同名条目。
  - 没取到的：Semantic Scholar API 两条路（curl、本地 fetch MCP）都返回 HTTP 429；DBLP 经代理 TLS 握手失败，经本地 fetch MCP 取回的是 HTML 而不是 JSON。所以「没有正式版本」只是上述三个来源的结论。
- 链接：https://arxiv.org/abs/2504.17376 ｜ https://arxiv.org/html/2504.17376v1 ｜ https://arxiv.org/pdf/2504.17376v1
- 代码：未见开源。全文（含参考文献）没有本文的代码或仓库链接，唯一的 GitHub 链接属于参考文献 [19] 的 llama2.c（本文 C 实现的出处，第 III-A 节）。2026-11-24 用 GitHub 搜索 API 查 `AWQ_MACRO`、`Qwen2.5 KV260 AWQ FPGA`、`Qwen AWQ KV260 accelerator` 都是 0 个仓库；`On-Device Qwen2.5` 命中 68 个，只看了前 8 个，均无关。这是「没找到」，不是「确证不存在」。
- 篇幅：PDF 5 页（正文约 4 页，第 4–5 页为参考文献），I–V 共 5 节，3 张表、4 张图、1 个公式；没有致谢或资助说明。

## 2 目标平台与资源

| 项 | 值 | 出处 |
|---|---|---|
| 板卡/芯片 | Xilinx Kria KV260，含 Kria K26 SOM（Zynq UltraScale+ MPSoC）；PS 为四核 ARM Cortex-A53，Fig. 1 里还画了 Cortex-R5F | 摘要、第 I 节、第 III 节、Fig. 1 |
| PS DDR 容量 | 论文未说明。Fig. 1 是改自 K26 SOM 数据手册 [10] 的通用框图，画的是 4 个「DDR4 (1GB) x16」，不能当作 KV260 的实配容量 | Fig. 1 |
| 内存带宽 | 19.2 GB/s（原文只说 KV260「constrained by a memory bandwidth of 19.2 GB/s」，没说是理论值还是实测；全文没有任何实测带宽或利用率数字）。🟡 应是理论峰值：Fig. 1 画 4 个「x16」DDR4 合计 64 bit，19.2 GB/s ÷ 8 B = 2.4 GT/s，正好是 64-bit DDR4-2400 的理论峰值（DDR 速率论文没写，这一步是推算） | 第 II-B 节、Fig. 1 |
| PL DDR / Flash / SD | 论文未涉及 | — |
| PL 时钟 | 200 MHz | 第 III-B 节 |
| LUT | 96,553（82%） | Table II |
| FF | 110,405（47%） | Table II |
| DSP | 384（30%） | Table II |
| BRAM / URAM | 论文未给出：Table II 只有 DSP、FF、LUT 三列。正文只在 Challenge 1 里说 PL 侧 Block RAM、URAM 的容量和带宽有限 | Table II、第 I 节 |
| PS↔PL 接口 | 4 条通道、每条 128-bit。第 III-A 节的原文是「4 channels, each with 128-bit data」，没有 AXI 字样；AXI 出现在第 III-B 节（「four Advanced eXtensible Interface (AXI) channels」）和 Fig. 4(a) 图注。Fig. 1 把 PL 侧接口标为 `S_AXI_HP0/1/2/3_FPD`，红色箭头是「Master AXI interface for the control signals」，蓝色双向箭头是「Master AXI interfaces for the memory transfer」 | 第 III-A、III-B 节，Fig. 4(a) 图注，Fig. 1 |

- 🟡 由百分比反推器件总量：DSP 384/0.30 ≈ 1,280，FF 110,405/0.47 ≈ 234,904，LUT 96,553/0.82 ≈ 117,748。器件总量论文未给，本笔记按 AMD DS987（Kria K26 SOM Data Sheet）「Programmable Logic」小节的 Table 1 核对：XCK26 有 CLB LUT 117,120、CLB flip-flop 234,240、DSP slice 1,248、Block RAM 144 个（36 Kb，共 5.1 Mb）、UltraRAM 64 块（288 Kb）。代入得 384/1,248 = 30.77%、110,405/234,240 = 47.13%、96,553/117,120 = 82.44%，与论文的 30% / 47% / 82% 一致（DSP 那一项论文写的是 30%，即 30.77% 的截尾值）。来源：`https://docs.amd.com/r/en-US/ds987-k26-som`（页面是 JS 应用，正文本次经 AMD 文档站 API `/api/khub/maps/gX6THsxXsWUzU8xcmObJnQ/topics/MX5P5OkogY6Pkd8~AvnflA/content` 取回，该文档最近发布于 2026-03-25）。
- 论文对算术精度的说明只有一句：「KV260 平台本身不支持更低精度的浮点格式，所以所有 MAC 都用 FP32」（第 III-B 节）；论文没有解释为什么 LUT/FF 占用高。🟡 本笔记的推断：占用高（82% 的 LUT、47% 的 FF）很可能来自用逻辑资源搭 FP32 乘法器。
- 🟡 若 4 个 128-bit 口都工作在 200 MHz，权重流入的理论上限是 4×16 B×200 MHz = 12.8 GB/s；论文未说明 AXI 时钟域是否就是 200 MHz。

## 3 模型与压缩

- 模型：Qwen2.5-0.5B，decoder-only（摘要、第 I 节、第 II-A 节）。参数量、层数、各维宽度论文均未给出。🟡 按 `https://huggingface.co/Qwen/Qwen2.5-0.5B/blob/main/config.json`（hidden 896、intermediate 4864、24 层、14 头、2 个 KV 头、vocab 151936、tie_word_embeddings=true）算：线性层权重 24×(2×896×896 + 2×896×128 + 3×896×4864) = 357,826,560，词嵌入 151936×896 = 136,134,656（与 lm_head 共享），合计 0.494 B；FP16 存储为 493,961,216×2 B = 987.9 MB，与论文的基线 988 MB 吻合。
- 量化方法：AWQ（Activation-aware Weight Quantization）[11]，用 AutoAWQ 库完成（第 III-A 节）。
  - 权重位宽：INT4（qweight）；scale 为 FP16；零点为 INT4（「8 zero values in INT4 precision (i.e., 32 bits)」，第 III-A 节；Fig. 3 图例 scales (16-bit) / zeros (32-bit) / qweights (32-bit)；Fig. 4(d) 图例 zero 4-bit、qweight 4-bit、scale 16-bit）。
  - 对称/非对称：非对称、带零点——PE 里先做 `weight_diff = qweight − zero`（Fig. 4(d)）。
  - 分组大小：AWQ 默认 GS=128（第 II-B 节）；本文部署用 **GS=64**，理由是「在 WNLI benchmark 上精度更高」（第 III-A 节；Table III 行名「AWQ GS=64」）。
  - 校准集：论文未说明（只写了 AWQ 的原理：按激活分布做 per-channel scaling、不依赖训练或重建，第 II-B 节）。
  - 量化了哪些层：论文未说明（没有提 lm_head、词嵌入、bias 的精度）。
- 剪枝 / 低秩分解：论文未涉及。
- 压缩后体积：988 MB → 443.81 MB（Table III）；压缩率 55.08%（只在摘要出现；第 I 节贡献 4 和第 IV 节写 55.1%；Table III 没有压缩率这一列，只有 Model Size）。各层各占多少字节论文未给出。
- 精度：WNLI 准确率 64.79% → 61.97%（Table III）。🟡 掉 2.82 个百分点（64.79 − 61.97）。

## 4 内存层级与卸载

论文没有专门讲内存层级，下表是原文能读出的全部内容：

| 数据 | 放在哪里 | 占多少 | 出处 |
|---|---|---|---|
| 量化后权重（AWQ_MACRO 形式） | 片外内存，推理时流式送进 PL；论文不区分 PS DDR / PL DDR（正文只说 off-chip memory、memory、binary file，「DDR」只在 Fig. 1 里出现，写「内存 = DDR」是 🟡 本笔记的读法） | 只有总量 443.81 MB | 第 I 节贡献 1、第 III-A、III-B 节、Table III |
| 原始权重（基线） | 基线在 PS 上运行（🟡 权重应从片外内存读，论文未明说） | 988 MB | Table III（988 MB）；基线在 PS 上跑的依据是第 III 节和 Table I 图注 |
| 词嵌入表 / lm_head | 论文未说明 | 论文未说明（Table I 只有一行「Token Embedding copy + Layer init.」32 μs） | Table I |
| KV cache | 论文未涉及（全文没有 KV cache、context length 字样） | — | — |
| 激活 / 部分和 | 累加在 PL 里做，一个输出通道累加完后把总和送给 PS | 论文未说明 | 第 III-B 节 |
| 片上缓存（BRAM / URAM） | 论文未说明（Table II 没有 BRAM / URAM 列） | — | — |
| Flash / SD 卡卸载 | 论文未涉及：模型整体在片外内存里，没有分层加载 | — | — |
| 模型文件 | 权重存成一个二进制文件，结构存成 JSON 文件 | — | 第 III-A 节 |

- 🟡 每生成一个 token 搬多少字节，论文未给出。按 batch=1、每个 token 把全部权重读一遍估算：基线 988 MB/token，本文 443.81 MB/token。
- 🟡 KV cache（论文未涉及）：按上面的 config 算，FP16 下 24 层×2（K、V）×2 头×64 维×2 B = 12,288 B = 12 KiB/token，相对权重可以忽略。
- 🟡 论文的出发点是 Challenge 1：PL 侧 Block RAM / URAM 的容量和带宽有限，参数放不下也载不快（第 I 节）。全文没有描述任何把权重缓存在片上的步骤，数据通路是 AXI → Unpack → MACRO_MAC（Fig. 4）。

## 5 数据通路与 PS/PL 分工

- 总体策略：hybrid execution，计算密集的算子放 FPGA，轻量算子放 CPU（摘要）。
- PL 侧（明确写了的）：权重的解包（unpack）、去量化（dequantize）和 MAC（第 I 节贡献 3、第 III-A 节）。论文只说加速「matrix multiplication / MAC」，没有逐层列举；按 Table I 的 MAC 行理解，是 Q/K/V、output、FFN gate/up/down 六个投影（🟡 本笔记的读法）。
- PS 侧（明确写了的）：非线性运算。「Once accumulations for an output channel are completed, the total sum will be transferred to the Processing System (PS) for non-linear operation computation」（第 III-B 节）。Table I 列出的非线性项是 RoPE（Q/K）、RMSNorm、SiLU + 逐元素乘法。
- 论文没有逐个交代的算子：注意力打分（QK^T）、softmax、Q/K/V bias addition、residual add（Table I 把它和 output/down projection 合在一行，没说在哪边做）、lm_head/logits、采样、词嵌入查表。全文没有 softmax、sampling 字样。
- 权重打包（AWQ_MACRO，第 III-A 节、Fig. 3、Fig. 4(b)）：论文改了 AWQ 原本的权重映射结构来适配宏。一个宏 = `GS × 8` 个 INT4 权重 + 8 个 scale + 8 个 zero，按 128-bit 一拍排：第 1 拍 8 个 FP16 scale，第 2 拍 8 个 INT4 zero（占 32 bit）加 96 bit 零填充，其后 `GS/4` 拍是打包成 32-bit 的 qweights（拍序是 🟡 本笔记按 Fig. 3、Fig. 4(b) 从左到右的列序读出来的，正文没有按拍序叙述）。
  - 🟡 GS=64 时：512 个权重、16 拍 qweights、共 18 拍 = 288 B，折合 4.5 bit/权重（288×8/512），其中零填充占 96/(18×128) = 4.17%。
- 权重流入顺序（Fig. 4(a)）：图上画的是 4 行×4 列共 16 个 AWQ_MACRO，按列优先编号——宏 0/1/2/3 在第 0 列、4/5/6/7 在第 1 列、8–11 在第 2 列、12–15 在第 3 列，列内箭头自上而下；灰色 CH0、黄色 CH1、青绿色 CH2、蓝色 CH3 四个箭头分别指向 MACRO MAC_0/1/2/3 下方的 Unpack。也就是每条通道连续取一列里的 4 个宏，一组 16 个宏内通道号 = ⌊宏序号/4⌋，不是逐个宏在 4 条通道间轮转（宏序号 mod 4 是宏在列内的行号）。4 个 MACRO_MAC 单元因为 4 条 AXI 通道相互独立而并行工作（第 III-B 节）。16 个之后的排法图上用省略号带过；🟡 末尾一组 4 列的底色仍是灰/黄/绿/蓝，推测按 16 个一组重复。正文没有给编号规则，只说宏「are carefully arranged in the memory as described in Section III-A」（第 III-B 节）。
- 解包单元（Fig. 4(b)、第 III-B 节）：把 scale、zero、qweight 分别拆成 128-bit；32-bit 的 qweight 字用移位加位掩码拆成 8 个 INT4，zero 同样处理；scale 全程保持 FP16。
- PE 阵列与累加（Fig. 4(c)(d)、第 III-B 节）：`8×8` PE 阵列；7 个加法器组成 8 输入加法树，对灰色滑窗内 8 个 PE 的 `p_sum` 求和并累加（图注）；每行有一条横向连线向下接入该行的每个 PE（图上没标线上是什么，🟡 按 Fig. 4(d) 的端口推测是 input activation）。PE 内部是 1 个减法器加 2 个乘法器。
  - 🟡 PE 总数论文未给出。若按 4 个单元×8×8 = 256 个 PE 算：每个 PE 摊 1.5 DSP（384/256）、431 FF（110,405/256）、377 LUT（96,553/256）；峰值 256×200 MHz = 51.2 G MAC/s。
- PE 里实际算什么（Fig. 4(d)、第 III-B 节）：`p_sum = weight_diff × scaled_activation`，其中 `weight_diff = qweight − zero`（「zero value is subtracted from the qweight」），`scaled_activation = input activation × scale`。scale 乘在输入激活上，不是先把权重还原成 FP32 再乘。端口位宽（Fig. 4(d) 图例）：zero 4-bit、qweight 4-bit、scale 16-bit、input activation 32-bit；weight diff、scaled activation、p_sum 的位宽论文未说明，只说 MAC 用 FP32（第 III-B 节）。🟡 这与先把权重还原成 `s×(q−z)` 再乘 `x` 在代数上等价；把 scale 挪到激活侧后，权重侧每个权重只需一次乘法（不过论文的 PE 里 `input activation × scale` 仍在每个 PE 内各算一遍，Fig. 4(d)）。
  - 论文对去量化发生在哪里有两种说法：第 III-A 节说宏里的 8 个 scale、8 个 zero「are used to dequantize the weights in INT4 to FP32 prior to the pre-fill stage and decode stage」；第 III-B 节说的是数据流进 MACRO_MAC 单元之后、「weight dequantization before multiplying with input activations」的流水过程。
- AXI：4 个口（第 III-B 节「four Advanced eXtensible Interface (AXI) channels」、Fig. 4(a) 图注「4 AXI channels」），每口 128-bit（第 III-A 节「4 channels, each with 128-bit data」）。是否用 DMA、读突发长度、PS→PL 控制口位宽、结果怎么从 PL 回到 PS：论文未说明。
- 第 I 节贡献 2 还提到利用了 Cortex-A53 的 VFP4 浮点单元，但没说用在哪一步。

## 6 性能实测

| 项 | 基线 | 本文 | 测试条件与出处 |
|---|---|---|---|
| 吞吐（Tokens/s） | 2.80 | 5.10\* | Table III。\*「Based on co-simulation results」：5.10 是协同仿真口径，不是上板端到端实测。基线 2.80 没有脚注，但论文也没写它怎么测的 |
| decode / prefill | 未分开报告 | 未分开报告 | 式 (1) 里有 `Ratio_throughput_P`（prefill）和 `_D`（decode）两项，但这两个吞吐的数值论文未给出 |
| 模型体积 | 988 MB | 443.81 MB | Table III、第 IV 节 |
| WNLI 准确率 | 64.79% | 61.97% | Table III |
| 综合得分 | 0.4 | 0.55 | Table III、式 (1) |
| 加速前延迟分解 | Total 15,952 μs，MAC 占 91.6% | 加速后的分解未给出 | Table I：PS 上、-Ofast 与 SIMD、用满 4 个 A53 核；时间含计算与访存 |
| 实测带宽 / 带宽利用率 | 论文未给出 | 论文未给出 | — |
| 功耗 / 能效 | 论文未涉及 | 论文未涉及 | 摘要和第 II-C 节只泛谈能耗 |

- 式 (1)：`Tot_1st = 0.4×Ratio_accuracy/MAX(Ratio_accuracy) + 0.2×Ratio_memory/MAX(Ratio_memory) + 0.2×Ratio_throughput_P/MAX(Ratio_throughput_P) + 0.2×Ratio_throughput_D/MAX(Ratio_throughput_D)`（第 IV 节）。
- Table I 明细（μs，括号内为占比）：Token Embedding copy + Layer init. 32（0.20%）；Q/K/V Projection MAC 1,815（11.38%）；Q/K/V Bias addition 35（0.22%）；Output projection + Residual Add 839（5.26%）；MHA computation (Concatenation) 42（0.26%）；FFN Gate + Up Projection 8,148（51.08%）；FFN Down Projection + Residual Add 4,651（29.15%）；Overall MAC operations 14,650（91.61%）；RoPE 87（0.54%）；RMSNorm 25（0.16%）；SiLU + 逐元素乘 278（1.74%）；Total 15,952（100%）。
- 🟡 提速 1.82×（5.1/2.8），每 token 357.1 ms → 196.1 ms。
- 🟡 论文没有报带宽。若按每 token 读一遍整个模型折算等效带宽：基线 988 MB×2.8 = 2.77 GB/s，本文 443.81 MB×5.1 = 2.26 GB/s，分别是 19.2 GB/s 的 14.4% 和 11.8%。这只是折算值，「每 token 全量读一遍」是本笔记的假设。
- 上下文长度、batch、prompt 长度、生成长度、重复次数：论文未说明。综合工具：论文未点名（全文没有 Vivado / Vitis HLS 字样），Table II 图注只写「Synthesized resource utilization」。
- 是否真的上板：论文声称做了端到端部署——第 I 节贡献 2「successfully realize end-to-end inference of the Qwen2.5-0.5B model」、第 III-A 节「fully automated, allowing for seamlessly inference deployment on the KV260 platform」、第 V 节「presents an end-to-end inference framework」；摘要和第 I 节贡献 4 把 5.1 tokens per second 直接当成果报告，不带限定。能确定的只有：唯一报出的本文吞吐来自协同仿真（Table III 脚注），Table II 只是综合结果（第 III-B 节「the synthesis results of our accelerator, which operates at a frequency of 200 MHz」，没提布线后时序），基线 2.80 的测法未写。
- 与仓库现有引用的对照：`docs/survey-2026.md:252` 和 `docs/zcu102-edge-inference-test-plan-2026.md:30` 把本文的 2.8 tok/s 当作 PS 基线锚点（前者并注明 5.1 tok/s 是协同仿真口径），与本次精读一致。另外 `docs/survey-2026.md:252` 括号里的「4GB DDR4」在本文里找不到出处（本文没有给 DDR 容量，见第 2 节）。

## 7 可迁移技术清单

本节的 Qwen3-8B 数字都是 🟡 本笔记按 `https://huggingface.co/Qwen/Qwen3-8B/blob/main/config.json`（hidden 4096、intermediate 12288、36 层、32 头、8 个 KV 头、head_dim 128、vocab 151936、tie_word_embeddings=false）的推算：线性层权重 6,945,767,424，词嵌入与 lm_head 各 622,329,856；板载内存 4 GiB PS DDR + 512 MiB PL DDR = 4.83 GB。

论文唯一直接提到 ZCU102 的地方在第 II-C 节：引用 [17]（LlamaF，本目录 `llamaf.md`）在 Xilinx ZCU102 上部署 TinyLlama 1.1B [18] 后「has achieved substantial improvements in both performance and power efficiency」，以此说明 FPGA 边缘部署可行；同段还引了 [16]（Chen 等，FPGA 空间加速研究）。对 ZCU102 目标来说这是论文自己给出的同板先例，但论文没有把本文方法与 [17] 做数值对比。

1. **AWQ INT4 量化 + PL 内在线去量化**
   - 做法：AutoAWQ 把权重压成 INT4（GS=64），scale 和零点随权重一起送进 PL，PE 内按 `p_sum = (qweight − zero) × (input activation × scale)` 计算（第 III-A 节、Fig. 4(d)）。
   - 收益：模型 988 MB → 443.81 MB（Table III），压缩率 55.08%（摘要）；WNLI 64.79% → 61.97%（Table III）。
   - 可行性：量化流程与板卡无关，可复用（AutoAWQ → 二进制权重 + JSON，第 III-A 节）。前提：Qwen3-8B 线性层按 W4（GS=128，FP16 scale + INT4 零点，0.5195 B/权重）是 3.61 GB，词嵌入与 lm_head 同样 W4 再加 0.65 GB，合计 4.26 GB（GS=64 为 4.42 GB）。PS DDR 4 GiB = 4.295 GB，单独放不下「全部权重 + 操作系统」，必须把一部分（例如 lm_head 的 0.323 GB）放到 PL DDR（0.537 GB）或 SD 卡流式读入。
2. **AWQ_MACRO 打包与流式解包**
   - 做法：一个宏 = GS×8 个 INT4 权重 + 8 个 scale + 8 个 zero，128-bit 对齐存放在内存；Unpack 单元用移位加掩码拆包；解包、去量化、MAC 流水执行（第 III-A、III-B 节，Fig. 3，Fig. 4(b)）。
   - 收益：论文没有单独量化这一项，只体现在端到端 2.8 → 5.1 tok/s（Table III）。
   - 可行性：思路可迁移，ZCU102 的 4 个 HP 口也是 128-bit。前提：(a) 去掉零填充——🟡 论文每个宏为 8 个 zero 留了 96 bit 空位，GS=64 时多搬 4.17%、GS=128 时 2.21%，折到 Qwen3-8B 线性层（6,945,767,424 个权重）是每 token 多搬 6.946 B×0.1875/8 ≈ 163 MB 或 ×0.09375/8 ≈ 81 MB；(b) GS 用 128；(c) 论文没有给出矩阵怎么切成宏、维度不是 8 的倍数怎么补，要自己定义。
3. **4 条独立 AXI 通道交织取数**
   - 做法：4 条 128-bit AXI 通道各喂一个 MACRO_MAC，内存里的宏排成 4 列，每条通道连续取其中一列的 4 个宏，4 个单元并行工作（Fig. 4(a)，第 III-A、III-B 节）。
   - 收益：论文未单独量化（没有带宽实测）。
   - 可行性：ZCU102 正好有 4 个 128-bit AXI HP 口，与 Fig. 1 标的 `S_AXI_HP0/1/2/3_FPD` 对应。前提：🟡 本仓库 M1 在双 128-bit 口上实测 7.95 GB/s、为端口理论上限的 99.4%（提交 52736d0），按此推到 4 口约 15.9 GB/s；Qwen3-8B 的 W4 线性层每 token 要读 3.61 GB，权重通路给出的上限约 4.4 tok/s（15.9 / 3.61）。
4. **PS/PL 混合执行**
   - 做法：MAC 进 PL，非线性运算留在 PS（摘要、第 III-B 节）。
   - 收益：Table I 里非线性三项合计 390 μs（2.44%），MAC 占九成以上；端到端 2.8 → 5.1 tok/s（Table III）。
   - 可行性：分工思路可迁移，但论文没有加速后的延迟分解，「非线性留 CPU」的比例不能照搬。前提：Qwen3-8B 的 RMSNorm（4096 维）、SiLU×up（12288 维）、注意力都要按 token 在 PS 上做一遍，得先在 ZCU102 上实测这部分耗时，再决定是否下沉到 PL。
5. **8×8 PE + 加法树的 MACRO_MAC**
   - 做法：每个通道一个 MACRO_MAC，内含 8×8 PE，8 输入加法树对滑窗内 8 个 PE 的部分和求和（Fig. 4(c)，第 III-B 节）。
   - 收益：200 MHz 下占 DSP 384（30%）、FF 110,405（47%）、LUT 96,553（82%）（Table II，第 III-B 节）。
   - 可行性：结构可参考，算术不能照搬。论文因为「KV260 不原生支持低精度浮点」而全部用 FP32 乘法（第 III-B 节），🟡 按 256 个 PE 摊，每个 PE 占 377 LUT；XCZU9EG 共 274,080 LUT（总量见本目录 `llamaf.md` 第 2 节），全用上也只够约 727 个 PE。前提：ZCU102 上改用 DSP48E2 做整数 MAC，PE 数和阵列维度按 4096 / 12288 重新设计；PE 的数据通路也不能照搬——论文的 PE 是「4-bit qweight 减 4-bit zero 得到的差值」去乘「32-bit 激活乘 16-bit scale 得到的积」（Fig. 4(d)），改成整数 MAC 后操作数位宽要重新定。
6. **先做 PS 延迟分解，再决定加速对象**
   - 做法：在 PS 上用 -Ofast + SIMD、4 个 A53 核跑出逐算子耗时（Table I）。
   - 收益：定位到 MAC 占 91.6%（第 III 节）。
   - 可行性：方法可迁移、成本低。前提：decode 阶段以矩阵-向量乘为主（第 II-A 节），分解表要把 lm_head、注意力、KV cache 读写单独列行——论文的 Table I 没有列这几项（见第 8 节）。

## 8 存疑与未说明

1. **5.1 tok/s 不是上板实测，但论文别处按端到端部署的口吻陈述。** Table III 脚注写「Based on co-simulation results」；摘要、第 I 节贡献 4、第 V 节则把 5.1 tokens per second 和 end-to-end inference 直接当成果，不区分哪些数字来自上板、哪些来自仿真（原文见第 6 节）。协同仿真的范围（只有加速器，还是含 PS 部分）、激励、周期数论文都没给。
2. **5.1 tok/s 的时间去向对不上。** 🟡 5.1 tok/s 即 196 ms/token；Table I 的非线性三项合计 390 μs；按 4×128-bit @200 MHz = 12.8 GB/s 读完整个 443.81 MB 也只要约 35 ms（443.81/12,800×1000）。其余时间花在哪里，论文没有加速后的延迟分解，无法判断。🟡 一个未经证实的猜测：lm_head（词嵌入 136,134,656 个参数，FP16 约 272.27 MB）若留在 PS 上按 FP16 算，按 Table I 的 FFN 访存速率（gate+up：8,716,288×2 B/8,148 μs = 2.14 GB/s；down：4,358,144×2 B/4,651 μs = 1.87 GB/s）要 127～146 ms/token（272.27/2.14 ～ 272.27/1.87），占 196 ms 的六成半到七成半——论文没有提 lm_head 在哪边做。
3. **Table I 内部不自洽。** 🟡 四行 MAC 加起来 1,815+839+8,148+4,651 = 15,453 μs（占 15,952 的 96.87%），而「Overall MAC operations」写的是 14,650 μs（91.61%）；14,650/15,952 实际是 91.84%，91.61% 对应的是 14,614 μs。
4. **Table I 的统计范围没说。** 🟡 总计 15,952 μs 若是整模型每 token 耗时，对应 62.7 tok/s，与基线 2.8 tok/s（357,143 μs/token）差 22.4 倍；若按单层理解，×24 = 382.8 ms（2.61 tok/s），与 2.8 接近但不相等。表里也没有 lm_head、注意力打分、softmax 的独立行。
5. **压缩后体积无法按十进制 MB 复现。** 🟡 按第 3 节的 config 算：线性层 W4-GS64（INT4 零点、FP16 scale）= 192.89 MB，词嵌入 FP16 = 272.27 MB，合计 465.16 MB；即使线性层按纯 INT4、不计 scale 和 zero，也至少 451.18 MB，都高于论文的 443.81 MB。465.16 MB 换成二进制单位是 443.61 MiB，与 443.81 只差 0.05%。🟡 因此怀疑论文的 443.81 是按 MiB 统计的，而基线 988 MB 是十进制。若属实，压缩率应为约 52.9%（1 − 465.16/987.9），而不是 55.08%。这只是推测，没有作者代码无法证实。
6. **综合得分无法独立复算。** 式 (1) 的四个 `MAX(...)` 取值、prefill 吞吐都没给，0.4 和 0.55 两个结果凑不出唯一解释。
7. **WNLI 的引用是错的。** 第 IV 节说准确率用 WNLI benchmark [20]，但参考文献 [20] 是 SiLU 激活函数的论文（Elfwing 等，2017）。评测的样本数、prompt 模板也没有说明。
8. **GS=64「精度更高」没有数字。** 只给了 GS=64 的 61.97%（Table III），GS=128 的结果未报告。
9. **图与正文对不上的地方。** (a) Fig. 4(c) 左图画的是竖直方向一列 8 个 PE 进加法树（灰色带），右图把最下面一行 8 个 PE 涂上底色并标「8 PEs」——加法树沿哪一维归约、滑窗沿哪一维滑动，图内不一致。(b) 图注写「PE arrays」（复数），正文写「an 8×8 PE array」，每个 MACRO_MAC 里有几个阵列、PE 总数未知。(c) Fig. 3 只是示意：`GS/4` 与 `AWQ_MACRO` 两个箭头的右端重合，宏内的 qweights 被空白隔成「2 列 + 1 列」，深红色竖条没有图例说明；两图的 `GS/4` 箭头都只跨权重列、不含 scale 列和 zero 列，这一点上两图一致。(d) 第 V 节结论写的是把参数「from off-chip memory to the PS」，正文写的是流进 PL。(e) Table II 行名写作「4-MAC_MACRO accelerator」，正文和图写作 MACRO_MAC。(f) 去量化发生的位置有两种说法（第 III-A 节与第 III-B 节，见第 5 节）。
10. **完全没写的内容：** KV cache、上下文长度、batch、采样策略、功耗、BRAM/URAM 用量、正文里的 AXI 口类型、DMA、Qwen2.5-0.5B 的层数和维度、权重矩阵与宏的切分对应关系、bias 与 RMSNorm 权重的精度、prefill 阶段怎么走。
