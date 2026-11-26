# 候选方案 B｜PL 全数据流：Qwen3-8B 在 ZCU102 上的候选部署方案

> 日期与版本：2026-11-25，v0.1（候选方案，供总架构师与另两个流派比较；未上板，也没有为本方案跑过任何新的综合）。
> 当前状态一句话：**论文形态（W4 全量 + 高精度激活 + INT8 KV）的 Qwen3-8B，只有在「PS 裸机 + PL 全数据流」下内存账才按物理容量闭合；预期 decode ≈ 3.4 tok/s（🟡 80% 带宽利用率、ctx 1024，上界 4.0）。在现有 Linux 镜像下，W4 全量按保守口径不闭合，退路是把 FFN 降到 W3（≈ 4.1 tok/s，精度风险更大）。**
> 分工范围：只写「PL 全数据流」一个流派——低比特打包的权重经 4 个 AXI HP 口流入 DSP 链，PS 只做调度、分词与采样，目标是不让权重流停顿。
> 撰写依据：五篇论文精读笔记（`docs/archive/qwen3-8b/papers/`）、仓库勘察报告、工具链探针报告、`build/qwen3-8b/budget.json`，以及本会话实跑的只读计算（附录 A、附录 B）。
> 与既有文档的关系：`docs/archive/hummingbird-zcu102-llm-deployment.md`（下称「既有 Hummingbird 文档」）回答的是 LLaMA3-8B 怎样部署；本文件换成 Qwen3-8B，并指出它的几处口径问题（§1.4），不改它。按勘察报告 §6.2，本方案登记为并行研究线，不改 Qwen 家族测试矩阵。
> 标注：🟢＝本会话实跑命令所得（命令与输出见附录 B）；📖＝文献或仓库文档原文（附 `path:line`；综合口径一律另注「非上板实测」）；🟡＝本方案的估算或推断（附算式）。MB＝10⁶ B，MiB＝2²⁰ B；带宽按十进制 GB/s。
> 别名：`Hummingbird 笔记`＝`docs/archive/qwen3-8b/papers/hummingbird.md`；`LlamaF 笔记`、`Qwen2.5 笔记`、`Lembda 笔记`、`MEADOW 笔记`、`DATE'25 补充笔记`＝同目录的 `llamaf.md`、`on-device-qwen2.5.md`、`embda.md`、`meadow.md`、`supp-date25-llama2-7b-kv260.md`；`勘察报告`＝`docs/archive/qwen3-8b/surveys/repo-survey.md`；`探针报告`＝`docs/archive/qwen3-8b/surveys/toolchain-probe.md`；`budget`＝`build/qwen3-8b/budget.json`；`rpt`＝`hls/gemv/reports/csynth_v4.rpt`。行号为 2026-11-25 现值。

---

## 0 结论速览

| 项 | 值 | 性质 |
|---|---|---|
| 目标形态（布局 A） | PS 裸机只做调度、分词、采样；W4 权重经 4×128-bit HP 口进 256-lane 整数乘加阵列；注意力、RoPE、RMSNorm、SiLU、量化全在 PL | 本方案设计 |
| 常驻权重 | PS DDR 3,903,533,056 B（3,722.7 MiB）＋ PL DDR 320,888,832 B（306.0 MiB）＝ **4,224,421,888 B** | 🟢 与 `budget` 的 `custom/INT4-g128` 非嵌入层、lm_head、嵌入表三项逐项相等（附录 B 第 2 条） |
| 内存闭合 | PS DDR：权重 + KV 76.5 MiB + 运行时（估 32 MiB）＝ 3,831.2 MiB ≤ 4,096 MiB，余 264.8 MiB；PL DDR 余 206.0 MiB | 🟢 算式；「4 GiB 全可用」与运行时大小是 🟡 |
| decode 预期（ctx 1024） | 2.35 / **3.41** / 4.00 tok/s（利用率 55 / 80 / 94%，已计 KV 读取） | 🟡 模型，无实测 |
| 第二带宽池 | PL DDR 再装 206 MiB（A3）或 512 MiB（A2，嵌入表改放 SD 卡）权重：3.60 / 3.94 tok/s @80% | 🟡 PL DDR 带宽未测 |
| Linux 退路 | 布局 B：注意力与 lm_head 用 W4、FFN 用 W3，按 `budget` 默认口径闭合，4.10 tok/s @80%；代价是占 78% 参数的 FFN 只有 3.125 bit/权重 | 🟢 账；🟡 tok/s |
| prefill | 默认逐 token（与 decode 同速，≈ 3.4 tok/s）；加 T=8 激活复用可到 ≈ 27 tok/s，需再加 1,792 个乘法器 | 🟡 |
| 最可能失败的地方 | 裸机启动链、板上带宽利用率、低比特精度、256-lane 线速内核的时序（§7） | — |

**给总架构师的一句提醒**：布局 A 用的是物理 4,096 MiB 口径，与 `budget` 的 MemTotal 3,900 MiB 口径不同。如果要求所有方案统一按 Linux／MemTotal 口径记账，本流派只能取布局 B（FFN 降 W3）或条件闭合的布局 C（§2.3）。

---

## 1 路线概述与依据

### 1.1 立场

decode 是取数受限的。Qwen3-8B 每个线性层每 token 做 7,568,097,280 次乘加（🟢 ＝注意力投影 1,509,949,440 ＋ FFN 5,435,817,984 ＋ lm_head 622,329,856，参数量取自 `budget` 的 `params`）。W4 下每 token 要读 3.90 GB 权重；按 17.06 GB/s、94% 利用率算，需要每秒 31.1 G 个权重（🟡 17.06e9 × 0.94 ÷ 0.5156 B），也就是 31 GMAC/s。器件有 2,520 个 DSP48E2（📖 `rpt:66`），按每拍一次乘加、250 MHz 算是 630 GMAC/s（🟡），算力余量约 20 倍。所以本流派的全部设计目标只有一条：**让权重流不停**。MEADOW 的结论同向——decode 里计算与存储可忽略，瓶颈是权重取数（📖 `MEADOW 笔记:147-148`）。

LlamaF 提供了三条反面教训，本流派逐条避开：

- PL 只做 GEMV、其余留给 PS 时，TinyLlama-1.1B 的 PS 侧串行时间就有 237 ms，整机上限被压到 4.2 tok/s（📖 `LlamaF 笔记:155`）。Qwen3-8B 的 PS 侧工作更重，所以本流派把逐层算子全部放进 PL。
- 权重经 host 中转再进 PL，每 token 在 DDR 上走两遍，拷贝时间约是 kernel 的 0.89 倍（📖 `LlamaF 笔记:159`）。本流派的存储引擎直接读 DDR。
- 所有端口共用一个 128-bit HP 口，150 MHz 下 2.4 GB/s 已经打满（📖 `LlamaF 笔记:29-30`、`:166`）。本流派 4 个口全开。

由此得到三条硬规矩：PS 不在逐层路径上；激活不出片；取数口全开并按 DDR 列对齐发命令。

### 1.2 从五篇论文取什么、不取什么

| # | 技术 | 出处 | 本方案怎么用 | 不照搬的部分 |
|---|---|---|---|---|
| H-1 | 列对齐多口访存：一条命令按 DDR column 对齐后拆给 4 个 HP 口，BTT 取 2¹³–2¹⁴ B，带宽利用率 84% → 93–95% | `Hummingbird 笔记:127-130`、`:168-172` | 存储引擎的子命令长度、基址对齐、口数做成寄存器可编程，上板重扫 | KV260 的 row／bank 位域不能套用，论文没说死 BTT 是整条命令还是每个口（`:172`、`:216`） |
| H-2 | DSP 链 INT24 GEMV，128 路并行刚好喂满一条 DDR | `Hummingbird 笔记:105-114`、`:178-182` | 沿用同一套并行度算式（§5.6）；用 Vitis HLS C 实现，接仓库现有工具链 | DSP 内部的四个技巧要手工例化 DSP48E2，HLS 做不了；资源按 256 lane、不超过 512 DSP 预算 |
| H-3 | GQA 数据流：online softmax、K 与 V 分时、AXPY 结果直送 W_O | `Hummingbird 笔记:131-135`、`:183-187` | 采用；K、V 不缓存，直接流过同一组 lane | 16＋2 块 URAM 的片上 KV 缓冲不用；补上 Qwen3 特有的 q_norm／k_norm（`:187`） |
| H-4 | W4 权重、高精度激活、INT8 KV，不剪枝不低秩 | `Hummingbird 笔记:50-58`、`:193-196` | S4-g128 权重 + INT16 定点激活 + q8_0 KV | 嵌入表由 FP16 改为 W4，放 PL DDR |
| H-5 | 嵌入表搬出 DDR：论文放 SD 卡，单向量 152 ms → 1.5 ms | `Hummingbird 笔记:88-92`、`:173-177` | 嵌入表放 PL DDR，每 token 读 1 行 2,112 B；PL DDR 改作权重池时再退回 SD 卡 | 不做 SD→PL 直写驱动改造 |
| H-6 | 隐状态全程片上；PS 只做 Tokenizer & Decode | `Hummingbird 笔记:96-104` | 采用，并把逐算子调度下沉成 PL 命令序列器 | — |
| H-7 | 两块内存叠带宽（ZCU104 双核张量并行） | `Hummingbird 笔记:136`、`:188-192` | 只借「PL DDR 作第二带宽池」：矩阵按行切分、两流并行 | 双核张量并行不做——PL DDR 只有 512 MB（`:192`） |
| L-1 | 同输入的矩阵拼接 | `LlamaF 笔记:160-162` | QKV 拼成 6,144 行、gate+up 拼成 24,576 行，共用一次 x 装载 | — |
| L-2 | 去掉中转 buffer，PL 直接读权重，层间预取 | `LlamaF 笔记:156-159` | 存储引擎直接读 DDR；FIFO 乒乓 | — |
| L-3 | 先 profile 再定卸载范围 | `LlamaF 笔记:170-172` | 写成 DF-M4 的周期账与 DF-M6 的带宽扫描 | — |
| Q-1 | 128-bit 对齐的宏打包；4 条独立 128-bit 通道 | `Qwen2.5 笔记:75-77`、`:117-124` | 宏 = 32 B scale + 整段权重，128-bit 对齐，零填充字节；4 个 HP 口 | 去掉每宏 96 bit 零填充（`:76`、`:120`）；分组取 128 而不是 64 |
| Q-2 | 全 FP32 的 PE，LUT 占 82% | `Qwen2.5 笔记:26-34`、`:129-132` | 不用；整数乘加进 DSP48E2 | — |
| E-1 | PL 读权重只有与 PS 算子重叠才有收益，串行插入关键路径反而变慢；需要双缓冲或流水调度 | `Lembda 笔记:86`、`:90` | 佐证「PS 不进逐层路径」 | 证据只有摘要级（`:3`、`:78`） |
| M-1 | 无损 weight packing（chunk 去重、只传 ID） | `MEADOW 笔记:53-59`、`:148-151`、`:175-177` | 只设一个廉价的实测门 DF-G0：先量 Qwen3-8B S4 权重的 chunk 重复率 | 整层收益只有 MLP 1.72×、注意力 1.29×（`:148`）；chunk 长度论文没给且前后对不上（`:188`）；不达门限就不做 |
| M-2 | TPHS 片上注意力流水；LUT 乘法器 | `MEADOW 笔记:149`、`:178`、`:184` | 不用 | TPHS 把注意力计算段拉长 2.3×；LUT 乘法器占面积且对取数受限的 decode 无用 |
| D-1 | 裸机、不装操作系统，DDR 全给权重（补充笔记，不属于五篇） | `DATE'25 补充笔记:30`、`:80-81`、`:147` | 作为布局 A 的平台形态 | Hummingbird 自身没说明软件环境（`Hummingbird 笔记:103`） |

### 1.3 前提判定：8B 在本流派下放不放得下

**放得下，但只在裸机口径下是确定的。** 账是这样的（全部 🟢，算式见 §2）：

- 论文形态的权重是 3,722.7 MiB（非嵌入层 + lm_head，W4-g128）。
- 按现有 Linux 镜像、`budget` 的保守口径（OS 预留 350 MiB、运行时 300 MiB），PS DDR 能给权重 3,173.5 MiB，PL DDR 放完 W4 嵌入表后还能给 206.0 MiB，合计 3,379.5 MiB——**差 343.2 MiB**。即使运行时按 0 算，嵌入表留在 PL DDR 的写法也差 43.2 MiB（§2.3 的 C3）。
- 裸机下没有 OS 预留，按物理 4,096 MiB 记账：权重 3,722.7 ＋ KV 76.5 ＋ 运行时（估 32）＝ 3,831.2 MiB，**余 264.8 MiB**。

所以本流派的主推形态是裸机。这与论文一致：Hummingbird 的前作 DATE'25 明写 bare-metal，理由是权重占满 DDR 后装不下 Linux（📖 `DATE'25 补充笔记:30`、`:81`）。

如果裸机这条路走不通，流派内的最佳退路是布局 B：留在 Linux，把 FFN 降到 W3，按 `budget` 默认口径闭合，余量 98.8 MiB。它的代价有两层：占 78.26% 参数的 FFN 只剩 3.125 bit/权重（🟡 5,435,817,984 ÷ 6,946,075,648）；而且只要 OS 预留到仓库文档估计的上限 800 MiB，就差 351.2 MiB（🟢 算式，§2.3）。

### 1.4 与仓库既有口径的关系

- 仓库总纲写「Q4 下参数量 ≤ ~4B，≥7B 全排除」（📖 `docs/archive/survey-2026.md:75`、`:111`、`:115`、`:231`）。那条结论的前提是 Linux 下「权重 + KV + 系统 ≤ ~3.5 GB」。本方案不推翻它：在同一个前提下，8B 的 W4 全量确实放不下（§1.3）。本方案是通过换平台形态（裸机）才把 8B 放进去的，因此不能拿本方案去反驳那条口径。
- 既有 Hummingbird 文档有三处与原始材料不符，本方案不沿用：「M1 已实测双 128-bit 口 7.95 GB/s」（`docs/archive/hummingbird-zcu102-llm-deployment.md:33`、`:91`）——7.95 GB/s 是综合口径（📖 `hls/gemv/RESULTS.md:3-4`；`勘察报告` §5-I）；「K、V 各 16 块 URAM」（同文 `:17`、`:45`）——论文是 K 或 V 共用 16 块，另加 softmax 2 块（📖 `Hummingbird 笔记:228`）；预期 ≈4.5 tok/s 用的分母是不含 scale 的 3.49 GB（同文 `:34`；`Hummingbird 笔记:235`）。
- 既有文档建议把 lm_head 放 PL DDR（同文 `:75`）。本方案反过来：lm_head 每 token 要整张读一遍，需要 PS DDR 的带宽，留在 PS DDR；每 token 只读 1 行的嵌入表放 PL DDR。
- 仓库 M2／M3 的验收线是 decode >8 与 ≥15 tok/s（📖 `docs/archive/survey-2026.md:219-220`），那是 0.6B 模型的口径。本方案的 3.4 tok/s 只满足 G2 的「LLM 交互 ≥2 tok/s」一条（📖 `docs/archive/zcu102-edge-inference-test-plan-2026.md:30`），不满足那两条线。

---

## 2 内存账

### 2.1 口径

| 量 | 值 | 性质 |
|---|---|---|
| MemTotal（PS DDR） | 3,900 MiB＝4,089,446,400 B | 📖 `budget.inputs`；任务给定 |
| 物理容量（裸机口径） | 4,096 MiB＝4,294,967,296 B | 📖 UG1182 口径的 4 GB；裸机下是否全部可用是 🟡（§2.5） |
| OS 预留 | 350 MiB＝367,001,600 B | 🟡 `budget.estimates`；仓库文档估 300–800 MiB（`docs/archive/zcu102-edge-inference-test-plan-2026.md:293`） |
| PS 可用（Linux） | 3,550 MiB＝3,722,444,800 B | ＝ MemTotal − OS 预留 |
| 运行时开销 | 300 MiB＝314,572,800 B | 🟡 `budget.estimates`，是 llama.cpp 式运行时的估计 |
| KV | q8_0：78,336 B/token × ctx 1024＝80,216,064 B（76.5 MiB） | 🟡 配置选择；数值 📖 `budget.kvCache` |
| PL DDR | 512 MiB＝536,870,912 B | 📖 `budget.budget`；颗粒 Micron MT40A256M16，16 位宽（`docs/archive/zcu102-board-bringup-guide.md:416`） |
| PS DDR 峰值带宽 | 17.06 GB/s（PC4-2133） | 📖 `docs/archive/zcu102-edge-inference-test-plan-2026.md:63`；未实测 |

各张量组在不同位宽下的字节数（🟢 附录 A 脚本第 2 段输出；W4 与 W8 两列同 `budget` 的 `custom/INT4-g128`、`custom/INT8-per-channel` 逐项相等）：

| 位宽 | 注意力 q/k/v/o | FFN gate/up/down | lm_head＝嵌入表 | 有效 bit/权重（含 scale） |
|---|---|---|---|---|
| W8（逐通道） | 1,440.7 MiB | 5,186.0 MiB | 593.8 MiB | 8.125 |
| W4 | 742.5 MiB | 2,673.0 MiB | 306.0 MiB | 4.125 |
| W3 | 562.5 MiB | 2,025.0 MiB | 231.8 MiB | 3.125 |
| W2 | 382.5 MiB | 1,377.0 MiB | 157.6 MiB | 2.125 |

W8、W3、W2 的格式定义见 §3.1；`budget` 只自带 W8 与 W4 两档，W3、W2 两行是本方案按同一算式补算的。

### 2.2 布局 A（主推）：裸机，W4 全量

| 数据 | 驻留位置 | 字节数 | 依据 |
|---|---|---|---|
| 注意力投影 q/k/v/o，36 层，W4 | PS DDR | 778,567,680 B（742.5 MiB） | 🟡 1,509,949,440 ÷ 128 × 66 |
| FFN gate/up/down，36 层，W4 | PS DDR | 2,802,843,648 B（2,673.0 MiB） | 🟡 5,435,817,984 ÷ 128 × 66 |
| norm／q_norm／k_norm，F32 | PS DDR（载入后留片上） | 1,232,896 B | 📖 `budget` 口径说明 |
| 以上三项小计（＝`custom/INT4-g128` 非嵌入层） | PS DDR | 3,582,644,224 B（3,416.7 MiB） | 📖 `budget.variants`；本会话复算相等 🟢 |
| lm_head，W4 | PS DDR | 320,888,832 B（306.0 MiB） | 📖 `budget.variants`；复算相等 🟢 |
| **PS DDR 权重合计** | PS DDR | **3,903,533,056 B（3,722.7 MiB）** | 🟢 |
| KV cache，q8_0，ctx 1024 | PS DDR | 80,216,064 B（76.5 MiB） | 📖 `budget.kvCache` |
| 裸机运行时（代码、栈、SD 读缓冲、logits、描述符） | PS DDR | 33,554,432 B（32 MiB，上限估） | 🟡 无实测 |
| **PS DDR 合计** | PS DDR | **4,017,303,552 B（3,831.2 MiB）≤ 4,294,967,296 B（4,096 MiB），余 277,663,744 B（264.8 MiB）** | 🟢 算式 |
| 嵌入表，W4 | PL DDR | 320,888,832 B（306.0 MiB），余 215,982,080 B（206.0 MiB） | 🟢 |
| 权重镜像（按层分卷）、嵌入镜像 | SD 卡（FAT32） | 与上面两块相同，另加描述符表 | 单文件都小于 FAT32 的 4 GiB 上限；分 9 卷时每卷约 414 MiB 🟡 |
| 激活、隐藏态、FIFO、描述符、score | 片上 BRAM | 约 264 KiB，约 59 个 BRAM36（器件 912 个的 6.4%） | 🟡 §4.4 |

**闭合。** 条件只有两个，都是未实测的 🟡：裸机下 4 GiB 全部可用；运行时不超过 296.8 MiB（ctx 1024 时的上限，🟢 4,096 − 3,722.7 − 76.5）。

ctx 换档（🟢 附录 A 第 3 段）：ctx 2048 时 PS DDR 合计 3,907.7 MiB，余 188.3 MiB；ctx 4096 时 4,060.7 MiB，余 35.3 MiB，此时运行时必须不超过 67.3 MiB。

### 2.3 Linux 下的两种闭合

留在现有 Linux 镜像时，`budget` 的保守口径（OS 350 + 运行时 300）照样适用。

**布局 B（保底）：注意力投影与 lm_head 用 W4，FFN 用 W3，嵌入表 W4 进 PL DDR。**

| 数据 | 位置 | 字节数 | 依据 |
|---|---|---|---|
| 注意力投影，W4 | PS DDR | 778,567,680 B | 🟡 |
| FFN，W3 | PS DDR | 2,123,366,400 B（2,025.0 MiB） | 🟡 5,435,817,984 ÷ 128 × 50 |
| norm，F32 | PS DDR | 1,232,896 B | 📖 |
| lm_head，W4 | PS DDR | 320,888,832 B | 📖 |
| 权重合计 | PS DDR | 3,224,055,808 B（3,074.7 MiB），平均 3.4079 bit/权重 | 🟢 |
| 运行时 + KV | PS DDR | 314,572,800 + 80,216,064 B | 📖 `budget`（🟡 估算项） |
| **合计** | PS DDR | **3,618,844,672 B（3,451.2 MiB）≤ 3,550 MiB，余 103,600,128 B（98.8 MiB）** | 🟢 |
| 嵌入表，W4 | PL DDR | 320,888,832 B，余 206.0 MiB | 🟢 |

余量 98.8 MiB 最多够把 5 层 FFN 升回 W4（每层多 18,874,368 B，即 18.0 MiB；升 4 层后余 26.8 MiB）——升哪几层应由 DF-M1 的敏感度实测决定。如果 OS 预留取仓库文档的上限 800 MiB，余量变成 −351.2 MiB，不闭合。

**布局 C（条件闭合）：W4 全量，嵌入表改放 SD 卡，PL DDR 装满 512 MiB 权重。**

PS DDR 放 3,366,662,144 B（3,210.7 MiB）权重 + KV 80,216,064 B，剩给运行时的上限是 262.8 MiB（🟢 3,550 − 3,210.7 − 76.5）。`budget` 的运行时估算是 300 MiB，所以 C 要成立，必须实测出 PS 运行时开销不超过 262.8 MiB。本流派的激活与计算缓冲都在片上，这个数大概率远小于 300 MiB（🟡），但没测过。C 另外还依赖两件未验证的事：SD 卡上每 token 随机读一行 2,112 B 的延迟，以及 Linux 下 3.2 GiB 权重区的物理连续性（§4.6）。

**明确放不下的写法**（🟢）：

- W4 全量、嵌入表留 PL DDR（C3）：PS DDR 侧权重 + KV＝3,593.2 MiB，超过 PS 可用 3,550 MiB，运行时按 0 也差 43.2 MiB。
- lm_head 升 W8（A8）在 PS DDR 里放不下：权重 4,205,277,952 B（4,010.5 MiB）＋ KV ＋ 运行时超过 4,096 MiB。必须把 206.0 MiB 挪进 PL DDR 才闭合，此时余 183.0 MiB。
- 任何 W8A8 方案：8.20 GB（`budget` 的 `custom/INT8-per-channel`），`LlamaF 笔记:150` 已算过放不下。

### 2.4 派生布局（裸机下的提速写法）

| 布局 | 与 A 的差别 | PS DDR 权重 | PL DDR | PS DDR 余量 | 闭合 |
|---|---|---|---|---|---|
| A3 | PL DDR 再装 206.0 MiB 权重 | 3,516.7 MiB | 嵌入 306.0 + 权重 206.0＝512.0 MiB | 470.8 MiB | 🟢 |
| A2 | 嵌入表改放 SD 卡，PL DDR 装满 512.0 MiB 权重 | 3,210.7 MiB | 512.0 MiB | 776.8 MiB | 🟢 |
| A8 | lm_head 升 W8，206.0 MiB 挪进 PL DDR | 3,804.5 MiB | 512.0 MiB | 183.0 MiB | 🟢 |

三者都按运行时 32 MiB、ctx 1024 计（🟢 附录 A 第 3 段）。

### 2.5 敏感性

| 情形 | 对 A 的影响 | 性质 |
|---|---|---|
| 裸机下物理 4 GiB 里仍有 196 MiB 不可用（MemTotal 与物理容量之差，去向未查） | 余量 264.8 → 68.8 MiB；ctx 1024 仍闭合，ctx 2048 不闭合 | 🟡 |
| 每个张量基址对齐到命令粒度带来的填充 | 最多 253 × 64 KiB＝16,187,392 B（15.4 MiB，占权重 0.41%）；填充不被读取，只占容量 | 🟡 |
| OS 预留取 800 MiB（只影响 B、C） | B 余量 −351.2 MiB | 🟢 算式，🟡 前提 |
| KV 改 f16（ctx 不变） | A 的 KV 76.5 → 144 MiB，余量 197.3 MiB | 🟡 |
| Linux 下改用裸 shell 启动（`docs/archive/zcu102-os-quickstart-2026.md:92-99` 已有实测剧本） | OS 预留可能下降，未测；每省 100 MiB，B 的余量多 100 MiB、C 的运行时上限多 100 MiB | 🟡 |

### 2.6 小结

- 主推布局 A 闭合，余量 264.8 MiB，但闭合依赖「裸机」这个平台形态。
- 留在 Linux 时，W4 全量要么条件闭合（C），要么不闭合；保底是 B，代价是 FFN 的精度。

---

## 3 权重格式与压缩

### 3.1 格式定义：S-k

- **权重**：k bit 有符号对称量化，k ∈ {2, 3, 4}；沿收缩维每 128 个权重一组，每组 1 个 FP16 scale；无零点（与 Hummingbird 的「对称 4 bit」一致，`Hummingbird 笔记:50`）。
- **每组字节**：16k + 2，即 W4 66 B、W3 50 B、W2 34 B；W8 为逐通道 INT8 + FP16 scale（每行 cols + 2 B）。这与 `budget` 自定义格式的定义相同（W4、W8 两档与 `budget` 逐项相等 🟢）。
- **量化域**：±(2^(k−1) − 1)，scale = 组内最大绝对值 ÷ (2^(k−1) − 1)，−2^(k−1) 那个码不用。这样做是为了不溢出——LlamaF 的论文公式在四舍五入下会溢出 int8，仓库实现改成了 max÷127（📖 `LlamaF 笔记:52`、`:151`）。
- **宏（流式单位）**：16 组 = 2,048 个权重。前 32 B 是 16 个 FP16 scale，后面是权重：W4 共 1,056 B（1,024 B 权重），W3 共 800 B，W2 共 544 B。三者都是 16 B 的整数倍，**没有任何填充字节**。Qwen2.5 那篇的 AWQ_MACRO 每个宏带 96 bit 零填充，GS=64 时白搬 4.17%（📖 `Qwen2.5 笔记:76`），本方案不付这笔钱。
- **行**：K=4096 的行是 2 个宏（W4 2,112 B），K=12288 的行是 6 个宏（W4 6,336 B）。Qwen3-8B 的两个收缩维 4096 与 12288 都是 2,048 的整数倍（📖 `budget.params.config`）。
- **描述符携带格式码**：每个张量一个描述符，写明 k、行数、列数、基址、命令粒度。同一个硬件可以混用 W4／W3／W2，所以布局 B 的混合位宽不需要两套权重通路。

### 3.2 量化方法

| 阶段 | 方法 | 依赖 | 说明 |
|---|---|---|---|
| 第一步 | RTN（就近取整），从现成的 Q8_0 GGUF 出发 | 只有 numpy；Q8_0 文件 8,709,518,112 B（📖 `budget`） | 现在就能做。质量是下界 |
| 第二步 | GPTQ 对称 W4（Hummingbird 的选择），或 AWQ 的激活感知缩放后再做对称量化 | 需要带 GPU 的框架；本机现在没有（`探针报告` §3、§10） | 质量目标 |

为什么第一步只能是 RTN：主机 Python 环境只有 numpy，torch 没装（`探针报告` §2）。校准类量化都要 torch。

**激活**：INT16 定点，每张量一个 2 的幂缩放（W4A16）。Hummingbird 用的是 INT24 定点激活（📖 `Hummingbird 笔记:105`），思路相同——权重低比特、激活保持高精度。乘积 int16 × int(k) 不超过 21 bit，累加 128 个不超过 28 bit，int32 够用（🟡）。

**KV**：q8_0，32 个值一块、一块一个 FP16 scale，与 `budget` 的 KV 口径一致。每行 128 个 int8 + 4 个 scale = 136 B，每个 token 写 36 层 × 8 头 × 2 × 136 B = 78,336 B（🟢 与 `budget.kvCache.perTokenBytes.q8_0` 相等）。

**嵌入表**：与 lm_head 同格式（W4，每行 2,112 B）。

**norm 类张量**：F32 保留，1,232,896 B。

### 3.3 MEADOW 的无损去重：只设一道实测门

MEADOW 的 weight packing 在单矩阵消融里是 2.63×，但在整层实测里 MLP 只有 1.72×、注意力 1.29×（📖 `MEADOW 笔记:148`、`:151`）；论文没给 chunk 长度，内部数字对不上（`:188`）。对 4 bit 数据，长 chunk 几乎不会重复，收益很可能是 1.0×（🟡 推断）。所以只设一道廉价门：

- **DF-G0**：在 DF-M1 产出的 S4 权重上，按 C = 8／16／32／128 个权重切 chunk，统计每张量的 unique chunk 数，算整模型的去重比（主机、numpy、确定性命令）。
- 去重比不到 1.15× 就不做（🟡 门限是建议值）。要做的话，片上解包逻辑（MEADOW 的 WILU）才立项。

### 3.4 精度验收方法

本方案没有任何精度数字，以下是方法和建议门限（🟡，待 DF-M1 跑出基线后由总架构师定）。

1. **黄金模型**：numpy 整数前向——逐层从 S-k 反量化，按与 PL 相同的位宽（INT16 激活、int32 累加、FP16 scale）计算。它同时是 HLS C 仿真的比对对象。
2. **困惑度**：WikiText-2-raw test 前 2,048 个 token，ctx 1024，逐 token。基线是同一份 Q8_0 权重走同一前向。建议门限：S4 全量 ≤ 1.08 × 基线；布局 B 的混合 ≤ 1.25 × 基线。
3. **交叉核对**：在 WSL 里原生编译仓库自带的 llama.cpp 源码（`chipdoctor/deploy/src/llama.cpp`，`勘察报告` §2-D；WSL 有 gcc 16.2.1、cmake 4.5.0，`探针报告` §6），用 Q8_0 跑固定 prompt，与 numpy 前向比 logits。
4. **位级等价**：HLS C 仿真与黄金模型对单层逐位一致（整数数据通路应当精确相等）。
5. **端到端**：PL 输出与黄金模型的 logits，建议 max 绝对偏差 ≤ 0.05、256 个 token 的 top-1 一致率 ≥ 99%（查表实现的超越函数有误差）。
6. **板上**：沿用 G3 的 10 条固定 prompt，格式合法率 ≥ 80%（📖 `docs/archive/zcu102-edge-inference-test-plan-2026.md:37-38`）。

---

## 4 PS／PL 分工与数据通路

### 4.1 算子归属

| 算子 | 归属 | 说明 |
|---|---|---|
| BPE 分词、detokenize | PS | 见 §4.6 的阶段划分 |
| 调度 | PL 命令序列器 + PS 每 token 三个寄存器写 | 见 §4.3 |
| 嵌入查表 | PL | 从 PL DDR 读 1 行 2,112 B |
| RMSNorm（每层 2 次 + 末尾 1 次） | PL 标量单元 | F32 norm 权重 |
| q/k/v 投影 | PL 乘加阵列 | 拼成一个 6,144 行的描述符，共用一次 x 装载 |
| q_norm／k_norm（逐头 128 维 RMSNorm） | PL 标量单元 | Qwen3 特有，Hummingbird 没有（`Hummingbird 笔记:187`） |
| RoPE（theta = 1e6） | PL 标量单元 | theta 取自 `tools/qwen3_8b_facts.json` 的 config |
| K／V 量化与写回 | PL | q8_0；K 在 k_norm 与 RoPE 之后写 |
| 注意力 QKᵀ、online softmax、ΣsV | PL | K、V 流过同一组 lane，见 §4.5 |
| o 投影、残差加 | PL | |
| gate/up 投影 | PL | 拼成一个 24,576 行的描述符 |
| SiLU·up、激活量化 | PL 标量单元 | |
| down 投影 | PL | K = 12,288 |
| lm_head | PL | 151,936 行 |
| 采样 | PS；greedy 之外的 top-k 预筛在 PL | logits 151,936 × FP16 = 303,872 B，经 HP 写通道写回 |

### 4.2 数据通路

```
PS DDR ─S_AXI_HP0..3（128-bit 读）→ 4×{地址发生器, 8 KiB BRAM FIFO} → 按序合并（512 bit/拍）
                                                                      │
PL DDR ─MIG DDR4（128-bit AXI，可选的第二输入，按行切分与上面并行）──┤
                                                                      ▼
                                             解包 → 256 lane（int16 × int(k) → int32）
                                                      → 组内和 × scale → 行和 × s_x → 标量单元 / x 缓冲

PS ─M_AXI_HPM0_FPD（仓库脚本里叫 M_AXI_GP0）→ AXI-Lite 控制寄存器
PL ─HP 写通道→ PS DDR：K／V 追加写（每 token 78,336 B）、logits（303,872 B）
```

- **四个 HP 口**。ZCU102 有 4 个 128-bit HP 口（任务给定；既有 BD 脚本注释「板卡预设已含默认 HP 配置，此处不改动」，`scripts/create_bd_llm_top.tcl:42-43`）。
- **列对齐发命令**。一条命令是 4 段连续的子命令，每个口一段，4 个口同时读同一个 DDR row 里的 4 段 column（Hummingbird 的做法，`Hummingbird 笔记:127-130`）。子命令长度、基址对齐、口数都做成寄存器可编程。
- **权重不需要细粒度重排**。子命令是连续段，权重镜像仍是线性存放；「重排」只剩每个张量的基址对齐到命令粒度。好处是上板重扫 BTT 时不用重新导出权重。
- **时钟**。目标 300 MHz（Hummingbird 与 DATE'25 在同族器件上的 HP 口时钟，`Hummingbird 笔记:23`、`:126`）；保底 250 MHz（M1 v4 的 C 综合估计是 2.92 ns，📖 综合口径，`rpt:23`，非布局布线结果）。两种时钟下口的合计上限分别是 19.20 与 16.00 GB/s，即峰值的 112.5% 与 93.8%（🟢 4 × 16 B × f）。**250 MHz 时口本身就是上限，利用率到不了 94%。** HP 口自身的频率上限本会话没查到（附录 B 第 7 条）。
- **lane 数**。64 B/拍 折成权重是 W4 124.1 个、W3 163.8 个、W2 240.9 个（🟢），所以 W4 至少 128 lane，W3 至少 164，W2 至少 241。取 256 lane 覆盖全部格式。Hummingbird 是 128 路配一条 19.2 GB/s 的 DDR（`Hummingbird 笔记:106-107`），算式相同。

### 4.3 命令与调度：PS 不在逐层路径上

decode 的算子顺序每个 token 都一样，所以命令表是静态的：36 层 × 7 个 GEMV + lm_head = 253 个描述符，每个 64 B，共 16 KiB，放在 BRAM 里（🟡）。PS 每个 token 只做四件事：

1. 写 `{token_id, 位置}`，写 START；
2. 等 DONE（轮询一个状态字）；
3. 读 top-k 候选并采样；
4. 拼接输出文本。

如果像 LlamaF 那样由 PS 逐算子启动，253 次 GEMV 加注意力，每次几十微秒的启动开销就是每 token 十几毫秒（🟡），在 290 ms 的 token 时间里占 5% 左右。全数据流把这部分清零。

### 4.4 片上缓冲

| 缓冲 | 大小 | 折 BRAM36 |
|---|---|---|
| x 激活（12,288 × int16），乒乓两份 | 48 KiB | 10.7 |
| 隐藏态 4096 × int16，三份（残差等） | 24 KiB | 5.3 |
| FFN 中间结果 12,288 × int16，两份 | 48 KiB | 10.7 |
| 注意力 score，4 个查询头 × 4096 × FP16 | 32 KiB | 7.1 |
| HP 读 FIFO，4 × 8 KiB | 32 KiB | 7.1 |
| 描述符表，253 × 64 B | 16 KiB | 3.5 |
| norm／q_norm／k_norm 权重与 RoPE 表（估） | 64 KiB | 14.2 |
| **合计** | **约 264 KiB** | **约 59（器件的 6.4%）** |

数字是 🟢（附录 A 第 7 段）；x 缓冲要分 bank 才能每拍供 256 个 lane 并发读，这一项的额外开销没算进去（🟡）。HP 读 FIFO 取 8 KiB 是为了盖住一次 DDR 刷新的停顿（🟡）。

### 4.5 KV 策略

- **格式**：q8_0，K、V 同档；ctx 默认 1024，裸机下最高 4096（§2.2）。
- **布局**：`[层][K 或 V][KV 头][位置]`。每行的 128 个 int8 与 4 个 scale 分开存放，保证 int8 那一段每行 128 B 对齐。
- **流式，不缓存**。每个 KV 头的 K 行按位置连续，直接流进 lane 阵列：一行 136 B 配 4 个查询头 × 128 = 512 次乘加，折 241 MAC/拍，不超过 256 lane（🟡）。V 行同理做 AXPY。所以注意力阶段取数照样是线速，不需要 Hummingbird 的 18 块 URAM。
- **流量**：ctx 1024 时每 token 读 80,216,064 B，是权重的 2.1%；ctx 4096 时 320,864,256 B，8.2%（🟢）。
- **精度**：q8_0 对 Qwen3 的影响没测过，列入 DF-M9。

### 4.6 平台形态：裸机为主，Linux 为辅

**(a) 裸机（布局 A 的前提）。** 现在能运行的 aarch64 编译器只有裸机链 `aarch64-xilinx-elf-gcc` 13.4.0；它能产出无 libc 的 ELF，但链接 glibc 程序失败（`探针报告` §5）。裸机形态与这个工具链状况是吻合的：它本来就不需要 glibc 程序。需要自己解决的有四件：SD 卡与 FAT 文件系统驱动（Xilinx standalone BSP 通常带这类驱动，本会话没核实；Hummingbird 的 Fig. 10 用的是 `ff.h`，笔记判断它是 FatFs，`Hummingbird 笔记:103`）；DDR 高地址访问（4 GB 里只有低 2 GB 在 32 位地址空间，`docs/archive/zcu102-board-bringup-guide.md:415`；AArch64 代码按 64 位地址访问不成问题，HP 口一侧的地址宽度要在 DF-M5 的工程里确认，未核实）；分词；启动链。启动链有两条路可试，都未验证：

- 在 U-Boot 提示符下 `fpga load` 加载比特流、`bootelf` 跳到应用，适合早期实验；
- 用 `bootgen` 重组 BOOT.BIN（`E:\Vivado\2026.1\Vivado\bin\bootgen.bat` 在位，🟢 只列了目录，没运行）。

**(b) Linux（标定与退路）。** 现有镜像能继续用，但有两个未验证点：

- **权重区的物理连续性**。列对齐要求 4 个口读同一个 DDR row 的相邻段，所以 3.2 GiB 权重必须是物理连续的大块。可选做法：在 `extlinux.conf` 的内核参数里加 1 GiB 大页（文件只有三行，`docs/archive/zcu102-os-quickstart-2026.md:29-31`；内核是否编入大页支持未核实）；或者设备树覆盖加 UIO；最差是按 4 KiB 页做散列表，那样列对齐基本失效。
- **控制程序**。没有 Linux 交叉编译器。可选做法：板上 python3 配 `chipdoctor/tools/regio.py`（镜像含 python3 的说法出自 `探针报告` §10，板上没核实）；或者用裸机链以 `-nostdlib -static` 产出一个直接发 `svc` 的静态 ELF（探针已证明该链能产出无 libc 的 aarch64 ELF，`探针报告` §5；在 Linux 下能否运行没验证）。

**(c) 决策点 DF-D2。** DF-M7 裸机启动验证通过就走布局 A；不通过就留在 Linux，取布局 B，并在 DF-M6 实测运行时开销后判断能否上 C。

### 4.7 资源估算（全部 🟡，未经综合）

| 资源 | 估算 | 依据 | 器件总量（📖 `rpt:66`） |
|---|---|---|---|
| DSP48E2 | 136–512 | M1 v4 的 32 lane 用了 17 个 DSP（综合口径，`rpt:77`），即 HLS 已经把乘法器打包；按线性外推 256 lane 约 136 个，留足余量到 512 | 2,520 |
| LUT | 40k–60k | M1 v4 核心实例 5,890 LUT（`rpt:77`）线性外推约 47k；Hummingbird 整个 IP 是 18,355 LUT（SpinalHDL、128 lane，`Hummingbird 笔记:29-36`） | 274,080 |
| BRAM36 | 不超过 150 | §4.4 的 59 个，加 x 缓冲分 bank 与写通道的余量 | 912（`rpt:66` 记 BRAM_18K 1,824） |
| URAM | 0 | KV 不缓存 | 报告写可用 0，仓库文档写 27.6 Mb（`docs/archive/zcu102-edge-inference-test-plan-2026.md:62`），两者不符，原因未查（`勘察报告` §5-H）；本方案不依赖 URAM |

PL DDR4 的 MIG 有板卡预设可用：Vivado 2026.1 的板卡文件里，`preset.xml` 有 `CONFIG.C0.DDR4_MemoryPart = MT40A256M16GE-075E`，`board.xml` 的元件名是 `ddr4_sdram`（🟢 附录 B 第 4 条）。预设里的时钟与位宽没读到。

---

## 5 性能模型

全部是 🟡 模型，没有任何上板数据。脚本见附录 A。

### 5.1 decode 每 token 字节数（布局 A，ctx 1024）

| 流向 | 字节 | 说明 |
|---|---|---|
| PS DDR 读：权重 | 3,903,533,056 | 📖 `budget` 的 `custom/INT4-g128` 非嵌入层与 lm_head 两项之和；再加上嵌入 1 行 2,112 B 就等于它的 `bytesPerToken` 3,903,535,168 B |
| PS DDR 读：KV | 80,216,064 | 📖 `budget` |
| PS DDR 写：K／V 追加 | 78,336 | 🟢 |
| PS DDR 写：logits | 303,872 | 🟡 |
| PL DDR 读：嵌入 1 行 | 2,112 | 🟡 |

逐算子（利用率 80%，即 13.648 GB/s）：

| 算子 | 36 层合计 | 每 token 耗时 |
|---|---|---|
| q 投影 | 297.0 MiB | 22.8 ms |
| k 投影 | 74.2 MiB | 5.7 ms |
| v 投影 | 74.2 MiB | 5.7 ms |
| o 投影 | 297.0 MiB | 22.8 ms |
| gate 投影 | 891.0 MiB | 68.5 ms |
| up 投影 | 891.0 MiB | 68.5 ms |
| down 投影 | 891.0 MiB | 68.5 ms |
| lm_head | 306.0 MiB | 23.5 ms |
| 合计 | 3,722.7 MiB | 286.0 ms |

FFN 占每 token 权重流量的 72%（🟡 3 × 68.5 ÷ 286.0）。

### 5.2 带宽假设

| 量 | 取值 | 性质 |
|---|---|---|
| PS DDR 峰值 | 17.06 GB/s | 📖 本板出厂条是 PC4-2133（`docs/archive/zcu102-edge-inference-test-plan-2026.md:63`）。文献里另有两个数：Hummingbird Table V 给 ZCU102 标 19.2 GB/s（`Hummingbird 笔记:160`），DATE'25 的 Table II 标 21.3 GB/s（`DATE'25 补充笔记:139`）。三份笔记互相不一致，以板上实测为准 |
| 利用率 | 55 / 80 / 94% 三档 | 任务给定口径；94% 与 Hummingbird 的实测一致（`Hummingbird 笔记:143`） |
| 口的合计上限 | 300 MHz 时 19.20 GB/s；250 MHz 时 16.00 GB/s | 🟢 4 × 16 B × f |
| PL DDR | 峰值 4.8 GB/s，按 80% 效率取 3.84 GB/s | 📖 估值为 `docs/archive/hummingbird-zcu102-llm-deployment.md:32`；效率是 🟡；未实测 |
| PS 与气泡 | 每 token 1.5 ms | 🟡 算子之间的标量处理与 PS 的采样 |

### 5.3 预期 tok/s（ctx 1024）

每 token 时间 = max（PS DDR 权重流时间，PL DDR 权重流时间）+ KV 读取时间 + 1.5 ms。

| 布局 | 55% | **80%** | 94% | PS DDR 权重流 @80% |
|---|---|---|---|---|
| **A 裸机 W4 全量** | 2.35 | **3.41** | 4.00 | 286.0 ms |
| A3（PL DDR 池 206 MiB） | 2.48 | 3.60 | 4.23 | 270.2 ms |
| A2（PL DDR 池 512 MiB，嵌入在 SD 卡） | 2.71 | 3.94 | 4.62 | 246.7 ms |
| A8（lm_head W8） | 2.30 | 3.34 | 3.92 | — |
| B Linux，FFN W3 | 2.83 | 4.10 | 4.82 | 236.2 ms |
| C Linux，W4 全量 + PL DDR 池 | 2.71 | 3.94 | 4.62 | 246.7 ms |

- 布局 A 在 80% 档的时间构成：权重 286.0 ms（97.5%）、KV 5.9 ms（2.0%）、PS 与气泡 1.5 ms（0.5%）。
- **预期值取 3.41 tok/s。** 理由是 80% 档：Hummingbird 的前作没做列对齐时是 84.5%（`DATE'25 补充笔记:117-120`），把 80% 当第一版实现的可信值。
- 第二带宽池的前提是 PL DDR 的有效带宽不被卡住：A2 要 PS DDR 权重流时间内读完 512 MiB，等价于 PL DDR 有效带宽不低于约 2.2 GB/s（🟡 536,870,912 B ÷ 246.7 ms）；3.0 GB/s 时被完全隐藏，2.0 GB/s 时 PL DDR 成为瓶颈。
- ctx 的影响（布局 A，80% 档）：1024 → 3.41；2048 → 3.34；4096 → 3.22 tok/s（🟢 附录 A）。
- 带宽口径的影响（布局 A，只算权重）：峰值取 17.06 时 2.40 / 3.50 / 4.11 tok/s（与 `budget` 的 `custom/INT4-g128.tokPerSecUpperBound` 相等 📖）；取 19.2 时 2.71 / 3.93 / 4.62；取 21.3 时 3.00 / 4.37 / 5.13。

### 5.4 与论文实测数字对照

| 工作 | 平台与模型 | decode | 带宽与利用率 | 口径 | 出处 |
|---|---|---|---|---|---|
| Hummingbird | KV260，LLaMA3-8B，W4 | 4.8 tok/s | 19.2 GB/s，94% | 论文称上板实测；短上下文，prefill:decode = 32:32 | `Hummingbird 笔记:141-148` |
| Hummingbird 的权重搬运 | KV260 | 3690 MB / 202 ms | 18.27 GB/s，峰值的 95.1% | 上板实测 | `Hummingbird 笔记:153-155` |
| DATE'25 前作（补充） | KV260，LLaMA2-7B，W4A16 | 4.9 tok/s | 84.5% | 上板实测 | `DATE'25 补充笔记:117-120` |
| LlamaF | ZCU102，TinyLlama-1.1B，W8 | 1.33–1.48 tok/s | 单口 2.4 GB/s 打满 | 上板实测；时钟是作者仓库口径 | `LlamaF 笔记:121-126`、`:29-30` |
| On-Device Qwen2.5 | KV260，Qwen2.5-0.5B，AWQ INT4 | 5.1 tok/s | 无 | **协同仿真** | `Qwen2.5 笔记:90`、`:140` |
| Lembda | KV260，Qwen2.5-0.5B，W4A8 | 9.7857 tok/s | 无 | 仅摘要，poster 轨 | `Lembda 笔记:69`、`:78` |
| MEADOW | ZCU102，OPT-1.3B，W8A8，设定带宽 12 Gbps | 约 1.8–1.9 tok/s | — | 读图值，延迟更像解析模型 | `MEADOW 笔记:117-120`、`:195` |
| **本方案 A** | ZCU102，Qwen3-8B，W4 | 2.35 / 3.41 / 4.00 tok/s | 17.06 GB/s × 55 / 80 / 94% | 🟡 模型 | §5.3 |

对照读法：

- 没有任何一篇论文在 ZCU102 上跑过 8B 模型。Hummingbird 笔记自己给 Qwen3-8B 在 ZCU102 的估算是 4.2 tok/s（17.06 × 93% ÷ 3.784 GB，不含 scale，`Hummingbird 笔记:200`）；本方案含 scale 是 4.11 tok/s（94%，只算权重），两者一致。
- 按 Hummingbird 的归一化口径（折到 7B）折算，本方案 80% 档是 3.41 × 8.19 ÷ 7 = 3.99 tok/s（🟡），对 KV260 的 5.48（`Hummingbird 笔记:144`）。差距来自峰值带宽（17.06 对 19.2）和利用率假设（80% 对 94%）。
- Qwen3-8B 的 lm_head 没有与嵌入表绑定，比 LLaMA3-8B 多一整块每 token 都要读的权重。Hummingbird 笔记推测论文的 3690 MB 里已经含 INT4 的 lm_head（`:209`），但论文没写。

### 5.5 prefill

本流派的引擎是 GEMV 结构，prefill 是它的固有弱项。Hummingbird 没有报告 prefill 吞吐，DATE'25 明写「牺牲 prefill 性能」（`Hummingbird 笔记:162`；`DATE'25 补充笔记:124`）。

- **默认做法**：逐 token 处理，速度与 decode 相同（≈ 3.4 tok/s）。256 个 token 的 prompt 要约 75 s（🟡），只能算功能可用。
- **可选增强（T 路激活复用）**：每个权重读进来之后乘 T 个激活向量，乘法器数变成 256 × T。T=4 需 1,024 个乘法器（DSP 的 40.6%），约 13.5 tok/s；T=8 需 2,048 个（81.3%），约 27.0 tok/s（🟡：每遍权重流 286.0 ms + 10 ms 的注意力与开销，出 T 个 token）。再往上受 DSP 数限制。
- **为什么不借 PS**：A53 是 ARMv8.0，没有 dotprod（`chipdoctor/deploy/out/aarch64-master/BUILD-INFO.md:29`，`勘察报告` §2-D）；仓库唯一的板上数据是 Qwen3-4B 的 prompt 1.1 t/s（`bench/board/bench-sweep-20261027.log:76`，没记 ctx 与线程数）。据此推断 PS 做 prefill 不会比 PL 逐 token 快（🟡，只有一个没记口径的板上点）。

### 5.6 线速与算力校核

- **线速下限**：布局 A 每 token 的权重流是 60,973,440 拍（🟢 3,902,300,160 B ÷ 64 B），300 MHz 下 203.2 ms，250 MHz 下 243.9 ms。这两个数是口不打嗝时的下限；实际时间由 DDR 决定（80% 档 286.0 ms）。
- **算力**：每 token 线性层 7,568,097,280 次乘加，折 124.1 MAC/拍（🟢），256 lane 在 250 MHz 有 64 GMAC/s，足够。
- **DSP**：256 lane 若一个乘法器占一个 DSP 是 256 个（10.2%）；M1 v4 的综合结果显示 HLS 会打包，实际应更少。

---

## 6 里程碑

编号前缀 DF（dataflow），不与仓库既有的 M／WP／R／G／P／T／H 混用（`勘察报告` §6.9）。「现在能否执行」一栏：✅ 主机侧现在可做；🔶 有依赖；⬜ 只能上板或依赖未验证的环境。

依赖链：DF-M0 → DF-M1 → DF-M2 → DF-M3 → DF-M4 → DF-M5 → {DF-M6，DF-M7} → DF-M8 → DF-M9 → DF-M10。

### DF-M0 账本脚本化 ✅（部分已完成）

- **交付物**：把附录 A 的模型并入 `tools/qwen3_8b_budget.py`，新增 S-k 格式档位与布局记账。
- **验收**：默认参数下原字段逐对象不变。命令（本会话已对现有计算器跑过，结果一致）：
  ```
  uv run --frozen --no-sync --project hls4ml python tools/qwen3_8b_budget.py --facts tools/qwen3_8b_facts.json --memtotal-mb 3900 --pl-ddr-mb 512 --os-reserve-mb 350 --runtime-overhead-mb 300 --ctx 1024 --kv q8_0 --out <临时文件>
  ```
  然后用 Python 比较两个 JSON 对象是否相等。本会话结果：`identical JSON objects: True | variants: 41 41`（🟢）。

### DF-M1 权重产物与精度基线 ✅

- **交付物**：numpy 版 GGUF 读取器、S-k 量化器、整数前向；分层 `.bin` 与清单（字节数、md5）；困惑度表；DF-G0 的去重比。
- **依赖**：DF-M0；下载 `Qwen/Qwen3-8B-Q8_0.gguf`（8,709,518,112 B，📖 `budget`），F 盘余 43.8 GiB（`探针报告` §8），够用。
- **验收**：
  1. 产物字节数与 §2 的表逐项相等（布局 A 的 PS DDR 权重 3,903,533,056 B）；
  2. 反量化误差不超过半个 scale（按定义成立，脚本断言）；
  3. §3.4 的困惑度比值；DF-G0 的去重比。

### DF-M2 HLS 线速 GEMV 核 ✅

- **交付物**：新目录 `hls/w4_gemv/`（另起目录，不覆盖 M1 v4，`勘察报告` §6.5）：`w4_gemv.cpp`、`w4_gemv_tb.cpp`、`w4_gemv.cfg`、`run_hls.py`、`reports/`、`RESULTS.md`。四个 `m_axi` 128-bit 口，子命令长度运行时可编程，按序合并，解包，256 lane。
- **依赖**：DF-M1 提供一个真实张量的测试向量（建议 `blk.0.ffn_gate`，12,288 × 4,096）。
- **验收**（命令形式照 `hls/gemv/RESULTS.md:54-61`）：
  ```
  cmd /d /c "chcp 65001 & set PYTHONUTF8=1 & E:\Vivado\2026.1\Vitis\bin\vitis.bat -s hls\w4_gemv\run_hls.py"
  ```
  日志出现 `CSIM PASSED`，且与黄金模型逐位一致；综合报告里流循环 II=1，Estimated ≤ 3.33 ns（目标）或 ≤ 4.00 ns（保底），DSP ≤ 512，LUT ≤ 70k。
- **说明**：本会话没有跑这一步，DF-M2 的资源与时序数字全部是 §4.7 的估算。

### DF-M3 标量单元与注意力核 ✅

- **交付物**：`hls/w4_spu/`：RMSNorm、q_norm／k_norm、RoPE、online softmax、SiLU·up、激活量化、K／V 量化。
- **验收**：C 仿真对黄金模型的误差在 §3.4 第 5 条的范围内；综合后 Estimated 满足时钟目标。

### DF-M4 整层模型与周期账 ✅

- **交付物**：`hls/w4_layer/` 整层 C 仿真；从各综合报告汇总每 token 拍数。
- **验收**：36 层前向与黄金模型比对通过；每 token 拍数合计不超过 1.05 × 60,973,440（即气泡不超过 5%）。

### DF-M5 Vivado 工程与比特流 🔶

- **交付物**：`scripts/create_bd_df_top.tcl`（新脚本，不改 `scripts/create_bd_llm_top.tcl`，`勘察报告` §6.6）：使能 S_AXI_HP0–3、挂四个 `m_axi`、AXI-Lite 接 M_AXI_HPM0_FPD、可选的 PL DDR4 MIG；输出比特流与 XSA。
- **验收**：`vivado -mode batch -source scripts/create_bd_df_top.tcl` 退出码 0；WNS ≥ 0；资源报告在 §4.7 的预算内。
- **依赖**：DF-M2、DF-M3。**Vivado 的许可是否有效没有验证过**（`探针报告` §1.2）。

### DF-M6 板上标定（Linux 现有镜像）⬜

- **依赖**：板卡可达；DF-M5。
- **测量步骤**：
  1. `bash tools/board_ssh.sh 'grep -E "MemTotal|MemAvailable" /proc/meminfo'`，记空载值，得到 OS 实占。
  2. 用裸 shell 启动剧本（`docs/archive/zcu102-os-quickstart-2026.md:92-99`）再测一次。
  3. 按列对齐模式让 PL 读完一段 1 GiB 的区，从周期计数器算 GB/s。扫描矩阵：子命令长度 {1, 2, 4, 8, 16, 32, 64} KiB × 口数 {1, 2, 4} × 基址对齐 {4 KiB, 64 KiB} × 时钟 {250, 300 MHz}。
  4. PL DDR 走 MIG 测同样一段。
  5. 交叉核对：tmpfs `dd`（`docs/archive/zcu102-edge-inference-test-plan-2026.md:210`）。
- **验收**：扫描表完整，每点三次取中位数；最优利用率 ≥ 84%（DF-G3 的通过线），目标 ≥ 93%。结果回填 `bench/RESULTS-QWEN3-8B.md`（`勘察报告` §6.3）。

### DF-M7 裸机启动验证 ⬜

- **依赖**：板卡可达；DF-M5；WSL 里的裸机链。
- **测量步骤**：
  1. 主机：用 `aarch64-none-elf-gcc` 链一个带 newlib 的最小程序，确认能链接（探针只验证过无 libc 的 ELF）。
  2. 板上 U-Boot 提示符：`fatload mmc 0:0 <addr> df.bit`，`fpga load 0 <addr> ${filesize}`。
  3. `fatload mmc 0:0 <addr> df_app.elf`，`bootelf <addr>`。
  4. 应用依次做：UART 输出、PL 控制寄存器读写回读、DDR 抽样读写（覆盖到 0xFFFF_FFFF）、SD 卡读一个 64 MiB 文件并与主机 md5 比对。
- **验收**：五项全过 → 走布局 A。任一项不过 → 留在 Linux，走布局 B（决策点 DF-D2）。

### DF-M8 端到端 decode ⬜

- **依赖**：DF-M6；DF-M7（或其 Linux 替代）。
- **测量步骤**：按仓库计时纪律（预热 1 次，每点重复 3 次取中位数，prefill 与 decode 分开报，显式给 ctx，`docs/archive/zcu102-edge-inference-test-plan-2026.md:208-216`），生成 256 token，ctx 取 512／1024／2048，裸机下加 4096。
- **验收**：ctx 1024 的 decode ≥ 2.9 tok/s（相当于利用率 ≥ 68%，建议线 🟡）；目标 3.4；上界 4.0。

### DF-M9 板上精度门 ⬜

- **测量步骤**：让 PL 对固定文本逐 token 输出 logits，由 PS 送回主机算困惑度，与 DF-M1 的数字比；再跑 G3 的 10 条 prompt。
- **验收**：板上困惑度与黄金模型相差不超过 2%；格式合法率 ≥ 80%。

### DF-M10 增强 ⬜

按收益排序：PL DDR 第二带宽池（A3 → A2）；lm_head 升 W8（A8）；prefill 的 T=8 激活复用；GPTQ 量化（依赖带 GPU 的框架）。每项单独测、单独回填。

---

## 7 风险与最可能失败的地方

按「最可能让这条路线失败」排序。

| # | 风险 | 失败征兆 | 影响 | 对策 |
|---|---|---|---|---|
| DF-R1 | **裸机启动链走不通**：BOOT.BIN 重组、U-Boot 跳转、SD 驱动、newlib 链接，四件都没验证 | DF-M7 任一步失败 | 布局 A 不成立，W4 全量在 Linux 下不闭合 | 退到布局 B（FFN 降 W3，精度受损）；或 DF-M6 实测后试布局 C |
| DF-R2 | **板上带宽利用率上不去**：ZCU102 的 DDR 行列映射未知；250 MHz 时口上限只有 93.8%；HP 口频率上限没查到 | DF-M6 最优利用率低于 84% | tok/s 按利用率线性下降，55% 档只有 2.35 | 子命令长度、口数、对齐全部可编程，上板扫；权重不用重导出 |
| DF-R3 | **低比特精度不够**：现在只能做 RTN，没有校准类量化；布局 B 的 FFN 只有 3.125 bit/权重 | DF-M1 的困惑度比值超门限 | 模型质量不可接受 | 布局 A 保住 W4 全量；装带 GPU 的框架后上 GPTQ；3 bit 换成片上 8 项码本（字节不变）作为备选 |
| DF-R4 | **256-lane 线速内核的时序与资源**：没跑过综合；4 口按序合并对单口停顿敏感；300 MHz 没经过布局布线 | DF-M2 的 Estimated 超 3.33 ns 或 II > 1 | 退到 250 MHz，利用率上限 93.8% | FIFO 加深；改成 4 个各自带 FIFO 的独立单元；用 M1 v4 的扁平化段循环经验（`hls/gemv/RESULTS.md:38-42`） |
| DF-R5 | **工程量**：标量单元（softmax、RoPE、q_norm／k_norm、量化）、命令序列器、K／V 流式通路都要从零写；论文没有开源代码（`Hummingbird 笔记:16`）；没有 PS 回退路径 | DF-M3、DF-M4 拖期 | 交付晚于另两个流派 | 先打通单个 GEMV 与单层；裸机分词放到最后，之前用主机预分词 |
| DF-R6 | **Linux 下权重区的物理连续性**（只在退路里出现）：大页、UIO 都没验证 | DF-M6 第 3 步在散列页上测不出列对齐收益 | 退路 B 的速度受损 | 列对齐退化到 84% 一档仍可接受；最差按 4 KiB 散列表 |
| DF-R7 | **Vivado 许可与比特流**：没验证 | DF-M5 起不来 | 一切上板工作停摆 | DF-M5 提前到 DF-M2 之后立刻试一次最小工程 |
| DF-R8 | **prefill 慢**：GEMV 结构的固有短板 | 256 token 的 prompt 要 75 s | 交互体验差 | 这是本流派明确接受的代价（§8）；T=8 复用是可选增强 |
| DF-R9 | **裸机下 4 GiB 不全可用**或运行时超过 296.8 MiB | DF-M7 的 DDR 抽样写失败 | 布局 A 余量缩水，ctx 上限下降 | 余量 264.8 MiB；缩到 68.8 MiB 时 ctx 1024 仍闭合（§2.5） |
| DF-R10 | **PL DDR 带宽未知**，只有「4.8 GB/s 量级」的估计 | DF-M6 第 4 步低于 2.2 GB/s | 第二带宽池收益消失，A2 退回 A 的 3.41 tok/s | A 本身不依赖 PL DDR 带宽，只读 1 行 |
| DF-R11 | **q8_0 KV 对 Qwen3 的精度影响**没测；长上下文时 KV 流量占 8.2% | DF-M9 困惑度偏差 | ctx 4096 时质量或速度下降 | KV 改 f16 时 A 仍闭合（余量 197.3 MiB，§2.5） |
| DF-R12 | **分词**：Qwen 的 BPE 需要正则预分词，裸机下没有现成实现 | DF-M10 之前只能用主机预分词 | 不满足「PS 负责分词」的字面要求 | 分阶段：先主机预分词，再移植 |

最可能失败的是 DF-R1 与 DF-R2 的叠加：裸机启动不通、Linux 下 W4 又放不下，最终只能以 FFN W3 的布局 B 交付，精度和速度都不如论文形态。

---

## 8 明确不做什么

- **不在 PS 上做任何逐层算子。** 不走 LlamaF、Lembda 那种「PL 做 GEMV、注意力与非线性留 PS」的分工。
- **不用 llama.cpp 的 K-quant 当 PL 数据面格式。** Q4_K_M 文件 5.03 GB，按 `budget` 放不下；它的 6 bit 子缩放对硬件不友好。llama.cpp 保留为主机侧参考实现与板上功能对照。
- **不做 W8A8。** LlamaF 的方案要 8.20 GB（`budget` 的 `custom/INT8-per-channel`）。
- **不做双核张量并行。** Hummingbird 在 ZCU104 上的形态要求每块内存放得下半个模型，ZCU102 的 PL DDR 只有 512 MB。
- **不做 MEADOW 的 TPHS 与 LUT 乘法器；weight packing 只在 DF-G0 达标后才立项。**
- **不照搬 On-Device Qwen2.5 的 FP32 PE。**
- **不做 SD→PL 直写的嵌入驱动改造**（首版）。嵌入表放 PL DDR。
- **不改 llama.cpp 内核**（`docs/archive/survey-2026.md:50` 的既定决策），**不改 Qwen 家族测试矩阵**（`docs/archive/survey-2026.md:5`），**不改既有文档**。
- **不在本方案里重出 PetaLinux 镜像。** 环境不可用（`探针报告` §4、§10）；Linux 形态只用现有镜像。
- **不追求既有 M2／M3 的 8 与 15 tok/s**，那是 0.6B 模型的口径。
- **不做量化感知训练、剪枝、低秩分解。**
- **不在没有板上数据时承诺任何 tok/s。** 本文所有 tok/s 都是模型值。

---

## 附录 A 复算脚本（本会话实跑）

把下面内容存成任意路径的文件，在仓库根目录运行 `uv run --frozen --no-sync --project hls4ml python <文件>`。脚本只读 `tools/qwen3_8b_budget.py`、`tools/qwen3_8b_facts.json`、`build/qwen3-8b/budget.json`，不写任何文件。本次运行退出码 0；§2 与 §5 的 🟢 数字都出自它的输出。

```python
# PL 全数据流方案：内存账 + 性能模型（只读仓库文件，不写任何文件）。在仓库根目录 F:/FPGA 下运行：
#   uv run --frozen --no-sync --project hls4ml python <本文件>
import importlib.util, json, sys
sys.stdout.reconfigure(encoding="utf-8")
spec = importlib.util.spec_from_file_location("b", "tools/qwen3_8b_budget.py")
b = importlib.util.module_from_spec(spec); spec.loader.exec_module(b)
facts, _ = b.load_facts("tools/qwen3_8b_facts.json")
P = b.derive_params(facts["config"]); B = json.load(open("build/qwen3-8b/budget.json", encoding="utf-8"))
MB = 1048576; L, V, H, M = P["L"], P["V"], P["H"], P["matrix"]; NORM = P["norms"] * 4
def tb(t, k):                                  # 张量 t 在 L 层的字节数；k bit 对称分组 g128 + fp16 scale；k=8 为逐通道
    r, c = M[t][0], M[t][1]; return L * r * ((c + 2) if k == 8 else (c // 128) * (16 * k + 2))
def vb(k): return V * ((H + 2) if k == 8 else (H // 128) * (16 * k + 2))     # 嵌入表 / lm_head
ATT, FFN = ["attn_q", "attn_k", "attn_v", "attn_o"], ["ffn_gate", "ffn_up", "ffn_down"]
grp = lambda ts, k: sum(tb(t, k) for t in ts)
MEMTOTAL, PLDDR, PSUS = B["budget"]["memtotalBytes"], B["budget"]["plDdrBytes"], B["budget"]["psUsableBytes"]
RT, KV1, CTX = B["budget"]["runtimeOverheadBytes"], B["kvCache"]["perTokenBytes"]["q8_0"], B["inputs"]["ctx"]
PHYS, BMRT, PEAK = 4096 * MB, 32 * MB, 17.06e9
def tok(w_ps, w_pl=0, ctx=CTX, bpl=None):      # tok/s @ 利用率 55/80/94%；PL DDR 按 4.8 GB/s×0.8；KV 走 PS DDR；PS+气泡 1.5 ms
    o = []
    for u in (0.55, 0.80, 0.94):
        t = max(w_ps / (PEAK * u), (w_pl / (bpl * 0.8)) if w_pl else 0) + KV1 * ctx / (PEAK * u) + 1.5e-3
        o.append(1 / t)
    return o
def line(name, ps, pl, cap, extra, per_ps, per_pl=0, ctx=CTX, bpl=None, note=""):
    print(f"{name}: PS权重 {ps/MB:,.1f} MiB + 其它 {extra/MB:,.1f} MiB = {(ps+extra)/MB:,.1f} / 上限 {cap/MB:,.1f} MiB 余 {(cap-ps-extra)/MB:,.1f} | PL权重 {pl/MB:,.1f} / 512 MiB 余 {(PLDDR-pl)/MB:,.1f} | tok/s " + "/".join(f"{x:.2f}" for x in tok(per_ps, per_pl, ctx, bpl)) + f" {note}")

print("## 1 基数（budget.json）")
print(f"MemTotal {MEMTOTAL/MB:.0f} MiB; OS预留 {B['budget']['osReserveBytes']/MB:.0f} MiB; PS可用 {PSUS/MB:.0f} MiB; 运行时 {RT/MB:.0f} MiB; KV q8_0 {KV1:,} B/token x {CTX} = {B['budget']['kvBytes']:,} B ({B['budget']['kvBytes']/MB:.1f} MiB); PL DDR {PLDDR/MB:.0f} MiB; 峰值 {B['bandwidth']['peakGBps']} GB/s -> " + "/".join(f"{e:.3f}" for e in B['bandwidth']['effectiveGBps']) + " GB/s")
print("## 2 各组字节 (MiB): attn(q,k,v,o) / FFN(gate,up,down) / lm_head=嵌入表 ; bpw")
for k in (8, 4, 3, 2):
    bpw = (128 + 2) * 8 / 128 if k == 8 else (16 * k + 2) * 8 / 128
    print(f"W{k}: attn {grp(ATT,k)/MB:,.1f} | FFN {grp(FFN,k)/MB:,.1f} | lm_head {vb(k)/MB:,.1f} | bpw {bpw:.4f}")
print(f"norms F32 {NORM:,} B; 参数: attn {P['attention']:,} FFN {P['ffn']:,} lm_head {P['lmHead']:,} 嵌入 {P['embedding']:,}")
A_ps, A_pl = grp(ATT, 4) + grp(FFN, 4) + NORM + vb(4), vb(4)
v4 = next(x for x in B["variants"] if x["name"] == "custom/INT4-g128")
print(f"对账 custom/INT4-g128: 非嵌入层 budget {v4['nonEmbeddingBytes']:,} vs 本算 {grp(ATT,4)+grp(FFN,4)+NORM:,}; lm_head {v4['lmHeadBytes']:,} vs {vb(4):,}; 合计 {v4['bytes']:,} vs {A_ps+A_pl:,}; budget 每 token 读 {v4['bytesPerToken']:,} B, tok/s 上限 {v4['tokPerSecUpperBound']}")
print("## 3 布局")
for ctx in (1024, 2048, 4096):
    line(f"A  裸机 W4全量 ctx={ctx}", A_ps, A_pl, PHYS, KV1 * ctx + BMRT, A_ps, 0, ctx, note=f"[运行时估 {BMRT//MB} MiB]")
print(f"A  运行时上限: ctx1024 { (PHYS-A_ps-KV1*1024)/MB:,.1f} MiB ; ctx4096 {(PHYS-A_ps-KV1*4096)/MB:,.1f} MiB")
A2_pl = PLDDR - A_pl
line("A3 裸机 W4全量+PL DDR 池(嵌入留 PL DDR)", A_ps - A2_pl, A_pl + A2_pl, PHYS, KV1 * CTX + BMRT, A_ps - A2_pl, A2_pl, bpl=4.8e9, note=f"[PL DDR 池 {A2_pl/MB:,.1f} MiB]")
line("A2 裸机 W4全量+PL DDR 池(嵌入住 SD 卡)", A_ps - PLDDR, PLDDR, PHYS, KV1 * CTX + BMRT, A_ps - PLDDR, PLDDR, bpl=4.8e9)
A8_ps = A_ps - vb(4) + vb(8)
line("A8 裸机 W4+lm_head W8 (206.0 MiB 挪到 PL DDR)", A8_ps - A2_pl, A_pl + A2_pl, PHYS, KV1 * CTX + BMRT, A8_ps - A2_pl, A2_pl, bpl=4.8e9)
B_ps, B_pl = grp(ATT, 4) + grp(FFN, 3) + NORM + vb(4), vb(4)
line("B  Linux attn W4/FFN W3/lm_head W4", B_ps, B_pl, PSUS, RT + KV1 * CTX, B_ps, 0, note=f"[平均 {(B_ps*8/(P['nonEmbedding']+P['lmHead'])):.4f} bpw]")
per_layer = (grp(FFN, 4) - grp(FFN, 3)) // L; marginB = PSUS - B_ps - RT - KV1 * CTX
print(f"B  余量 {marginB/MB:,.1f} MiB; FFN 一层 W3->W4 增 {per_layer:,} B ({per_layer/MB:.1f} MiB) -> 最多升 {int(marginB // per_layer)} 层 (升 4 层后余 {(marginB-4*per_layer)/MB:,.1f} MiB); OS 预留 800 MiB 时余 {(MEMTOTAL-800*MB-B_ps-RT-KV1*CTX)/MB:,.1f} MiB")
line("C  Linux W4全量, 嵌入住 SD, PL DDR 装满权重", A_ps - PLDDR, PLDDR, PSUS, KV1 * CTX + (PSUS - (A_ps - PLDDR) - KV1 * CTX), A_ps - PLDDR, PLDDR, bpl=4.8e9, note=f"[运行时上限 {(PSUS-(A_ps-PLDDR)-KV1*CTX)/MB:,.1f} MiB]")
print(f"C3 Linux W4全量, 嵌入留 PL DDR: PS 权重+KV {(A_ps-(PLDDR-A_pl)+KV1*CTX)/MB:,.1f} MiB > PS 可用 {PSUS/MB:,.1f} MiB, 差 {(A_ps-(PLDDR-A_pl)+KV1*CTX-PSUS)/MB:,.1f} MiB (运行时按 0)")
print("## 4 A 的逐算子账（每 token）")
for t in ATT + FFN:
    r, c = M[t][0], M[t][1]; by = tb(t, 4)
    print(f"{t:9s} {L}x{r}x{c}: {by/MB:8.1f} MiB  {by/(PEAK*0.8)*1e3:6.1f} ms @80%")
print(f"lm_head   1x{V}x{H}: {vb(4)/MB:8.1f} MiB  {vb(4)/(PEAK*0.8)*1e3:6.1f} ms @80% ; norms {NORM:,} B")
mac_lin = P["attention"] + P["ffn"] + P["lmHead"]
print(f"## 5 线速校核: 每 token 线性层 MAC = {mac_lin:,}; GEMV 个数 {L*7+1}")
for f in (300e6, 250e6):
    bw = 64 * f; print(f"  4x128bit @ {f/1e6:.0f} MHz: 口上限 {bw/1e9:.2f} GB/s = 峰值的 {100*bw/PEAK:.1f}%")
print(f"  64 B/拍 折权重: W4 {64*128/66:.1f} / W3 {64*128/50:.1f} / W2 {64*128/34:.1f} 个每拍 -> lane 下限 W4 128(整组) / W3 164 / W2 241")
print(f"  128 lane @300MHz = {128*300e6/1e9:.1f} GMAC/s, 需 {PEAK*0.94*8/4.125/1e9:.1f} G 权重/s (94%); 256 lane @250MHz = {256*250e6/1e9:.1f} GMAC/s; DSP48E2 2520 -> 256 lane 占 {100*256/2520:.1f}%")
cyc = (A_ps - NORM) / 64
print(f"  A 每 token 权重流拍数 (64 B/拍) = {cyc/1e6:,.2f}M 拍 = {cyc/300e6*1e3:.1f} ms @300MHz / {cyc/250e6*1e3:.1f} ms @250MHz (口线速下限); 每 token 线性层 MAC {mac_lin:,} = {mac_lin/cyc:.1f} MAC/拍")
for T, nmac in ((1, 256), (4, 1024), (8, 2048)):
    print(f"  prefill T={T}: MAC {nmac} ({100*nmac/2520:.1f}% DSP) -> 每遍 {((A_ps/(PEAK*0.8)) + 10e-3)*1e3:.1f} ms 出 {T} 个 token, 即 {T/((A_ps/(PEAK*0.8)) + 10e-3):.1f} tok/s")
print("## 6 KV 与注意力")
for ctx in (1024, 2048, 4096):
    kv = KV1 * ctx; print(f"  ctx={ctx}: KV 驻留 {kv/MB:,.1f} MiB; 每 token 读 {kv:,} B = 权重的 {100*kv/A_ps:.1f}%, {kv/(PEAK*0.8)*1e3:.1f} ms @80%; 注意力 MAC {L*8*2*ctx*4*128:,}")
print(f"  K/V 行: 128 int8 + 4xfp16 scale = 136 B; 每层每 token 写 8 头 x 2 x 136 = {8*2*136*1:,} B, 36 层 {L*8*2*136:,} B")
print("## 7 片上缓冲 (KiB)")
for n, x in (("x 激活 12288 x int16", 12288*2), ("x 乒乓 x2", 2*12288*2), ("隐藏态 4096 x int16 x3", 3*4096*2), ("FFN 中间 12288 x int16 x2", 2*12288*2), ("score 4x4096 x fp16", 4*4096*2), ("HP 读 FIFO 4x8 KiB", 4*8192), ("描述符 253x64 B", 253*64), ("norm/qk_norm/rope 表 估", 64*1024)):
    print(f"  {n}: {x/1024:.0f} KiB = {x*8/36864:.1f} BRAM36")
print(f"  合计约 {sum([2*12288*2, 3*4096*2, 2*12288*2, 4*4096*2, 4*8192, 253*64, 64*1024])*8/36864:.0f} BRAM36 = 器件 912 的 {100*sum([2*12288*2, 3*4096*2, 2*12288*2, 4*4096*2, 4*8192, 253*64, 64*1024])*8/36864/912:.1f}%")
print("## 8 带宽口径对照 (A, 只算权重不含 KV)")
for peak in (17.06, 19.2, 21.3):
    print(f"  峰值 {peak} GB/s: tok/s " + "/".join(f"{peak*u/(A_ps/1e9):.2f}" for u in (0.55, 0.80, 0.94, 0.95)))
print(f"  Hummingbird 口径自检: KV260 3690MB/0.202s = {3.690/0.202:.2f} GB/s = 19.2 的 {100*3.690/0.202/19.2:.1f}%")
```

## 附录 B 本会话实跑的检查与没做的事

**跑过的（都是只读）：**

1. `sed`／`grep -n` 通读五篇论文笔记、两份勘察报告、`tools/qwen3_8b_budget.py`、`docs/archive/survey-2026.md`、测试计划、上板手册、快速上手手册、既有 Hummingbird 文档、`hls/gemv/` 源码与 `scripts/create_bd_llm_top.tcl`，用来取行号。
2. 重跑预算计算器（DF-M0 那条命令，输出写到仓库外的临时文件）：退出码 0；输出 JSON 与 `build/qwen3-8b/budget.json` 逐对象相等（`identical JSON objects: True | variants: 41 41`）。输入文件 sha256 前 16 位：facts `a6a535b7c5bf97f4`（与 `budget.facts.sha256` 一致），`budget.json` `62ff71b7669a71a9`，计算器 `8233f156d5f9ee91`。
3. 附录 A 的脚本：先以仓库外临时文件的形式运行，写入本文后又把代码块原样取出重跑一遍。两次都是退出码 0，输出逐字相同（59 行）；文档内嵌版本的 sha256 前 16 位是 `f3b4435e9abfc634`。§2、§5 标 🟢 的数字都出自它的输出。与 `budget` 的对账行是：非嵌入层 3,582,644,224 B、lm_head 320,888,832 B、合计 4,224,421,888 B，三处与 `custom/INT4-g128` 相等；`custom/INT8-per-channel` 的 6,949,801,984 B 与 622,633,728 B 也相等。
4. `command grep -r -i -E 'MT40A256M16|plddr4' E:/Vivado/2026.1/Vivado/data/xhub/boards/XilinxBoardStore/boards/Xilinx/zcu102/3.4`：命中 `board.xml`、`changelog.txt`、`preset.xml` 三个文件；`preset.xml` 里有 `CONFIG.C0.DDR4_MemoryPart` 取 `MT40A256M16GE-075E` 与 `MT40A256M16LY-062E` 两行。
5. `ls E:/Vivado/2026.1/Vivado/bin/`：`bootgen.bat`、`vivado.bat`、`xsim.bat`、`xsdb.bat`、`hw_server.bat` 在位（只列目录，都没运行）。
6. `grep -n` 取 `hls/gemv/reports/csynth_v4.rpt` 的关键行：时钟 `:23`（4.00 ns / 2.920 ns）、延迟 `:32`（32,877 cycles）、全设计合计 `:64`（BRAM_18K 24、DSP 17、FF 8,020、LUT 9,161）、可用量 `:66`（BRAM_18K 1,824、DSP 2,520、FF 548,160、LUT 274,080、URAM 0）、核心实例 `:77`（DSP 17、FF 5,029、LUT 5,890）。

**没做的：**

7. **HP 口频率上限没核实。** AMD 文档站的 DS925 页面是 JS 渲染，抓回来只有「Loading application...」；抓 PDF 镜像的那次调用被拒绝，没有重试。一次网页搜索的摘要自称相关表在 DS925「PS Clocks」，但摘要自身前后矛盾，没有采信。
8. **没有为本方案跑任何 Vitis HLS 或 Vivado。** 256-lane 内核、标量单元的资源与时序都是 §4.7 的估算；Vivado 的许可是否有效仍未验证。翻看板卡文件细节（MIG 预设的时钟与位宽）的那次调用也被拒绝。
9. **没连板**（板卡不通，`探针报告` §9），没进 WSL，没编译 llama.cpp，没下载模型，没装任何 Python 依赖。
10. **URAM 数量的矛盾没查清**：综合报告写可用 0，仓库文档写 27.6 Mb。

*引用口径：本文 🟢 数字全部出自附录 B 列出的本会话命令；📖 数字出自所附 `path:line` 的文献笔记或仓库文档，综合口径已注明非上板实测；🟡 数字是本方案的估算，附有算式或依据。本文没有任何上板实测值，所有 tok/s 都是模型值。*
