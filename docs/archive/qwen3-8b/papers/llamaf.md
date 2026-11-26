# LlamaF 精读笔记

> 读法：论文数字后括号内是出处（节号/表号/图号），全部读自 arXiv v1（HTML 全文页 + PDF 共 7 页逐页核对，含全部图表与实验设置）。〔仓库〕标记的内容出自作者仓库 hanxu12/LlamaF（main 分支，2026-11-24 读取，附文件与行号），不是论文内容；论文与仓库不一致时两边分别写。🟡 开头的是本笔记自己的换算或推断，附算式。「论文未说明 / 论文未涉及」表示论文原文没有这项内容。ZCU102 规格（XCZU9EG，4GB PS DDR4 + 512MB PL DDR，2520 个 DSP48E2，4 个 128-bit AXI HP 口）取自任务说明，不是论文内容。

## 1 书目信息

- 题目：LlamaF: An Efficient Llama2 Architecture Accelerator on Embedded FPGAs
- 作者/单位（PDF 首页）：Han Xu（University of Illinois at Urbana-Champaign，Urbana, Illinois）；Yutong Li（UIUC，Champaign, Illinois）；Shihao Ji（Georgia State University，Atlanta, Georgia）。
- 出处：arXiv:2409.11424v1 [cs.AR]，2024-09-12 提交，arXiv 页面上只有 v1。正式版：2024 IEEE 10th World Forum on Internet of Things (WF-IoT)，加拿大 Ottawa，2024-11-10～13，pp. 1–7，DOI 10.1109/WF-IoT62078.2024.10811385。
  - 核实方式：arXiv 摘要页实读；会议名/地点/日期/页码/DOI 由 Crossref API 与 Semantic Scholar API 两个来源一致确认。IEEE Xplore 页面抓取为空、DBLP 有人机验证，这两处没有取到内容。
  - 没做的：IEEE 正式版在付费墙内，没有读，不能确认它与 arXiv v1 的数字完全一致。
- 链接：https://arxiv.org/abs/2409.11424 ｜ https://arxiv.org/html/2409.11424v1 ｜ https://arxiv.org/pdf/2409.11424v1
- 代码：有公开仓库 https://github.com/hanxu12/LlamaF（MIT）。论文 v1 本身没有任何代码链接，仓库的身份只能靠自述和旁证，账号身份没有做强验证：
  - README 第 5–6 行写明「This is the code for the paper …」，并列出三位作者、WF-IoT 2024 和同一个 DOI；CITATION.cff 的题录与论文一致；账号主页显示「Han Xu / Student at UIUC」，与第一作者同名同校。
  - main 分支只有两次提交，都在 2026-11-06：6b78c76「Initial commit: LlamaF FPGA accelerator for Llama2 inference」、88ffdf1（README 补引用链接）。
  - 内容与论文对得上：`matmul1`、`matmul2` 即 kernel1、kernel2，GS=256、8 组与 22 组、三段 GQMV、按层异步载权重，Table VI 的数字原样照录（README.md 第 14–34 行；kernels/matmul1.cpp）。
  - 检索提示：按仓库名搜 `LlamaF`，靠前的结果全是 LlamaFactory、llamafile 一类无关项目，容易漏掉这个仓库。
- 资助：VMware Inc. university research fund（Acknowledgment）。
- 同一作者的前作（只用 Crossref 核对了题录，没读内容）：Han Xu, Xingyuan Wang, Shihao Ji, "Towards Energy-Efficient Llama2 Architecture on Embedded FPGAs", CIKM'24, pp. 5570–5571。

## 2 目标平台与资源

| 项 | 值 | 出处 |
|---|---|---|
| 板卡/芯片 | Xilinx Zynq ZCU102，Zynq UltraScale+ XCZU9EG MPSoC，四核 ARM Cortex-A53 | 第 V-A 节 |
| PS DDR | 4GB DDR4 | 第 V-A 节（第 I 节写「4GB off-chip and 5.11MB on-chip memory」） |
| PL DDR | 论文未涉及（全文只提 4GB，没有提板上另一片 DDR） | — |
| DDR 带宽 | 论文未涉及（理论值、实测值都没有） | — |
| PS↔PL 接口 | 论文：HP AXI，每个「128 bits per second」（原文如此，应为 per cycle 的笔误），「maximum full-duplex bandwidth of 85 Gbps」；端口数量论文未说明。〔仓库〕所有 kernel 端口共用 HP0，权重只走一个 128-bit 口，150 MHz 下 2.4 GB/s；拆到 HP0–HP3 被列为未做的改进 | 第 V-A 节；仓库 README.md 第 162 行 |
| PL 时钟 | 论文写 205 MHz。〔仓库〕论文测量所用 xclbin 的 kernel 实际跑在平台默认时钟 150 MHz，205 MHz 只是 Vitis HLS 对 kernel1 最高频率的估计；150 MHz 以上没有验证过时序收敛 | 第 V-A 节；仓库 README.md 第 114–116 行、scripts/build_hw.sh 第 40–44 行 |
| LUT | 59.72%（总量 274080） | Table III |
| FF | 31.31%（总量 548160） | Table III |
| BRAM | 24.45%（总量 912） | Table III |
| DSP | 20.95%（总量 2520） | Table III |
| URAM | 论文未涉及（Table III 没有这一列） | — |

- 🟡 折算成个数：LUT 274080×0.5972≈163,681；FF 548160×0.3131≈171,629；BRAM 912×0.2445≈223；DSP 2520×0.2095≈528。
- 🟡 单个 128-bit 口的上限：按论文时钟是 16 B×205 MHz = 3.28 GB/s，按〔仓库〕时钟是 16 B×150 MHz = 2.4 GB/s。下文两种都给。
- 工具链（第 V-A 节）：host 与 accelerator 都用 C++ 写；Vitis HLS 2022.2 转 Verilog；aarch64-xilinx-linux-g++ 11.2.0 编 host；Vivado 2022.2 生成 bitstream；Vitis 2022.2 生成 platform 与 boot image。〔仓库〕平台是 `xilinx_zcu102_base_202220_1`，host 用 `-O3 -fopenmp` 编译（scripts/build_hw.sh 第 15、28–30 行）。
- 资源口径一：Table III 是否已包含 kernel1、kernel2 两个 kernel：论文未说明。
- 资源口径二：〔仓库〕论文用的 xclbin 开着 profiling（`debug=1`、`[profile] data=all:all:all`），会加入 AXI 与 kernel monitor，多占 LUT 和 FF；运行时还开过 `native_xrt_trace=true`（README.md 第 118–125 行；config/zcu102.cfg 第 3–8 行）。Table III 是否出自这个带 monitor 的 build，仓库没说。

## 3 模型与压缩

- 模型：TinyLlama 1.1B（Llama2 架构：GQA、RoPE、RMSNorm、SwiGLU），22 层，dim=2048，hidden_dim=5632（第 II-A、III-B 节）。batch size 固定为 1（第 II-A 节）。vocab_size、kv_dim、注意力头数的具体数值论文未说明。〔仓库〕模型是 `TinyLlama/TinyLlama-1.1B-Chat-v0.2`（revision c907b2fa）；词表 32003；4 个 KV 头，kv_dim=256（README.md 第 55、86–88、191 行；host/run.cpp 第 694–695 行注释）。
- 位宽/格式：W8A8。权重做 post-training quantization，激活在运行时量化（第 I 节贡献列表；Algorithm 2 每次调 kernel 前都有 quantize）。
  - 对称量化，公式里没有零点项：Q(r)=Int(r/S)，S=2max(|r|)/255.0，r̂=Q(r)×S（Eq. 1–2，第 II-B 节）。
  - 分组量化 group-wise，GS=256，每组一个 scale。选 256 是因为它能整除 TinyLlama 的各个维度（第 III-A 节）；dim=2048 分成 8 组，hidden_dim=5632 分成 22 组（第 III-B 节）。
  - scale 用 FP32 存（Fig. 3：`ws hls::vector<FP32, n/GS>`、`xs hls::vector<FP32, n/GS>`）。
  - 量化范围：token embedding、Wq/Wk/Wv/Wo、W1/W2/W3、classifier 全部量化（Table I「Quantized: Yes」，第 III-A 节）；三个 RMSNorm 权重不量化（Table I）。
  - 校准集：论文未说明。max(|r|) 有没有做裁剪：论文未说明。
  - 〔仓库〕实现与 Eq. 1 有出入：scale = max|x|/127、`torch.round`，范围 [-127,127]，全零组单独写 0（export/export.py 第 52–68 行；host/run.cpp 第 212–280 行）。🟡 两种 scale 相差 127.5/127−1 ≈ 0.39%。照论文公式取 S 时，若 Int() 是四舍五入，max(|r|) 会映射到 127.5，取整后溢出 int8；论文对 Int() 是取整还是截断写得含糊（「rounds or truncates」，第 II-B 节）。
- 剪枝、低秩分解：论文未涉及。
- 压缩后大小：4.4GB → 1.1GB（第 III-A 节）。〔仓库〕checkpoint 文件 1,117,524,416 B，llama2.c v2（Q8_0）格式，RMSNorm 权重以 FP32 存，classifier 与 embedding 不共享（README.md 第 78、99–101 行）。
- 🟡 复算（kv_dim=256、vocab=32003 取自仓库）：每层 INT8 权重 = 2560×2048（QKV）+ 2048×2048（Wo）+ 2×5632×2048（W1,W3）+ 2048×5632（W2）= 44,040,192 B；×22 层 = 968,884,224 B；加 embedding 与 classifier 各 32003×2048 = 65,542,144 B；合计 1,099,968,512 B ≈ 1.10GB，与论文的 1.1GB 吻合。再加 FP32 scale 1,099,968,512/256×4 = 17,187,008 B 和 RMSNorm 权重 368,640 B，得 1,117,524,160 B，与仓库的文件大小只差 256 B。
- 精度：WikiText-2 PPL 7.05（W32A32）→ 7.09（W8A8, GS=256），论文称「+0.57%」（Table V，第 V-B2 节）。量化误差 Error=|r̂−r|（Eq. 3）：Max 0.0115、Min 0.0、Mean 0.000265、Std 0.000173（Table IV）；相对误差均值 3.30%、标准差 11.57%（第 V-B1 节）。

## 4 内存层级与卸载

论文原话只给出四条：量化后的模型存在 off-chip DDR，经 off-chip memory interface 送到 FPGA（第 I 节）；带 KV cache 的 transformer controller 跑在 PS 上（第 III-B 节）；每层权重逐个载入 buffer，buffer 只要 111.5 MB，而一次性载入全部需要 1.1 GB（第 III-B 节）；「After finishing a GQMV operation, the next layer's corresponding weights are loaded asynchronously during the kernel execution」，且第 0 层权重在程序启动时载入（第 III-B 节）。
- 🟡 论文对「预取的是哪个矩阵」说法不一：第 III-B 节写的是下一层对应的权重，第 I 节却写「asynchronous FPGA computation during weight transfer within each layer」。〔仓库〕两种都做了：QKV kernel 运行时拷同层的 Wo，Wo kernel 运行时拷 W3，W1+W3 kernel 运行时拷 W2 和下一层的 QKV，W2 kernel 运行时拷下一层的 W1/W3，classifier kernel 运行时拷第 0 层（host/run.cpp 第 564–796 行）。

| 数据 | 放在哪 | 字节 | 出处/性质 |
|---|---|---|---|
| 权重（INT8）+ scale（FP32） | 论文：常驻 off-chip DDR（第 I 节），kernel 从 off-chip DDR 读 wq 与 ws（Fig. 3）。〔仓库〕checkpoint 放 SD 卡启动分区，mmap 进 PS 内存；每类矩阵一个 XRT buffer object，每个 token 每层用 `std::memcpy` 从 mmap 区拷进 BO 的 host 映射，再 `bo.sync` 到设备，与 kernel 重叠 | 全模型 1.1GB；buffer 111.5MB | 第 I、III-B 节；Fig. 2、Fig. 3；仓库 README.md 第 133–134 行、host/run.cpp 第 391–396、564–796、1187–1222 行 |
| buffer 落在哪块 DDR | 论文未说明。〔仓库〕BO 没有显式指定 bank（`xrt::bo(device, size, krnl.group_id(n))`），在 PS DDR4 还是 PL DDR4 从代码看不出来；README 说让 22 层全部常驻需要板上 CMA ≥ 约 1.1 GB | — | 仓库 host/run.cpp 第 1187–1222 行、README.md 第 163 行 |
| 嵌入表 W_embeddings | 已量化（Table I）；查表在 host 代码里做（Algorithm 2 第 1 行）；是否进 buffer 论文未说明。〔仓库〕读入后反量化成 PS 上的 FP32 表，不经过 FPGA | 🟡 32003×2048×4 = 262,168,576 B | Table I；仓库 host/run.cpp 第 342–344 行 |
| lm_head（W_classifier） | 已量化，由 kernel1 算 logits（Algorithm 2 第 17 行）。〔仓库〕BO 只在启动时同步一次 | 🟡 65,542,144 B + scale 1,024,096 B | Algorithm 2；仓库 host/run.cpp 第 763–764、1220–1222 行 |
| KV cache | PS（第 III-B 节）；精度与大小论文未说明。〔仓库〕FP32，按 n_layers×seq_len×kv_dim 分配 | 🟡 seq_len=256 时 K、V 各 22×256×256×4 = 5,767,168 B | 仓库 host/run.cpp 第 173–174 行 |
| 激活 xq（INT8→INT16）与 xs | PS 量化后传给 PL；PL 侧缓存在 BRAM，供后续各行复用（论文的说法，第 IV-B 节）。〔仓库〕数组名 `x_stream16_arr`，README 说提时钟要先把它用 `BIND_STORAGE` 绑到 BRAM | 🟡 dim=2048 时 2048×2 + 8×4 = 4,128 B | 第 IV-B 节；仓库 kernels/matmul1.cpp 第 163–169 行、README.md 第 161 行 |
| 输出 out | FP32，每个标量 sum 写回 off-chip DDR | 🟡 最大一次是 logits：32003×4 = 128,012 B | 第 IV-D 节 |
| RMSNorm 权重 | 不量化；在 PS 上用（Algorithm 2 第 3/11/16 行） | 🟡 (22×2+1)×2048×4 = 368,640 B | Table I |
| Flash / SD 卡 | 论文未涉及（模型怎么进 DDR 没写）。〔仓库〕SD 卡启动分区 | 1,117,524,416 B | 仓库 README.md 第 133–134 行 |

- 🟡 buffer 111.5 MB 的构成：一层权重 44,040,192 B + 该层 scale 688,128 B + classifier 65,542,144 B + 其 scale 1,024,096 B = 111,294,560 B = 111.29 MB，与论文相差 0.18%。〔仓库〕五个权重 BO 连 scale 按 host/run.cpp 第 1187–1222 行的尺寸相加是 111,294,776 B，与这个算式一致。
- 🟡 每生成一个 token 的搬运量（论文未说明，按第 III-B 节的文字推算；每层 4 次 GEMV 对应 4 次权重搬运，Fig. 2 的窗口多画了下一层开头的 kernel1，所以同步行里有 5 段 memcpy）：
  - memcpy 进 buffer：22×(44,040,192+688,128) = 984,023,040 B ≈ 0.98 GB。classifier 不逐 token 重拷（〔仓库〕host/run.cpp 第 763–764 行）。
  - kernel 从 DDR 读：984,023,040 + 65,542,144 + 1,024,096 = 1,050,589,280 B ≈ 1.05 GB。
  - 合计每 token 约 2.03 GB 在 DDR 上走一遍，其中至少 1.05 GB 要过 PS↔PL 接口。按 1.478 tok/s（每 token 676.6 ms）折合 DDR 总流量 3.0 GB/s，按 1.328 tok/s（753.0 ms）折合 2.7 GB/s。
  - 其中 kernel 的权重读是 1.05/0.6766～0.7530 = 1.40～1.55 GB/s，相当于单口上限 3.28 GB/s 的 43～47%，或 2.4 GB/s 的 58～65%。
- 〔仓库〕每 token 时间模型（README 自述是估算，未上板实测）：CPU ≈ 237 ms，kernels ≈ 440 ms，weight copy ≈ 391 ms，拷贝与 kernel 重叠（README.md 第 155–157 行）。🟡 交叉验证：237+440 = 677 ms，对应 Table VI 的 1.478 tok/s（676.6 ms）；237+440+391 = 1068 ms，对应无调度的 0.936 tok/s（1068.4 ms）。

## 5 数据通路与 PS/PL 分工

交给 FPGA 的是 Fig. 1 里的蓝色模块：Query/Key/Value、Feed Forward Network、Linear Layer（第 II-C 节「as indicated by the blue modules in Fig. 1」）。RMSNorm 与注意力不在内。

| 算子 | 谁做 | 出处 |
|---|---|---|
| QKV 投影（Wq+Wk+Wv 拼成一个矩阵，行数 dim+kv_dim+kv_dim） | PL，kernel1 | Algorithm 2 第 4 行；第 III-B 节 |
| 注意力输出投影 Wo | PL，kernel1 | Algorithm 2 第 9 行 |
| FFN 上投影（W1+W3 拼接） | PL，kernel1 | Algorithm 2 第 12 行 |
| FFN 下投影 W2（列数 hidden_dim=5632，22 组） | PL，kernel2 | Algorithm 2 第 14 行 |
| lm_head / classifier | PL，kernel1 | Algorithm 2 第 17 行 |
| token embedding 查表、RMSNorm、残差相加、SwiGLU | PS（A53） | Algorithm 2 第 1、3、10、11、13、15、16 行 |
| RoPE、多头注意力、softmax、KV cache | PS。理由是 FPGA 上做 softmax 复杂，且注意力占比很小；用 OpenMP 并行 | 第 III-B 节；Algorithm 2 第 5–7 行 |
| 采样 | 🟡 推断在 PS：论文只说用 greedy 采样，host 代码的输出是 logits，没有一句话说采样在哪执行。〔仓库〕采样在 host 端（`sample_argmax`） | 第 II-A 节；第 V-C 节；Algorithm 2 输出；仓库 host/run.cpp 第 1135–1140 行 |

- 列数与行数：GQMV 的列数 n 是收缩维，行数 m 是输出维（Algorithm 1：offset=i×n）。两个 kernel 按列数划分：列数 dim=2048（8 组）用 kernel1，列数 hidden_dim=5632（22 组）用 kernel2（第 III-B 节）。🟡 kernel 调用的第三个参数是行数，运行时可变：2560、2048、11264、2048、vocab_size（Algorithm 2 第 4、9、12、14、17 行）；列数与组数是每个 kernel 的编译期常量。
- 权重打包：每个矩阵按行展平成 INT8 数组 wq，scale 顺序存成 FP32 数组 ws（Algorithm 1）。共享同一输入向量的矩阵拼在一起，以减少 kernel 启动次数（第 III-B 节；Algorithm 2 第 4、12 行）。
- 权重流入：DDR → memcpy 进 buffer → kernel 从 off-chip DDR 读 wq 与 ws 两路流（Fig. 2、Fig. 3）。Fig. 2 的同步版是 kernel 与 memcpy 串行；异步版是「kernel 执行中 ∥ memcpy」。
- kernel 结构（第 IV 节，Fig. 3，Algorithm 3），三段之间用 `#pragma HLS DATAFLOW` 做任务级流水：
  1. Pre-process：读 x，INT8→INT16，xq 与 xs 缓存进 BRAM；读 wq（INT8）转 INT16，按 GS=256 打包成 `hls::vector<INT16, GS>` 送 w_stream，ws 打包成 `hls::vector<FP32, n/GS>` 送 ws_stream。
  2. Dot-product：同一组的 wq 向量与缓存的 xq 向量逐元素相乘，再经深度 8 的加法树（log2 256）求和，首层先 INT16→INT32 防溢出；每行得到 n/GS 个 INT32 group_sum。
  3. Accumulate：float_scale = xs⊙ws（FP32），group_sum 由 INT32 转 FP32 后与 float_scale 做点积，得到一个 FP32 标量写入 DDR 的 out[i]。
- 〔仓库〕实现细节：
  - dataflow 里有 5 个进程：`read_w`、`castw`、`read_scale`、`mul`、`acc2`，对应论文的三段。`read_w` 以 II=1 的流水每拍读一个 256×INT8 的向量（2048 bit）。`mul` 做 256 宽 SIMD 乘法；加法树是 `sum1`…`sum7` 七级数组再加最后一次相加，共 8 层，第 1 层转 INT32，与论文的 depth 8 吻合。xs 放在 scale 数组下标 0，其后每行 n/GS 个 ws（kernels/matmul1.cpp 第 18–30、52–62、64–128 行）。`matmul2`（22 组）改成逐个读 FP32 scale（kernels/matmul2.cpp）。
  - 每个 kernel 有 3 个 `m_axi` bundle：`aximm1`（xout 与 x）、`aximm2`（w）、`aximm3`（scale）（kernels/matmul1.cpp 第 154–157 行）。
  - 150 MHz 下的关键路径是激活缓存数组 `x_stream16_arr` 的写使能，几乎全是布线延迟；提速要先把它用 `BIND_STORAGE` 绑到 BRAM（README.md 第 161 行）。
- 位宽路径：INT8→INT16→INT32→FP32 逐级加宽（第 IV-D 节）。
- 并行度：论文只说「transfers 16 8-bit values per cycle」（第 V-B 节）；展开因子、initiation interval、PE 数、乘法落在 DSP 还是 LUT，论文都未说明。〔仓库〕瞬时并行度是 256 路乘法。🟡 口宽只有 128 bit 时，凑满一个 2048-bit 向量至少要 16 拍，持续吞吐是每拍 16 个 INT8，与论文的说法一致。
- DSP 链 / PE 阵列：论文未涉及（既没有 DSP chain，也没有二维阵列的描述）。
- AXI：论文只给出 HP 口、128 bits；〔仓库〕所有端口共用 HP0。

## 6 性能实测

测试条件：ZCU102；batch=1（第 II-A 节）；greedy 采样；「omit the EOS token」（原话，没解释含义）；在 SQuAD 的一个子集上回答问题，把 step size 取 64/128/256 统计 tok/s；基线是同一个量化后的 TinyLlama（同样的 W8A8）只跑在 ZCU102 PS 上；功耗在 step=256 下用 ZCU102 system controller user interface（SCUI）读取（除 batch=1 外见第 V-A、V-C 节）。
- 〔仓库〕计时口径：公开代码里没有 SQuAD 评测脚本，论文的测量过程无法从仓库确认。就 run.cpp 而言，tok/s = (pos−1)/(end−start)，计时从第二次迭代开始，steps 是总位置数（含 prompt token），prompt 逐个 token 走 forward（host/run.cpp 第 1271–1309 行）。

Table VI（原文数值）：

| Method | GOPS | tok/s step=64 | tok/s step=128 | tok/s step=256 | Efficiency (tok/s/W) |
|---|---|---|---|---|---|
| ZCU102 PS | 0.201 | 0.0935 | 0.0933 | 0.0928 | 0.0480 |
| LlamaF (no scheduling) | 4.696 | 0.936 | 0.915 | 0.853 | 0.207 |
| LlamaF | 4.696 | 1.478 | 1.424 | 1.328 | 0.291 |
| 倍数（论文给出） | 23.4x | 15.8x | 15.3x | 14.3x | 6.1x |

- decode 吞吐：1.328～1.478 tok/s（Table VI）。step 越大越慢，论文归因于注意力计算量随位置增长（第 V-C 节）。
- prefill 吞吐：论文未涉及（没有单独报告；prompt 长度、tok/s 是否含 prompt 处理时间也没写）。
- 实测带宽与带宽利用率：论文未涉及。🟡 按第 4 节的估算，权重读是 1.40～1.55 GB/s，为单口上限的 43～47%（论文时钟）或 58～65%（〔仓库〕时钟）。
- GOPS 口径：因为 GQMV 既有整数又有浮点运算，论文取「logits computation 的平均运行时间」折算 GOPS（第 V-C 节），这是 kernel 级指标，不是整机吞吐。一个 MAC 算几个 op：论文未说明。
- 异步调度收益：比「只用硬件加速器、不做调度」高 55.6～57.9%（第 V-C 节）。🟡 复算：1.478/0.936=1.579，1.424/0.915=1.556，1.328/0.853=1.557。
- 功耗：瓦数论文没有直接给。🟡 反推：LlamaF 1.328/0.291≈4.56 W；PS 基线 0.0928/0.0480≈1.93 W；无调度 0.853/0.207≈4.12 W。
- 🟡 单 token 时间：PS 基线 10.70～10.78 s；LlamaF 676.6 ms（step=64）～753.0 ms（step=256）。
- 🟡 时间构成（用〔仓库〕的时间模型）：异步方案每 token 677 ms 里，PS 侧不与 kernel 重叠的部分约 237 ms，占 35%；kernel 440 ms，对 1.05 GB 的权重读即 2.39 GB/s，已到 150 MHz 单口上限的 99%；拷贝 391 ms，约是 kernel 的 0.89 倍。
- 软件基线的算子耗时占比（Table II，TinyLlama 只跑在 PS 上，OpenMP 用满 4 个 A53 核，第 II-C 节）：Matrix Computation 98.98%/98.53%/97.64%，Multi-head Attention 0.47%/0.92%/1.82%，SwiGLU 0.13%，RoPE 0.07%，RMSNorm 0.06%/0.06%/0.05%（pos=63/127/255）。
- 与 FlightLLM、FQ-BERT 等其他 FPGA 工作的定量对比：论文未涉及（第 II-D 节只有文字讨论）。
- 重复测试次数、方差：论文未说明。
- 未来工作：用近似 softmax 把多头注意力也搬到 FPGA（第 V-C 节、第 VI 节）。

## 7 可迁移技术清单

目标平台按任务说明：XCZU9EG，4GB PS DDR4 + 512MB PL DDR，2520 个 DSP48E2，4 个 128-bit AXI HP 口。Qwen3-8B 的形状取自 HuggingFace `Qwen/Qwen3-8B` 的 config.json（36 层，hidden 4096，intermediate 12288，32 个 Q 头 / 8 个 KV 头，head_dim 128，vocab 151936，embedding 与 lm_head 不共享），不是论文内容，本项目文档里也没有记录。

🟡 先算体量：Qwen3-8B 每层 = 2×4096×4096（Q,O）+ 2×1024×4096（K,V）+ 3×12288×4096（gate,up,down）= 192,937,984；×36 层 = 6,945,767,424；加 embedding 与 lm_head 各 151936×4096 = 622,329,856；合计 8,190,427,136 ≈ 8.19B。INT8 权重 8.19 GB，加 FP32 scale（GS=256）8.19/64 = 0.13 GB，约 8.32 GB。本项目调研总纲的资源预算已写明「Q4 下参数量 ≤ ~4B，≥7B 全排除」（`docs/survey-2026.md` §2.1，第 75 行）。

1. **W8A8 分组量化 + 激活运行时量化，权重留在 DDR 逐 token 流式读**
   - 做法：GS=256 对称 INT8，scale 用 FP32，只量化大矩阵，norm 不量化。
   - 收益：模型 4.4GB→1.1GB，PPL 7.05→7.09（第 III-A 节，Table V）。
   - 可行性：🟡 W8A8 直接照搬不可行，8.32 GB 放不进 4 GB + 512 MB 的 DDR。INT4 权重是 8.19/2 ≈ 4.10 GB，scale 不随位宽减半，再加 0.13 GB 是 4.22 GB，而板上 MemTotal 约 3.9GB（`docs/survey-2026.md` 第 75 行），同样放不下。前提是先把权重压到 DDR 容量以内：更低比特、压缩 lm_head、剪枝，或把部分权重放到 SD/SSD 分层加载。这些做法本文没有实现，无可借鉴之处。
   - 实现提醒：论文的 S=2max(|r|)/255.0 在四舍五入下会溢出（见第 3 节），照搬时应像〔仓库〕那样用 max|x|/127。
2. **只卸载 GEMV，注意力/softmax/RoPE/RMSNorm/采样留在 A53**
   - 收益：PS 上矩阵计算占 97.64～98.98%（Table II），只加速这一项就拿到整机 14.3～15.8x（Table VI）。
   - 可行性：思路成立，HLS kernel 不必处理 attention，工程量最小。
   - 前提：🟡 留在 A53 上的不只是注意力。按〔仓库〕的时间模型，PS 侧每 token 串行约 237 ms，占异步方案的 35%；PL 侧 kernel 与拷贝都降到 0 时，整机上限是 1/0.237 ≈ 4.2 tok/s。Qwen3-8B 的 PS 侧工作更重，须先在 A53 上量出这部分时间，再决定卸载范围。
3. **任务级调度：权重搬运与当前 kernel 执行重叠**
   - 收益：0.936→1.478、0.853→1.328 tok/s，+55.6～57.9%（Table VI，第 V-C 节，Fig. 2）。
   - 可行性：调度思路可以直接搬。〔仓库〕的做法是 kernel 异步启动，host 在等待之前把后面的矩阵 memcpy 进 BO 并 sync（host/run.cpp 第 564–796 行）。
   - 前提：🟡 这种做法让权重每 token 在 DDR 上走两遍（memcpy 一遍、kernel 读一遍，见第 4 节），拷贝耗时约是 kernel 的 0.89 倍，kernel 一提速拷贝就会露出来：按同一时间模型，kernel 降到 0 后每 token 仍是 237+391 = 628 ms，约 1.59 tok/s。〔仓库〕给的消除办法是让全部 22 层常驻 device buffer（约 1 GB，README.md 第 163 行），这对 Qwen3-8B 做不到。可行方向是去掉中转 buffer，让 PL 直接读权重，并在层间预取。
4. **同输入的矩阵拼接、按列数分 kernel**
   - 收益：论文未量化（只说是为了减少 kernel launch overhead，第 III-B 节）。
   - 可行性：直接可用。🟡 Qwen3-8B 的收缩维只有 4096 和 12288 两种：列数 4096（16 组）的 kernel1 型覆盖 QKV（拼接后 6144 行）、O（4096 行）、gate+up（24576 行）、lm_head（151936 行）；列数 12288（48 组）的 kernel2 型覆盖 down 投影（4096 行）。行数是运行时参数，所以两个 kernel 就够。激活缓存随之变为 4096×2+16×4 ≈ 8.3 KB 和 12288×2+48×4 ≈ 24.8 KB，仍然很小。
5. **三段 DATAFLOW 的 GQMV kernel（INT 组内点积 + FP32 组间加权）**
   - 收益：GQMV 4.696 GOPS，对 PS 的 0.201 GOPS 为 23.4x（Table VI）；资源 LUT 59.72%、DSP 20.95%（Table III）。
   - 可行性：结构可以照着写 HLS，〔仓库〕里有可读的实现。资源画像要留意：LUT 已用近六成，DSP 只用两成，且 Table III 可能含 profiling monitor。
   - 前提：🟡 这套 kernel 的瓶颈在取数，不在乘法器数量。256 路乘法是瞬时并行度，持续速率受单个 128-bit 口限制。按〔仓库〕的 150 MHz，单口上限是 16 B×150 MHz = 2.4 GB/s：Qwen3-8B 即使用 INT4（4.22 GB/token），也要 4.22/2.4 ≈ 1.76 s/token，约 0.57 tok/s（按论文的 205 MHz、3.28 GB/s 算是 0.78 tok/s）；按论文的端到端字节速率线性外推则只有 1.328～1.478×(1.05/4.22) ≈ 0.33～0.37 tok/s。要提速必须把取数加宽到多个 HP 口，〔仓库〕把「拆成 4 个 m_axi 接 HP0–HP3」列为未做的改进，与本项目 M1 GEMV 的双 HP 口工作（`docs/survey-2026.md` 第 76 行；csynth 口径 7.95 GB/s，板上实测为零）正好接上。论文的可借鉴点在系统层分工与调度，不在取数宽度。
6. **激活 x 缓存在片上，各行复用**
   - 收益：论文未量化（只说减少后续迭代的读取，第 IV-B 节）。
   - 可行性：做法可用，代价很小（🟡 dim=2048 时约 4 KB；Qwen3-8B 最大 24.8 KB）。前提：〔仓库〕这个数组在 150 MHz 下是关键路径（写使能高扇出），要显式用 `BIND_STORAGE` 绑到 BRAM 才有望提时钟（README.md 第 161 行）。
7. **基线对照与 profile 先行的评估方法**
   - 收益：用同一量化模型的 PS-only 作基线，先 profile 再决定卸载什么（第 II-C 节 Table II，第 V-C 节）。
   - 可行性：方法可搬。前提是对比时把基线的来源和优化程度交代清楚（见第 8 节第 1 条）。

## 8 存疑与未说明

1. **对 `docs/survey-2026.md` 第 10 节那句话的核实**（原文第 251 行：「同板 CPU 基线 0.093 tok/s（自写 W8A8 naive 栈，非 llama.cpp，引用须注明）」；第 211 行的测量纪律里是同一说法）：
   - 「同板」成立，指的是 ZCU102。基线是「the same quantized TinyLlama (using the same W8A8 scheme) running exclusively on the ZCU102 PS (without FPGA acceleration)」（第 V-C 节），Table VI 的行名就是「ZCU102 PS」；profile 用 OpenMP 跑满 4 个 A53 核（第 II-C 节）。
   - 「0.093 tok/s」成立。Table VI 为 0.0935/0.0933/0.0928 tok/s（step=64/128/256），是取三位有效数字的归纳。
   - 「非 llama.cpp」成立：全文没有出现 llama.cpp、ggml 等任何框架名。「自写」不能算论文事实：论文对基线代码的来源只字未提，不能由「没出现框架名」推出「自写」。〔仓库〕写明 host 端改编自 Karpathy 的 llama2.c（runq.c，Q8_0 推理），量化方案、checkpoint 格式、tokenizer、采样、前向都来自该项目；PS 侧的 GEMV 是按行 OpenMP 并行的标量 C 循环，权重按 checkpoint 原样顺序读取（README.md 第 185–191 行；host/run.cpp 第 4–9、471–496 行）。
   - 「naive 栈」论文没有这个说法。从代码看，它没有 NEON intrinsics，也没有为 SIMD 重排权重，就是 llama2.c 的标量循环加 `-O3`（编译器有没有自动向量化，没有核对）。建议改写成「改编自 llama2.c runq.c 的 W8A8（GS=256）实现，按行 OpenMP 四核并行，未做手工优化」。
   - 补充两点。其一，这个数是 TinyLlama-1.1B 的，不是 8B 模型的。其二，🟡 基线跑的是分组量化的 GQMV（Algorithm 1 每组还要乘 FP32 scale），比纯 INT8 GEMV 更慢；14.3～15.8x 是相对这条基线的倍数，引用时宜同时给出绝对值 1.328～1.478 tok/s。
2. buffer 落在哪块 DDR、由谁搬运：论文未说明。〔仓库〕显示是 host 用 `std::memcpy` 加 `bo.sync` 搬的，但 BO 没有显式指定 bank，物理位置仍不能确定。第 4 节的每 token 搬运量是按文字推的，不是论文实测。
3. 「128 bits per second」是笔误；「85 Gbps」怎么算出来、用了几个 HP 口：论文未说明。〔仓库〕的回答是全部端口共用 HP0。
4. 时钟：论文写 205 MHz（第 V-A 节），〔仓库〕写实测 xclbin 跑在 150 MHz（README.md 第 114–116 行）。两者矛盾，本笔记倾向采信 150 MHz，因为仓库写得具体，且有下面 GOPS 的交叉验证；换算两种时钟都给。🟡 GOPS 的 op 口径论文未定义，两种时钟各有一种读法：按 1 MAC=2 ops，logits kernel 耗时 32003×2048×2/4.696e9 = 27.9 ms，读 66.57 MB 即 2.38 GB/s，是 150 MHz 单口上限 2.4 GB/s 的 99%，是 205 MHz 上限 3.28 GB/s 的 73%。所以更可能是「150 MHz 加 2 ops/MAC，logits kernel 已打满单口」。若按 1 MAC=1 op 则是 4.77 GB/s，两种时钟下都超过单口上限，不成立。
5. 「16 8-bit values per cycle」与 256 宽 SIMD 向量相乘、深度 8 加法树如何对应：论文未说明展开因子与 II。〔仓库〕的回答是瞬时 256 路、平均每拍 16 个 INT8（见第 5 节）。资源用量的明细（乘法与加法树各占多少 LUT/DSP）论文和仓库都没有给。
6. Table III 是否含两个 kernel 和平台固定逻辑、URAM 用量：论文未说明。〔仓库〕说论文的 xclbin 带 profiling monitor，Table III 的 LUT 59.72% 很可能含这部分，但出自哪个 build 没有确认。🟡 DSP≈528 接近 2×256=512，可以猜是两个 kernel 各 256 个乘法器，但没有证据，只算待核线索。
7. 第 I 节称 ZCU102 片上存储「5.11MB」。🟡 按 Table III 的 BRAM 912 个、每个 36 Kb 算是 912×36×1024/8 ≈ 4.2 MB（不含 URAM；每块 36 Kb 是本笔记的假设，论文没写块容量），对不上，来源不明。
8. Table II 各列加起来是 99.71%，剩 0.29% 没有列出。Table II profile 的是 FP32 模型还是 W8A8 模型、与 Table VI 的基线是不是同一个程序：论文未说明。
9. 功耗瓦数没给；SCUI 读数覆盖哪些电源轨、是不是整板功耗：论文未说明。🟡 本笔记判断（没有实测）：反推出的 1.93 W / 4.56 W 对 ZCU102 整板来说偏低，疑为片内电源轨读数而非整板墙插功耗；6.1x 能效在引用前应按整板墙插功耗复测。
10. prompt 长度、SQuAD 子集大小、tok/s 是否包含 prompt 处理时间：论文未说明。〔仓库〕的 run.cpp 计时从第二次迭代起、steps 含 prompt token，但论文那套 SQuAD 测量在仓库里没有脚本，不能据此断定论文的口径。
11. KV cache 的精度与大小：论文未说明，〔仓库〕是 FP32。Table II 与 Table VI 的 step 是「总位置数」还是「生成 token 数」：论文未说明。
12. 「PPL 增加 0.57% 在理论精度退化范围内」这个判断没有给出推导（第 V-B2 节）。Table IV 的口径：论文交代了误差是逐值计算的（「calculating the quantization error for each value」，第 V-B1 节），统计量是在全部组上汇总的理论值；没交代的是统计对象是逐值误差还是每组最大误差，以及相对误差 Error/r 在 r→0 时怎么处理。〔仓库〕的导出脚本算的是每组最大误差（export/export.py 第 70–75 行），🟡 据此猜 Table IV 是「每组最大误差在全部组上的 Max/Min/Mean/Std」。
13. 论文与仓库不一致的地方汇总：时钟（205 MHz 对 150 MHz）；量化公式（S=2max(|r|)/255.0、[-128,127] 对 max|x|/127、[-127,127]）；预取对象（第 III-B 节「next layer's corresponding weights」对代码里同层与下一层都拷）。
14. 与核对员意见的三处分歧（都不影响结论）：其一，核对员说 kernel 再快整机上限也只有约 4.2 tok/s，本笔记认为那是 kernel 与拷贝都消掉后的数，只压 kernel 的话拷贝不再被遮住，是 1.59 tok/s。其二，核对员写加法树是「7 级」，代码里是七级数组加最后一次相加，共 8 层，与论文的 depth 8 一致。其三，核对员给的 INT4 scale 是 128,006,672 B，按 8,190,427,136/256×4 应为 127,975,424 B。
15. IEEE 正式版没有读到，不能确认它与 arXiv v1 完全一致。
