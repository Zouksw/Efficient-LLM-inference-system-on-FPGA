# 候选方案 A：CPU-FPGA 协同处理——llama.cpp 运行时做主干，PL 只接 GEMV（Qwen3-8B @ ZCU102）

> 日期：2026-11-25 · 版本：v1（候选稿，供总架构师与另两个流派比较）· 流派：CPU-FPGA 协同处理
> **当前状态一句话**：内存账在 `budget` 口径下闭合，但 PS DDR 余量只有 43.8 MiB；decode 预期约 4.1 tok/s（🟡，按 80% 带宽利用率）；主机侧可行性探针跑过一部分，**板上数字全部缺失、权重质量未测、aarch64 交叉编译器未装、`write_bitstream` 尚无一次成功记录**。
> **分工范围**：只覆盖「PS 上的 llama.cpp 做运行时主干、PL 只接管 `GGML_OP_MUL_MAT`」这一条路线。全 PL 数据流、嵌入表卸载到 SD、bare-metal、自写 decode 循环不在本方案内。
> **撰写依据**：五篇论文精读笔记与一篇补充笔记（`docs/archive/qwen3-8b/papers/`）、勘察报告、工具链探针报告、`build/qwen3-8b/budget.json`（复核状态：已核实）、`tools/qwen3_8b_facts.json`、llama.cpp `f5027fb` 源码树，以及本会话实跑的主机侧探针（附录 A）。
> **与既有文档的关系**：只引用，不重复定义字节数与 md5（以 `chipdoctor/models/MANIFEST.md`、`BUILD-INFO.md` 为准）。本方案登记为并行研究线，不改 Qwen 家族测试矩阵（勘察 §6-2）。它与仓库既有结论有三处冲突，写在 §7 的 CP-R10，需要总架构师裁决。
> **别名**：`勘察`＝`docs/archive/qwen3-8b/surveys/repo-survey.md`；`探针`＝`docs/archive/qwen3-8b/surveys/toolchain-probe.md`；`budget`＝`build/qwen3-8b/budget.json`；`facts`＝`tools/qwen3_8b_facts.json`；`llamaf`、`embda`、`qwen2.5`、`meadow`、`hummingbird`、`date25`＝`docs/archive/qwen3-8b/papers/` 下的 `llamaf.md`、`embda.md`、`on-device-qwen2.5.md`、`meadow.md`、`hummingbird.md`、`supp-date25-llama2-7b-kv260.md`；`llama.cpp` 源码路径均相对 `chipdoctor/deploy/src/llama.cpp/`（HEAD `f5027fb`）。
> **标注**：🟢＝本会话实跑命令所得；📖＝引自仓库文件或论文笔记（附 `path:line` 或小节号，本次未复验）；🟡＝本方案的估算或推断，附算式。编号统一加前缀 `CP-`（里程碑 CP-M、上板步骤 CP-B、风险 CP-R、裁决点 CP-J），不复用既有 R、G、P、H、T 号。

---

## 0. 结论速览

| 问题 | 回答 |
|---|---|
| 怎么做 | PS 上跑 llama.cpp `f5027fb` 做主干。新增一个 ggml 后端（照 BLAS 的 ACCEL 模式），只把权重为 Q2_K / Q3_K / Q4_K / Q6_K 的 `GGML_OP_MUL_MAT` 交给 PL。PL 的 GEMV 核直接按 GGUF 量化块的原布局读 PS DDR，不重打包、不搬第二份权重。其余算子全部留在 PS。 |
| 内存账 | 原厂 `unsloth/Qwen3-8B-Q2_K.gguf`（3,281,733,440 B）整体驻留 PS DDR，PL DDR 不用。闭合，余量 45,922,496 B（43.8 MiB）。 |
| decode | 每 token 读 3,071,575,360 B 权重。带宽 17.06 GB/s × 55% / 80% / 94%，再减去 PS 串行段，得 2.65–4.73 tok/s；中心估计 4.1 tok/s（80%、ctx≈256）。 |
| prefill | 第一版留在 A53：🟡 0.5–0.8 tok/s，64 token 约 1–2 分钟，256 token 约 4–8 分钟。这是本流派最硬的短板。 |
| 前提成立吗 | 「8B 装得下」成立，但板上只能放下约 3.25 bit/权重的档，且账面余量极薄。「这个位宽的质量可用」没有任何实测，是头号风险。 |
| 现在能做什么 | 主机侧：GEMV 核的 C 仿真与综合、后端软件的主机仿真对拍、权重质量测量、BD 与比特流。做不了：一切板上数字（板卡不通，探针 §9）。 |
| 要先解决的前提 | ① aarch64 交叉工具链：包在 Arch `extra` 仓库里，一条 `pacman` 可装，需 sudo，未装。② `llama-cli` / `llama-server` 目前编不出来（内嵌 Web UI 资源步骤失败）。③ PL 直读 PS DDR 需要物理连续或地址翻译，方案未定，要上板裁决。 |

**给总架构师的三句话**

1. 这条路线上限和全 PL 流派相同：decode 都卡在同一条 PS DDR 带宽上。差别只在带宽利用率（本方案第一版按 80% 估，纯 PL 流派可冲 94%）和 PS 串行段（🟡 每 token 20–50 ms）。
2. 它的代价最小：权重不重排、不搬第二份；BD 只加 4 个 HP 口和 1 个 PS 主口；不改设备树、不写内核驱动；llama.cpp 既有源码一行不动，只新增一个后端目录和一个 CMake 开关。
3. 它的短板也最明确：prefill 慢到不可交互；留 PS 的算子只能串行，Lembda 讲的「算子级并行」在 llama.cpp 调度器下拿不到；质量门完全未测。

---

## 1. 路线概述与依据

### 1.1 设计立场

- **运行时主干在 PS**：分词、图构建、调度、KV cache、RMSNorm、q/k norm、RoPE、注意力、softmax、SiLU、残差、采样、HTTP 服务，全部是 llama.cpp 原有代码。
- **只交出最耗时的算子**：decode 时耗时集中在矩阵×向量的权重读取上（LlamaF 的 PS 分解：矩阵计算占 97.64%–98.98%，`llamaf` §6 Table II；On-Device Qwen2.5 的 PS 分解：MAC 占 91.6%，`qwen2.5` §6 Table I）。本方案只把 `GGML_OP_MUL_MAT` 交给 PL。
- **权重留在原地**：PL 直接读 PS DDR 里 GGUF 张量的字节。同一份权重同时服务 PL（decode）和 CPU 内核（prefill 与回退），不需要第二份拷贝。
- **复用**：GEMV 核由 M1 v4 演进（§4.3）；量化器、词表、服务端、评测工具直接用 llama.cpp；寄存器访问沿用 `chipdoctor/tools/regio.py`；BD 沿用 `scripts/create_bd_llm_top.tcl` 的底座另起脚本。

### 1.2 一个 token 的数据流

```
PS：RMSNorm → 激活量化成 Q8_K 行 → 写入 PL 的片上缓冲 → 下发描述符
PL：4 个 HP 口读权重流 → 拆位 → 组内整数点积 → ×组 scale → ×块 fp 因子 → 行结果写入片上缓冲
PS：读回结果 → RoPE / 注意力 / softmax → 下一个投影 …… → lm_head（PL）→ 采样
```

每层 7 个 `MUL_MAT`（q、k、v、o、gate、up、down），全模型 253 个（7×36＋lm_head）。依赖链上 PS 算子与 PL 算子**串行**执行（§4.7、§7 CP-R8）。

### 1.3 从五篇论文各取什么

| 来源（笔记与小节） | 论文里的做法 | 本方案怎么用 | 不照搬的部分与理由 |
|---|---|---|---|
| `llamaf` §5（第 III-B 节、Algorithm 2）、§7-2 | PL 只做 QKV / O / FFN 上投影 / FFN 下投影 / lm_head 的 GQMV；embedding 查表、RMSNorm、残差、SwiGLU、RoPE、多头注意力、softmax、KV cache、采样留在 A53 | 算子归属照此（§4.1）。区别是主干用 llama.cpp，不是自写循环 | 位宽方案（W8A8、GS=256）不搬：8.32 GB 放不进 DDR（§7-1 可行性） |
| `llamaf` §7-4 | 同输入的矩阵拼接、按列数分 kernel；行数是运行时参数 | Qwen3-8B 的收缩维只有 4096 和 12288 两种，GEMV 核做两个编译期实例，行数运行时给；q、k、v 三个 `MUL_MAT` 一次入队、一次同步 | — |
| `llamaf` §7-5、§5（第 IV 节、Fig. 3） | 三段 dataflow：读权重 → 整数组内点积 → FP32 组间加权；INT8→INT16→INT32→FP32 逐级加宽 | v5 核的结构模板（§4.3）：整数一直到块末，每 256 个权重只做 1–2 次浮点乘 | — |
| `llamaf` §7-3（第 V-C 节、Fig. 2） | 权重搬运与当前 kernel 重叠，+55.6%–57.9% | **不搬**。LlamaF 把权重 `memcpy` 进 device buffer，每 token 在 DDR 上走两遍（`llamaf` §4：约 2.03 GB）。本方案 PL 直读，只走一遍 | — |
| `llamaf` §7-2 前提、§6 | PS 侧每 token 串行约 237 ms，占 35% | 当作教训：把 PS 串行时间 `T_PS` 单列建模（§5.1），并列为上板必测项 | — |
| `llamaf` §5〔仓库〕 | 所有端口共用 HP0，150 MHz 下 2.4 GB/s 已打满 | v5 核一开始就用 4 个 HP 口 | — |
| `embda` §5、§7-1 | PL 承担不了的算子留在 PS（摘要） | 分工框架的来源 | — |
| `embda` §7-5 | 编排 PL/PS 操作，利用算子级并行 | **不承诺**。llama.cpp 调度器按 split 逐个提交（`ggml/src/ggml-backend.cpp:1865-1901`），依赖链上的 PS 算子与 PL 算子不能重叠。能做的只有同一个 split 里的多个 `MUL_MAT` 一次入队 | 全文未读到（付费墙），poster 轨 6 页，机制不明（`embda` §1、§8） |
| `embda` §7-3、§7-4 | 注意力稀疏、多项式拟合近似非线性 | **不采用**。只有摘要级证据，模型是 0.5B；笔记自己也判断对带宽受限的 decode 帮助有限（§7-3） | — |
| `qwen2.5` §7-6 | 先做 PS 延迟分解，再决定加速对象 | CP-B1 的第一步就是纯 PS 基线和逐算子分解 | — |
| `qwen2.5` §7-4 | PS/PL 混合执行：MAC 进 PL，非线性留 PS | 同本方案分工 | 加速后没有延迟分解，「非线性留 CPU」的比例不能照搬（§7-4 可行性） |
| `qwen2.5` §7-3 | 4 条独立 128-bit AXI 通道 | 对应 4 个 HP 口 | — |
| `qwen2.5` §7-2、§7-5 | AWQ_MACRO 打包；全 FP32 的 PE（LUT 占 82%） | **不搬**。本方案读原布局，天然没有零填充；乘法用整数 | — |
| `qwen2.5` §6、§8-1 | 5.1 tok/s | 只作口径警示：那是协同仿真口径，不是上板实测 | — |
| `hummingbird` §7-1（第 IV-B 节、Fig. 9、Table II） | 列对齐的多口访存：4 个口落在同一 row 的不同 column 段，利用率 84% → 93%–95% | CP-B2 板上带宽扫描的设计依据。v5 核把分块大小、对齐、口间交织做成寄存器参数，扫描不用重出比特流 | BTT 甜点必须在 ZCU102 上重扫；DDR4 的 row/column 几何与 KV260 的 LPDDR4 不同 |
| `hummingbird` §7-2（第 IV-D 节） | 嵌入表留在 SD 卡，直写 PL | **不做**。需要改 SD 驱动寻址或 PL 直通路径；llama.cpp 的 mmap 按需调页能得到近似效果（§2.5） | — |
| `hummingbird` §7-7 | 带宽口径预估：带宽 × 利用率 ÷ 每 token 字节 | 性能模型同此口径（§5） | — |
| `meadow` §7-1（Fig. 9） | decode 的优化重心在权重取数，不在注意力 | 性能模型只算权重流，注意力单列为 `T_PS` | — |
| `meadow` §7-2、§7-3 | weight packing（chunk 去重） | **不做**。要先在 Qwen3-8B 量化权重上实测重复率；且会破坏「PL 读原布局」 | — |
| `date25` §7-8、§7-10（补充笔记，不在五篇之内） | PS 只发 token index；利用率＝实测 tok/s ÷（带宽 ÷ 每 token 权重字节） | 利用率口径照搬，作为 CP-B3 的验收指标 | bare-metal 不采用：本方案的主干就是 Linux 上的 llama.cpp；「PS 只发 token index」只作参考，不做实现 |

### 1.4 复用的仓库资产

| 资产 | 用法 |
|---|---|
| M1 GEMV v4（`hls/gemv/`） | 演进为 v5（§4.3）。原目录不动，新核另开 `hls/gemv_k/`（勘察 §6-5） |
| llama.cpp 源码树 `f5027fb` 与 `BUILD-INFO.md` 的构建旗标 | 主干；新增后端用同一棵树编译 |
| 现成静态四件（`chipdoctor/deploy/out/aarch64-master/`） | CP-B1 的纯 PS 基线，不需要重编 |
| BD 底座 `scripts/create_bd_llm_top.tcl` | 另起 `scripts/create_bd_llm_k.tcl`，不改原脚本（现役 BOOT.BIN 的复现依赖它） |
| `chipdoctor/tools/regio.py` 的 `DevMemBackend`（`:25-71`） | 控制寄存器读写 |
| 启动三件与 `~/zcu102/plnx/zcu102_llm/images/linux/` 下的 fsbl、pmufw、bl31、u-boot、system.dtb | 重出 BOOT.BIN 时不经 PetaLinux，用 Windows 侧 `bootgen`（§6 CP-M5） |

---

## 2. 内存账

口径与 `budget` 一致：1 MB＝1,048,576 B；MemTotal 3900 MiB；PS 可用＝MemTotal−OS 预留。

### 2.1 主配置 C0：原厂 `unsloth/Qwen3-8B-Q2_K` 整体驻留 PS DDR

| 数据 | 驻留位置 | 字节 | 性质与出处 |
|---|---|---|---|
| OS 预留 | PS DDR | 367,001,600（350 MiB） | 🟡 `budget.estimates`（initramfs 根文件系统、内核与常驻进程；任务给定默认值，未实测） |
| 权重（GGUF 文件） | PS DDR | 3,281,733,440（3129.7 MiB） | 📖 `budget.variants`「unsloth/Qwen3-8B-Q2_K」`bytes`；＝张量 3,275,776,000＋非张量 5,957,440。🟢 镜像页给出的大小相同（附录 A-5） |
| KV cache，q8_0，ctx 1024 | PS DDR | 80,216,064（76.5 MiB） | 🟡 `budget.kvCache.selected`（78,336 B/token × 1024） |
| 运行时开销（compute buffer、激活） | PS DDR | 314,572,800（300 MiB） | 🟡 `budget.estimates`（任务给定默认值，未实测） |
| **余量** | PS DDR | **45,922,496（43.8 MiB）** | `budget.variants`「…Q2_K」`psDdrMarginBytes` |
| **合计** | PS DDR | **4,089,446,400（3900 MiB）** | 五项相加＝MemTotal，闭合 |
| 权重 | PL DDR | 0 / 536,870,912 | 不用，理由见 §2.6 |
| GGUF 文件、二进制 | SD 卡（FAT32，initramfs 系统的唯一持久层） | 同一文件的 3,281,733,440 B | 不是第二份驻留。3.28 GB＜FAT32 单文件 4 GiB 上限 |
| 激活缓存 | PL 片上 | ≤14,016 B | 🟡 K＝12288 的 Q8_K 行：48 块 × 292 B（`ggml/src/ggml-common.h:371-376`） |
| x / y 缓冲环 | PL 片上（BRAM） | 🟡 约 0.5 MB | 目标 BRAM 用量 ≤20%（§4.4） |

### 2.2 权重由什么构成（C0）

由 `facts` 的张量清单与块大小逐张量累加，合计与 `tensorBytes` 对账一致（🟢 附录 A-1）。**原厂名叫 Q2_K 的文件其实是 K-quant 混合**：

| 类型 | 张量 | 参数量 | 字节 | 占张量字节 |
|---|---|---|---|---|
| Q2_K（2.625 bit/权重） | attn_q、attn_k、ffn_gate、ffn_up、token_embd | 5,001,183,232 | 1,641,013,248 | 50.1% |
| Q3_K（3.4375） | attn_output、ffn_down | 2,415,919,104 | 1,038,090,240 | 31.7% |
| Q6_K（6.5625） | output.weight（lm_head） | 622,329,856 | 510,504,960 | 15.6% |
| Q4_K（4.5） | attn_v | 150,994,944 | 84,934,656 | 2.6% |
| F32 | 各 norm 权重 | 308,224 | 1,232,896 | 0.04% |

每 token 读 3,071,575,360 B（`budget.bytesPerToken`），构成：36 层线性层 2,559,836,160＋lm_head 510,504,960＋norm 1,232,896＋嵌入 1 行 1,344。线性层有效位宽（含 scale）＝(2,559,836,160＋510,504,960)×8÷7,568,097,280＝3.246 bit/权重。

### 2.3 余量有多薄

C0 能闭合，当且仅当 OS 预留 ≤394 MiB 且运行时开销 ≤300 MiB。`budget.sensitivity` 给出的四种情形里，C0 只在主口径下成立：

| 改动 | 结果 | 代价 |
|---|---|---|
| OS 预留取仓库估计上限 800 MiB | 放不下 | 最大可放档位退到 `custom/bpw-3.0` |
| 叠加仓库 G1 门（加载后 MemAvailable ≥512 MiB） | 放不下 | 同上 |
| KV 改 F16（144 MiB，比 q8_0 多 67.5 MiB） | 放不下 | — |
| ctx 改 4096（q8_0，306 MiB） | 放不下 | — |

仓库文档对 OS 驻留内存的估计是 300–800 MiB（`docs/archive/zcu102-edge-inference-test-plan-2026.md:293`，引自 `budget.notes`）。**C0 能不能在真板上跑起来，是一个还没测的事实。**

### 2.4 变体与退路梯（按顺序尝试）

| 档 | 做法 | 文件字节 | PS DDR 余量 | 每 token 读 | 性质 |
|---|---|---|---|---|---|
| C0 | 原厂 Q2_K | 3,281,733,440 | 43.8 MiB | 3,071,575,360 | 📖 `budget` |
| C1 | 同样的层类型，只把 lm_head 从 Q6_K 改成 Q4_K（4.5 bit/权重） | ≈3,121,289,024（2976.7 MiB） | 196.8 MiB（q8_0 KV）；129.3 MiB（F16 KV） | 2,911,130,944 | 🟡 本方案推算：3,281,733,440−510,504,960＋350,060,544；实际字节以 `llama-quantize --dry-run` 为准 |
| C2 | `unsloth/Qwen3-8B-UD-IQ2_M` | 3,110,897,472 | 206.7 MiB | 2,837,534,432 | 📖 `budget`。类型构成（🟢 由附录 A-1 的脚本算出）：IQ2_S 占 53.7%，另有 Q5_K、IQ3_S、Q3_K、IQ3_XXS、Q4_K、IQ4_XS、IQ2_XS。PL 要比 C0 多支持 6 种格式（其中 5 种要查码本）。🟡 IQ 类在无 dotprod 的 A53 上 CPU 内核偏慢，是推断，未测 |
| C3 | `unsloth/Qwen3-8B-UD-IQ2_XXS` | 2,605,221,696 | 689 MiB | 2,331,858,656 | 📖 `budget`。质量风险更大 |
| C4 | 自己从 Q8_0 重量化到任意目标体积（只用 PL 支持的类型） | 任意 | 任意 | 任意 | 🟡 留给质量搜索（§3.4） |
| 退路 | 已入库的 `Qwen3-4B-Instruct-2507-Q4_K_M.gguf` | 2,497,281,120 | 约 0.8 GB | 约 2.3 GB | 📖 `chipdoctor/models/MANIFEST.md:16`。同一套 PL 核、后端、BD 全部可用。每 token 字节不在 `budget` 里，是文件大小减嵌入表的粗估 |

**退路说明**：如果上板后发现 C0、C1 都放不下（OS 预留偏大），而 C2、C3 的质量又过不了门，那么「Qwen3-8B 在本流派下部署」这个前提就不成立。本流派内的最佳退路是同一套机制跑 Qwen3-4B-Q4_K_M：工程量零增量，内存余量约 0.8 GB，decode 按 §5.1 同一模型估约 5.3 tok/s（🟡 2.3 GB÷13.648 GB/s＋20 ms）。

### 2.5 mmap 对「驻留」的含义

llama.cpp 默认 mmap 模型文件。嵌入表 194.7 MiB 是文件页，只有被采样的 token 所在的页才会进内存，干净的文件页又可被内核回收。所以真正必须常驻的热集是每 token 都读的约 2,928 MiB（36 层 2,559,836,160 B＋lm_head 510,504,960 B）。**实际余量可能比账面的 43.8 MiB 多出至多约 194.7 MiB**。这是推断，没有实测。另一个推断同样要上板验证：内存紧张时权重页被回收，下次访问要从 SD 卡重读，速度会塌到 SD 的读取速度。

这条路要与 §4.6 的段表配合，还需要权重页的物理位置保持不变：对权重所在的文件区间加 `mlock`（root），嵌入表不加。

### 2.6 PL DDR 为什么不用

把嵌入表或 KV 挪进 PL DDR 需要给 PL DDR4 配 MIG、再给 PS 开一条到 PL 的访问通路，工程量和风险都不小。能挪进去的只有每 token 读一行的嵌入表（194.7 MiB）和 KV（76.5–144 MiB）。lm_head 每 token 要整张读一遍，不能放进这块 16 位宽的窄存储（`docs/archive/zcu102-board-bringup-guide.md:416`）。腾出的 PS DDR 折成权重位宽，最多约 0.30 bit/权重（🟡 271 MiB×8÷7,568,097,280）。本流派的立场是最小工程量，所以第一版不用 PL DDR，把它列为后续可选项。

---

## 3. 权重格式与压缩

### 3.1 选 K-quant 家族的 GGUF，不自定义格式

1. **零格式工作**：原厂文件直接可用，现成的静态二进制就能跑（CP-B1 基线）。
2. **同一份权重两处可用**：PL 读它做 decode，CPU 的原生内核读它做 prefill 和回退。
3. **块结构对硬件友好**：四种 K-quant 都是「组内小整数点积 → 乘整数组 scale → 块末乘一次浮点因子」。结构取自 llama.cpp 的通用点积实现（`ggml/src/ggml-cpu/quants.c:565`、`:617`、`:696`、`:851`）：

| 类型 | 块布局（`ggml/src/ggml-common.h`） | 每个码的值 | 浮点乘的次数 |
|---|---|---|---|
| Q2_K（`:298-309`） | 16 个 4-bit 的 scale/min、64 B 的 2-bit 码、fp16 的 d 与 dmin；84 B / 256 权重 | `(码 & 3)×scale` 再减 `min×Σx` | 每 256 权重 2 次 |
| Q3_K（`:315-321`） | 32 B 符号掩码、64 B 低 2 位、12 B 的 6-bit scale、fp16 的 d；110 B | `(码 & 3) − (符号位为 0 时 4)`，乘 `(scale − 32)` | 每 256 权重 1 次 |
| Q4_K（`:327-338`） | fp16 的 d 与 dmin、12 B 的 6-bit scale/min、128 B 的 4-bit 码；144 B | `(低 4 位)×scale`，减 `min×Σx` | 每 256 权重 2 次 |
| Q6_K（`:362-368`） | 128 B 低 4 位、64 B 高 2 位、16 个 int8 scale、fp16 的 d；210 B | `(低 4 位＋高 2 位) − 32`，乘 int8 scale | 每 256 权重 1 次 |

### 3.2 激活格式

激活行由 PS 用 llama.cpp 自己的函数量化成 Q8_K（`float d; int8 qs[256]; int16 bsums[16]`，`ggml/src/ggml-common.h:371-376`；K-quant 的 `vec_dot_type` 就是 `GGML_TYPE_Q8_K`，`ggml/src/ggml-cpu/ggml-cpu.c:299-336`）。**PS 送给 PL 的字节与 CPU 内核用到的字节完全相同**，所以 PL 算出的每个块的整数部分和应当与 `ggml_vec_dot_q*_K_q8_K_generic` 逐位相同，只有浮点求和顺序不同。这是 CP-M2 对拍的验收依据。

### 3.3 C1：把 lm_head 降一档

lm_head 是 Q6_K，占每 token 读取量的 16.6%，又是全模型最大的单块。把它改成 Q4_K 可以省 160,444,416 B 内存，每 token 少读 5.2%。在主机上用量化工具重新量化即可，不需要板卡，也不需要交叉工具链。

**不做「量化后再量化」，而是从 `Qwen/Qwen3-8B-Q8_0.gguf`（8,709,518,112 B）一次量化到位**：层类型照 C0 指定，lm_head 指定为 Q4_K，嵌入表指定为 Q2_K。量化工具的 `--output-tensor-type`、`--token-embedding-type`、`--tensor-type 名字=类型`、`--dry-run` 都在（`tools/quantize/quantize.cpp:123-146`）。类型名的大小写写法、逐张量指定的完整命令，在 CP-M1 里用 `--dry-run` 核对体积后定稿，本文不预设。C1 是否采用，以 §3.4 的困惑度对比为准。

### 3.4 精度验收

**现状：没有任何质量数据。** unsloth 模型卡镜像页只有文件大小，没有质量表（🟢 附录 A-5）；固定版本 `f5027fb` 的 README 没有量化对照表（📖 `README.md` 全文无 Q2_K 字样）。源码树的 `tools/` 里没有标准的准确率评测工具，可用的只有 perplexity 与 imatrix（📖 `tools/` 目录清单）。

| 层级 | 方法 | 在哪做 | 依赖 |
|---|---|---|---|
| 困惑度 | `llama-perplexity` 在固定语料上跑 C0、C1 与参照模型（Q8_0 或 Q4_K_M），记 PPL 与比值 | 主机 | CP-M0-b、模型下载 |
| 任务级 | 仓库的 10 条固定中文 prompt，贪心解码，三步判据（`docs/archive/zcu102-edge-inference-test-plan-2026.md` G3）；外加与参照模型输出的一致率 | 主机 | 同上 |
| PL 路径等价性 | PL 路径与纯 CPU 路径跑同一模型，困惑度相对差 ≤1e-3 | 主机仿真，再上板复核 | CP-M2、CP-M3、CP-B3 |

**阈值待裁决（CP-J1）**：困惑度比值多少算通过，本方案没有文献依据，不自拟数字。建议由总架构师在看到 C0 的实测比值后再定。若 C0 过不了门，退路是 §2.4 的 C2–C4 或 4B。

### 3.5 不采用的压缩

AWQ / GPTQ INT4（`qwen2.5` §7-1、`hummingbird` §7-6）：INT4 在这块板上放不下（`budget`：`custom/INT4-g128` PS DDR 余量 −243.2 MiB，`Q4_K_M` 余量 −1621.4 MiB）。weight packing（`meadow`）：见 §1.3。剪枝、低秩：不涉及。

---

## 4. PS/PL 分工与数据通路

### 4.1 算子归属

Qwen3 的图见 `src/models/qwen3.cpp`：每层 attn_norm → `build_qkv` → q_norm / k_norm → `ggml_rope_ext`（`:105`、`:114`）→ `build_attn` → 残差 → ffn_norm → FFN → 残差；lm_head 在 `:61`。

| 算子 | 谁做 | 依据 |
|---|---|---|
| attn_q / attn_k / attn_v / attn_output / ffn_gate / ffn_up / ffn_down 的 `MUL_MAT`（decode，src1 为 1 行） | **PL** | 权重类型属于 {Q2_K, Q3_K, Q4_K, Q6_K} |
| lm_head 的 `MUL_MAT` | **PL** | 同上 |
| K·Q 与 softmax·V（注意力内部） | PS | 这两个 `MUL_MAT` 的 src0 是 KV cache，不是权重（`src/llama-graph.cpp:3020`、`:3064`）；后端不支持 |
| n_tokens＞1 的 `MUL_MAT`（prefill） | PS（第一版） | 后端声明不支持，调度器自动分给 CPU |
| RMSNorm、q_norm、k_norm、RoPE、softmax、SiLU、残差、嵌入查表、KV cache 读写、采样、分词 | PS | llama.cpp 原有实现 |

### 4.2 后端怎么挂进 llama.cpp

llama.cpp 把 `GGML_BACKEND_DEVICE_TYPE_ACCEL` 类型的设备加进后端列表（`src/llama-context.cpp:439-449`，注释写的就是「such as BLAS」）。BLAS 用的正是这个类型（`ggml/src/ggml-blas/ggml-blas.cpp:357`）。调度器有两处关键逻辑：

- 权重所在的 buffer 是主机内存时，优先级更高的后端只要 `supports_op` 且 `offload_op`，就可以把这个节点抢过去（`ggml/src/ggml-backend.cpp:1115-1124`）。
- 「多个后端可以共用主机内存、同一种 buffer type（例如 BLAS 和 CPU）」，节点可以被升级到这类后端（`ggml/src/ggml-backend.cpp:1352-1357`）。

新增的 `ggml-fpga` 后端照此实现：设备类型 ACCEL；buffer 类型用 CPU 的（权重留在 PS DDR）；`supports_op` 只对 §4.1 第一、二行的节点返回真。不支持的节点自动落回 CPU，所以后端可以逐个张量类型地启用，任何一步失败都有可用的回退。`op_offload` 默认为真（`src/llama-context.cpp:4026`）。

### 4.3 v5 核：从 M1 v4 改什么

M1 v4 现状（📖）：固定 1024×1024，实例化写死 `gemv_core<1024, 1024, 32>`（`hls/gemv/gemv_int8.cpp:87`）；扁平化段循环 II＝1，行号靠 `s >> 5`、段号靠 `s & (SEGS − 1)`（`:53-56`）；两个 128-bit 权重口加一个 x/y 口（`:78-81`）；int8×int16 累加到 int32（`:69`）；无 scale、无反量化。综合口径：32,877 cycles，目标 4.00 ns、估计 2.92 ns，全设计 LUT 9,161 / FF 8,020 / DSP 17 / BRAM_18K 24 / URAM 0（`hls/gemv/reports/csynth_v4.rpt:23`、`:32`、`:64-66`）。**这些是综合口径，不是板上实测。**

| 项 | v4 | v5 |
|---|---|---|
| 维度 | 1024×1024 | 收缩维 4096 与 12288 两个编译期实例；行数运行时给（1024–151,936） |
| 权重口 | 2 个 128-bit | 4 个 128-bit（HP0–HP3），每拍共 64 B；Q2_K 即每拍 256 个码 |
| 位拆解 | 无 | 按描述符给的类型分四路，Q2_K / Q3_K / Q4_K / Q6_K |
| 乘加 | int8×int16 | 码×int8 的组内点积 → 乘整数组 scale → 块 int32 → 乘 fp 因子。🟡 乘法器做成一组 256 路带符号 6-bit×8-bit，四种类型共用，约 256 个 DSP48E2 |
| 地址 | 32 位 | 40 位。4 GB 的 PS DDR 只有低 2 GB 在 32 位地址空间内（`docs/archive/zcu102-board-bringup-guide.md:415`） |
| 物理段表 | 无 | 可参数化深度的段表（§4.6） |
| x / y | 经 `gmem1` 走 DDR | 走 PL 片上缓冲（§4.4），不再占 DDR 口 |
| 控制 | `s_axilite`，一次一调 | 描述符环（≥16 项）加完成计数器 |
| 时钟 | 250 MHz（估计 2.92 ns） | ≥250 MHz，争取 300 MHz（§5.2） |

🟡 资源包络（综合后验收）：DSP ≤630（25%）、BRAM_18K ≤365（20%）、LUT ≤68,520（25%）。器件总量取自综合报告：DSP 2,520、BRAM_18K 1,824、LUT 274,080、**URAM 0**（`csynth_v4.rpt:66`）。`docs/archive/zcu102-edge-inference-test-plan-2026.md:62` 写的「27.6Mb URAM」与报告不符，以报告为准（勘察 §5-H 记过这处不一致）。

### 4.4 端口、时钟、片上缓冲

| 通路 | 端口 | 位宽 | 承载 |
|---|---|---|---|
| 权重流 | `S_AXI_HP0`–`HP3`（PS 作从） | 4×128 bit | 只读权重 |
| 控制与激活 | `M_AXI_HPM0_FPD`（PS 作主，PL 内 AXI4 从口） | 128 bit | 描述符、Q8_K 激活行、行结果 |
| （现有）控制面 | `M_AXI_GP0` | 32 bit | 寄存器读写，沿用 `scripts/create_bd_llm_top.tcl:37-39` 的开启方式 |

激活和结果走片上缓冲的理由：v4 的 x/y 口走 DDR，v5 的 4 个 HP 口要全部留给权重；x 最长 14,016 B、y 最大 607,744 B（lm_head），量很小，放进 BRAM 后 DDR 口上只有权重流量，也不需要做 cache 维护。Vitis HLS 自带的 `s_axilite` 是 32 位、不能突发，传 14 KB 太慢，所以需要 BD 级的 AXI4 从口（🟡 用 `axi_bram_ctrl` 加 SmartConnect 之类的标准 IP 组合，CP-M4 定稿）。

时钟：4 个口在 250 MHz 下的端口上限是 16.00 GB/s，267 MHz 才等于 DDR 峰值 17.06 GB/s，300 MHz 是 19.20 GB/s。

### 4.5 KV 策略

llama.cpp 的 KV cache 实现不动。C0 用 q8_0、ctx 1024（76.5 MiB）；C1 可换 F16（144 MiB）。注意力在 CPU 上做，工作量随 ctx 线性增长（§5.1）。KV 量化类型对 CPU 注意力路径的速度影响未测。

### 4.6 PS 虚拟地址到 PL 物理地址

PL 按**物理地址**读 DDR，而 llama.cpp 看到的是虚拟地址。这是本方案最重要的未决技术点（CP-R3）。

| 方案 | 做法 | 需要的条件 | 判断 |
|---|---|---|---|
| A1 短段表 | 权重常驻后，PS 读 `/proc/self/pagemap`，把连续物理页合并成段表，PL 预取进片上 | root；透明大页或内存未碎片化。有 2 MB 大页时全模型约 1,500 项 | 首选 |
| A2 页表流 | 同上，但物理页是碎片时，PL 在读权重的同时流式读页表（每 4 KiB 权重对应 8 B 表项，约 0.2% 额外流量） | root；PL 里多一个页表读取级；lm_head 按行分块调用 | A1 不成立时的同一方案降级 |
| B CMA / dma-buf | 启动参数留出 CMA 区，权重放进连续区 | 内核配置与启动参数，都未知 | 备选 |
| C 1 GB 大页 | 启动参数预留 hugepages | 同上 | 备选 |
| D 分层暂存 | 每次把一个矩阵拷进一小块连续缓冲再让 PL 读（LlamaF 的做法） | 一块连续区，lm_head 要分块 | 保底，收益有限，见下 |

A1 与 A2 是同一个接口：描述符给「段表指针＋段数」，PL 的地址生成器照表发突发。两者的差别只在表有多大。B、C 要改启动参数或设备树——设备树路径现在走不通（探针 §10-3）。

D 不解决 A 的问题，只是绕开它，而且代价大：每个矩阵在 DDR 上要走三遍（拷贝读一遍、写进暂存区一遍、PL 再读一遍），🟡 decode 约 1.4 tok/s 以下，可能与纯 PS 基线相当。所以 D 只在 A 与 B、C 全部不可行时才考虑，那时应当重新评估这条路线是否还值得做。

A 的前提是 root 能从 `/proc/self/pagemap` 读到物理页帧号、且权重页不会被换出或回收（initramfs 系统无 swap；文件页要 `mlock`）。这些都没在本板上验证。CP-B1 的第一件事就是用一段只读脚本量出实际情况（§6），据此裁决（CP-J2）。

### 4.7 控制与同步

- 不改设备树，不写内核驱动：寄存器与片上缓冲经 `/dev/mem` 映射访问，沿用 `regio.py`。
- PS 用轮询完成计数器等待，不用中断。一个 token 等待约 145 次（每层 4 个 split，加 lm_head）。
- 同一个 split 里的 q、k、v 三个 `MUL_MAT` 一次入队，只同步一次。

---

## 5. 性能模型

### 5.1 decode

模型：`T(token) = 每 token 字节 ÷ (17.06 GB/s × U) + T_PS`

- 每 token 字节：C0 为 3,071,575,360 B，C1 为 2,911,130,944 B（§2）。
- 带宽 17.06 GB/s 是文档口径，未实测（`budget.bandwidth.measured = false`）。U 取任务给定的 55% / 80% / 94%。
- `T_PS`＝PS 串行段：注意力、norm、RoPE、SiLU、调度开销、PL 调用开销。🟡 未测。按注意力工作量估算（32 头 × ctx × 128 × 2 × 36 层，A53 四核按 12–19 GFLOPS）：ctx 256 约 8–13 ms，ctx 1024 约 32–50 ms；加其余小算子与调用开销约 10 ms。取 ctx≈256 时 20 ms、ctx 1024 时 50 ms。

| 利用率 U | 有效带宽 | C0 权重流 | C0，ctx≈256 | C0，ctx 1024 | C1，ctx≈256 | C1，ctx 1024 |
|---|---|---|---|---|---|---|
| 55% | 9.383 GB/s | 327.4 ms | 2.88 tok/s | 2.65 tok/s | 3.03 tok/s | 2.78 tok/s |
| 80% | 13.648 GB/s | 225.1 ms | 4.08 tok/s | 3.64 tok/s | 4.29 tok/s | 3.80 tok/s |
| 94% | 16.036 GB/s | 191.5 ms | 4.73 tok/s | 4.14 tok/s | 4.96 tok/s | 4.32 tok/s |

🟢 表中数字由附录 A-2 的脚本算出。**预期值取 4.1 tok/s**（C0，U＝80%，ctx≈256），区间 2.65–4.73。

与 `budget.tokPerSecUpperBound`（3.05 / 4.44 / 5.22）相比，本方案在每一档都低，差距 6%–21%：预算没计 PS 串行段。

逐张量的时间尺度（C0，U＝80%）：k_proj 最短，1.376 MB 约 101 µs，每 token 36 次；lm_head 510.5 MB 约 37.4 ms。若每次调用的固定开销是 30 µs，253 次合计 7.6 ms，占一个 token 的 3.1%。

**PL 侧带宽利用率 U 是整份方案里最不确定的数。** 旁证：Hummingbird 不做列对齐时 84%，做了 93%–95%（`hummingbird` §5、§7-1）；DATE'25 是 84.5%（`date25` §6）；两者都在 KV260 的 LPDDR4 上。ZCU102 的 DDR4 上 4 个 HP 口能到多少，没有任何数据。

### 5.2 时钟与端口

| PL 时钟 | 4 口端口上限 | 能支撑的 U |
|---|---|---|
| 250 MHz | 16.00 GB/s | 最高约 94%，且要端口跑满 |
| 267 MHz | 17.09 GB/s | 等于 DDR 峰值 |
| 300 MHz | 19.20 GB/s | 留 12% 余量给仲裁 |

要冲 94% 这一档，PL 时钟至少 267 MHz。v4 综合估计 2.92 ns（约 342 MHz），但那是 32 路无拆位的核；v5 加了拆位、scale 和 4 个口之后能不能保住 267 MHz，要综合后才知道。

### 5.3 prefill

**第一版：留在 A53，慢。** 每 token 的 MAC 数是 7,568,097,280。🟡 按 4–8.8 GMAC/s 估（下限是对 Q2_K / Q3_K 内核的推测，上限由仓库唯一的板上数据外推：Qwen3-4B-Q4_K_M prefill 1.1 t/s，`bench/board/bench-sweep-20261027.log:76`，那次没记 ctx 与线程数），每 token 0.86–1.89 s。64 token 的 prompt 要 55–121 s，256 token 要 3.7–8.1 分钟。对交互式使用不可接受；对批量或离线任务勉强可用。

**第二版（CP-M7）：PL 按 P 个 token 一遍权重。** 同一个 v5 核，激活缓存放 P 行 Q8_K，权重流每拍对 P 个向量做点积。

| P | 乘法器路数（256×P） | 256 token prompt | prefill 吞吐（U＝80%） |
|---|---|---|---|
| 4 | 1,024 | 14.4 s | 17.8 tok/s |
| 8 | 2,048 | 7.2 s | 35.5 tok/s |
| 16 | 4,096（超过 2,520 个 DSP，需用 LUT 或移位加） | 3.6 s | 71.1 tok/s |

🟡 P＝4 或 8 在资源上可行。它比 CPU prefill 快约 15–65 倍，但仍是「牺牲 prefill」的量级。

### 5.4 与论文实测对照

| 工作 | 平台 / 模型 / 位宽 | decode | 口径与可比性 |
|---|---|---|---|
| 本方案（预估） | ZCU102 / Qwen3-8B / 2.6–6.6 bit 混合，每 token 3.07 GB | 4.1 tok/s（80%） | 🟡 估算，未上板 |
| Hummingbird（`hummingbird` §6 Table V） | KV260 / LLaMA3-8B W4，每遍 3690 MB | 4.8 tok/s，94% | 上板实测，全 PL。DDR 峰值按 19.2 GB/s；同一屋脊线折算 19.2×0.94÷3.69＝4.89，自洽 |
| DATE'25（`date25` §6） | KV260 / LLaMA2-7B W4A16 | 4.9 tok/s，84.5% | 上板实测，bare-metal |
| LlamaF（`llamaf` §6 Table VI） | ZCU102 / TinyLlama-1.1B W8 | 1.328–1.48 tok/s | 上板实测。单口 2.4 GB/s 打满，权重读速 1.40–1.55 GB/s（§4） |
| Lembda（`embda` §6） | KV260 / Qwen2.5-0.5B W4A8 | 9.7857 tok/s | 摘要数字，poster 轨；按笔记折算只用掉约 13% 带宽 |
| On-Device Qwen2.5（`qwen2.5` §6） | KV260 / Qwen2.5-0.5B AWQ INT4 | 5.10 tok/s | 协同仿真口径 |
| MEADOW（`meadow` §6） | ZCU102 / OPT-1.3B W8A8 | TBT 降 1.4–1.52× | 带宽是仿真自变量（12 Gbps 等），不是实测 DDR |

**读法**：8B 级模型在 4 GB 板上的 decode 都落在 4–5 tok/s，差别来自每遍字节数和利用率。本方案的每 token 字节比 Hummingbird 少 17%，但 DDR 峰值低 11%，利用率假设也保守，所以预估与它持平。

### 5.5 纯 PS 基线（未测）

仓库唯一的板上吞吐数据（📖 `bench/board/bench-sweep-20261027.log:43`、`:76`，build `b1-f5027fb`）：Qwen3-0.6B-Q4_K_M 生成 4.8 t/s；Qwen3-4B-Instruct-2507-Q4_K_M 生成 0.9 t/s。两次都没记 ctx 和线程数（勘察 §2-H）。🟡 由此外推，Qwen3-8B Q2_K 在纯 PS 上约 0.5–1.0 tok/s。所以 PL 路径相对纯 PS 的加速比是 4–8 倍，不确定性很大，以 CP-B1 实测为准。

---

## 6. 里程碑

依赖关系：

```
主机：CP-M0-a ── CP-M0-c ─────────┐
      CP-M0-b ── CP-M1 ── CP-M2 ──┴─ CP-M3 ─┐
      CP-M4 ── CP-M5 ───────────────────────┤
上板：                           CP-B1 ─────┴─ CP-B2 ─ CP-B3 ─ CP-M7 ─ CP-B4
```

CP-M0-b、CP-M1、CP-M2、CP-M4 不依赖板卡，可以立即开始；CP-M0-a 也不依赖板卡，但要 sudo。CP-B1 只依赖板卡恢复，不等任何主机侧里程碑。CP-B2 要等 CP-M4、CP-M5 与 CP-B1。

### CP-M0 主机构建前提（主机侧）

**CP-M0-b 主机原生构建 llama.cpp `f5027fb`**（今天实跑，见附录 A-6）

```
# WSL archlinux（gcc 16.2.1、cmake 4.5.0、ninja 1.13.2，探针 §6）
mkdir -p ~/qwen3-8b/src && tar --exclude=.git -C /mnt/f/FPGA/chipdoctor/deploy/src/llama.cpp -cf - . | tar -C ~/qwen3-8b/src -xf -
cmake -S ~/qwen3-8b/src -B ~/qwen3-8b/host -G Ninja -DCMAKE_BUILD_TYPE=Release -DLLAMA_CURL=OFF -DGGML_NATIVE=OFF -DLLAMA_BUILD_UI=OFF
cmake --build ~/qwen3-8b/host --target llama-quantize llama-perplexity llama-imatrix llama-bench -j 24
```

- 交付物：`build/bin/` 下四个工具。
- 验收：`llama-bench --version` 打印 `version: 0.7.0-dev (build 0, commit unknown)` 与 `built with GNU 16.2.1 for Linux x86_64`。🟢 今天四个工具都编过了，输出就是这两行。
- **不要把 `llama-cli`、`llama-server` 列进目标。** 它们依赖 `tools/ui` 的 `llama-ui-assets`，这一步要从 huggingface.co 下载 server 的 Web UI 资源，今天在这一步失败（`scripts/ui-assets.cmake:137`，提示缺少带哈希的资源文件）。要连默认目标一起构建时，再加 `-DLLAMA_BUILD_SERVER=OFF`，`tools/ui`、`tools/cli`、`tools/server` 就不会加入（`tools/CMakeLists.txt:24-27`）。
- 实跑口径：🟢 通过的就是上面这组旗标与四个目标。`-DLLAMA_BUILD_SERVER=OFF` 只做过重配置（返回 0），没有在它下面完整构建过。
- 目录：今天实际跑在 WSL 的 `/tmp/q8b-proposal-probe/`，跑完已删。命令里的 `~/qwen3-8b/` 是建议的正式位置，尚未创建。

**CP-M0-a 安装 aarch64 交叉工具链**（需 sudo，本会话未执行）

```
wsl.exe -d archlinux -- sudo pacman -S --needed aarch64-linux-gnu-gcc aarch64-linux-gnu-binutils aarch64-linux-gnu-glibc aarch64-linux-gnu-linux-api-headers
```

- 依据：🟢 只读查询确认这四个包都在 Arch `extra` 仓库（`gcc 16.2.0-1`，安装体积 410.85 MiB；`glibc 2.44-1`）。
- 验收：`aarch64-linux-gnu-gcc --version` 报 16.2.0；静态编译一个 hello world，`file` 显示 `ARM aarch64 … statically linked`。
- 风险：GCC 16 与目标 glibc 2.44 都是新版，能否对上板上的 glibc 未知。沿用全静态链接（`BUILD-INFO.md:15-21` 的做法）可以绕开。

**CP-M0-c 交叉编译 llama.cpp**（依赖 CP-M0-a）

- 旗标照 `chipdoctor/deploy/out/aarch64-master/BUILD-INFO.md:15-21`，编译器名改成 Arch 的前缀，加 `-DLLAMA_BUILD_SERVER=OFF`，目标为 `llama-bench`、`llama-perplexity` 与后续的 `llama-completion`。
- 验收：`file` 显示 `ELF 64-bit LSB executable, ARM aarch64 … statically linked`。上板跑 `--version` 属于 CP-B1。

**CP-M0-d 修 server 与 cli 的构建**（只有需要 llama-server 时才做）

- 现状：`llama-cli` 和 `llama-server` 编不出来（附录 A-6）。仓库里 10-23 编出的静态四件是好的，纯 PS 基线不受影响。
- 待查：让 UI 资源步骤走代理重试，或固定资源版本，或关掉预置资源。未验证。

### CP-M1 权重文件与质量门（主机侧；依赖 CP-M0-b）

1. 下载 C0：`curl --noproxy '*' -L -C - -o chipdoctor/models/Qwen3-8B-Q2_K.gguf https://hf-mirror.com/unsloth/Qwen3-8B-GGUF/resolve/main/Qwen3-8B-Q2_K.gguf`。验收：字节数等于 3,281,733,440，md5 登记进 `chipdoctor/models/MANIFEST.md`。🟢 今天量到镜像速度 4.2 MB/s，约需 13 分钟。
2. 下载一个参照模型（`Qwen/Qwen3-8B-Q8_0.gguf`，8,709,518,112 B）。约 35 分钟。
3. 定语料。今天试的 `datasets/ggml-org/ci/resolve/main/wiki.test.raw` 在镜像上是 404，**语料尚未找到**。
4. 跑困惑度：`llama-perplexity -m <模型> -f <语料> -c 512 --chunks 8 -t 24`，C0、参照各一遍。参数写法以 `llama-perplexity --help` 为准。
5. 做 C1：从 Q8_0 量化，先 `--dry-run` 看体积，再正式输出；重跑困惑度。
6. 交付物：`bench/RESULTS-QWEN3-8B.md` 里的质量表（文件名按勘察 §6-3）。
- 验收：三组困惑度数字入表；CP-J1 的阈值裁决后再判通过与否。

### CP-M2 v5 GEMV 核（主机侧 Vitis HLS；依赖 CP-M0-b 提供对拍符号）

- 新目录 `hls/gemv_k/`，文件套用 `hls/gemv/` 的命名（勘察 §6-5）。核心算法用 `<cstdint>` 写成可移植 C，综合包装里才出现 `ap_int` 与 pragma，这样同一份源码既进 Vitis HLS，也进主机对拍程序。
- 命令：`E:\Vivado\2026.1\Vitis\bin\vitis.bat -s hls\gemv_k\run_hls.py`（写法照 `hls/gemv/run_hls.py`；入口与副作用见探针 §1.3）。
- 交付物：C 仿真日志、综合报告、`RESULTS.md`。
- 验收：
  1. C 仿真：对四种类型，每个 256 权重块的整数部分和与 `ggml/src/ggml-cpu/quants.c` 的通用实现**逐位相同**；行结果的浮点值相对误差 ≤1e-5。
  2. 综合：权重流循环 II＝1；估计时钟 ≤4.0 ns；资源在 §4.3 的包络内。
- 协同仿真（`C RTL COSIM`）从未跑过（探针 §1.7），在本里程碑里第一次跑通也算交付。

### CP-M3 FPGA 后端（主机侧；依赖 CP-M0-b，交叉版依赖 CP-M0-c）

- 新增 `ggml/src/ggml-fpga/` 与 CMake 开关 `GGML_FPGA`。🟡 约 1,000–1,500 行 C++：后端骨架、描述符下发、pagemap 段表生成、每调用计时、`/dev/mem` 寄存器访问。
- 仿真模式 `GGML_FPGA_EMULATE=1`：在进程内调用 v5 核的 C 模型，不碰硬件。
- 交付物：带后端的 `llama-perplexity`、`llama-bench`（主机版与交叉版）。
- 验收（主机，确定性）：同一模型下，开与不开仿真后端的 `llama-perplexity` 结果相对差 ≤1e-3。

### CP-M4 BD 与比特流（主机侧 Vivado）

- 新脚本 `scripts/create_bd_llm_k.tcl`：板卡预设、开 4 个 HP 口与 `M_AXI_HPM0_FPD`、挂 v5 IP 与片上缓冲、地址映射、出比特流与 XSA。原脚本不动。
- 交付物：`build/export/llm_k.xsa`、`.bit`、利用率与时序报告。
- 验收：时序 WNS ≥0（目标时钟见 §5.2）；资源在包络内。
- 现状：🟢 Vivado 2026.1 的 CORE 许可有效（到期 2027-09-09），器件 `xczu9eg` 的综合与实现许可都取到过，板文件 `xilinx.com:zcu102:part0:3.3`、`:3.4` 都找得到；一个最小设计走到了布线完成。**`write_bitstream` 至今没有一次成功记录**（附录 A-7）。v5 设计本身的实现与出比特流未做。

### CP-M5 不经 PetaLinux 重出 BOOT.BIN（主机侧）

- 依据：🟢 `~/zcu102/plnx/zcu102_llm/images/linux/` 下 fsbl、pmufw、bl31、u-boot、system.dtb 齐全；`bootgen.bif` 里的路径还是旧的 `/home/ulin/…`；`E:/Vivado/2026.1/Vivado/bin/bootgen.bat` 在。
- 做法：抄一份 BIF，把路径改成现在的位置，把 `system.bit` 换成新比特流，用 `bootgen -image … -arch zynqmp -o BOOT.BIN -w` 重出。设备树不动。
- 备选：不重出 BOOT.BIN，用 Vivado 硬件管理器经 JTAG 在运行时加载比特流。
- 验收：BOOT.BIN 能在板上启动并保留原有网络（上板项，归 CP-B1）。

### CP-B1 板卡恢复后的第一天（上板）

1. 只读检查（root）：`cat /proc/meminfo`（MemTotal、MemAvailable、CmaTotal）；`cat /sys/kernel/mm/transparent_hugepage/enabled`；`zcat /proc/config.gz | grep -E 'CONFIG_(CMA_SIZE_MBYTES|DMABUF_HEAPS_CMA|STRICT_DEVMEM|TRANSPARENT_HUGEPAGE|HUGETLBFS)='`；`dmesg | grep -i -E 'cma|hugetlb'`。板上镜像带 python3（`README.md` M0 行），用一段脚本分配 1 GB 匿名内存、读 pagemap、统计连续物理段的长度分布。
2. PS DDR 带宽实测（补 WP0-2）。
3. 纯 PS 基线：现有静态 `llama-bench -m Qwen3-8B-Q2_K.gguf -c 1024 -t 4 -p 64 -n 64 -r 3`，另加 `-p 0` 与 `-n 0` 各一次；同时记加载后的 MemAvailable 与 `dmesg | tail` 有无 oom-killer。
4. `T_PS` 不在这一步量：纯 PS 阶段 llama-bench 给不出逐算子分解。正式测法放在 CP-B3——FPGA 后端给每次 PL 调用计时，token 时间减去 PL 时间即得。
- 计时纪律照 `docs/archive/zcu102-edge-inference-test-plan-2026.md` §4.2：预热 1 次，每点重复 3 次取中位数并记 min/max，prefill 与 decode 分开报，显式给 `-c`。
- 交付物与验收：`bench/RESULTS-QWEN3-8B.md` 的 B1 节。要回答三个问题：C0 装不装得下；`T_PS` 多大；CP-J2 裁决——段表方案走 A1 还是 A2，或者是否需要 B、C、D。

### CP-B2 PL 带宽实测与扫描（上板；依赖 CP-M4、CP-M5、CP-B1）

- 用 v5 IP 的权重流端口做纯读测试：口数 1–4，分块大小 2^11–2^16 B，口间交织方式（行轮转、连续四等分、列对齐）。
- 交付物：一张「口数 × 分块 × 交织」的带宽表（Hummingbird Fig. 9B 的 ZCU102 版）。
- 验收：4 口合计 ≥9.4 GB/s（55%）为底线，≥13.6 GB/s（80%）为目标。

### CP-B3 端到端 decode（上板；依赖 CP-B2、CP-M3）

- 命令同 CP-B1 第 3 步，换成带后端的二进制。
- 验收：
  1. decode：ctx≈256 时 ≥2.9 tok/s 为通过，≥4.0 tok/s 为目标（§5.1 的 U＝55% 与 80%）。
  2. 正确性：与纯 CPU 路径的困惑度相对差 ≤1e-3；10 条固定 prompt 过 G3。
  3. 稳定性：连续 3 次 256 token 生成无崩溃、无 OOM（G4）。
  4. 利用率按 `date25` §7-10 的口径报：实测 tok/s × 每 token 字节 ÷ 实测带宽。

### CP-M7 PL prefill（上板；可选，CP-B3 之后）

- v5 核加 P 行激活模式，先做 P＝4。
- 验收：256 token prompt 的 prefill ≥15 tok/s；输出与 CPU prefill 的困惑度相对差 ≤1e-3。

### CP-B4 调优（上板；最后）

- 按 CP-B2 的扫描结果固定交织方式与分块；加大描述符环；重测 CP-B3。
- 可选实验：把嵌入表挪进 PL DDR，看质量搜索能否多挤出半位。

---

## 7. 风险与最可能失败的地方

按「发生的可能性 × 后果」排序。

**CP-R1 质量过不了门（最可能让整件事失去意义）。** 板上只能放下约 3.25 bit/权重的档，这已经是量化的下限区。它的困惑度、任务准确率一个都没测。失败后果：即便所有工程都做成，模型也不可用。对策：CP-M1 放在最前面做；C2–C4 与 4B 是退路。

**CP-R2 内存余量只有 43.8 MiB，且两个减项都是估计。** OS 预留和运行时开销都没实测，仓库对前者的估计上限是 800 MiB。失败后果：加载即 OOM。对策：C1 把余量放到约 197 MiB；CP-B1 第一件事就是量。

**CP-R3 PS 虚拟地址到 PL 物理地址。** PL 直读 PS DDR 这条设计的前提是 PS 能把权重的物理地址告诉 PL，而这一点完全没验证：root 能否从 pagemap 读到页帧号、权重页能否钉住、有没有透明大页，都要上板才知道。失败后果：退化到 A2（PL 里多一级页表流，工程量上升）或 D（DDR 流量三倍，约 1.4 tok/s 以下，与纯 PS 相当）。对策：CP-B1 的只读脚本放在最前面，当天裁决。

**CP-R4 4 口带宽利用率未知。** 55%–94% 都有可能，对应 2.9–4.7 tok/s。ZCU102 的 DDR4 上没有任何已发表的 4 口数据；Hummingbird 的 BTT 甜点是在 KV260 上扫的。

**CP-R5 工具链断点。** aarch64 交叉编译器没装（装它需要 sudo）；`llama-cli` / `llama-server` 现在编不出来。后者的根因今天查到一半：Web UI 资源从 huggingface.co 取包后校验失败。

**CP-R6 prefill 不可用。** CPU prefill 🟡 0.5–0.8 tok/s；PL prefill 是第二版功能，且 P＝8 要占 81% 的 DSP。仓库的 ReAct 应用是少样本长 prompt，恰恰是 prefill 重负载。

**CP-R7 PS 串行段比估计的大。** LlamaF 的 PS 侧占了 35% 的时间。本方案的 `T_PS` 是估的；ctx 到 1024 时它吃掉 18%。

**CP-R8 拿不到 Lembda 的算子级并行。** llama.cpp 的调度器串行提交 split；要做重叠就得改调度器或自写循环，那就不成本流派了。

**CP-R9 工具链与集成细节没验证过。** `write_bitstream` 没成功过；HLS 协同仿真没跑过；40 位地址、HP 口的配置、片上缓冲的 BD 胶合、1 GB 大页、pagemap 是否对 root 可见，全是待核项。PetaLinux 不可用，改不了设备树。

**CP-R10 与仓库既有结论冲突（需要总架构师裁决）。**

| 既有结论 | 出处 | 本方案的做法 |
|---|---|---|
| 「≥7B 全排除」 | `docs/archive/survey-2026.md:75`、`:115`、`:231` | 部署 8B。能成立的唯一理由是把位宽压到约 3.25 bit/权重，而那条结论的前提是 Q4 |
| 「不改 llama.cpp 内核，自写只支持 Qwen3-0.6B 结构的 decode 循环」 | `docs/archive/survey-2026.md:50` | 反过来：以 llama.cpp 为主干，加一个后端。不改内核，但改调度面的配置 |
| G1：加载后 MemAvailable ≥512 MiB | `docs/archive/zcu102-edge-inference-test-plan-2026.md:23` | 8B 做不到（`budget.sensitivity` 已算过）。需要给 8B 研究线另立一道门 |

**CP-R11 板卡不通。** 所有 CP-B 项都无法开始。

---

## 8. 明确不做什么

- 不自写 decode 循环，不改 llama.cpp 的图构建、算子内核、调度器、KV cache 实现。
- 不重打包权重，不生成自定义权重格式，不维护第二份权重拷贝。
- 不把 RMSNorm、RoPE、softmax、SiLU、注意力搬进 PL。
- 不做 bare-metal，不改设备树，不写内核驱动，不用 UIO 与中断。
- 第一版不用 PL DDR，不做 MIG。
- 不把嵌入表卸载到 SD 卡，不改 SD 驱动。
- 不做 weight packing、注意力稀疏、多项式拟合、剪枝、低秩。
- 不用 LlamaF 的「拷进 device buffer 再重叠」调度。
- 第一版不做 PL prefill；不做多序列批处理。
- 不覆盖 `hls/gemv/`（v4）与 `scripts/create_bd_llm_top.tcl`。
- 不修 PetaLinux；不去恢复 `petalinux-build`。
- 不做功耗与能效测量。

---

## 附录 A　本会话实跑记录

全部是只读查询或在临时目录里的构建。Windows 侧的临时文件在 `build/qwen3-8b/proposal-scratch/`（`build/` 被 `.gitignore:2` 忽略，不入库）；WSL 侧的临时构建目录 `/tmp/q8b-proposal-probe/` 在收尾时已删除（255 MB）。

**A-1 权重类型分布。** 脚本读 `facts` 的张量分组与块大小，逐类型累加。命令：`uv run --frozen --no-sync --project hls4ml python -I -X utf8 build/qwen3-8b/proposal-scratch/type_dist.py tools/qwen3_8b_facts.json Q2_K Q2_K_L UD-IQ2_M UD-IQ3_XXS UD-Q2_K_XL Q3_K_S UD-IQ2_XXS UD-IQ1_M UD-Q3_K_XL Q4_K_M`。十一个文件的张量字节合计都与 `facts` 的 `tensorBytes` 相符（输出 `match`）。C0 的输出见 §2.2。

**A-2 内存账与性能模型。** `… python -I -X utf8 build/qwen3-8b/proposal-scratch/perf_model.py 20 50`。C0 每 token 权重读算出 3,071,575,360 B，与 `budget.bytesPerToken` 差 0 B。§5 的各表出自这里。

**A-3 WSL 只读查询。** `MSYS_NO_PATHCONV=1 wsl.exe -d archlinux -- bash -s < build/qwen3-8b/proposal-scratch/wsl_ro.sh`。要点：`pacman -Ss` 列出 `extra/aarch64-linux-gnu-gcc 16.2.0-1`、`-binutils 2.47-1`、`-glibc 2.44-1`、`-linux-api-headers 7.0-1`，均未安装；`qemu-user-static 11.1.3-1` 在仓库里、未安装；`images/linux/` 下有 `zynqmp_fsbl.elf`、`pmufw.elf`、`bl31.elf`、`u-boot.elf`、`system.dtb`、`system.bit`（26,510,995 B）与 `bootgen.bif`，BIF 里的路径指向不存在的 `/home/ulin/…`。Windows 侧 `E:/Vivado/2026.1/Vivado/bin/bootgen.bat` 在。

**A-4 代理状态。** `curl -x http://127.0.0.1:7897 … https://www.gstatic.com/generate_204` 返回 `http_code=000`，连接被拒。**Clash 未运行。** 除 A-6 交代的那一次构建副作用外，本次的外部访问只走了境内镜像 hf-mirror.com。

**A-5 镜像访问。** `hf-mirror.com/unsloth/Qwen3-8B-GGUF/raw/main/README.md`：HTTP 200，20,119 B，内容是模型卡，**没有量化质量表**。同一仓库页面里列出的文件大小与 `budget` 一致。对 Q2_K 文件做 50 MB 的 Range 请求：HTTP 206，12.4 s，4,219,069 B/s。`datasets/ggml-org/ci/resolve/main/wiki.test.raw`：HTTP 404。

**A-6 llama.cpp 主机原生构建。** 在 WSL `/tmp/q8b-proposal-probe/` 里分四步跑，源码用 `tar --exclude=.git` 从 `/mnt/f/FPGA/chipdoctor/deploy/src/llama.cpp` 拷入。命令里的目录省略了前缀 `/tmp/q8b-proposal-probe/`：

```
cmake -S src -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DLLAMA_CURL=OFF -DGGML_NATIVE=OFF                          # 配置返回 0
cmake --build build --target llama-cli llama-quantize llama-perplexity llama-imatrix llama-bench llama-server -j 24   # 返回 1，用时 226 s
cmake -S src -B build -G Ninja -DLLAMA_BUILD_UI=OFF                                                                   # 重配置返回 0
cmake --build build --target llama-quantize llama-perplexity llama-imatrix llama-bench -j 24                  # 返回 0
```

| 目标 | 结果 |
|---|---|
| `libggml*`、`libllama*` | 编过 |
| `llama-quantize`、`llama-perplexity`、`llama-imatrix`、`llama-bench` | 编过；`llama-perplexity --version` 打印 `version: 0.7.0-dev (build 0, commit unknown)`、`built with GNU 16.2.1 for Linux x86_64` |
| `llama-cli`、`llama-server` | 失败于 `tools/ui` 的 `llama-ui-assets` 步骤（`FAILED: [code=1] tools/ui/CMakeFiles/llama-ui-assets …`）。日志显示它先从 `…/resolve/b0/dist.tar.gz` 下载失败，改从 `latest` 取到了包，随后在 `scripts/ui-assets.cmake:137` 报错。加 `-DLLAMA_BUILD_UI=OFF` 无效 |

需要交代的一个副作用：第一次构建没带 `-DLLAMA_BUILD_SERVER=OFF`，那个默认目标在 WSL 里**直连 huggingface.co 拉了一次 UI 资源包**，没有走 Clash。之后只构建不依赖它的四个目标，并另用 `-DLLAMA_BUILD_SERVER=OFF` 重配置过一次（在该配置下 `llama-cli` 目标不存在）。编译器本身没有报任何 error。

**A-7 Vivado 许可与出比特流。** 在 `build/qwen3-8b/proposal-scratch/vivado_check/` 用一个最小设计跑 `synth_design → opt_design → place_design → route_design → write_bitstream`，器件 `xczu9eg-ffvb1156-2-e`。

| 跑次 | 结果 |
|---|---|
| 第 1 次 | 日志首行：`A valid Vivado Design Suite CORE license has been detected. Your current license is active and will expire on 09-sep-2027.` 综合许可取到；布局完成后被探针脚本自己的一行断言打断 |
| 第 2 次 | 实现许可取到；`Design State : Routed`；`write_bitstream` 在前置 DRC 处失败：`NSTD-1`、`UCIO-1`，50 个顶层端口没有引脚与电平约束——这是探针设计没有板级 XDC 造成的 |
| 第 3 次 | 探针脚本的 Tcl 顺序写错（时钟约束放在综合之前），立即失败 |
| 第 4 次 | 补上时钟约束并把两条 DRC 降级为警告后重跑。综合完成，布局进行到 `Phase 2.1.1.3 PBP: Compute Congestion` 时进程结束（19:26，会话被打断时被一并终止），没有跑到布线和出比特流。没有再重跑 |

所以能确认的是：许可有效，综合与实现在这个器件上可用，板文件在。**不能确认 `write_bitstream` 在这个器件上能否成功**：唯一到达那一步的第 2 次跑被探针自己缺失的引脚约束挡在了前置 DRC，与许可无关的结论也下不了。

## 附录 B　本方案没有做的事

- 没有上板：板卡不通。MemTotal、带宽、`T_PS`、纯 PS 基线、物理页分布，全部未测。
- 没有下载任何模型，没有跑困惑度。
- 没有安装任何软件包（交叉工具链、qemu-user 都需要 sudo）。
- 没有写 v5 核、后端、BD 脚本。
- 没有重跑 M1 的 C 仿真与综合（探针 §1 在本工作流的另一步跑过）。
- 没有访问境外站点获取 unsloth 的量化质量文档（Clash 未运行）。

*引用口径：本会话实跑的标 🟢 并在附录 A 给出命令与输出；引自仓库文件的标 📖 并附 `path:line`；论文数字一律转引自 `docs/archive/qwen3-8b/papers/` 的精读笔记并注明小节，原文未在本会话复核；标 🟡 的是本方案的估算与推断。*
