# Hummingbird（arXiv:2507.03308）精读笔记

> 读本：arXiv:2507.03308 **v2** 的 HTML 全文和 PDF（9 页）。正文 I–VII 节、Fig. 1–13、Table I–VII 都读过，图内的数字按 300 到 600 dpi 裁切放大核对过。
> 标注约定：括号里是出处（节号 / 表号 / 图号）；🟡 开头是本笔记自己的换算或推断，附算式；「论文未说明」表示原文缺这个细节，「论文未涉及」表示原文完全没有这个话题。
> 有三类内容不是论文给的，出现时会点名来源。(1) ZCU102 的板级参数（4 GB PS DDR4、512 MB PL DDR、2520 个 DSP48E2、4 个 128-bit HP 口）取自任务书。(2) ZCU102 的 PS DDR 带宽 17.06 GB/s 取自 `docs/hummingbird-zcu102-llm-deployment.md`（下称「既有文档」）第 31 行；它和论文 Table V 给 ZCU102 标的 19.2 GB/s 对不上，见第 6 节。(3) Qwen3-8B 的结构数值取自仓库自备的 config 摘录 `tools/qwen3_8b_facts.json`，见第 7 节。

## 1 书目信息

- **题目**：Hummingbird: A Smaller and Faster Large Language Model Accelerator on Embedded FPGA
- **作者**：Jindong Li\*、Tenglong Li\*、Ruiqi Chen、Guobin Shen、Dongcheng Zhao、Qian Zhang、Yi Zeng。\* 是共同一作（脚注 "Equal Contribution"）；Qian Zhang 和 Yi Zeng 是通讯作者（脚注 "Corresponding author"）。
- **单位**（PDF 首页的上标编号）：¹ Brain-inspired Cognitive Intelligence Lab, Institute of Automation, Chinese Academy of Sciences；² Center for Long-term Artificial Intelligence；³ Beijing Institute of AI Safety and Governance；⁴ Vrije Universiteit Brussel；⁵ School of Future Technology；⁶ School of Artificial Intelligence, University of Chinese Academy of Sciences；⁷ Key Laboratory of Brain Cognition and Brain-inspired Intelligence Technology, Chinese Academy of Sciences。
- **出处**：arXiv:2507.03308 [cs.AR]。v1 提交于 2025-07-04，v2 提交于 2025-10-17。arXiv 摘要页的 Comments 栏写 "Accepted by ICCAD2025"。
- **ICCAD 2025 正式条目**（本次经 Crossref API 核实，命令是 `curl -x http://127.0.0.1:7897 https://api.crossref.org/works/10.1109/iccad66269.2025.11241002`，返回 HTTP 200）：DOI 10.1109/ICCAD66269.2025.11241002；收录于 2025 IEEE/ACM International Conference On Computer Aided Design (ICCAD)，Munich, Germany，会期 2025-10-26 至 10-30；页码 1–9；出版日期 2025-10-26；出版方 IEEE；作者 7 人与 arXiv 一致。
- **没有核实的部分**：IEEE Xplore 的文档页（核对员查到文档号 11241002，2025-11-20 入库，本笔记没有复核）；ICCAD 版 PDF 与 arXiv v2 是否逐字一致（ICCAD 版 PDF 没有下载）。
- **链接**：https://arxiv.org/abs/2507.03308 ；HTML 全文 https://arxiv.org/html/2507.03308v2 ；PDF https://arxiv.org/pdf/2507.03308v2
- **代码**：未见开源。全文唯一的 GitHub 链接指向 SpinalHDL 本身（参考文献 [32]）。本次只查了论文原文，没有去代码托管站检索。
- **前作**：同组的 DATE 2025 论文 [11]，在 KV260 上跑 LLaMA2-7B，是本文的对比基线。

## 2 目标平台与资源

| 平台（核数） | 外部存储 | 峰值带宽 | 时钟 | LUT | FF | BRAM | URAM | DSP | 功耗 |
|---|---|---|---|---|---|---|---|---|---|
| KV260（单核） | PS DDR4 4 GB，2400 Mbps × 64 bit | 19.2 GB/s | 300 MHz | 26K | 35K | 59 | 18 | 179 | 3.81 W |
| ZCU104（双核） | PS DDR4 2 GB，加 PL 侧插条 DIMM，都是 2133 Mbps × 64 bit | 34.1 GB/s | 266 MHz | 66K | 92K | 133 | 40 | 362 | 7.09 W |
| Alveo U250（四核） | 4 路 2400 Mbps × 64 bit DDR4，分布在 4 个 SLR | 76.8 GB/s | 300 MHz | 168K | 218K | 361 | 76 | 771 | 14.61 W |

出处：存储配置和峰值带宽见第 V-A-2 节（Platforms），这一节没有时钟数字；时钟、资源、功耗见 Table V。KV260 的 300 MHz 另见第 II-C 节和 Fig. 6 的 "Freq = 300MHz"。ZCU104 上 PL DIMM 的容量（2048 MB）只有 Fig. 1 标了，正文没写。

Hummingbird IP 单独的资源拆分（Table IV）：

| 模块 | LUT | FF | BRAM | URAM | DSP |
|---|---|---|---|---|---|
| VPU | 2859 | 5173 | 12 | 0 | 150 |
| SPU | 5790 | 6811 | 11 | 0 | 29 |
| MMU | 7670 | 9232 | 34 | 18 | 0 |
| Total | 18355 | 25422 | 59 | 18 | 179 |

- 🟡 Table IV 里三行之和不等于 Total：LUT 是 16319（差 2036），FF 是 21216（差 4206），BRAM 是 57（差 2）。差额归哪个模块（推测是 DCU 等）论文未说明；Table IV 里也没有 DCU 这一行。
- 🟡 Table V 里 KV260 上的整设计是 26K LUT / 35K FF，比 IP 本体的 18355 / 25422 多。多出的部分（接口、互连之类）论文未说明。BRAM、URAM、DSP 两个口径一致。
- **功耗不是板上测的**："Resource and power consumption metrics are derived from Vivado reports."（第 V-A-1 节）
- **实现流程**：SpinalHDL 编写，每个模块用 Verilator 验证，在 Vivado 里实现（第 V-A-1 节）。
- **芯片型号**：论文只写板名 KV260 和 ZCU104，论文未说明具体的 XCZU 型号。KV260 和 ZCU104 的 URAM 总数分别是 64 和 96（第 IV-E 节）。
- **Spartan UltraScale+ 上的部署**（第 V-E 节，Table VII）：SU150P 有 63K LUT / 126K FF / 168 BRAM / 16 URAM / 384 DSP。单核 Hummingbird 是 18K / 25K / 59(+16) / 18(−2) / 179，双核是 34K / 47K / 108 / 40 / 359。括号里 (+16) 和 (−2) 的含义论文未说明，见第 8.1 节第 7 条。
- **PS 到 PL 的访存通道**：要把 19.2 GB/s 暴露给 PL，需要 4 个 128-bit AXI 口跑 300 MHz（第 II-C 节）。Fig. 4 和 Fig. 9A 把它们标为 AXI HP0–HP3。PL 侧的 DDR 经 MIG，对用户逻辑是一个 512-bit AXI 口（第 II-C 节）。

## 3 模型与压缩

- **模型**：LLaMA3-8B（第 V-A-3 节，引 [13]）。是 Instruct 还是 Base、是 3.0 还是 3.1，论文未说明。
- **参数量**：论文只写 "8B"，并在第 V-C 节说它比 7B 大 10%；精确参数量论文未说明。hidden size、层数、注意力头数都没有给，只给了 k 和 v 的 "dimension 128"（第 IV-E 节），以及 GQA 以 "group size of 4" 为例（第 IV-E 节）。
- **权重**：GPTQ 对称 4 bit，原文是 "symmetrically quantized to 4 bits using GPTQ"（第 V-A-3 节）；Table V 的 Opt. 一栏记为 W4。
  - 分组大小：论文未说明。
  - scale 的位宽和格式：论文未说明。只说了 SPU 会收到 "weight scales" 用来反量化（第 III 节，连接 (4)）。
  - 零点：是对称量化，论文未给零点。校准集：论文未说明。
  - INT4 的编码方式（符号位怎么放、是不是补码）、scale 是按组还是按通道：论文未说明，全文没有 complement、encoding、per-channel 这些词。
- **嵌入表**：保留 FP16（第 II-A 节；Fig. 3 的标题写 "Embedding table kept in FP16"）。
- **KV cache**：8 bit，"simple linear quantization"（第 V-A-3 节）。Fig. 6 的规格里写 "4/8-bit Weight/KVCache"。
- **剪枝、低秩、稀疏**：都没有，"No extra compression techniques are applied."（第 V-A-3 节）
- **压缩后的精度**（困惑度、准确率）：论文未涉及。
- **压缩后的权重大小**：论文有三个口径，互不相同。
  - Fig. 1：Weights 3587M，Embedding Table 978M，KVCache 256M。
  - Table II："Model Size (Per Inference)"，LLaMA3-8B 是 3690MB，LLaMA2-7B 是 3249MB。
  - Fig. 2：Weights 3.5GB，Embedding ~1GB，KVCache 0.2GB。
  - Fig. 3：INT4 量化后嵌入表占模型的 22%；同一张图里 Qwen2.5-7B 是 39%，Gemma-7B 是 28%，LLaMA2-7B 是 7%。
- 🟡 用 LLaMA3-8B 的公开结构复算（hidden 4096、32 层、FFN 14336、KV 维 1024，这些数值不是论文给的）：非嵌入参数 = 32 × (2 × 4096² + 2 × 1024 × 4096 + 3 × 4096 × 14336) = 6.979B。纯 INT4 是 3489.7 MB（3328.0 MiB）；如果每 128 个权重配一个 FP16 scale，是 3598.7 MB（3432.0 MiB）。两个结果和 3587M、3690MB 都对不上，见第 8 节。
- **lm_head**：全文没有出现 lm_head 或 logits。它放在哪里、算不算进上面的权重量，论文未涉及。

## 4 内存层级与卸载

| 数据 | 放在哪里 | 大小 | 出处 |
|---|---|---|---|
| 非嵌入权重（INT4） | KV260：PS DDR。ZCU104：PS DDR 加 PL DDR，两个核各访问一块独立的区域 | 3587M（Fig. 1）；每遍解码 3690MB（Table II） | Fig. 1，第 IV-C 节 |
| 嵌入表（FP16） | SD 卡 | 978M | Fig. 1，第 IV-D 节 |
| 当前 token 的嵌入向量 | 片上的 Embedding Buffer，是一个 FIFO | 论文未说明字节数 | 第 III 节 |
| KV cache（INT8，4096 上下文） | 外部存储；每步解码流过片上的 URAM 缓冲 | 总量 256M；片上缓冲占 16 块 URAM | Fig. 1，第 III 节连接 (3)(5)，第 IV-E 节 |
| softmax 的输出 sᵢ | 片上 URAM | 2 块 URAM | 第 IV-E 节，Fig. 11C |
| 激活和残差 | 片上的 Activation Buffer | 论文未说明 | Fig. 5 |
| LayerNorm 参数、weight scale | 送进 SPU | 论文未说明 | 第 III 节，连接 (4) |
| lm_head | 论文未涉及 | — | — |

- **KV260 的内存账**：PS DDR 4096MB = Weights 3587M + KVCache 256M（Fig. 1）。🟡 余量 = 4096 − 3587 − 256 = 253。
- **ZCU104 的内存账**：PS DDR 2048MB 加 PL DDR 2048MB。Fig. 1 在两块内存上方都标了 "Weights 3587M / KVCache 256M"，这是总量；每块各放多少论文未说明。🟡 按张量并行推断每块放一半：(3587 + 256) ÷ 2 = 1922，小于 2048。
- **上下文长度**：4096 token（第 I 节贡献 3）。LLaMA3-8B 原生的 8K 上下文超出 KV260 和 ZCU104 的内存上限，卸载嵌入表也装不下（第 V-A-3 节）。如果换回 LLaMA2-7B，省出来的空间可以把上下文从 1024 加倍到 2048（第 II-A 节）。
- **片上 KV 缓冲有多大**：给一个 KV 头缓存 4096 个 8 bit、128 维的 k 或 v，要 16 块 URAM（第 IV-E 节）。🟡 4096 × 128 × 8 bit = 4.19 Mbit，也就是 512 KiB；一块 URAM 是 288 Kbit；4.19 ÷ 0.295 = 14.2，取整到 16，和论文对得上（16 块是 576 KiB）。
- **每生成一个 token 要搬多少字节**：
  - 权重：每步解码把全部权重读一遍（第 II-A 节），也就是 3690MB（Table II）。
  - 嵌入：从 SD 卡取 1 个向量（第 II-A 节）。🟡 字节数 = 4096 维 × 2 B = 8 KiB。
  - KV cache：KV cache 每步都从外部存储流过片上的缓冲，这是这套结构固有的行为。依据有四处：MMU 负责 "buffering of the key-value (kv) cache"（第 III 节）；连接 (3) 把权重和 KV cache 一起送进 VPU，连接 (5) 把算出来的 KV cache 写回外部存储（第 III 节）；片上一次只缓冲一个 KV 头的 k 或 v（第 IV-E 节）；Fig. 11C 把它画成逐头的 Kcache / Vcache Buffering Period。所以短上下文下可以忽略，原文是 "the kv cache size is negligible compared to model weights"（第 V-C 节）。🟡 每个 token 新增 256 MiB ÷ 4096 = 64 KiB。🟡 到 4096 上下文时每步要流过整份 KV，即 256 MiB/token，相当于权重流量的 256 ÷ 3587 = 7%。这两个字节数论文没有逐字写，这种情况下的吞吐论文也没有报告。
- **嵌入卸载的做法**（第 IV-D 节，Fig. 10）：
  1. FastSeek：第一次扫描文件时建一张 cluster link map（簇链表），之后直接跳到目标簇。
  2. 绕过 DDR：在 PL 的地址空间里开一块区域，让 APU 调 `sd_read` 直接写进去。Fig. 10B 的代码是 `u8 *pl_buf=PL_BUF_ADDR; sd_read(&fil, pl_buf);`。这样不再经过 PS DDR 中转，也不再经过 DMA。
  - 走哪个 PS 到 PL 的端口、是否经过 cache：论文未说明。
  - 耗时（Table III，"Averaged Embedding Vector Loading Latency"）：不做优化是 152 ms；加 FastSeek 但仍经 DDR 缓冲是 2.8 ms；加 FastSeek 并绕过 DDR 是 1.5 ms。🟡 152 ÷ 1.5 ≈ 101 倍。

## 5 数据通路与 PS/PL 分工

- **模块划分**（第 III 节，Fig. 5）：
  - MMU（Memory Management Unit）：调度片上和片外的访存，缓冲 KV cache。
  - VPU（Vector Processing Unit）：做稠密 GEMV。
  - SPU（Scalar Processing Unit）：做 RoPE、softmax、LayerNorm（Fig. 5 里标的是 RMSNorm）、SiLU、量化，以及 INT24 到 FP16 的转换。
  - DCU（Dataflow Control Unit）：论文对它的全部描述是 "orchestrates system-wide data movement and computational flow across modules"，没有写它做任何运算。全文唯一的标量处理单元是 SPU。
  - 其余是 Embedding Buffer、Activation Buffer 和核间通信用的 Interconnect Link。
- **PS 侧做什么**：Fig. 1 在 PS 里标了 "PS CPU Program — Tokenizer & Decode"，正文没有展开。采样方式（greedy、top-p 之类）、logits 的处理、上电后权重怎么灌进 DDR，论文未涉及，全文没有出现 sampling、logits 这些词。
- **PS 侧的软件环境**：论文未说明，全文没有出现 Linux 或 PetaLinux。线索只有 Fig. 10：驱动被标成 "SD Driver ff.h"，代码用的是文件句柄 `fil` 和 `sd_read(&fil, buf)`，DMA 传输是手写的 `transfer(&dma, buf, DMA2device)`。🟡 ff.h 是嵌入式 FAT 文件系统 FatFs 的头文件名（这是本笔记的识别，论文未说明）；这种写法更像裸机式的驱动路径，不像 Linux 下的驱动。
- **PL 侧做什么**：稠密 GEMV 都在 VPU，Fig. 7 的标注显示权重和 K cache 作 DOT 操作数、权重和 V cache 作 AXPY 操作数；RoPE、softmax、LayerNorm、SiLU、量化在 SPU（第 III 节）。lm_head 走哪条路，论文未涉及。
- **数据格式**：激活以 24 bit 定点（INT24）进 GEMV，结果转成 FP16 交给 SPU（第 III 节）。权重和 KV cache 是 4 或 8 bit，输出是 48 bit（Fig. 6）。🟡 Fig. 6 写 "Weight Bus Width = 512" 和 "Parallelism = 128"，512 = 128 × 4，也就是每个周期给每个 MAC 配 4 bit 的操作数；而 K、V 是 8 bit，又画在权重操作数的位置（Fig. 7）。8 bit 的操作数怎样进入这条按 4 bit 配的通路、占一个周期还是两个周期，论文未说明。
- **GEMV 引擎的结构**（第 IV-A 节，Fig. 6）：32 条 DSP MAC 链，每条链 Len = 4，合计 128 路并行（"Parallelism = 128"）；权重总线宽 512 bit；各链的部分和送进一棵加法树，加法树的基本单元是 6 输入、Len = 3 的 DSP 加法链（Fig. 8），每组用 3 个 DSP 和 48 个触发器；末级是一个 Pipe = 4 的环形累加器；频率 300 MHz。
  - 🟡 算力 = 128 × 300 MHz = 38.4 GMAC/s。KV260 上需要喂进来的权重速率 = 19.2 GB/s × 94% ÷ 0.5 B = 36.1 G/s，占算力的 94%。也就是说，这套 128 路的算力刚好够一条 19.2 GB/s 的内存，没有余量再接一条。
- **DSP 内部的四个技巧**（第 IV-A-1 节，Fig. 7）：
  - In-DSP prefetching：沿 A 口的级联路径用 A1、A2 两级寄存器，A1 预取，A2 锁住激活供复用。链长 4 时激活每 4 个周期刷新一次。
  - In-DSP multiplexing：用 pre-adder 加两个 AND 门当多路选择器，靠 INMODE 在 DOT 操作数（A 口）和 AXPY 操作数（D 口）之间切换。
  - In-DSP accumulation：DOT 模式下沿级联的加法链累加部分和。
  - In-DSP offloading：AXPY 模式下累加结束后，结果经 P 级联口依次卸载，由 OPMODE 控制 W、X、Y、Z 四个 Mux。
  - 端口分工（Fig. 7B，只有图里有，正文没有逐条写）：权重走 B 口；DOT 模式的激活走 A 口的级联路径；AXPY 模式的激活走 D 口；偏置走 C 口；INMODE 选操作数；OPMODE 选 W、X、Y、Z 四个 Mux。
  - 论文强调这些写法工具链推不出来，必须手动例化 DSP48E2 原语。
- **计算引擎的资源消融**（Table I）：

| 结构 | LUT | FF | DSP | 支持激活复用 | 支持 AXPY |
|---|---|---|---|---|---|
| FP16 MAC Tree | 31872 | 44809 | 256 | 否 | 否 |
| INT24 MAC Tree | 0 | 9936 | 256 | 否 | 否 |
| INT24 MAC Chain | 0 | 59535 | 128 | 否 | 否 |
| Hybrid | 0 | 8784 | 160 | 否 | 否 |
| Hybrid+（未优化） | 6570 | 11856 | 160 | 是 | 是 |
| Hybrid+（优化后） | 1962 | 4355 | 148 | 是 | 是 |

- **AXI 端口**：PS DDR 走 4 个 128-bit 口（HP0 到 HP3），跑 300 MHz。加速器发一条命令，由 Cmd Split 拆成 4 条子命令，每个口一条（Fig. 9A）。🟡 4 × 16 B × 300 MHz = 19.2 GB/s，正好等于 DDR 的峰值带宽。Fig. 9A 在 4 个 HP 口下面还画了 3 条标着 "Unused" 的虚线口，是哪些口论文未说明。PL DDR 走 MIG 的 512-bit AXI 口。
- **列对齐访存**（第 IV-B 节）：
  - 问题：4 个口在存储控制器里互相仲裁，合计带宽只有理论值的 84%。论文称之为 "1+1+1+1 < 4" 问题。
  - 做法：一条事务里，4 个口访问的数据落在 DDR 的同一个 row、同一个 bank 里，各占一段不同的 column。这样口的先后顺序无所谓，不会触发换行或换 bank。约束有两条：命令的基址按 column 边界对齐；每条事务的 BTT（bytes-to-transfer）不超过 column 的大小。Fig. 9A 画的地址划分是 Row、Bank、Col、BG、Col、Bytes 六段，位号依次是 31–16、16–14、14–7、7–6、6–3、3–0；4 个口的访问各标 "4K"。
  - 实验：搬一个 256 KB 的矩阵，BTT 从 2^10 扫到 2^18 字节。最优值是 2^13 或 2^14 字节，也就是 8 KB 或 16 KB，KV260 和 ZCU104 上都一样。论文说最优出现在事务大小等于 column size 或 grouped column size 的时候。论文说最高到 95%，比已有的 Zynq 带宽压力测试（75–82%，第 II-C 节）和前作 [11] 高 10%。Fig. 2 把剩下的 5% 标成 "Refresh Loss"。
- **注意力的 GQA 数据流**（第 IV-E 节，Fig. 11）：
  - 把两个 query 的计算提到前面，让 q₀ 做完 RoPE 的结果及时就绪，消掉 RoPE 的 78 个尾周期造成的空转。
  - 在 K 的缓冲期内，先算完组内所有的 qᵢ·K，把 softmax 的输出 sᵢ 存进 2 块 URAM；然后进入 V 的缓冲期，算 sᵢ·V。K 和 V 的生命周期不重叠，所以一共只用 16 块 URAM。直接照搬 MHA 的数据流要 32 块。
  - softmax 用的是单遍的 online softmax，第一遍有 47 个尾周期，被上面的流水藏掉了。
  - sᵢ·V 的 AXPY 结果就地回送到本条 DSP 链的激活输入口，直接当作这个注意力头输出投影的输入，不做全局收集。
- **张量并行**（第 IV-C 节）：照 Megatron-LM 的切法。注意力按头切；MLP 的 up 投影按输出维切，down 投影按输入维切。all-reduce 只在 normalization 之前做，并且和注意力输出投影、MLP down 投影的 GEMV 同时进行，所以能线性扩展。ZCU104 上是双核，U250 上是四核。核间的物理通路是 IP 边界上的 Interconnect Link（Fig. 5），对应连接 (10)（all-reduce 同步）和 (11)（核间通信数据通路）；Fig. 1 在 ZCU104 的两个 LLM Accel. 之间标了 AllReduce。

## 6 性能实测

| 指标 | KV260 | ZCU104 | Alveo U250 | 出处 |
|---|---|---|---|---|
| 解码速度（token/s） | 4.8 | 8.6 | 19.4 | Table V |
| 带宽效率 BW. Eff. | 94% | 93% | 91% | Table V |
| 归一化性能 Norm. Perf. | 5.48 | 9.83 | 22.17 | Table V |
| 功耗 | 3.81 W | 7.09 W | 14.61 W | Table V |
| 功耗效率 PW. Eff. | 1.44 | 1.39 | 1.51 | Table V |

- **测试条件**（第 V-C 节）：单 batch 解码；短上下文，KV cache 相对于权重可以忽略；"prefill:decode = 32:32"。
- **指标定义**（第 V-C 节）：Norm. Perf. 是把模型规模折算到 7B、把压缩折算到稠密 4 bit 之后的 token/s；BW. Eff. 是实测 token/s 与「带宽理论上每秒能搬几遍模型权重」之比；PW. Eff. 是 Norm. Perf. 除以功耗。
- 🟡 复算 Norm. Perf.：4.8 × 8 ÷ 7 = 5.49，8.6 × 8 ÷ 7 = 9.83，19.4 × 8 ÷ 7 = 22.17，和表中一致。
- 🟡 每个 token 的耗时：KV260 是 1 ÷ 4.8 = 208.3 ms；ZCU104 是 116.3 ms；U250 是 51.5 ms。
- **权重搬运的单独测量**（Table II，在 KV260 上）：
  - LLaMA3-8B（3690MB）：不做列对齐是 228 ms（4.3 遍/s）；做了是 202 ms（5 遍/s）。
  - LLaMA2-7B（3249MB）：从 201 ms（5 遍/s）降到 178 ms（5.6 遍/s）。
  - 🟡 折成带宽：3690 ÷ 0.202 = 18.27 GB/s，是 19.2 GB/s 的 95.1%；不做优化是 3690 ÷ 0.228 = 16.18 GB/s，即 84.3%。耗时降了 11%。
  - 论文补了一句：实际推理时利用率还会再掉 1–2%（第 IV-B 节）。
- **BTT 扫描曲线**（Fig. 9B；🟡 下面的百分数是从图上读的近似值）：2^10 约 76%，2^11 约 83%，2^12 约 77%，2^13 约 95%，2^14 约 95%，2^15 约 86%，2^16 约 85%，2^17 约 75%，2^18 约 57%（图上标为 "Without Command Splitting"）。图里的虚线是已有压力测试的上限，约 82%。
- **和前作 [11] 比**（两篇都在 KV260 上，见 Table V）：前作跑 LLaMA2-7B，4.9 token/s，84%，6.57 W，78K LUT，291 DSP。本文是 4.8 token/s，略低；论文的解释是模型大了 10%（第 V-C 节）。摘要和第 I 节给的节省是 LUT 67%、DSP 39%、功耗 42%。🟡 复算：1 − 26 ÷ 78 = 66.7%；1 − 179 ÷ 291 = 38.5%；1 − 3.81 ÷ 6.57 = 42.0%。
- **和 Jetson 比**（Table VI，第 V-D 节，比的都是 4 bit 的 LLaMA3-8B）：OrinNano（68 GB/s）用 NanoLLM 跑到 15 token/s，79%，1.0；OrinAGX（204.8 GB/s）是 40 token/s，71%，0.66。两台 Jetson 的 token/s 在表里标注引自 Jetson AI Lab 的公开 benchmark（参考文献 [35]）。
- **论文里唯一的 ZCU102 数据点**（Table V）：LlamaF [36] 跑在 ZCU102 上，峰值带宽记为 19.2 GB/s，205 MHz，5.08 W，不用 URAM（223 BRAM）。它跑的是 llama-1.1b、W8，1.48 token/s，BW. Eff. 只有 8%，占 164K LUT / 171K FF / 528 DSP。论文还写 "Hummingbird is the only accelerator capable of deploying LLMs larger than 7B on a single FPGA"（第 V-C 节）。这里给 ZCU102 的 19.2 GB/s 和既有文档第 31 行的 17.06 GB/s 对不上。哪个对本板成立论文没有说，本笔记也没有核实，要以板上实测为准。
- 🟡 每个 token 的能耗（用 Vivado 报告的功耗除以 token/s）：KV260 是 3.81 ÷ 4.8 = 0.79 J；ZCU104 是 7.09 ÷ 8.6 = 0.82 J。功耗里是否包含 PS 和 DDR 论文未说明，所以这不是整板能耗。
- **论文没有报告的**：prefill 吞吐（只给了 32:32 这个设置）；4096 长上下文下的解码吞吐；CPU 上的软件基线（如 llama.cpp）；整板的实测功耗。

## 7 可迁移技术清单

每条按「做法、收益、出处、搬到 ZCU102 上的可行性与前提」四段写。

1. **列对齐的多口访存**
   - 做法：一条命令拆给 4 个 HP 口，4 个口落在同一个 row，基址按 column 对齐，BTT 取 2^13 到 2^14 字节。
   - 收益：带宽利用率从 84% 提到 93–95%；权重搬运从 228 ms 降到 202 ms。
   - 出处：第 IV-B 节，Fig. 9，Table II。
   - 迁移：可行，而且是最该先做的一条，因为它只是访存模式，不增加硬件。前提有四条。(a) 权重文件要按这个粒度预先重排。(b) ZCU102 的 PS DDR 峰值带宽有两个口径：既有文档第 31 行写 17.06 GB/s（PC4-2133），论文 Table V 给 LlamaF 所在的 ZCU102 标 19.2 GB/s，哪个对本板成立没有核实。按 17.06 算它比 KV260 慢，按 19.2 算两者相同。无论哪个数，DDR 的 row 和 column 几何都可能与 KV260 不同，Fig. 9B 那套扫描要在板上重做一遍。(c) 正文说的 2^13 到 2^14 是按 "per command" 计的，而 Fig. 9A 画的是每个口 4K；这是整条命令的大小还是每个口子命令的大小，论文没有说死，重扫时要覆盖 2^11 到 2^14。(d) 既有文档第 33 行和第 91 行说 M1「实测」双 HP 口 7.95 GB/s，这不准确：`hls/gemv/RESULTS.md:3-4` 写明 7.95 GB/s 是综合口径的等效带宽（1 MiB 权重流量 ÷ 综合延迟），上板实测是还没做的三步之一（`hls/gemv/RESULTS.md:44-49`）。所以仓库目前没有任何上板的带宽测量，列对齐的效果要靠板上实测确认。🟡 四口加列对齐的目标，按 17.06 GB/s 算是 17.06 × 93% ≈ 15.9 GB/s，按 19.2 GB/s 算是 19.2 × 93% ≈ 17.9 GB/s。
2. **嵌入表卸载到 SD 卡，直写 PL**
   - 做法：FP16 嵌入表整张留在 SD 卡上；用簇链表加速寻址；APU 读 SD 时直接写 PL 的地址，不经过 DDR，也不经过 DMA。
   - 收益：取一个向量从 152 ms 降到 1.5 ms；DDR 里腾出约 1 GB。
   - 出处：第 II-A 节，第 IV-D 节，Fig. 10，Table III。
   - 迁移：可行。ZCU102 同样是 4 GB，卸载嵌入表是装下 8B 模型的前提。前提有四条。(a) 要在 SD 驱动里改寻址，论文没有给这部分细节。论文的软件环境论文未说明，Fig. 10 的写法更像裸机驱动（第 5 节）；仓库用的是 PetaLinux（`hls/gemv/RESULTS.md:48`），在 Linux 下「直接写 PL 地址、手调 DMA」要走 UIO 或内核模块，是额外的工程量。(b) PL 侧要给嵌入 FIFO 开一个 PS 能直接写的 AXI 从口；论文用的是哪个端口论文未说明。(c) Fig. 3 里 Qwen2.5-7B 的嵌入表占 INT4 模型的 39%，LLaMA3-8B 是 22%，这是论文的数；但不能据此说「Qwen 系卸载收益更大」。🟡 这两个百分数的统计口径论文未说明：按公开 config 复算（配置数值取自核对员给的材料，本笔记没有独立抓取），LLaMA3-8B 的 22% 只在「只算嵌入表」时对得上（23.1%），Qwen2.5-7B 的 39% 只在「嵌入表和未绑定的 lm_head 都按 FP16 保留」时对得上（40.1%）；同口径比较是 23.1% 对 25.0%，基本持平。(d) Qwen3-8B 自己的数（`tools/qwen3_8b_facts.json:12-39`，仓库自备的 config 摘录，注明取自 HF raw、revision b968826；本笔记没有从 HF 复核）：词表 151936（`:38`），`tie_word_embeddings = false`（`:33`）。🟡 嵌入表 FP16 = 151936 × 4096 × 2 B = 1244.7 MB；lm_head 按 INT4 是 311.2 MB。嵌入表能卸载是因为每步只取一个向量（第 II-A 节）；lm_head 每步都要读整张表，所以未绑定的 lm_head 不能一起卸载到 SD 卡。论文没有处理 lm_head。
3. **分段 DSP 链的 INT24 GEMV，加上 DSP 内部的四个技巧**
   - 做法：32 条 Len = 4 的 MAC 链，加一棵由 6 输入 DSP 加法链组成的树；激活复用和 DOT、AXPY 的切换都在 DSP 内部完成。
   - 收益：计算引擎的 LUT 从 6570 降到 1962，FF 从 11856 降到 4355，DSP 从 160 降到 148（Table I）；整机相对前作 LUT 省 67%，DSP 省 39%。
   - 出处：第 IV-A 节，Fig. 6 到 Fig. 8，Table I。
   - 迁移：可行。DSP48E2 是同一代原语，写法可以直接搬；ZCU102 的 2520 个 DSP 远多于 179 个的需求。前提有两条。(a) 必须手写原语例化，这和仓库现在的 HLS GEMV 路线不是同一条路。(b) 🟡 128 路 × 300 MHz = 38.4 GMAC/s，只够喂一条 17 到 19 GB/s 的内存。如果想让 PL DDR 也承担一大块权重，算力要按带宽的比例往上加。
4. **GQA 数据流：K 和 V 分时复用片上缓冲**
   - 做法：先算完全部的 qᵢ·K 并存下 softmax 的结果，再算 sᵢ·V；K 和 V 不同时驻留在片上。
   - 收益：片上 KV 缓冲从 32 块 URAM 降到 16 块，另加 2 块存 softmax 的结果；RoPE 和 softmax 的尾周期被流水隐藏。
   - 出处：第 IV-E 节，Fig. 11。
   - 迁移：可行，前提是 Qwen3-8B 用的是 GQA，并且 head_dim 是 128。仓库自备的 config 摘录正是这样写的：`num_attention_heads = 32`、`num_hidden_layers = 36`、`num_key_value_heads = 8`（`tools/qwen3_8b_facts.json:26-28`）、`head_dim = 128`（`:18`）。🟡 head_dim 是 128 时，一个 KV 头 4096 上下文的缓冲是 4096 × 128 × 8 bit = 4.19 Mbit，也就是 512 KiB；16 块 URAM 是 576 KiB，装得下。ZCU102 芯片的 URAM 总数论文没有给；既有文档第 30 行写的是 27.6 Mb，🟡 27.6 ÷ 0.288 = 96 块。有一处和论文的模型不同：Qwen3-8B 每层有逐头的 q_norm 和 k_norm，各是一个 128 维的张量（`tools/qwen3_8b_facts.json:88`、`:616`、`:620`）。论文的数据流里，Q、K 的 GEMV 之后直接就是 RoPE（Fig. 11C），没有这一级。核对员指出这两级 norm 位于 QKV 投影之后、RoPE 之前；本笔记没有对照模型代码核实它们的位置，但搬这套数据流时要在 SPU 的流水里给它们留位置。
5. **Megatron 式张量并行，用两块内存叠带宽**
   - 做法：每个核接一块独立的内存，各存一半权重，在 normalization 之前做一次 all-reduce。
   - 收益：ZCU104 双核是 8.6 token/s，KV260 单核是 4.8 token/s；对应的带宽是 34.1 和 19.2 GB/s，接近线性。
   - 出处：第 IV-C 节，Table V。
   - 迁移：不能照搬。论文里每块内存都放得下半个模型（各 2 GB），ZCU102 的 PL DDR 只有 512 MB。🟡 512 ÷ 3690 = 13.9%，PL DDR 最多分走这么多权重，剩下 3178 MB 仍然要走 PS DDR，解码速度的上限大约是 5 token/s。另外，ZCU102 上 PL DDR 的位宽和带宽论文没有涉及，论文里的 ZCU104 用的是 64 bit 的 DIMM。核间的 Interconnect Link 只在每个核各接一块内存时才有带宽收益；在只有一块 PS DDR 可用的配置下让两个核共享它，不会提速。
6. **W4 权重、FP16 嵌入、INT8 KV 的组合**
   - 收益：8B 模型装进 4 GB，上下文 4096，不需要剪枝或低秩。
   - 出处：第 V-A-3 节，Fig. 1。
   - 迁移：可行，路线成熟。前提：分组大小、校准集、精度论文都没有给，要自己定并自己测精度；KV 用 INT8 才能撑到 4096。
7. **用论文的带宽口径预估 ZCU102**
   - 论文的 BW. Eff. 口径（token/s × 权重字节 ÷ 带宽）可以直接拿来预估。
   - 🟡 短上下文，按论文模型的每遍 3690MB：带宽取 17.06 GB/s 时是 17.06 × 93% ÷ 3.690 = 4.3 token/s；取论文 Table V 给 ZCU102 的 19.2 GB/s 时是 19.2 × 93% ÷ 3.690 = 4.8 token/s。条件是 8B 级模型、INT4、嵌入表已卸载。
   - 🟡 换成 Qwen3-8B（config 取自 `tools/qwen3_8b_facts.json:12-39`）：非嵌入权重 INT4 = 3472.9 MB，lm_head INT4 = 311.2 MB，嵌入表 FP16 = 1244.7 MB。每步要搬的权重是 3472.9 + 311.2 = 3784.1 MB（不含 scale），按 17.06 GB/s 的口径是 17.06 × 93% ÷ 3.784 = 4.2 token/s。
   - 🟡 4096 上下文：Qwen3-8B 是 36 层，INT8 的 KV 是每 token 8 × 128 × 36 × 2 B = 72 KiB，4096 上下文共 288 MiB（论文的 LLaMA3-8B 是 32 层，256 MiB）。按结构每步要流过整份 KV（第 4 节）。17.06 × 93% = 15.87 GB/s 的带宽下，权重 3784.1 ÷ 15.87 = 238.5 ms，KV 302.0 ÷ 15.87 = 19.0 ms，合计 257.5 ms，约 3.9 token/s。论文没有报告长上下文的实测值。
   - 🟡 内存账：非嵌入权重 3312 MiB 加 lm_head 297 MiB 加 KV 288 MiB = 3897 MiB，离 4096 MiB 只剩 199 MiB，还没算 scale。

## 8 存疑与未说明

### 8.1 论文自身的问题

1. **权重大小的三个口径对不上**：3587M（Fig. 1）、3690MB（Table II）、3.5GB（Fig. 2）。嵌入表也是，978M（Fig. 1）对 ~1GB（Fig. 2）。MB 是按 10^6 还是按 2^20 算，论文未说明。🟡 Table II 内部按 10^6 算是自洽的：3690 ÷ 0.202 = 18.27 GB/s，是峰值的 95.1%。🟡 嵌入表按 FP16 算是 128256 × 4096 × 2 B = 1050.7 MB（1002.0 MiB），不是 978。
2. **lm_head 的去向是最大的空白**，全文没有提。🟡 有一种能对上数的解释，纯属推测：Table II 的 3690 ≈ 3328.0（非嵌入权重 INT4）+ 250.5（lm_head INT4）+ 111.8（全部权重每 128 个配一个 FP16 scale）= 3690.3 MiB。如果成立，lm_head 就是 INT4 放在 DDR 里、每步都要读，同时说明 Fig. 1 的 3587M 少算了约 104 MiB 的 scale。复现之前必须自己把这笔账算清。
3. **带宽效率不能全部复算**。🟡 按 Table II 的 3690MB 算：KV260 是 4.8 × 3.690 ÷ 19.2 = 92%（表中 94%），U250 是 19.4 × 3.690 ÷ 76.8 = 93%（表中 91%），ZCU104 是 93%（对得上）。🟡 按 Fig. 1 的 3587 MiB 算，KV260 是 94%（对得上）。93–94% 也可能只是 95% 减去论文自己说的 1–2% 掉落。
4. **量化和位宽的细节缺失**：分组大小、scale 的格式、校准集、GPTQ 的具体实现都没有；INT4 的编码方式也没有说。8 bit 的 KV cache 怎样进入按 4 bit 配的操作数通路（Fig. 6、Fig. 7），论文同样未说明。复现时精度和打包格式都对不齐。
5. **功耗不是实测**：来自 Vivado 报告（第 V-A-1 节），是否包含 PS 和 DDR 论文未说明。
6. **吞吐只有一个测试点**，就是短上下文、32:32。4096 上下文下的吞吐和 prefill 吞吐都没有。KV cache 每步的字节数论文没有逐字写，但按结构每步流过整份 KV（第 4 节），所以论文的 token/s 不能直接当作长上下文的成绩。
7. **资源表内部不一致**：Table IV 三行之和小于 Total；Table V 的 26K LUT 大于 IP 本体的 18.4K。ZCU104 双核的 DSP 在 Table V 里是 362，Table VII 里 Spartan UltraScale+ 器件上的双核是 359。器件不同，不算矛盾，但论文没有解释。Table VII 的 59(+16) 和 18(−2) 两个括号论文未解释。🟡 按容量推断，是把 2 块 URAM 改用 16 块 BRAM 实现（2 × 288 Kbit = 16 × 36 Kbit = 576 Kbit）；折算后 URAM 是 16 块，等于 SU150P 的 16 块，BRAM 是 75 块，小于 168 块，和正文说的「放得下」（第 V-E 节）不矛盾。
8. **Table V 里 ChatOPU 的两个配置没有说明**：ChatOPU 的表头跨两列（HTML 版是 colspan=2），两列数都是它的：19.2 和 76.8 GB/s，43.2 和 166.2 token/s。这两个配置分别对应什么论文没说；第二子列的 LUT、FF、DSP、B/URAM 都写 4×，第一子列是 755K / 998K / 1091 / 417/540。🟡 看起来是多板配置。正文写的是 "ChatOPU [37]"，但参考文献 [37] 是 OpenAI 的 ChatGPT 网页，真正的 ChatOPU 是 [9]。正文说 ChatOPU 跑的是 OPT-1.3B（第 I 节），Table V 里写的是 opt-350m。
9. **BTT 的口径不明确**：论文给了对应关系，最优 BTT 出现在事务大小等于 column size 或 grouped column size 的时候，KV260 和 ZCU104 上是 2^13 或 2^14 字节，即 8 KB 或 16 KB（第 IV-B 节）。论文没有交代的是两点：BTT 指整条命令还是每个口的子命令（Fig. 9A 画的是每个口 4K，见第 7 节第 1 条的 (c)）；别的器件上 row 和 column 的几何。
10. **4.8 token/s 和 Table II 的 5 遍/s 之间有差**：🟡 每个 token 208.3 ms，其中权重搬运 202 ms，剩下 6.3 ms 由什么构成（嵌入 1.5 ms 加上什么）论文未说明。
11. **其他没有写的**：芯片型号；权重上电加载的流程；采样和 tokenizer 的实现；SD 卡的型号和读取速度；PS 侧的操作系统。
12. **Fig. 3 的百分数口径不一**：🟡 见第 7 节第 2 条的 (c)。LLaMA3-8B 的 22% 对得上「只算嵌入表」，Qwen2.5-7B 的 39% 对得上「嵌入表加未绑定的 lm_head」；同口径下两者接近，得不出 Qwen 系卸载收益更大。论文未说明它的统计口径。

### 8.2 既有文档与原文不一致的地方

对照的是 `docs/hummingbird-zcu102-llm-deployment.md`，行号是本仓库当前版本的行号。

| 行 | 既有文档的写法 | 原文 |
|---|---|---|
| 16 | 把 Table II 的 3690MB 当成「单次推理的 DDR 内存量」，并注「6.98B × 0.5B ≈ 3.49GB ＋ KV/缓冲」 | Table II 的标题是 "Comparison of Model Weight Transfer Latency"，这一行是 "Model Size (Per Inference)"，指每遍解码搬运的权重量。KV 和缓冲不在其中（Fig. 1 把 KVCache 256M 另列）。3690MB 比 6.98B × 0.5B 多约 200 MB，差额原文没有解释 |
| 17、45 | 「K、V 各 16 块 URAM，softmax 2 块」 | K 或 V 要 16 块，两者不同时驻留，合计 16 块，加 softmax 的 2 块一共 18 块（第 IV-E 节，Table IV）。按「各 16 块」算是 34 块，和原文不符 |
| 17 | 硬件数据面的时钟只写了「300MHz」 | KV260 和 U250 上是 300 MHz，ZCU104 上是 266 MHz（Table V） |
| 19 | 「IP 资源 26K LUT / 179 DSP / 133 BRAM / 18 URAM」 | IP 本体是 18,355 LUT / 59 BRAM / 18 URAM / 179 DSP（Table IV）。26K LUT 是 KV260 上的整设计，133 BRAM 是 ZCU104 双核的整设计（Table V）。两个配置被混在了一起 |
| 19 | 把 3.81 W 和 7.09 W 列在「实测」栏 | 这两个数来自 Vivado 报告（第 V-A-1 节），不是板测 |
| 22 | 带宽自校验「4.8 × 3.49GB ≈ 16.8GB/s ≈ 19.2 × 94%」 | 🟡 19.2 × 94% = 18.05 GB/s，和 16.75 GB/s 差 7%，这个校验不成立。用原文自己的数是 3690 ÷ 0.202 = 18.27 GB/s |
| 31 | ZCU102 的 PS DDR 写「4GB @17.06GB/s（PC4-2133，UG1182 p24 口径，以 WP0-2 实测为准）」 | 论文 Table V 给 LlamaF 所在的 ZCU102 标的峰值带宽是 19.2 GB/s。两个数不是同一个来源，哪个对本板成立论文没有说；既有文档自己也写了以实测为准 |
| 33、91 | 「M1 已实测双 HP 口 7.95GB/s」 | 这一条不是论文内容，是和仓库自己的记录不符：`hls/gemv/RESULTS.md:3-4` 写明 7.95 GB/s 是综合口径的等效带宽，上板实测还在待办里（`hls/gemv/RESULTS.md:44-49`） |
| 34 | ZCU102 上预期约 4.5 token/s（17.06 × 93% ÷ 3.49） | 分母用的是不含 scale 的纯 INT4 字节。🟡 按原文每遍 3690MB 算，带宽取 17.06 GB/s 是 4.3 token/s，取论文 Table V 的 19.2 GB/s 是 4.8 token/s |
| 63 | 「152ms/向量，decode 掉到 ~6 tok/h」 | 原文只给了 152 ms（Table III）。🟡 202 + 152 = 354 ms，是 2.8 token/s，不是每小时几个的量级 |
| 72 | 采样和 tokenizer「未描述」 | Fig. 1 在 PS 侧标了 "PS CPU Program — Tokenizer & Decode"；正文确实没有展开 |
| 18、83 | 「SPU/DCU 标量单元」 | 论文对 DCU 的描述只有「编排数据搬运和计算流程」一句（第 III 节），全文唯一的标量处理单元是 SPU，Table IV 也没有 DCU 一行。「DCU 是标量单元」没有原文依据；「DCU 不做运算」是据此外推的，论文没有明说 |
| 14 | 嵌入表「≈ 1.05GB」 | 原文 Fig. 1 标的是 978M。1.05GB 是既有文档自己算的，没有标注 |
