# MEADOW 精读笔记

> 读法：论文数字后括号内是出处（节号/表号/图号），读自 arXiv v1 的 HTML 全文页，并与 arXiv v1 PDF、MLSys 2025 正式版 PDF（各 12 页）逐页对照，含全部 13 张图、2 张表与实验设置。标「读图」的绝对值论文正文没写，是本笔记用脚本量 arXiv PDF 内嵌原图（pdfimages 提取）的像素、按坐标轴刻度换算的：柱高取柱顶黑边中心到底边框中心，线性轴一般 ±1.5%，对数轴、OPT-1.3B 的短柱和 Fig. 13 的短柱约 ±3–5%；正文给了倍数的以正文为准。🟡 开头是本笔记自己的换算或推断，附算式。「论文未说明 / 论文未涉及」表示论文原文没有这项内容。ZCU102 规格（XCZU9EG，4GB PS DDR4 + 512MB PL DDR，2520 个 DSP48E2，4 个 128-bit AXI HP 口）取自任务说明；PS DDR4 带宽 17.06 GB/s 取自 `docs/hummingbird-zcu102-llm-deployment.md` 第 31 行；XCZU9EG 资源总量取自本目录 `llamaf.md` 第 31–34 行；Qwen3-8B 形状取自 HuggingFace `Qwen/Qwen3-8B` 的 config.json（本笔记 2026-11-24 用 curl 经代理取回，HTTP 200，728 B；独立核对员复核时没能取回这份文件，本笔记修订时代理 127.0.0.1:7897 也不可达，没能重新抓取，字段是按早先取回的那份文件通读核对的）。这些都不是论文内容。本笔记经独立核对员复核，与核对员意见不一致的地方在原位注明。

## 1 书目信息

- 题目（原文）：MEADOW: Memory-efficient Dataflow and Data Packing for Low Power Edge LLMs。任务给的题目大小写略有出入（Memory-Efficient、Low-Power），以原文为准（arXiv 摘要页、两版 PDF 首页）。
- 作者/单位（PDF 首页脚注）：Abhishek Moitra、Arkapravo Ghosh、Priyadarshini Panda（Department of Electrical and Computer Engineering, Yale University, CT, USA）；Shrey Agarwal（IIT Roorkee：MLSys 正式版写「IIT Roorkee, Roorkee, India; Work done during internship at Yale」，arXiv v1 写「IIT Roorkie, Roorkie, India」）；Aporva Amarnath、Karthik Swaminathan（IBM Research - Yorktown Heights, Yorktown Heights, NY, USA）。通讯作者 Abhishek Moitra。
- 出处：arXiv:2503.11663v1 [cs.AR]（交叉 cs.AI、cs.LG），2025-02-14 提交，arXiv 页面上只有 v1，注明「Accepted to The Eighth Annual Conference on Machine Learning and Systems (MLSys), 2025」，12 pages, 13 figures。正式版：Proceedings of Machine Learning and Systems 第 7 卷，页面标注发表日期 2025-05-12（MLSys proceedings 页面实读）。
  - 两版对照：两版 PDF 都是 12 页，本笔记逐页看过，正文和图表的数字一致。差别有三处：arXiv 版有左侧水印和页脚「Accepted to …」；正式版重新排版，图所在的页和栏不同（Fig. 1 在第 2 页对第 3 页，Fig. 6、7 在第 7 页对第 8 页）；首页脚注的作者单位写法不同（见上一条，用 pdftotext 和 300 dpi 渲染两版首页核对）。正式版网页元数据把第三作者拼成「Agrawal, Shrey」，PDF 里是「Shrey Agarwal」。核对员说正式版邮箱后多一个句点：两版渲染出来句末都有句点，本笔记不把它算作差别。
- 链接：https://arxiv.org/abs/2503.11663 ｜ https://arxiv.org/html/2503.11663v1 ｜ https://proceedings.mlsys.org/paper_files/paper/2025/hash/259a5df46308d60f8454bd4adcc3b462-Abstract-Conference.html
- 代码：未见开源。论文全文没有代码或数据链接；arXiv 摘要页的「Code, Data, Media」栏是空的；MLSys proceedings 页面没有链接；WebSearch 按「MEADOW + 作者 + github」检索没有找到官方仓库。没做的：没有逐个翻作者的 GitHub 个人主页，不能排除代码放在个人仓库而论文未提。
- 资助（Acknowledgment）：CoCoSys（JUMP2.0，DARPA 与 SRC 资助）、NSF（CAREER Award、Grant #2312366、#2318152）、DARPA Young Faculty Award、DoE MMICC center SEA-CROGS（#DE-SC0023198）。

## 2 目标平台与资源

| 项 | 值 | 出处 |
|---|---|---|
| 板卡 | Xilinx ZCU102（Zynq UltraScale+ MPSoC）。第 1 节还把 ZCU104 列为同类平台，但全部实验都在 ZCU102 上 | 第 1 节；Fig. 1 图注；第 6.1 节 |
| 芯片型号、PS/PL DDR4 容量 | 论文未说明（全文只有「off-chip DRAM」一个说法） | — |
| DDR 带宽 | 论文没有给出板载 DDR 的标称或实测带宽。实验把「off-chip DRAM bandwidth」当自变量：12 / 6 / 3 / 1 Gbps（Fig. 6、7、13），12 与 1 Gbps（Fig. 1 图注、Fig. 11），1 / 6 / 25 / 51 Gbps（Fig. 12a）；第 1 节贡献 3 写的是「1-6 Gb/s」 | 同左 |
| PL 时钟 | 100 MHz | Table 1 |
| LUT | 150K | 第 6.1 节 |
| FF | 论文未说明（只说寄存器堆与流水寄存器用 LUT-based registers 实现） | 第 6.1 节 |
| BRAM | 845 | 第 6.1 节 |
| URAM | 论文未涉及 | — |
| DSP | 2034 | 第 6.1 节 |
| 功耗 | 摘要写「consumes less than 10W」，第 1 节贡献 3 写「peak power budget of 10W」；第 1 节正文把 ZCU102、ZCU104 称作「sub-10 Watt power budget」的平台，并说 Alveo「consume over 200 Watts of power」。正文没有任何功耗测量 | Abstract；第 1 节 |
| 开发工具、HLS/RTL、AXI 口 | 论文未说明 | — |

Table 1（ZCU102 评估用的硬件参数，原文照抄）：

| Parameter | Value |
|---|---|
| #Parallel & #Broadcasting PEs | 84, 12 |
| #Multipliers per PE | 64 |
| #SM, #LN & #ReLU Modules | 84, 8, 8 |
| Weight, Input & Output BRAM Size | 1MB, 1MB & 1MB |
| Weight, Input & Output RF Size | 4KB, 4KB & 4KB |
| Clock Frequency | 100 MHz |

- 🟡 乘法器总数 = (84+12)×64 = 6144，多于 2034 个 DSP。论文说「To maximize the number of PEs, we utilize both LUTs and the DSP blocks」（第 6.1 节），按一个 DSP 实现一个乘法器算，约 6144−2034 = 4110 个乘法器（67%）落在 LUT 上。
- 峰值算力：正文没给；Fig. 12b 的 roofline 平台高度读图是 0.896×10¹¹ Ops/s（14 PE）与 6.1×10¹¹ Ops/s（96 PE），等于 PE 数 × 64 × 100 MHz（8.96×10¹⁰、6.144×10¹¹），即每个乘法器每拍 1 OP。🟡 按此，Table 1 配置的峰值是 6144 × 100 MHz = 614.4 GOP/s（614.4 GMAC/s）。
- 🟡 占 XCZU9EG 总量（总量见 `llamaf.md` 第 31–34 行）：LUT 150,000 ÷ 274,080 = 54.7%；BRAM 845 ÷ 912 = 92.6%；DSP 2034 ÷ 2520 = 80.7%。845 应是 36 Kb 块的个数：按 36 Kb 算是 845 × 36 × 1024 ÷ 8 ≈ 3.9 MB，装得下 Table 1 的 3 MB 片上缓存；按 18 Kb 算只有 1.9 MB，装不下。
- 🟡 论文评估的带宽区间比 ZCU102 实际 PS DDR4 窄得多：17.06 GB/s ≈ 136.5 Gbps，是 12 Gbps 的 11.4 倍、1 Gbps 的 136.5 倍，也高于 Fig. 12a 最高的 51 Gbps。

## 3 模型与压缩

- 模型：OPT-125M 与 OPT-1.3B（第 6.1 节、Fig. 6、Fig. 7）。第 1 节贡献 3 和第 6.1 节又写成「OPT-1.1B」，全文只这两处。参数量、层数、隐层宽度论文均未给出。另用 ImageNet 训练的 DeiT-S、DeiT-B 验证 ViT（第 6.6 节）。
- 量化：W8A8。「The weights and inputs are quantized to 8-bit precision」，用 SmoothQuant 做 post-training quantization（第 6.1 节）；Table 2 三种方法都标 W8A8。逐通道还是逐 token、分组大小、对称/非对称、零点、scale 精度：论文未说明。校准集：论文未说明（原文只写「finetuned on the LAMBADA dataset using zero-shot adaptation with Smoothquant post-training quantization」）。
- 精度：8-bit 的 OPT-125M 与 OPT-1.1B 在 LAMBADA 上「60.7% and 69.7% accuracy」（第 6.1 节）。指标怎么算论文未说明，也没有量化前的基线。
- 剪枝、低秩：MEADOW 自身不用，Weight Packing 自称「approximation-less」「loss-less」（第 1 节贡献 2）。对照方法里 CTA 用 token 压缩、FlightLLM 用非结构化 N:M 稀疏（第 6.4 节）。
- Weight Packing 的做法（第 5.1–5.4 节；prefill 与 decode 两个阶段都开，第 6.1 节）：
  - 权重 W（N×M，M 是内积维）沿 M 切成每段 C 个 Q-bit 元素的 chunk；去重得到 Unique Matrix，每段一个 ID；原矩阵只剩 ID，叫 Encoded W（第 5.1 节，Fig. 4a）。chunk 长度 C 论文未说明。
  - reduction ratio =（N×M/C）÷ unique chunk 数（第 5.1 节）。Fig. 4a 的柱值（各解码层平均）：OPT-125M 的 Q 152.0、K 275.0、V 5.8、Proj 6.0、MLP1 12.0、MLP2 154.0；OPT-1.3B 的 Q 2416、K 3785、V 1241、Proj 1090、MLP1 1719、MLP2 1251。
  - 多个 ID 拼成一个 packet 传输（第 5.2 节）。packet-specific encoding precision：每包按包内最大 ID 选位宽，包首加 mode bits（第 5.2 节，Fig. 4b）。
  - frequency-aware re-indexing：出现次数多的 chunk 分配小 ID，让更多 ID 落在低位宽（第 5.3 节，Fig. 4c）。
  - 解包：WILU 模块从 Weight BRAM 读「mode bits + packed encodings」，MAU 按 mode 拆开，查 reindexed unique matrix 得到真实权重，经 NoC 送进 PE 的 weight RF（第 5.4 节，Fig. 5）。第 5.4 节的例子是 8-bit packed encoding 在 mode 0/1/2 下拆成 1/2/4-bit；Fig. 5b 画的是 3 个 mode bit（m2 m1 m0）加 d7–d0。
  - Fig. 4 的玩具例子：naive 8 clock cycles → packet-specific 7 clock cycles → re-indexed 6 clock cycles（Fig. 4b、4c）。
- 压缩后权重总字节：论文未说明。全文唯一带绝对数的单矩阵实验见第 6 节的 weight packing 消融。

## 4 内存层级与卸载

| 数据 | 放在哪 | 字节 | 出处 |
|---|---|---|---|
| 原始权重、输入、输出 | off-chip DRAM | 论文未说明 | 第 3 节 |
| 打包编码后的权重 | DRAM → Weight BRAM（存 packed & encoded 权重）→ WILU → weight RF | BRAM 1MB；RF 4KB（Table 1 没写是否每个 PE 一份，Fig. 2b 的 PE 内各有一套 RF，🟡 按每个 PE 一份理解） | 第 3 节；Table 1；Fig. 2a、2b |
| Unique Matrix（重排后） | 论文写「transferred from the DRAM for processing」；上片后存在哪、多大：论文未说明 | 论文未说明 | 第 5.3、5.4 节；Fig. 5a |
| 输入 token | DRAM → Input BRAM → input RF。流水模式下 Input BRAM 不用，输入直接来自上一级的流水寄存器 | BRAM 1MB；RF 4KB | 第 3 节；Table 1 |
| 输出 | output RF → Output BRAM → DRAM；流水模式下经 NoC 直接送下一级模块的流水寄存器 | BRAM 1MB；RF 4KB | 第 3 节；Table 1 |
| K、V（历史 token） | off-chip DRAM。算某个头之前要先把 K_H、V_H（各 T×HD）备好；片上缓冲多大论文未说明 | 论文未说明 | 第 4 节；Fig. 3a |
| Q、QKᵀ、softmax 中间量 | 片上：流水寄存器与 SM 各级 buffer，不落 DRAM。注意力输出 SMV 仍写回 DRAM | 论文未说明 | 第 3、4 节 |
| LayerNorm、激活 | 片上：LN 模块 8 个，ReLU/GeLU 模块 8 个 | 论文未说明 | Table 1 |
| 嵌入表、lm_head、位置编码 | 论文未涉及 | — | — |
| Flash / SD 卡分层加载 | 论文未涉及 | — | — |

- 所有 RF 与流水寄存器都双缓冲（第 3 节）。
- 每生成一个 token 搬多少字节：论文未说明。
  - 🟡 GEMM 基线每个 decode 步至少读一遍全部非嵌入权重。按 OPT 的公开配置算（不是论文内容）：OPT-125M = 12×(4×768² + 2×768×3072) = 84,934,656 B ≈ 84.9 MB；OPT-1.3B = 24×(4×2048² + 2×2048×8192) = 1,207,959,552 B ≈ 1.21 GB。与读图一致：Fig. 9a 的 MLP 取数 2.96 ms × 1.5 GB/s = 4.44 MB，与单层 MLP 权重 768×3072×2 = 4.72 MB 只差 6%。
  - 🟡 MEADOW 搬多少论文没有给。按 Fig. 9a 的单层取数时间折算，decode 每 token 读的权重约是基线的 3.3 ÷ 5.0，即 84.9 MB × 3.3 ÷ 5.0 ≈ 56 MB。注意力中间量不再往返 DRAM（第 4 节）。

## 5 数据通路与 PS/PL 分工

- 分工：全部算子画在同一个片上阵列里（Fig. 2a）。PS（ARM）做什么、嵌入查表和采样在哪做、AXI 口数与位宽、DMA：论文未说明。
- 算子落位（第 1 节、第 3 节、第 6.1 节、Table 2）：GEMM 模式跑 K、V、Proj、MLP；TPHS 数据流跑 Q、QKᵀ、SM、SM×V。「GEMM baseline」是同一套硬件全部走 GEMM 模式（第 6.1 节）。
- 混合 PE（Fig. 2b）：一个 MAC 单元，加 input/weight/output 三套 RF 和一个流水寄存器 PREG，都双缓冲。GEMM 模式：BRAM → RF → MAC → output RF → Output BRAM。流水模式：权重从 BRAM 进 weight RF，输入来自 PREG，结果经 NoC 进下一级模块的 PREG（第 3 节）。
- 两种 PE（Fig. 2c）：Parallel MAC PE 带加法树，一拍乘完 d_mult 维；Broadcasting MAC PE 带累加器，把输入元素沿 d_mult 广播，用 d_mult 拍累加完。论文只举了 PE1–8（Parallel）算 Q 与 QKᵀ、PE9–10（Broadcasting）算 SM×V 的例子（Fig. 2a、Fig. 3a）；实现规模是 84 + 12（Table 1）。K、V、Proj、MLP 在 GEMM 模式下用哪种 PE：论文未说明。
- 权重流入：DRAM → Weight BRAM（mode bits + packed encodings）→ MAU 按 mode 拆包 → 查 unique matrix → NoC → weight RF（第 5.4 节，Fig. 5）。NoC 连接各 BRAM、PE、SM、LN、NL 模块（第 3 节）。DSP 链怎么级联、加法树位宽：论文未说明。
- softmax：片上 SM 模块 84 个（Table 1），分 MAX / EXP / DIV 三级，每级对一个 token 逐特征处理 F 拍，各级之间按 token 流水；指数用 EXP LUT（第 3 节，Fig. 2d，Eq. 1）。LayerNorm 由 8 个 LN 模块做，ReLU/GeLU 由 8 个 NL 模块做（Table 1）。RoPE、因果掩码、采样：论文未涉及（流程里 Q 与 K 直接相乘，第 4 节）。
- TPHS 数据流（第 4 节，Fig. 3）：
  - 以两个 token、一个头为例：IP1、IP2（各 1×D）与 W_Q,H1（D×HD）分别在 PE1–3、PE4–6 上相乘得 Q1、Q2；Q 送 PE7、PE8 的流水寄存器，与 K_H1（T×HD）相乘，T 拍出 QKᵀ；每拍送 SM 的 MAX 级，EXP、DIV 级再各用 T 拍；softmax 结果送 Broadcasting PE9、PE10，与 V_H1 相乘 T 拍，得 SMV1、SMV2（HD），写回 DRAM。
  - 每级 T 拍。头与头顺序执行：先把所有 token 的 H1 算完再算 H2，以减少 W_Q、K、V 的往返（第 4 节，Fig. 3b）。
  - Fig. 3b 的例子是 3 个头、4 个 token，同时处理的 token 只有 2 个。token 并行度怎么随 T 变化、与 84 个 SM 模块和 PE 数的关系：论文未说明。
- 数据流选路（Fig. 12a；OPT-125M 的最优 prefill 延迟，单位图注没写；绿格 TPHS、橙格 GEMM）：

| BW (Gbps) ＼ #PEs | 14 | 36 | 48 | 96 |
|---|---|---|---|---|
| 1 | 38.3 TPHS | 14.7 TPHS | 46.5 TPHS | 45.4 TPHS |
| 6 | 18.9 GEMM | 9.5 TPHS | 13.3 TPHS | 12.2 TPHS |
| 25 | 10.6 GEMM | 5.8 GEMM | 5.1 TPHS | 3.9 TPHS |
| 51 | 9.2 GEMM | 4.4 GEMM | 3.7 GEMM | 2.5 GEMM |

- 正文结论：高带宽的 (BW:51, PE:14) 与 (BW:51, PE:96) 选 GEMM，TPHS 适合低带宽配置（第 6.5 节）。
- 🟡 Table 1 的 84+12 = 96 个 PE 正好是 Fig. 12a 的「96」列：该列在 1、6、25 Gbps 选 TPHS（45.4、12.2、3.9），51 Gbps 选 GEMM（2.5）。论文没有明说两者是同一配置。

## 6 性能实测

- 测试条件（第 6.1 节）：ZCU102，Table 1 参数，W8A8；基线是同一硬件的全 GEMM 模式。TTFT 量 prompt 提交到第一个 token 的时间，TBT 量 prefill 之后第 N 个 token 的生成时间。延迟是板上计时还是模型估算、带宽怎么扫：论文未说明。
- decode（TBT，Fig. 7；prefill 固定 512 token，量第 64 与第 512 个 token）：
  - 正文倍数（第 6.2 节）：12 Gbps 下 OPT-125M 降 1.4–1.46×，OPT-1.3B 降 1.4–1.52×；1 Gbps 下分别降 1.4–1.47× 与 1.5–1.53×。
  - 读图绝对值（ms，GEMM → MEADOW）：

| 模型 | token | 12 Gbps | 6 Gbps | 3 Gbps | 1 Gbps |
|---|---|---|---|---|---|
| OPT-125M | 第 64 个 | 59 → 41 | 119 → 81 | 239 → 163 | 478 → 325 |
| OPT-125M | 第 512 个 | 65 → 45 | 129 → 91 | 259 → 183 | 519 → 366 |
| OPT-1.3B | 第 64 个 | 790 → 510 | 1580 → 1040 | 3160 → 2080 | 6320 → 4160 |
| OPT-1.3B | 第 512 个 | 820 → 550 | 1630 → 1100 | 3270 → 2190 | 6550 → 4370 |

- 🟡 折成吞吐（1 ÷ TBT，论文没有直接给 token/s）。MEADOW 在 12 Gbps 下：OPT-125M 约 25 与 22 token/s，OPT-1.3B 约 1.9 与 1.8 token/s（前者第 64 个 token，后者第 512 个）。1 Gbps 下：OPT-125M 约 3.1 与 2.7 token/s，OPT-1.3B 约 0.24 与 0.23 token/s。
- 论文对 decode 收益来源的说明：输入只有 1 个 token，TPHS 对 Q+SM(QKᵀ)V 的加速「marginal」，decode 的延迟收益主要来自 weight packing（第 6.1 节）。
- prefill（TTFT，Fig. 6，对数轴；64 与 512 token）：
  - 正文倍数（第 6.2 节）：12 Gbps 下 OPT-125M 低 1.5–1.7×，OPT-1.3B 低 1.5–1.6×；1 Gbps 下分别低 1.57–2.5× 与 1.55–2×。摘要的「1.5× decode、2.5× prefill」取的是各档里最好的一端附近（prefill 的 2.5× 是 OPT-125M、512 token、1 Gbps；decode 全部实测区间是 1.4–1.53×）。
  - 读图绝对值（ms，GEMM → MEADOW）：

| 模型 | prefill token 数 | 12 Gbps | 6 Gbps | 3 Gbps | 1 Gbps |
|---|---|---|---|---|---|
| OPT-125M | 64 | 71 → 47 | 133 → 86 | 256 → 164 | 505 → 321 |
| OPT-125M | 512 | 284 → 165 | 495 → 240 | 908 → 395 | 1740 → 695 |
| OPT-1.3B | 64 | 925 → 620 | 1730 → 1130 | 3340 → 2150 | 6570 → 4190 |
| OPT-1.3B | 512 | 2620 → 1660 | 4190 → 2370 | 7380 → 3780 | 13700 → 6570 |

- 🟡 折成吞吐（token 数 ÷ TTFT）：MEADOW 在 12 Gbps 下 512 token 的 OPT-125M 约 3,100 token/s，OPT-1.3B 约 310 token/s。这是整模型一次前向的 TTFT（读图值约等于单层延迟 ×12 层，见第 8 节第 7 条），论文没有单独给 prefill 吞吐。
- 单层延迟分解（Fig. 8、9；OPT-125M 一个解码层，512 prefill token；decode 量第 64 个 token；读图，ms）：

| 条件 | KV+Proj | Q+SM(QKᵀ)V | MLP | 单层合计 |
|---|---|---|---|---|
| prefill，12 Gbps，GEMM（Fig. 8a） | 4.06（取 1.85 / 算 1.48 / 存 0.73） | 10.87（5.30 / 1.15 / 4.42） | 9.34（4.19 / 3.94 / 1.21） | 24.3 |
| prefill，12 Gbps，MEADOW（Fig. 8a） | 3.80（1.59 / 1.48 / 0.73） | 3.80（0.94 / 2.63 / 0.23） | 8.09（2.94 / 3.94 / 1.21） | 15.7 |
| prefill，1 Gbps，GEMM（Fig. 8b） | 22.1（14.8 / 1.48 / 5.9） | 78.8（42.3 / 1.21 / 35.3） | 47.2（33.5 / 4.03 / 9.7） | 148 |
| prefill，1 Gbps，MEADOW（Fig. 8b） | 20.1（12.8 / 1.48 / 5.9） | 12.0（7.5 / 2.69 / 1.8） | 37.3（23.7 / 3.90 / 9.7） | 69.4 |
| decode，12 Gbps，GEMM（Fig. 9a） | 1.11 | 0.93 | 2.96 | 5.0 |
| decode，12 Gbps，MEADOW（Fig. 9a） | 0.86 | 0.76 | 1.72 | 3.3 |
| decode，1 Gbps，GEMM（Fig. 9b） | 8.9 | 7.5 | 23.7 | 40 |
| decode，1 Gbps，MEADOW（Fig. 9b） | 6.9 | 6.1 | 13.8 | 27 |

- 论文对 Fig. 8、9 的解读：prefill 的收益来自 TPHS 省掉 Q+SM(QKᵀ)V 的取数与存储，加上 weight packing 减少 MLP、KV+Proj 的权重取数；decode 里 compute 与 store 可忽略，瓶颈是权重取数（第 6.2 节，Fig. 9 图注）。
- weight packing 在整层上的实际降幅（读图，上表）：decode 的 MLP 取数 2.96 → 1.72 ms（1.72×），KV+Proj 1.11 → 0.86 ms（1.29×），Q+SM 0.93 → 0.76 ms（1.22×），1 Gbps 档同样。prefill 的 MLP 取数 4.19 → 2.94 ms（1.42×），KV+Proj 取数 1.85 → 1.59 ms（1.16×）。都远低于单矩阵消融的 2.63×。
- TPHS 的代价（读图，Fig. 8a）：Q+SM(QKᵀ)V 的计算段从 GEMM 的 1.15 ms 涨到 2.63 ms（2.3×），整层计算段从 1.48+1.15+3.94 = 6.57 ms 涨到 1.48+2.63+3.94 = 8.05 ms；MEADOW 在 12 Gbps 的收益全部来自取数加存储，每层 17.7 → 7.6 ms。带宽越高这块越吃亏，与论文自己在 51 Gbps 全选 GEMM 一致（第 6.5 节）。
- Fig. 1（图注：OPT-125M，12 Gbps）读图：(b) prefill 为 KV+Proj 4.0、Q+SM(QKᵀ)V 10.8、MLP1+MLP2 9.3 ms，与 Fig. 8a 的 GEMM 相同；(c) decode 为 8.9、7.5、23.7 ms。
- weight packing 消融（Fig. 10a，第 6.3 节；OPT-125M 第 1 个解码层的 MLP1，1272 个 unique chunk，11-bit ID）。相对不打包的权重传输延迟：naive 1.4×，packet-specific 1.54×，re-indexed 2.63×。读图绝对值：1.48 → 1.06 → 0.96 → 0.56 ms。只测了这一个矩阵，带宽图注没写。
- 与已有方法对比（Fig. 11，第 6.4 节，Table 2）：CTA 与 FlightLLM 是作者在 MEADOW 架构上的再实现，三者都 W8A8，KV、Proj、MLP 都走 GEMM，只有 MEADOW 对 Q+SM(QKᵀ)V 用 TPHS 并做 weight packing。正文结论：OPT-125M 上端到端延迟比 FlightLLM 与 CTA 好 40%（第 6.4 节）。读图（ms，TTFT 取整根堆叠柱，蓝色段是 Data Fetch & Store、浅色段是 Compute）：

| | Baseline | CTA | FlightLLM | MEADOW |
|---|---|---|---|---|
| TTFT，12 Gbps | 24 | 17 | 20 | 15 |
| TTFT，1 Gbps | 147 | 118 | 133 | 69 |
| TBT，12 Gbps | 4.9 | 4.8 | 4.8 | 3.3 |
| TBT，1 Gbps | 40 | 37 | 38 | 27 |

- 🟡 MEADOW 的优势：TBT 在 1 Gbps 下比 CTA、FlightLLM 快 37.4 ÷ 26.5 = 1.41×、38.4 ÷ 26.5 = 1.45×，即延迟低 29–31%，与「40%」最接近；TTFT 在 12 Gbps 下对 Baseline、CTA、FlightLLM 是 1.56×、1.12×、1.28×，在 1 Gbps 下是 2.12×、1.70×、1.92×。Fig. 11 的 token 数论文未说明。
- ViT（Fig. 13，第 6.6 节）：正文称 DeiT-S、DeiT-B 推理延迟低 1.5–1.6×（第 1 节贡献 4 写 1.6×）。读图（ms，GEMM → MEADOW，12 / 6 / 3 / 1 Gbps）：DeiT-S 为 36→33、64→55、121→97、235→183；DeiT-B 为 114→97、198→166、363→306、699→584。
- 算力 roofline（Fig. 12b，第 6.5 节）读图：平台高度 0.896×10¹¹ Ops/s（14 PE）、6.1×10¹¹ Ops/s（96 PE）；四个工作点（蓝点）的横坐标都约 27 Ops/Byte，BW=1 的两块落在斜边上，BW=51 的两块落在平台上。按斜边反推带宽：BW=1 的两块都约 1.6 GB/s（约 13 Gbps），BW=51 的 96 PE 面板约 4×10¹⁰ B/s，BW=51 的 14 PE 面板斜边贴近纵轴，量不出来。
- 实测带宽与带宽利用率：论文未说明。🟡 只能反推：Fig. 9 的 MLP 层权重 768×3072×2 = 4.72 MB，GEMM 基线在 12 Gbps 档取数 2.96 ms，相当于 4.72 MB ÷ 2.96 ms = 1.60 GB/s（12.8 Gbps）；在 1 Gbps 档 23.7 ms，相当于 0.20 GB/s（1.6 Gbps），并不是 1 Gbps（见第 8 节第 3 条）。
- 功耗与能效：论文未说明测量，只有摘要和第 1 节的说法。
- 与软件基线（CPU/GPU）的对比：论文未涉及。

## 7 可迁移技术清单

「可行性」一栏是本笔记的判断，不是论文内容。Qwen3-8B 的数字都是 🟡 按 config.json 推算：线性层权重 36×(2×4096×4096 + 2×4096×1024 + 3×12288×4096) = 6,945,767,424，其中 MLP 占 3×12288×4096 ÷ 192,937,984 = 78%；embedding 与 lm_head 各 151936×4096 = 622,329,856（不共享）。

| # | 做法 | 论文里的收益 | 出处 | 搬到 ZCU102 部署 Qwen3-8B 的可行性与前提 |
|---|---|---|---|---|
| 1 | decode 阶段把优化重心放在权重取数，而不是注意力 | decode 里 compute、store 可忽略；decode 收益主要来自 weight packing | Fig. 1c、Fig. 9；第 6.1 节 | 方向成立。🟡 W8 下每个 token 读 6.95 GB，按 17.06 GB/s 是 407 ms，上限 2.46 token/s；而 6144 MAC @ 100 MHz 算一个 token 只要 6.946e9 ÷ 6.144e11 = 11.3 ms，decode 是带宽受限 |
| 2 | 权重按 chunk 去重，只传 unique chunk 的 ID（无损） | 单矩阵权重传输 2.63×；整层 decode 里 MLP 1.72×、KV+Proj 1.29×；decode TBT 低 1.4–1.53× | 第 5.1 节；Fig. 4a；Fig. 9；Fig. 10a | 做法与位宽无关，可以在 PS 上离线做。前提：Qwen3-8B 量化后的 chunk 重复率必须先实测。论文只给了 OPT-125M/1.3B 的数，而且自身前后对不上（第 8 节第 1、2 条），不能假设 Qwen3-8B 也有几十到上千倍的冗余 |
| 3 | 按出现频率重排 ID，再按包内最大 ID 选位宽（mode bits） | naive 1.4× → packet-specific 1.54× → re-indexed 2.63×（单矩阵） | Fig. 10a；第 5.2、5.3、6.3 节 | 可行，纯编码层面的技巧。🟡 预期要打折：照论文整层的降幅（MLP 1.72×、注意力 1.29×）折算，每 token 读 6.946 × (0.78 ÷ 1.72 + 0.22 ÷ 1.29) ≈ 4.3 GB，约 254 ms、3.9 token/s；只有整层都做到 2.63× 才是 2.64 GB、155 ms、6.5 token/s。这些都是算术，没有实测依据 |
| 4 | 片上 WILU：MAU 按 mode 拆包，查 unique matrix 还原权重 | 权重以编码形式走 DRAM→BRAM，解包在片上完成 | 第 5.4 节；Fig. 5 | 结构简单，HLS 可做。前提：unique matrix 要放得进片上，论文没给它的大小；WILU、MAU、NoC 的吞吐论文没有给，🟡 满负荷时 96 PE × 64 乘法器 × 100 MHz 每拍要 6144 个权重，W8 即约 614 GB/s，而论文实验的 DRAM 入口只有 1.5 GB/s；Fig. 5b 只画到 4-bit 的 mode，11-bit ID 怎么传没说明 |
| 5 | TPHS：Q、QKᵀ、softmax、SM×V 逐头流水，中间量不出片 | prefill TTFT 低 1.5–2.5×（OPT-125M），带宽越低收益越大 | 第 4 节；Fig. 3；Fig. 6；Fig. 8a | 优先级低。论文自己的 Fig. 12a 在 51 Gbps 全选 GEMM，ZCU102 的 PS DDR4 约 136.5 Gbps；TPHS 还把 Q+SM 的计算段拉长 2.3×。🟡 Qwen3-8B 每层权重 193 MB，512 token 时可省的注意力中间量（Q、QKᵀ、softmax 输出各存一次取一次）2×(4096×512 + 2×32×512²) B ≈ 37.7 MB，约为权重字节的 20%；且 512 token 的纯计算要 512×11.3 ms = 5.8 s，prefill 是算力受限。还要补 GQA（4 个 Q 头共用一组 K、V）、RoPE、因果掩码，论文都没写 |
| 6 | 头顺序执行：一个头的全部 token 算完再换下一个头 | 减少 W_Q、K、V 的往返 | 第 4 节；Fig. 3b | 可行。🟡 TPHS 要求当前头的 K、V 常驻片上，Qwen3-8B 每个 KV 头是 2×T×128 B，4096 上下文时 1 MB |
| 7 | 混合 PE：GEMM 与流水两种模式共用 MAC 与 RF，RF 与流水寄存器双缓冲 | 没有单独的消融数字 | 第 3 节；Fig. 2b | 可行，属于常规的 HLS 双缓冲写法。前提：论文的配置已占 XCZU9EG 约 55% LUT、93% BRAM、81% DSP（🟡，见第 2 节），照搬规模就没有余量再加大阵列 |
| 8 | 流水化 softmax：MAX / EXP(LUT) / DIV 三级按 token 流水 | 没有单独的消融数字 | 第 3 节；Fig. 2d | 可行。prefill 每个头要算 T×T 的 softmax，片上流水能把它藏进 QKᵀ 的 T 拍里；decode 只有 1 行，用不上 |
| 9 | 两种 PE：加法树型（论文例子里算 Q、QKᵀ）与广播累加型（例子里算 SM×V） | 没有单独的消融数字 | 第 3 节；Fig. 2c；Fig. 3a | 可行。decode 是 GEMV，广播累加型（权重逐个流过、输出通道并行累加）更合适；论文没有给 decode 下两种 PE 的分配 |
| 10 | 用 roofline 按（带宽，PE 数）在 GEMM 与 TPHS 之间选路 | Fig. 12a 的 16 格查找表 | 第 6.5 节；Fig. 12 | 方法可借，表不能照搬：它是 OPT-125M 的结果，单位没写。🟡 96 PE 在 17.06 GB/s 下的脊点是 6.144e11 ÷ 17.06e9 ≈ 36 Ops/Byte，对应约 407 ÷ 11.3 ≈ 36 个 token（W8），prompt 超过这个长度 prefill 就以计算为主；论文四个工作点的强度都只有约 27 Ops/Byte |
| 11 | 乘法器同时用 DSP 和 LUT，把 PE 数做到 96 个 | 6144 个乘法器，2034 DSP 加 150K LUT | 第 6.1 节；Table 1 | 不建议照搬。LUT 乘法器占面积大，论文的 LUT 已用到 54.7%（🟡）；Qwen3-8B 的 decode 是带宽受限，加乘法器不提速 |

## 8 存疑与未说明

1. **chunk 长度 C 没给，weight packing 的压缩比无法复算，论文内部对不上。** 第 6.3 节：第 1 层 MLP1 有 1272 个 unique chunk、11-bit ID。🟡 若延迟只取决于编码位数，naive 压缩比应为 C×8 ÷ 11；Fig. 10a 实测只有 1.4×，反推 C ≈ 1.9。🟡 再按 Fig. 10c 重排后的直方图估：柱边线每 12 px 一根（横轴 2.384 px/ID），每根柱是 5 个 ID 的 bin，高度是该 bin 的出现次数（首柱约 24,000），29 根可见柱的高度之和约 5.4 万，加上量不出的尾部，chunk 总数在 5.4–7.5 万；MLP1 有 768×3072 = 2,359,296 个权重，反推 C ≈ 2,359,296 ÷ (5.4–7.5)万 ≈ 31–44，最接近 32。两条路差十几倍；且按后一条路，naive 就该有 256 ÷ 11 ≈ 23× 的压缩。WILU 如何承载 11-bit ID 也没说明。与核对员的分歧：核对员把直方图的面积（约 25.8 万）当作出现次数，得 C≈9.2；本笔记认为每根柱是 5 个 ID 的 bin，总次数应取各柱高度之和，不是面积。
2. **Fig. 4a 与正文矛盾。** 第 5.1 节说 reduction ratio「在 10² 到 10³ 量级」，Fig. 4a 里 OPT-125M 的 V 5.8、Proj 6.0、MLP1 12.0 都不到 10²。
3. **「1 Gbps」各点的延迟偏低。** 🟡 GEMM 基线每个 decode 步要读完 84.9 MB（OPT-125M）权重：12 / 6 / 3 Gbps 档的 TBT 读图值与 84.9 MB ÷ 带宽相差不超过 6%（应为 56.6 / 113 / 226 ms，读图 59 / 119 / 239 ms）；1 Gbps 档应 ≥ 680 ms，读图只有 478 ms。OPT-1.3B 同样：应为 805 / 1611 / 3221 / 9664 ms，读图 790 / 1580 / 3160 / 6320 ms。TTFT 的 1 Gbps 档同理。带宽是怎么设定论文未说明。
4. **Fig. 11 的量级与 Fig. 6、7 对不上。** 🟡 Fig. 11 的柱高等于单个解码层的延迟：(a) Baseline 24 ms、MEADOW 15 ms（12 Gbps）对应 Fig. 8a 的 24.3、15.7 ms，1 Gbps 的 147、69 ms 对应 Fig. 8b 的 148、69 ms；(b) 的 5.0、40 ms 与 3.3、27 ms 对应 Fig. 9 的单层延迟。而 Fig. 7(a) 同条件的整模型 TBT 是 59 / 478 与 41 / 325 ms。Fig. 11 用的 token 数与统计口径论文未说明，「40% end-to-end」也没有定义；按单层 ×12 层，1 Gbps 的 TTFT 约是 1.76 s 对 0.83 s。
5. **Fig. 1(c) 的图注与数据不符。** 图注写 12 Gbps，但 (c) 的三根柱读图是 8.9 / 7.5 / 23.7 ms，与 Fig. 9(b) 的 1 Gbps 分布（8.9 / 7.5 / 23.7 ms）一致，而不是 Fig. 9(a) 的 12 Gbps 分布（1.11 / 0.93 / 2.96 ms）。
6. **ViT 的倍数与 Fig. 13 不符。** 正文 1.5–1.6×（第 6.6 节），读图只有 DeiT-S 1.07–1.28×、DeiT-B 1.17–1.20×。
7. **Fig. 8 与 Fig. 6 的 MEADOW 对不上。** 🟡 Fig. 8a 单层合计 ×12 层：GEMM 291 ms，对 Fig. 6a 的 284 ms（差 2.5%）；MEADOW 188 ms，对 165 ms（差 14%）。1 Gbps 档的 MEADOW 是 833 ms 对 695 ms（差 20%）。
8. **测量方式没交代。** 🟡 Fig. 8a 的 compute 段与「MAC 数 ÷ (6144×100 MHz)」吻合：MLP 在 512 token 下是 2×512×768×3072 = 2,415,919,104 MAC，÷ 6.144e11 = 3.93 ms，图上 3.94 ms；KV+Proj 是 3×512×768² ÷ 6.144e11 = 1.47 ms，图上 1.48 ms。这更像解析或周期模型给出的数（乘法器利用率 100%），而不是板上计时；延迟究竟怎么得到论文未说明。
9. **功耗。** 「less than 10W」出现在摘要和第 1 节贡献 3；第 1 节正文另有「sub-10 Watt power budget」和 Alveo「over 200 Watts」两处说法。都是平台定位，没有测量方法、电源轨或表格。
10. **Fig. 12 的带宽口径。** Fig. 12a 单位图注没写；BW=1 这一行 PE 从 14 加到 96，延迟是 38.3 → 14.7 → 46.5 → 45.4，不单调，论文没解释。Fig. 12b 按斜边反推的带宽（约 1.6 GB/s 与约 4×10¹⁰ B/s）跟表里按 Gbps 写的 1 和 51 都对不上，论文未说明。与核对员的分歧：核对员读 (1,96) 面板的工作点约 14 Ops/Byte、带宽约 3.2 GB/s，并认为两块 BW=1 面板互不一致；本笔记读该面板横轴刻度是 0 / 200 / 400 / 600，工作点约 27 Ops/Byte、带宽约 1.6 GB/s，两块 BW=1 面板一致。
11. **mode 的定义前后不一。** 第 5.2 节写 mode 0、1 对应 3-bit、2-bit，第 5.4 节与 Fig. 5b 写 mode 0、1、2 对应 1、2、4-bit。
12. **模型叫法。** 「OPT-1.3B」与「OPT-1.1B」混用：第 6.1 节同一段里相邻两句各用一种，另一处在第 1 节贡献 3。
13. **带宽范围说法不一。** 第 1 节贡献 3 写「1-6 Gb/s」，Fig. 6、7、13 画到 12 Gbps，Fig. 12a 到 51 Gbps。
14. **对照方法不是原论文的数。** CTA、FlightLLM 是作者在 MEADOW 架构上的再实现（第 6.4 节），FlightLLM 的 N:M 比例论文未说明。
15. **OPT-1.3B 的 decode 倍数。** 第 6.2 节正文和 Fig. 7(b) 的标注都写 12 Gbps 下第 512 个 token 降 1.4×，按柱高读是 820 → 550 ms，即 1.49×。
16. **同一组 MLP 权重的降幅前后不同。** prefill 的 MLP 取数只降 1.42×，decode 降 1.72×（Fig. 8、9），论文未解释。
17. **旁证。** 🟡 Fig. 4a 给出 OPT-125M 各层 MLP1 的平均 reduction ratio 是 12.0；若它与第 6.3 节的 1272 个 unique chunk 同时成立（前提是第 1 层等于平均值），C ≈ 2,359,296 ÷ (1272×12) ≈ 154，naive 的位宽压缩应是 8×154 ÷ 11 ≈ 112×，与 Fig. 10a 的 1.4× 差两个数量级。
18. **论文的数字不含 embedding、lm_head 和采样。** 🟡 TTFT、TBT 约等于 12 个解码层之和（decode GEMM 5.0×12 = 60 ms 对 Fig. 7a 的 59 ms；prefill GEMM 24.3×12 = 291 ms 对 Fig. 6a 的 284 ms）。🟡 按 OPT 公开配置，OPT-125M 的 lm_head 与嵌入共用，50272×768 = 38.6 MB，若每 token 读一遍，12 Gbps 下还要 26 ms。对 Qwen3-8B：W8 的 lm_head 约 0.62 GB，在 17.06 GB/s 下每个 token 还要再加约 36 ms。
19. **TPHS 例子的 token 并行度只有 2**（Fig. 3b），并行度怎么随 T 变化论文未说明。
20. **论文未涉及的部署细节：** PS/ARM 的角色、AXI 口、DDR 容量与实测带宽、KV cache 的精度与大小、嵌入表与 lm_head、采样、RoPE、GQA、因果掩码、token/s、压缩后权重总字节。
