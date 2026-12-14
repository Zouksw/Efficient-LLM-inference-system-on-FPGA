# Qwen3-8B @ ZCU102 部署方案（唯一执行版）

> **历史文档（2026-12-14 注）**：本方案是「llama.cpp + PL GEMV」路线，已被
> `qwen/edgellm` 的 EdgeLLM 全数据流 fork 取代；当前上板方案见
> `qwen/edgellm/docs/bringup-plan.md`。以下内容只作历史记录，不要按它施工。

> 日期与版本：2026-11-25 起草，2026-11-26 定稿；v1.2（第二轮评审后修订：探针拓扑补流消费者、恢复 v5 规格段、修正 4B/0.6B 绑定嵌入表的每 token 读、bench 命令显式 `-b/-ub`、S2 拆两轮解环；候选方案 A/B/C 的比较结论不变，三份原文保留在 `docs/archive/qwen3-8b/proposals/`）。
> **当前状态一句话**：主线仍是「llama.cpp 做运行时主干、PL 只做 K-quant GEMV 并直读 PS DDR」。v1.1 改掉四处会在板上直接失效的写法（等价性验收改 decode 口径＋执行计数；PS↔PL 每 token 约 7.2 MB 改走 DDR 环并进性能模型；补「最终比特流」「协同仿真」两个主机里程碑；带宽探针改 4 个独立读通道）；v1.2 再改五处：探针的读流补消费者（悬空的 AXI-Stream 量不出带宽）、恢复 v5 核规格段、修正 4B/0.6B 绑定嵌入表的每 token 读（4B 为 2,491,323,904 B）、所有 bench 命令显式 `-b 128 -ub 128`、S2 拆两轮解除与 S3 的环。内存账按主机读数重算。板上数据仍然为零；`write_bitstream` 仍无一次成功记录；控制面吞吐一个数都没有。
> **分工范围**：只管 Qwen3-8B 这一条并行研究线，不改 Qwen 家族测试矩阵（登记方式见 §9.2）。不改 `hls/gemv/`（v4）、`scripts/create_bd_llm_top.tcl`、现役 `build/sdcard/` 三件。
> **撰写依据**：候选方案 A/B/C、五篇论文笔记、`docs/archive/qwen3-8b/surveys/` 两份报告、`build/qwen3-8b/budget.json`（复核状态：已核实），以及本会话实跑（命令与输出见 §9.3）。
> 别名：`勘察`＝`docs/archive/qwen3-8b/surveys/repo-survey.md`；`探针`＝`docs/archive/qwen3-8b/surveys/toolchain-probe.md`；`budget`＝`build/qwen3-8b/budget.json`；`A`/`B`/`C`＝三份候选方案；`survey`＝`docs/archive/survey-2026.md`；`test-plan`＝`docs/archive/zcu102-edge-inference-test-plan-2026.md`；`quickstart`＝`docs/archive/zcu102-os-quickstart-2026.md`；`bringup`＝`docs/archive/zcu102-board-bringup-guide.md`；`hb-plan`＝`docs/archive/hummingbird-zcu102-llm-deployment.md`；`rpt`＝`hls/gemv/reports/csynth_v4.rpt`；llama.cpp 路径相对 `chipdoctor/deploy/src/llama.cpp/`（HEAD `f5027fb`）；内核源路径相对 WSL `~/zcu102/plnx/zcu102_llm/build/tmp/work-shared/zynqmp-generic-xczu9eg/kernel-source/`。
> **标注**：🟢＝本会话实跑命令所得；📖＝引自仓库文件或论文笔记（附 `path:line`，本会话未复验；只带 `path:line` 不带符号的数字都属这一类）；🟡＝估算或推断。编号：里程碑 S1–S18，决策点 J1–J4，连续性级别 CF1–CF4，板上测量项 QB1–QB6，风险 QR1–QR14（不复用仓库既有 R/G/P/T/H 号）。

---

## 0 结论先行

| 问题 | 结论 | 证据 |
|---|---|---|
| 走哪条路 | **A 的架构做主干**（llama.cpp `f5027fb` + 新增 ggml 后端，PL 只接权重为 Q2_K/Q3_K/Q4_K/Q6_K 的 `GGML_OP_MUL_MAT`）；吸收 C 的「预算内逐张量位宽表 + 先在真实权重上实测再定压缩」，用现成 GGUF 类型实现；B 的「PS 不进逐层路径、四口列对齐发命令」留作 v2 | §1、§3 |
| ① 放不放得下 | **放得下，但只在 Q2_K 级（线性层 3.25 bit/权重）**：`unsloth/Qwen3-8B-Q2_K` 3,281,733,440 B，按任务口径余量 43.8 MiB。按主机读到的缓冲区重算（KV q8_0 76.5＋compute 84.5＋output 0.6＝161.6 MiB），L0 的闭合条件是 OS 预留 ≤ 609 MiB（🟡，主机 `-t 8` 的读数，板上待复核）。W4 放不进 PS DDR 单池（INT4-g128 单池口径余量 −855.2 MiB）；只有 C 的「双 DDR 池＋嵌入表不驻留」以 11.2 MiB 闭合且依赖 PL DDR | §2 |
| ② 精度怎么验 | 主机：全集困惑度相对 Q8_0 增幅 ≤ 25%（🟡 建议线）＋ 10 条 prompt 格式合法率 ≥ 80%＋ **decode 口径的数值等价**（PL 路径与 CPU 路径逐 token 一致，且后端执行计数达标）。小样本探针：原厂 Q2_K 比 Q8_0 高 16.1%（前 16 块）；10 条 prompt 的裸补全粗探针里 Q2_K 格式合法 6/10、Q8_0 8/10 | §4 |
| ③ 现在能做什么 | **现在**：S1–S10（工具链、质量门、闭合器、v5 核含协同仿真、后端仿真、探针比特流、最终比特流、BOOT.BIN、板上脚本包、交叉版后端）；S11（FSBL 重放）按条件触发。**等板卡**：S12–S18 | §6 |
| ④ 与 M1→M2 的衔接 | M1 v4 的扁平段循环演进为 v5 K-quant 核（另开 `hls/gemv_k/`）；8B 线不写 decode 循环，用 llama.cpp 调度器；同一后端与同一块比特流直接跑 Qwen3-0.6B、4B、8B；上板顺序是「0.6B 先行、8B 收尾」 | §3.1 |
| ⑤ 推翻了什么 | 「一切 ≥7B 排除」修正为「≥7B 的 Q4 排除」；「无法为板卡新编 C/C++ 程序」被本会话推翻；G1 的 512 MiB 余量门与 8B 互斥，**待裁决** | §9.2 |

**为什么是 A 而不是 B/C**（三者的 decode 上限相同，都是同一条 PS DDR 带宽决定的 3.4–4.7 tok/s，B/C 多付的工程量换不到速度，只换到位宽；而 A 用的 Q2_K 级位宽，小样本探针给出的困惑度代价是 +16%，不是不可用；质量不过门时还有「同一后端跑 4B」这条零增量退路）：

- B（裸机 + W4 全 PL）要新写 Hummingbird 级的完整数据通路、裸机启动链、SD 驱动、分词器，没有 CPU 回退路径，每一步都要板卡才能验证；还要放弃 Linux——ssh、python3、llama-server 都没了，ReAct 线（`PROGRESS.md:64-81`）无法复用；它的裸机链带 printf 链 newlib 至今失败（§9.3 第 9 条）。
- C（W4-g256 + PL DDR 分池 + 嵌入表留 SD）余量只有 11.2 MiB，依赖 PL DDR 通路、SD 随机读延迟两件本仓库从未启用过的东西，PS 侧同样要全 PL 数据通路。
- A 的 PL 工作量最小（一个 GEMV 核），每一步都有 CPU 回退，正确性基线现成；代价是位宽最低、prefill 第一版留在 A53（🟡 256 token 至少 7.3 分钟）；PS↔PL 的控制面数据量在本板内核下走不了 Device 映射，所以 v1.1 把它改成默认走 DDR 环（§3.4、§5）。
- **决定性的一点放在最前面**：Q2_K 级的质量只有小样本探针（§4.3）。所以 S2（质量门）排在所有硬件工作之前；测不过有三条路，按序是「继续 8B 主线」「同一后端跑 Qwen3-4B」「转备选路线 B」（J1）。

**本会话新确立的事实（🟢，详 §9.3）**：Vivado 许可有效（到期 2027-09-09）、板文件 3.4 在位；现役镜像的 PS 配置里 **4 个 HP 口都没使能**；构建树里的内核配置是 `STRICT_DEVMEM` 未设、CMA 256 MiB、THP=madvise、`HUGETLBFS=y`、`DMABUF_HEAPS_CMA=y`；非 RAM 地址经 `/dev/mem` 映射恒为 MT_DEVICE_nGnRnE；Windows 原生与 aarch64 交叉构建 llama.cpp 都已打通；bootgen 可逐字节复现现役 BOOT.BIN 的非比特流分区。

**没做到的**：`write_bitstream` 没跑通一次（构建脚本跑了四次，都止于 BD 搭建，随后被中止）；协同仿真从未跑过；FSBL 没重放；板上一项都没测；困惑度只有前 16 块的英文探针，全集、中文语料没跑；10 条 prompt 只做了裸补全口径的粗探针；最终比特流没有产出；控制面在真实映射下的吞吐一个数都没有。

---

## 1 五篇论文取舍表

| 论文（笔记） | 采用 | 不采用及理由 |
|---|---|---|
| LlamaF（`llamaf.md`） | **算子归属**：PL 只做投影与 lm_head 的 GEMV，注意力/softmax/RoPE/RMSNorm/采样留 PS（第 87–96 行）；**三段 kernel 结构**：整数组内点积 → 乘整数组 scale → 块末乘一次浮点因子（第 101–104 行）；**同输入矩阵拼接**（第 99 行） | W8A8（8.32 GB 放不下，第 145 行）；`memcpy` 进 device buffer 再重叠的调度（权重每 token 在 DDR 走两遍，第 76–80 行）；单 HP0（第 29 行）。PS 侧串行时间必须单列（第 81、135 行） |
| Hummingbird（`hummingbird.md`） | **四口列对齐发命令**（第 127–130 行），BTT 甜点上板重扫；**带宽利用率口径**（第 149 行） | 嵌入表卸载到 SD 卡并直写 PL（第 88–92 行）：要改 SD 驱动，且 Qwen3-8B 不卸载也放得下；双存储叠带宽（第 188–192 行）：PL DDR 只有 512 MB；DSP 原语链（第 108–114 行）：与仓库 HLS 路线不同 |
| On-Device Qwen2.5（`on-device-qwen2.5.md`） | **先做 PS 延迟分解再定卸载对象**（第 133–136 行）——落地手段见 §5；**四条独立 128-bit 通道**（第 121–124 行） | AWQ_MACRO 及其 96-bit 零填充（第 75–76 行）；全 FP32 的 PE（LUT 82%，第 27–34 行）；INT4（放不下，`budget`） |
| Lembda（`embda.md`，仅摘要级） | 「PL 做不了的算子留 PS」这一分工框架（第 55–58 行） | 算子级并行、注意力稀疏、多项式拟合：只有摘要、模型 0.5B；llama.cpp 调度器串行提交，decode 各层本就依赖前一层输出，拿不到重叠 |
| MEADOW（`meadow.md`） | 「decode 瓶颈在权重取数」（第 147 行） | weight packing：论文报告整层 MLP 取数降 1.72×，但没交代测法（第 148、195 行），整层收益不能当实测值用；TPHS 把注意力计算段拉长 2.3×（第 149 行）；LUT 乘法器 |

---

## 2 内存账

口径同 `budget`：1 MB＝1,048,576 B；MemTotal 3,900 MiB；带宽按十进制 GB/s。

| 项 | 字节 | 性质 |
|---|---|---|
| MemTotal（PS DDR） | 4,089,446,400 | 任务给定；板上未测 |
| − OS 预留 | 367,001,600（350 MiB） | 🟡 `budget.estimates`。旁证：initramfs 解压后 147.2 MiB（🟢 构建树 `images/linux/rootfs.cpio` 154,387,968 B），另约 200 MiB 留给内核与常驻进程 |
| − 运行时开销（KV＋compute＋output，主机读数） | 169,449,882（161.6 MiB） | 🟢 主机 `-c 1024 -b 128 -ub 128 -t 8` 的读数：KV q8_0 76.50＋compute 84.52＋output 0.58 MiB；板上 `-t 4` 会不同（每线程一份工作缓冲），待 QB2 复核。任务口径的 300 MiB 在这里是上界 |
| − KV cache（q8_0，ctx 1024） | 80,216,064（76.5 MiB） | 已含在上一行；单列以免重复计 |
| ＝ 权重文件上限（任务口径） | **3,327,655,936（3173.5 MiB）** | ＝ 3,900 − 350 − 300 − 76.5 MiB，与 `budget` 相同 |
| ＝ 权重文件上限（按主机读数） | **3,552,994,918（3388.4 MiB）** | ＝ 3,900 − 350 − 161.6 MiB；多出约 214.9 MiB |

每 token 的非权重开销（主机读数，`-c 1024 -b 128 -ub 128 -t 8`）：模型 3,124.02 MiB（`-lm mlock` 时的 `CPU model buffer size`；默认 mmap 时另有一块 81.00 MiB 的 `CPU_REPACK`，板上 A53 没有这条路径）＋KV 76.50＋compute 84.52＋output 0.58。合计 3,285.6 MiB，即给 OS 与进程其余部分留约 614 MiB。

### 2.1 内存阶梯（GGUF 整文件驻留 PS DDR；PL DDR 不用）

主配置 L0 的每 token 读取量 3,071,575,360 B＝36 层线性层 2,559,836,160＋lm_head（Q6_K）510,504,960＋norm 1,232,896＋嵌入 1 行。类型构成（`tools/qwen3_8b_facts.json` 张量清单，本会话读出）：attn_q/k、ffn_gate/up、嵌入表 Q2_K；attn_output、ffn_down Q3_K；attn_v Q4_K；lm_head Q6_K。

| 档 | 做法 | 文件 B（MiB） | 每 token 读 B | 余量 MiB（任务口径 / 主机读数口径） | 闭合要求的 OS 预留上限（任务口径 / 主机读数口径） |
|---|---|---|---|---|---|
| **L0** | 原厂 `unsloth/Qwen3-8B-Q2_K` | 3,281,733,440（3129.7） | 3,071,575,360 | 43.8 / 258.7 | ≤ 393.8 / ≤ 608.7 MiB |
| L1 | L0，lm_head Q6_K→Q4_K | 3,121,289,024（2976.7） | 2,911,130,944 | 196.8 / 411.7 | ≤ 546.8 / ≤ 761.7 MiB |
| L2 | L1，attn_q 升 Q3_K | 3,182,630,720（3035.2） | 2,972,472,640 | 138.3 / 353.2 | ≤ 488.3 / ≤ 703.2 MiB |
| L4 | L0，lm_head→Q2_K | 2,975,430,464（2837.6） | 2,765,272,384 | 335.9 / 550.8 | ≤ 685.9 / ≤ 900.8 MiB |
| L5 | 层、lm_head、嵌入全 Q2_K | 2,694,674,240（2569.8） | 2,484,516,160 | 603.7 / 818.6 | ≤ 953.7 / ≤ 1,168.6 MiB |
| I2 | 原厂 `unsloth/Qwen3-8B-UD-IQ2_M`（含 IQ 码本类型） | 3,110,897,472（2966.8） | 2,837,534,432 | 206.7 / 421.6 | — |
| **4B** | 原厂 `Qwen3-4B-Instruct-2507-Q4_K_M`（已在库；嵌入表与 lm_head 绑定） | 2,497,281,120（2381.6） | 2,491,323,904 | 791.9 / 1,006.8 | ≤ 1,141.9 / ≤ 1,356.8 MiB |

🟢 表由脚本算出（L0 的文件字节、每 token 读、任务口径余量三项与 `budget.variants` 逐项相等；其余两列按 §2 开头的主机读数重算，脚本 `build/qwen3-8b/plan-scratch/plan_numbers2.py`）。L1–L5 是 🟡 设计值（用 `llama-quantize --tensor-type`/`--output-tensor-type`/`--token-embedding-type` 生成，实际字节以 `--dry-run` 为准，选项在 `tools/quantize/quantize.cpp:140-150`）。放不下的参照：`Q3_K_S` 余量 −421.5 MiB、`Q4_K_M` −1,621.4 MiB、`custom/INT4-g128` 单池 −855.2 MiB（分层口径 −243.2 MiB）（`budget`）。

探针（§4.3）：L0 与 I2 的困惑度相当（13.29 对 13.27），所以 I2 的价值在余量（206.7 MiB）和每 token 少读 7.6%，不在质量。

### 2.2 余量有多薄

`budget.sensitivity` 的四种扰动里 L0 只在任务口径下成立：OS 预留取 800 MiB、叠加 G1 的 512 MiB 门、KV 改 F16、ctx 改 4096，任何一条都放不下。按主机读数重算后这句要改：运行时开销约 161.6 MiB（`-t 8`）而不是 300 MiB，L0 给 OS 与进程其余部分留约 609 MiB；F16 KV 时约 541 MiB；ctx 4096（q8_0）时约 379 MiB；叠加 G1 的 512 MiB 门后只剩约 97 MiB（都 🟡，主机 `-t 8` 的读数，板上 `-t 4` 会不同）。OS 预留若真到 800 MiB：任务口径下只剩 L5 放得进；主机读数口径下 L4、L5 放得进，L1 及以上放不进。

### 2.3 上板后用什么证实（QB1–QB5，脚本 `tools/qwen3_8b_board_facts.py`）

1. **QB1 OS 预留**：空载读 `/proc/meminfo`（MemTotal、MemAvailable、Shmem、Slab、CmaTotal、HugePages_Total）；OS 预留＝MemTotal − 空载 MemAvailable。`zcat /proc/config.gz` 复核内核选项（`CONFIG_IKCONFIG_PROC=y`，🟢 构建树 `.config:149`；`.config:7489` 是 `PROC_PAGE_MONITOR`）。
2. **QB2 运行时开销与内存闭合**：板上现成静态四件里的 `llama-cli` 在两种加载模式下各跑一遍（默认 `-lm mmap`，以及 CF1 要用的 `-lm mlock`），抄 `-v` 输出的 model / KV / compute / output buffer 四行与加载前后的 MemAvailable（`llama-bench -v` 实测也打印这四行，但日志带 ANSI 色码，脚本剥离后再 grep，🟢）。**`llama-bench` 没有 `-c`**（`tools/llama-bench/llama-bench.cpp:1308`：n_ctx＝n_prompt＋n_gen＋n_depth；带 `-c` 实跑报 `error: invalid parameter for argument: -c`，🟢），吞吐用 `-p 128 -n 128`（ctx 256）与 `-p 512 -n 512`（ctx 1024）两组。**所有命令必须显式 `-b 128 -ub 128`**：bench 默认 `-b 2048 -ub 512`，ctx 1024 下 compute buffer 实测涨到 337.85 MiB（`-ub 128` 时 84.52、ctx 256＋`-ub 256` 时 168.59，🟢），照默认跑会把账面口径打穿、误触发降档。KV 类型显式给 `-ctk q8_0 -ctv q8_0`（默认 F16，`common/common.h:348-349`；主机 CPU 后端上生效，KV buffer 76.50 MiB，🟢）。记 `VmHWM`、`dmesg` 无 oom-killer，跑满 256 token。
3. **QB3 常驻**：decode 前后各读 `/proc/vmstat` 的 `pgpgin`。两种加载模式的含义不同：mmap 模式下增长表示权重页被回收、从 SD 重读；`-lm mlock` 模式下权重不可换出，这项应当不增长。
4. **QB4 物理段长分布**：`tools/qwen3_8b_physmap.py` 按 llama.cpp 真实的分配形态量——本会话在默认 mmap 模式的日志里读到 37 个缓冲：35 个 65.59 MiB、1 个 52.14 MiB、1 个 695.07 MiB（嵌入表与 lm_head），不是一整块；`-lm mlock` 模式只打印合计 3,124.02 MiB，逐缓冲的划分按同样的加载逻辑推断不变（🟡）。段数 ≤ 4,096 才走 CF1；否则走 CF2/CF3。
5. **QB5 控制面吞吐**：CPU 写 1 MiB 到 WC 映射的 DDR 环再读回（`tools/qwen3_8b_cp_probe`，交叉编译）；`/dev/mem` 映射 BRAM 读 1 MiB（需探针比特流）；用户态 `dc civac` 能否执行。三项都只报数，不预设能过多快的线。

---

## 3 系统架构（PS/PL 分工与数据通路）

### 3.1 与仓库既有路线的衔接

| 既有资产 | 怎么用 |
|---|---|
| M1 GEMV v4（`hls/gemv/`） | **复用**扁平化段循环的思路（`gemv_int8.cpp:52-71`）、LCG 确定性测试平台、`run_hls.py` 的 `vitis.bat -s` 入口、`RESULTS.md` 约定。v5 另开 `hls/gemv_k/`（勘察 §6-5）。**不复用** v4 的口内步距 2 交织（`gemv_int8.cpp:62-64`）：每口读地址步距 32 B，综合不模拟 AXI 与 DDR，真实带宽存疑；v5 要求每口发 ≥ 64 拍的连续突发，**在协同仿真里数 AR 个数验收**（S4） |
| BD 底座 `scripts/create_bd_llm_top.tcl` | 另起 `scripts/create_bd_llm_k.tcl`，原脚本不动 |
| `chipdoctor/tools/regio.py` | 上板第一阶段（S15）读 ID 寄存器、单算子下发用 `DevMemBackend`（`:25-71`）；后端是 C++，自带 `/dev/mem` 访问，不依赖 python3 |
| llama.cpp 静态四件与源码树 | S13 的纯 PS 基线直接用现成 `llama-bench`；主干用同一棵源码树（内核与调度器文件不动） |
| `test-plan` 的计时纪律、10 条 prompt、结果模板 | 全部沿用（`:208-216`、`:349-351`、`:232-246`） |
| M2「自写 decode 循环」 | 8B 线**不写**。同一个后端与同一块比特流可以直接跑 Qwen3-0.6B-Q4_K_M（K＝1024/3072，运行时参数），也可以直接跑已在库的 Qwen3-4B-Instruct-2507-Q4_K_M（K＝2560/9728）；上板先用 0.6B 打通、再上 4B 或 8B。0.6B 的 M2 是否也改走后端，留给 J4 |

**新写**：v5 核、ggml-fpga 后端、物理段表工具、内存闭合器、质量门脚本、BD 脚本、BOOT.BIN 脚本、板上事实采集脚本、控制面吞吐探针。

### 3.2 算子归属（v1）

| 算子 | 谁做 | 条件 |
|---|---|---|
| 7 个投影与 lm_head 的 `MUL_MAT` | **PL**，仅 decode | src0 是权重张量、在主机缓冲里、类型 ∈ {Q2_K, Q3_K, Q4_K, Q6_K}；src1 是 F32 且只有 1 行。调度时 src1 是 F32 而不是 Q8_K（CPU 内核在算的时候才把这一行量化，`ggml/src/ggml-cpu/ggml-cpu.c:1328-1331`；重排缓冲那一路同样只认 F32，`ggml/src/ggml-cpu/repack.cpp:5201`） |
| n_tokens＞1 的 `MUL_MAT`（prefill） | PS | v1 的后端不支持，调度器自动落回 CPU |
| K·Q、softmax·V（src0 是 KV cache）、RMSNorm、q/k norm、RoPE、SiLU、残差、嵌入查表、采样、分词、HTTP | PS | llama.cpp 原有实现 |

### 3.3 后端怎么挂进 llama.cpp

- 设备类型 `GGML_BACKEND_DEVICE_TYPE_ACCEL`（BLAS 同款，`ggml/src/ggml-blas/ggml-blas.cpp:356-358`）；llama-context 把所有 ACCEL 后端加进调度器（`src/llama-context.cpp:439-445`）。
- **`supports_op` 的条件必须照调度器看到的样子写**：`op == GGML_OP_MUL_MAT`；src0 是权重（缓冲 usage 为 WEIGHTS）、类型 ∈ {Q2_K, Q3_K, Q4_K, Q6_K}；src1 是 F32 且只有 1 行。调度时 src1 是 F32 而不是 Q8_K：CPU 内核在计算时才把这一行量化成 `vec_dot_type`（`ggml/src/ggml-cpu/ggml-cpu.c:1328-1331`）；重排缓冲那一路同样只认 F32（`ggml/src/ggml-cpu/repack.cpp:5201`）。满足则由后端抢过去（`ggml/src/ggml-backend.cpp:1117-1122`，`op_offload` 默认为真，`src/llama-context.cpp:4026`）。
- **主机上有一处陷阱**：AVX2 主机默认把 Q4_K 权重放进 CPU_REPACK 缓冲（`ggml/src/ggml-cpu/repack.cpp:5006-5009`），这种缓冲没有 `is_host` 回调（`:5248`），`ggml_backend_buft_is_host` 返回假（`ggml/src/ggml-backend.cpp:221-226`），高优先级后端的抢占分支根本不走。所以主机上的等价性命令一律加 `--no-repack`（板上 A53 没有 dotprod/i8mm，不走这条路径，`bringup:379`；但命令里照样写上，两边口径一致）。
- **无硬件时不能初始化失败**：`llama-context.cpp:442-445` 对初始化失败的 ACCEL 后端直接抛异常。后端在打不开 `/dev/mem` 时注册成功但 `supports_op` 恒假，并打一行警告。
- 源码放 `chipdoctor/ggml-fpga/`（受版本管理），因为 `chipdoctor/deploy/src/` 被忽略（`.gitignore:21`）。构建胶水是一份补丁（`ggml/CMakeLists.txt` 加开关、`ggml/src/ggml-backend-reg.cpp:65-67` 同处加注册），打在构建用的源码拷贝上；`ggml-cpu`、调度器、图构建零改动。
- 仿真模式 `GGML_FPGA_EMULATE=1`：在进程内调用 v5 的可移植 C 模型，不碰硬件。
- **执行计数是验收的准入条件**：后端累加「候选数、被抢走并执行的数、同步次数」，`GGML_FPGA_STATS=1` 时随退出打印。没有它，等价性测试通过也可能什么都没走 PL。
- **逐算子计时是「先做 PS 延迟分解」的落地手段**：仿真模式下后端给每个被接走的算子记墙钟时间，汇总打印；板上则用「token 时间 − PL 忙时间 − T_CP」反推（§5）。

### 3.4 数据通路（设计值 🟡）

```
PS：RMSNorm → F32 激活行 → 量化成 Q8_K → 写进 DDR 环（WC）→ 写描述符与门铃（Device）
PL：按描述符取段表 → 4 个 HP 口发突发读权重 → 对齐 FIFO → 拆位 → 组内整数点积
     → 乘整数组 scale → 块末乘 fp16 因子 → 行结果写 DDR 环（HP 写通道）
PS：轮询状态字（Device）→ 从 DDR 环读回行结果（WC）→ 采样 → 下一个 token
```

| 通路 | 端口 | 说明 |
|---|---|---|
| 权重流 | `S_AXI_HP0`–`HP3_FPD`，4×128 bit，地址 40 位 | 一条命令拆 4 段，每口各发一段连续突发；BTT 与口间交织方式是寄存器参数 |
| 激活与结果 | DDR 环（激活环、结果环），PS 侧以 `/dev/mem`＋`O_SYNC` 映射 | RAM 页帧才走得到 MT_NORMAL_NC（`arch/arm64/mm/mmu.c:111-112`）；连续性按 CF1–CF4 |
| 控制面 | `M_AXI_HPM0_FPD` → SmartConnect → v5 `s_axilite`（AXI-Lite），基址 0xA000_0000 | 只放 ID、CTRL、描述符（每次调用约 8 个 32 位字）、门铃、状态、`MUL_CNT`、`SYNC_CNT`、`ERR`；全是 Device-nGnRnE |
| PL 时钟 | 板载 Si570 `user_si570_sysclk`（🟢 板文件 3.4 在位）→ Clocking Wizard → 300 MHz，保底 250 MHz | 现役 PS 的 PL0 是 100 MHz（🟢） |
| 片上 | 激活 BRAM 16 KiB、段表 BRAM 64 KiB（4,096 项×16 B）、结果 BRAM 640 KiB | 结果 BRAM 只在出口 B 里用 |

**控制面的映射属性（本板内核的事实，🟢）**：`/dev/mem` 对不在 RAM 里的页帧一律返回 MT_DEVICE_nGnRnE，与 `O_SYNC` 无关（`arch/arm64/mm/mmu.c:106-110`、`arch/arm64/include/asm/pgtable.h:786-787`、`drivers/char/mem.c:351-353`、`mm/memblock.c:1964-1970`）。所以 PL 地址 0xA000_0000 上的每一次访问都是 Device 型；v1.0 里「两种开法测吞吐」那个实验作废。

**每 token 的控制面字节**（按本节设计值算，🟡）：

| 项 | 字节 | 走哪条映射 |
|---|---|---|
| 激活行（Q8_K，每层 3×(16×292)＋48×292＝28,032 B，×36，加 lm_head 4,672 B） | 1,013,824 | 出口 A：DDR 环（WC） |
| 行结果（每层 38,912 行×4 B＝155,648 B，×36，加 logits 607,744 B） | 6,211,072 | 出口 A：DDR 环（WC）；出口 B：BRAM（Device） |
| 描述符（每次调用约 8 个 32 位字）×145 次同步 | 约 4.6 KB | AXI-Lite（Device） |
| 门铃 1 写＋状态轮询 ×145 次同步 | 约 1–3 KB | AXI-Lite（Device） |
| **合计** | **7,224,896 B（约 7.22 MB）数据 ＋ 约 8 KB 控制** | |

**v5 核的设计规格（S4 的实现依据、S7 的包络出处）**：

- 收缩维 K 是 256 的倍数且 ≤ 12,288（0.6B 的 1024/3072、4B 的 2560/9728、8B 的 4096/12288 都在内，一套硬件全覆盖）；行数是运行时参数，≤ 151,936（lm_head 全表）。
- 四种类型分四路拆位；乘法器阵列 256 路整数 MAC。按 64 B/拍的线速：Q2_K 块 84 B＝1.3125 拍 → 每拍需处理 195.0 个权重；Q3_K 148.9；Q4_K 113.8；Q6_K 78.0。每 256 权重块块末只做 1–2 次浮点乘。
- 描述符环（≥ 16 项）＋完成计数器 `MUL_CNT`/`SYNC_CNT`；段表 BRAM 64 KiB（4,096 项×16 B）；控制面三个出口（§3.7）可切换。
- 资源包络（综合后按报告验收，器件总量取 `rpt:66`：DSP 2,520、BRAM_18K 1,824、LUT 274,080）：**DSP ≤ 630（25%）、BRAM_18K ≤ 365（20%）、LUT ≤ 68,520（25%）**。

### 3.5 一个 token 的时序

每个 token 有 253 个 `MUL_MAT`（7×36＋1），q/k/v 一次入队，同步点 145 个（4×36＋1）。PS 与 PL 串行：decode 各层依赖前一层输出，Lembda 的算子级并行拿不到（§1）。

### 3.6 PS 虚拟地址 → PL 物理地址（连续性级别 CF1–CF4）

| 级 | 做法 | 需要什么 | 段表规模 🟡 |
|---|---|---|---|
| CF1（默认） | `-lm mlock`＋`echo always > /sys/kernel/mm/transparent_hugepage/enabled`；建表后复核，之后每 token 开头再复核一次（整张表一次 `pread`，每个 2 MiB 页 8 B） | root；`ulimit -l` 提到无上限 | 权重落在 37 个缓冲里（35 个 65.59 MiB、1 个 52.14 MiB、1 个 695.07 MiB，🟢），每个缓冲的头尾不在 2 MiB 页里：约 1,570 段 |
| CF2 | 1 GiB 大页：`extlinux.conf` 加 `hugepagesz=1G hugepages=3` | 改 SD 卡上的文本文件；本板未验证 | 只装得下 L1 及以下的档（L0 的张量 3,124.0 MiB 装不进 3,072 MiB） |
| CF3 | `mem=` 把 Linux 限在 960 MiB 以内，其余约 3,136 MiB 当固定物理窗口 | 改启动参数；本板未验证 | 段表为空（地址固定）；L0 刚好装得下 |
| CF4（兜底） | 4 KiB 页逐页流式读页表 | PL 加一级读取；v5.1 再议 | 约 85 万项 |

CF1–CF4 都要 root。建表前先让 THP 折叠到位：本内核源里有 `madvise_collapse`（`mm/khugepaged.c:2744`），用法上对应 `madvise(MADV_COLLAPSE)`，本板未验证。

**mlock 不能省**：khugepaged 的折叠、内存压缩、CMA 分配都会挪页（构建树 `.config:964`、`:967`、`:993` 都开着）。mlock 的页不可换出（`include/llama.h:211` 的注释原话）；迁移路径确实排除 mlocked/unevictable 页（`mm/migrate.c:311` 一带、`mm/compaction.c:1098-1102`，🟢 只读核对），但后者的注释明说「Compaction might skip unevictable pages but CMA takes them」——CMA 路径仍可能拿走，所以每 token 复核段表：页帧变了就重建并记一笔。

**权重的分配形态要按真实情况量**：llama.cpp 把每层权重放在各自独立的缓冲里（mmap 模式下 37 个缓冲，见上；都是 64 B 对齐），每个缓冲的头尾不在 2 MiB 页里。若段数超 4,096，先走 CF2/CF3；确需改分配方式时，给模型加载器的缓冲对齐加 2 MiB 开关（改 `src/llama-model-loader.cpp`，单独登记为加载器改动）。

### 3.7 控制面的三个出口（v5 从 S4 起就做，默认 A）

| 出口 | 数据走向 | 映射属性 | 评语 |
|---|---|---|---|
| A（默认） | 激活环、结果环在 DDR 里的连续区域；PL 经 HP 口自取自写；描述符走 AXI-Lite；PS 侧经 `/dev/mem`＋`O_SYNC` 映射 | RAM 页帧 → MT_NORMAL_NC（`mmu.c:111-112`、`pgtable.h:788-789`）；PS 侧无缓存维护 | 吞吐未知（QB5）。连续内存的来路：dma-buf CMA 堆（`CONFIG_DMABUF_HEAPS_CMA=y`，构建树 `.config:6217`，CMA 256 MiB）、CF3 的固定窗口、或 CF1 里 `mlock` 的 2 MiB 页 |
| B | 结果写 BRAM 640 KiB，PS 经 `M_AXI_HPM0_FPD` 读回 | 非 RAM → MT_DEVICE_nGnRnE | 6.2 MB/token 走它，按几十 MB/s 估要上百毫秒；只留作吞吐对照 |
| C | 同 A 的 DDR 环，但 PS 侧是可缓存映射，读写前后做用户态缓存维护 | Normal 可缓存 | 本内核 `SCTLR_EL1` 的初始值含 UCI 位（`arch/arm64/include/asm/sysreg.h:876`，🟢 只读核对），用户态 `dc civac` 大概率可执行；开销多少 S14 里测 |

---

## 4 权重格式与压缩

### 4.1 格式：不引入自定义格式，用 GGUF 现成 K-quant

- 块结构对硬件友好：四种类型都是「组内小整数点积 → 乘整数组 scale → 块末乘一次浮点因子」（`ggml/src/ggml-common.h:298-309`、`:315-321`、`:327-338`、`:362-368`）。
- 同一份权重两处可用：PL 读它做 decode，CPU 内核读它做 prefill 与回退。后端用 llama.cpp 自己的量化函数把 F32 激活行量化成 Q8_K（`ggml/src/ggml-cpu/ggml-cpu.c:392-393`、`:1328-1331`；Q8_K 的块定义在 `ggml/src/ggml-common.h:371-376`），所以 PL 算出的每个块的整数部分和应与 CPU 内核**逐位相同**——这是 S4 的验收依据。
- IQ 系列（码本查表）是否进 v5 由 J1 定：探针里现成 `UD-IQ2_M` 的困惑度与 Q2_K 相当（13.27 对 13.29，§4.3），所以**不为质量而加**；它的余量是 206.7 MiB、每 token 少读 7.6%，若 S2/S3 最终选的档里出现 IQ 类型再加码本 ROM。

### 4.2 压缩手段的取舍

| 手段 | 结论 | 依据 |
|---|---|---|
| imatrix 量化 | **采用**。`llama-imatrix` 算重要度矩阵，`llama-quantize --imatrix` 使用（`tools/quantize/quantize.cpp:136-139`）；不需要 torch 与 GPU | 主机只有 numpy（`探针` §2） |
| 逐张量位宽表 | **采用 C 的思路、换实现**：用 `--tensor-type`/`--output-tensor-type`/`--token-embedding-type` 落成 GGUF 类型表（§2.1），由 S3 的闭合器算字节 | 不引入自定义格式，省掉一套量化器与一套运行时 |
| GPTQ / AWQ | 不做。需要带 GPU 的框架，本机没有（`探针` §3）；B 自己也只能先做 RTN | |
| 无损去重 / 熵编码 | 不做。C §3.4 在 Qwen3-8B 真实权重上实测：4-bit 码取 4 码一个 chunk，含字典 1.07–1.13×；逐码 Huffman 1.19×，但要求 PL 每拍解约 148 个码 | |
| 嵌入表卸载到 SD / PL DDR 分池 | 不做（v1）。见 §9.1 | |
| 剪枝、低秩 | 不做 | |

### 4.3 精度验收

**数据**：① WikiText-2 raw test 全集（`datasets/ggml-org/ci` 的 `wikitext-2-raw-v1.zip`，本会话取到 🟢 sha256 `ef7edb56…35a11`，解出 `wiki.test.raw` 1,290,590 B、sha256 `173c87a5…7dd08`）；② 仓库 10 条固定中文 prompt（`test-plan:349-351`）；③ 中文困惑度语料：**尚未选定**，S2 内固定并登记 sha256。

**指标与阈值**（参照模型 `Qwen/Qwen3-8B-Q8_0.gguf`，8,709,518,112 B）：

| 门 | 指标 | 阈值 | 性质 |
|---|---|---|---|
| Q-G1 | 10 条 prompt，按仓库 G3 的对话口径（对话模板、`/no_think`、贪心、`-c 1024 -n 64`）；格式合法率；答案对错与是否重复另记 | ≥ 80% | 沿用 `test-plan:38` |
| Q-G2 | WikiText-2 raw test 全集困惑度相对 Q8_0 的增幅 | ≤ 25% | 🟡 本方案自定，待裁决。仓库内可引的锚点只有 llama.cpp 自己的表：Llama-3-8B 上 Q2_K＋3.5199、Q3_K_M＋0.6569、Q4_K_M＋0.1754（`tools/quantize/quantize.cpp:50-69`），C 给 W4/W3 提的是 5%/10%，B 给的是 1.08×/1.25×，都只覆盖到 3 bit |
| **Q-G3** | **decode 口径的数值等价**：① 后端执行计数达标；② 两路 decode 模式困惑度相对差 ≤ 1e-3；③ 10 条 prompt 贪心 64 token 逐 token 相同 | **必过**。v1.0 拿困惑度当等价门是错的：`llama-perplexity` 是批处理，按 §3.2 的条件后端一个 `MUL_MAT` 都接不到；后端不接时又静默落回 CPU，结果同样「相等」 | 集成验收的门（S5 的仿真、S16、S17 的板上） |
| Q-G4 | 贪心输出与 Q8_0 的 token 级一致率（前 64 token） | 只记录不设门 | |

**怎么跑**（S2，脚本 `tools/qwen3_8b_quality.py`；耗时口径见下）：

- **Q-G2**：`llama-perplexity -m <模型> -f wiki.test.raw -c 512 -b 512 -ub 512 --chunks -1`（全集）。候选先各跑前 16 块初筛，入围的 2–3 个再跑全集。本会话的速度：Q2_K 约 26.5 s/块、Q8_0 约 60 s/块（8 线程，主机有其它负载），IQ2_M 约 10.6 s/块（24 线程，主机空闲）；全集要数小时一个模型。
- **Q-G1**：10 条 prompt，`llama-completion -cnv --temp 0 -n 64 -c 1024 --no-repack`，带对话模板与 `/no_think`；具体写法以 S2 脚本首次跑通为准。逐条记格式合法、是否重复、答案对错。
- **Q-G3**（三个条件都满足才算过）：
  1. **执行计数**：`GGML_FPGA_STATS=1` 下，每个 decode token 被后端执行的 `MUL_MAT`＝253 个（8B、4B；0.6B 为 197 个），同步点＝145（0.6B 为 113），候选数＝执行数（没有静默落回 CPU 的）。
  2. **decode 模式困惑度**：`llama-perplexity -m <模型> -f wiki.test.raw -c 512 -b 512 -ub 1 --chunks 2 --no-repack`（1024 个 decode token），后端开（`GGML_FPGA=1`）与关（`GGML_FPGA=0`）各跑一遍，相对差 ≤ 1e-3。
  3. **逐 token 一致**：10 条 prompt，`llama-completion -n 64 --temp 0 -no-cnv --no-repack`，后端开与关的贪心输出逐 token 相同；第一次分叉的位置要报出来。
  主机上是仿真模式（`GGML_FPGA_EMULATE=1`），板上是真 PL：CPU 路径是同一个交叉版二进制关掉后端。
- **Q-G4**：同 Q-G3 第 3 条，改成 PL 路径的贪心输出对 Q8_0 参照（`llama-completion --temp 0 -n 64`，10 条 prompt），只记录一致率，不设门。

**主机耗时**（🟡）：仿真后端是标量模拟，速度未知，所以主机侧 Q-G3 只跑 128 个 decode token（`-c 128 -b 128 -ub 1 --chunks 1`）加 10 条 prompt 的前 32 token。

**J1**（S2 之后，三选一）：① 8B 的 Q-G1、Q-G2 过——继续 8B 主线；② 8B 不过而 4B 的 Q-G1、Q-G2 过——**同一后端改跑 Qwen3-4B-Instruct-2507-Q4_K_M**（已在库，零增量工程：v5 的类型集与 K 都覆盖）；③ 两者都不过——转备选路线 B。Q-G2 的线留到 S2 出表后由仓库所有者定。Q-G3 是集成验收的门（S5、S16、S17），不在 J1 的判据里。

**本会话的探针结果**（🟢，前 16 块＝8,192 token）：原厂 Q2_K 困惑度 **13.2900 ± 0.6497**，Q8_0 参照 **11.4484 ± 0.5588**，比值 **1.161**（逐块累计比值在 1.12–1.17 之间）；按建议线 Q-G2（≤ 25%）是过的。现成的 `UD-IQ2_M` 是 **13.2680 ± 0.6364**，与 Q2_K 相差 0.2%，在误差带内：IQ 码本类型在这个样本上没有换来困惑度上的好处，它比 Q2_K 多的是 163 MiB 余量和每 token 少读 7.6%。**但这不是验收数字**：样本只有英文维基开头 16 块（8,192 token），误差带约 ±5%，中文、任务级、全集都没测，而且 llama.cpp 自己表里 Llama-3-8B 的 Q2_K 退化大得多（`tools/quantize/quantize.cpp:50`），锚点不能跨模型套用。

**10 条 prompt 的粗探针（🟢，口径与仓库 G3 不同）**：`llama-completion -n 64 --temp 0 -no-cnv`，即不走对话模板的裸补全。格式合法（无乱码、无纯重复循环）的条数：原厂 Q2_K **6/10**（把「先给出正确答案、随后开始重复」的 2 条也算合法则是 8/10），`UD-IQ2_M` **8/10**，Q8_0 参照 **8/10**；Q2_K 与 Q8_0 的输出逐字相同的只有 **1/10**。读法：① Q2_K 多出的失败是重复循环，困惑度看不出这一点，所以 Q-G1 不能省；② 参照模型自己在 10 条里也循环了 2 条，G3 这条线对谁都不是稳过的，判「有条件通过」时要连同参照模型的结果一起看；③ 这是裸补全口径、每条只有一次，样本很小。

---

## 5 性能模型

全部是 🟡 模型值，板上数据为零。

`T(token) ＝ 每 token 权重字节 ÷ min(17.06 GB/s × U, 4 口线速) ＋ 7,224,896 ÷ v_CP ＋ T_PS`。

- 17.06 GB/s 是文档口径（PC4-2133，`test-plan:63`；Hummingbird 给 ZCU102 标 19.2，`hummingbird.md:160`），以板上实测为准。利用率 U 取 55% / 80% / 94%。
- **`v_CP` 是控制面的有效吞吐，一个数都没有**。控制面每 token 要搬：激活行 1,013,824 B（每层 3×(16×292)＋48×292＝28,032 B，×36，加 lm_head 4,672 B）、行结果 6,211,072 B（每层 38,912 行×4 B＝155,648 B，×36，加 logits 607,744 B），合计 **7,224,896 B**；描述符与门铃另约 8 KB，走 Device 映射。出口 A 下 PS 侧走 WC 映射、PL 侧走 HP 写通道，两边都不经 A53 缓存；出口 B 下 7.22 MB 全走 Device-nGnRnE 映射，按几十 MB/s 估要上百毫秒，只作对照。
- `T_PS`＝PS 串行段：按注意力 MAC 数估，ctx 256 约 4–6 ms、ctx 1024 约 16–25 ms（36 层 × 32 头 × ctx × 128 × 2 次 MAC，A53 四核按 12–19 GMAC/s）。20 ms 是乐观端：评审员读数是 decode 图 1,701 个节点、接上后端后每层约 8 次 split，llama-bench 给不出逐算子分解。落地手段是仿真模式里后端逐算子计时（S5）加板上「token 时间 − PL 忙时间 − T_CP」（S16）。

| L0（每 token 3,071,575,360 B），T_PS＝20 ms | v_CP＝100 MB/s | v_CP＝300 MB/s | v_CP＝500 MB/s | v_CP＝1,000 MB/s |
|---|---|---|---|---|
| U＝55% | 327.4＋72.2＋20＝419.6 ms（2.38 tok/s） | 327.4＋24.1＋20＝371.4（2.69） | 327.4＋14.4＋20＝361.8（2.76） | 327.4＋7.2＋20＝354.6（2.82） |
| U＝80% | 225.1＋72.2＋20＝317.3（3.15） | 225.1＋24.1＋20＝269.1（3.72） | 225.1＋14.4＋20＝259.5（**3.85**） | 225.1＋7.2＋20＝252.3（3.96） |

🟢 表由 `build/qwen3-8b/plan-scratch/plan_numbers2.py` 算出。**`v_CP` 一个数都没有，这张表只是量级示意**：预期值从 v1.0 的 4.1 tok/s 下调到「约 3.5–4.0 tok/s（U＝80%，`v_CP` 500 MB/s，`T_PS` 20–50 ms）」，区间 2.4–4.4。`v_CP` 只有 100 MB/s 时连 U＝80% 都到不了 3.2 tok/s，所以 S14 要先量它（QB5），不够就走出口 C。

- **口线速**：250 MHz 时 16.00 GB/s（峰值的 93.8%），267 MHz 时 17.09，300 MHz 时 19.20。要冲 94% 档，PL 时钟至少 267 MHz。
- **时间尺度**（L0，U＝80%）：lm_head 37.4 ms，ffn_down 57.1 ms，attn_k 3.6 ms；最短的一次调用约 3.6 ms，每次调用的固定开销若为 30 µs，253 次合计 7.6 ms（3%）。
- **prefill（v1 留在 A53）**：唯一的板上点是 Qwen3-4B prefill 1.1 t/s（`bench/board/bench-sweep-20261027.log:76`，未记 ctx 与线程数）。本会话读本地 GGUF 头核出 36 层、hidden 2560、FFN 9728、32 个 Q 头、8 个 KV 头，每 token 约 4.02 G 次乘加，折 4.4 GMAC/s；8B 是 7,568,097,280 次，按同一个算力是 1.71 s/token，256 token 至少 7.3 分钟（🟢 脚本算出）。那个点跑的是 Q4_K 内核，Q2_K/Q3_K 更慢，未测，所以 7.3 分钟是下限。v1.0 的「3.7–8.1 分钟」与「8.8 GMAC/s」作废。
- **纯 PS 基线**：Qwen3-8B Q2_K 在纯 PS 上估 0.5–1.0 tok/s（A §5.5），以 S13 实测为准。
- **4B 退路的速度**：4B 的嵌入表与 lm_head 绑定（该文件 398 个张量、无 `output.weight`，`token_embd.weight` 为 Q6_K 319,065,600 B，🟢 本会话解析；logits 直接用嵌入表整表算），每 token 读＝热张量 2,172,258,304＋嵌入表 319,065,600＝**2,491,323,904 B**，权重流（U＝80%）182.5 ms；控制面 5,527,976 B（激活 717,736、结果 4,810,240）。decode 约 4.8 tok/s（182.5＋11.1＋15 ms：`v_CP` 500 MB/s、`T_PS` 15 ms，🟡）。0.6B 同样绑定（310 个张量、无 `output.weight`）：每 token 读 390,753,280 B，`MUL_MAT` 197 个/token、同步 113。
- **对照**：Hummingbird 在 KV260 上 4.8 tok/s（上板实测，19.2 GB/s、94%，`hummingbird.md:142-149`）；DATE'25 4.9 tok/s（84.5%，`supp-date25` 第 117–120 行）；LlamaF 在 ZCU102 上 1.33–1.48 tok/s（`llamaf.md:121-126`）。8B 级模型在 4 GB 板上的 decode 都落在 4–5 tok/s。

---

## 6 实施里程碑

依赖：S1 → **S2 第一轮**（只测现成件 L0/I2/4B）→ **S3**（出位宽表并生成 L1–L5）→ **S2 第二轮**（补测 L1–L5）→ J1。S4 不依赖板卡，可与 S2/S3 并行；S5 依赖 S4；S6 与 S9 互相独立；S7 依赖 S4 与 S6；S8 依赖 S6 与 S7；S10 依赖 S5；S11 只在 S14 证明需要时做；S12 → S13 → S14 → S15 → S16 → S17 → S18，其中 S14 还要 S6，S15 还要 S7，S16 还要 S10，S17 还要 S3 的第二轮结果。S13 用现成静态四件，不依赖 S10。

| 决策点 | 时点 | 裁决什么 | 输入 |
|---|---|---|---|
| J1 | S2 第二轮之后 | 三选一：继续 8B 主线 / 同一后端改跑 4B / 转备选路线 B；Q-G2 的线一并定 | 两轮质量表 |
| J2 | S13 之后 | 阶梯里取哪一档；连续性取 CF1–CF4 哪一级 | QB1–QB4 |
| J3 | S15 之后 | HP 口是否需要新 FSBL；PL 时钟、口间交织与 BTT；控制面取哪个出口 | 带宽表与 QB5 |
| J4 | S16 之后 | 0.6B 的 M2 是否改走同一后端 | S16 数据（仓库所有者定） |

板上测量项一览：QB1 OS 预留、QB2 运行时开销与内存闭合、QB3 权重常驻（`pgpgin`），见 §2.3；QB4 物理段长分布，见 §3.6；QB5 控制面吞吐，见 §3.7；QB6 HP 口带宽表，见 S14。全部由 `tools/qwen3_8b_board_facts.py` 与 `scripts/qwen3_8b_bringup.sh` 采集，回填 `bench/RESULTS-QWEN3-8B.md`（列沿用 `test-plan:232-246` 的模板，命名沿勘察 §6-3）。

### 6.1 主机侧（现在就能做，按先后）

| # | 名称 | 交付物（仓库路径） | 主机验收（命令与判据） |
|---|---|---|---|
| S1 | 主机工具链落地 | `tools/qwen3_8b_toolchain_check.sh`；产物 `build/qwen3-8b/host/bin/`、`build/qwen3-8b/aarch64/bin/` | `bash tools/qwen3_8b_toolchain_check.sh`：原生版 `llama-bench --version` 打印 `version: 0.7.0-dev (build 1, commit f5027fb)`；交叉版 `file` 显示 `ARM aarch64 … statically linked` |
| S2 | 质量门（两轮：第一轮测现成件 L0/I2/4B；第二轮在 S3 生成后补测 L1–L5） | `tools/qwen3_8b_quality.py`（`--round 1`/`--round 2`）；`bench/RESULTS-QWEN3-8B.md` 质量表；`build/qwen3-8b/quality/*.json` | 第一轮：`uv run --frozen --no-sync --project hls4ml python -I -X utf8 tools/qwen3_8b_quality.py --round 1 --run-dir build/qwen3-8b/quality --out bench/qwen3-8b-quality.json`（候选 L0、I2、4B）：退出码 0，逐候选打印 Q-G1、Q-G2、Q-G4 的 PASS/FAIL；第二轮：同一命令换 `--round 2 --table docs/archive/qwen3-8b/bitwidth-table.json`，候选补 L1–L5 |
| S3 | 内存阶梯闭合器 | `tools/qwen3_8b_layout.py`；`docs/archive/qwen3-8b/bitwidth-table.json`（逐张量位宽表）；`build/qwen3-8b/layout.json` | `uv run --frozen --no-sync --project hls4ml python -I -X utf8 tools/qwen3_8b_layout.py --budget build/qwen3-8b/budget.json --table docs/archive/qwen3-8b/bitwidth-table.json --runtime-mib 161.6 --out build/qwen3-8b/layout.json`：任务口径（`--runtime-mib 376.5`）下 L0 的文件字节＝3,281,733,440、余量＝45,922,496，与 `budget` 相等；换成主机读数后余量＝271,261,478 B；连跑两次输出 sha256 相同 |
| S4 | v5 K-quant GEMV 核（含协同仿真） | `hls/gemv_k/`（`gemv_k.cpp` 可移植 C 核心、`gemv_k_tb.cpp`、`gemv_k.cfg`、`run_hls.py`、`host/check_gemv_k.cpp`、`run_checks.sh`、`RESULTS.md`、`reports/`） | `bash hls/gemv_k/run_checks.sh`：① 主机 g++ 对拍打印 `GEMV_K_HOST_CHECK PASSED`（四种类型每个 256 权重块的整数和与 llama.cpp 通用点积逐位相同，行结果相对误差 ≤ 1e-5）；② `vitis.bat -s` 日志出现 `CSIM PASSED`；③ **协同仿真跑通**：`run_hls.py` 里加协同仿真一步，日志通过，报告里的 AR 个数 ÷ 读拍数 ≤ 1/64（平均每条突发 ≥ 64 拍），并核对突发地址落在段表给定的范围内；协同仿真从未跑过，步骤名与报告字段以首次跑通为准。④ **三个出口都可切换**：仿真后端与主机对拍程序对 A、B、C 三个出口各跑一遍，结果逐位相同 |
| S5 | 后端（仿真模式） | `chipdoctor/ggml-fpga/`（源码、补丁、`check_emulation.sh`、`README.md`）；构建胶水补丁 `0001-ggml-fpga-backend.patch`，打在构建用的源码拷贝上 | `bash chipdoctor/ggml-fpga/check_emulation.sh`：补丁对 `f5027fb` 干净应用；`GGML_FPGA=ON`、`GGML_FPGA_EMULATE=1` 主机构建通过；**所有验收命令带 `--no-repack`**；Qwen3-0.6B-Q4_K_M 上 Q-G3 的三个条件全过（128 个 decode token、10 条 prompt 的前 32 token）：执行计数 197/token、同步 113、候选数＝执行数；逐 token 贪心输出后端开与关完全相同；decode 模式困惑度相对差 ≤ 1e-3 |
| S6 | 探针比特流（4 读＋1 写） | `scripts/create_bd_llm_k.tcl`（`PROBE=1` 变体）、`scripts/check_bd_llm_k.sh`；产物 `build/export/llm_k_probe.{bit,xsa}` 与 `build/qwen3-8b/vivado/*.rpt`。拓扑：4 个 AXI DMA（关 SG、128 bit、40 位地址），每个 DMA 的 `M_AXIS_MM2S` 接**自己的** `S_AXIS_S2MM`（流回环，TREADY 有消费者——悬空的流 FIFO 填满后 MM2S 就停发读，量出的是假吞吐）；`M_AXI_MM2S` 分别接 `S_AXI_HP0`–`HP3_FPD`（只读 DDR）；`M_AXI_S2MM` 接各自的 AXI BRAM 控制器＋64 KiB scratch BRAM（废料写进 BRAM，不占 DDR 带宽，DDR 上是纯读）；DMA 的 AXI-Lite 从口接 `M_AXI_HPM0_FPD`。写吞吐另测：把某个 DMA 的读源改指 BRAM、`M_AXI_S2MM` 改接 HP0 写通道（寄存器选模式，不重出比特流） | `bash scripts/check_bd_llm_k.sh`：`write_bitstream` 完成；WNS ≥ 0；新 XSA 的 `psu_init` 与现役镜像相比只多出 HP 口相关的 AFIFM 写；拓扑核对逐项断言：4 条 `M_AXIS_MM2S` 都接到消费者、4 个 `M_AXI_MM2S` 落在 4 个不同的 HP 口、4 个 `M_AXI_S2MM` 落在 BRAM 控制器 |
| S7 | **最终比特流（v5 IP 进 BD）** | `scripts/create_bd_llm_k.tcl`（`PROBE=0`）；产物 `build/export/llm_k.{bit,xsa}`；报告 `build/qwen3-8b/vivado/llm_k_utilization.rpt`、`llm_k_timing.rpt`、`llm_k_psinit.diff` | `bash scripts/check_bd_llm_k.sh --final`：综合、实现、`write_bitstream` 全部完成；WNS ≥ 0；资源在 §3.4 的包络内（DSP ≤ 630、BRAM_18K ≤ 365、LUT ≤ 68,520；器件总量取 `rpt:66`：2,520 / 1,824 / 274,080）；`psu_init` 差异只多出新增从口相关的 AFIFM 写。**本会话没有任何一次 `write_bitstream` 成功记录**，这一步是全案第一个必须拿下的主机验收 |
| S8 | BOOT.BIN 重出与分区核验 | `tools/qwen3_8b_bootbin.py`；`build/qwen3-8b/boot/BOOT_Q8B.BIN`（最终比特流版）与 `BOOT_Q8B_PROBE.BIN`（探针版）；`scripts/make_sd.sh` 新档位 `q8b`；`chipdoctor/models/MANIFEST.md` 新条目 | `uv run --frozen --no-sync --project hls4ml python -I -X utf8 tools/qwen3_8b_bootbin.py verify --old build/sdcard/BOOT.BIN --new build/qwen3-8b/boot/BOOT_Q8B.BIN`：`bootgen -dump` 后逐分区 sha256 比较，除 `system.bit.0.bin` 外全部相同。**依赖 S6 与 S7** |
| S9 | 板上脚本包 | `tools/qwen3_8b_physmap.py`（pagemap 段表工具，含 `--selftest`）、`tools/qwen3_8b_board_facts.py`（QB1–QB5 采集，含 `--selftest`）、`tools/qwen3_8b_cp_probe.cpp`（控制面吞吐探针）、`scripts/qwen3_8b_bringup.sh` | `uv run --frozen --no-sync --project hls4ml python -I -X utf8 tools/qwen3_8b_physmap.py --selftest && uv run --frozen --no-sync --project hls4ml python -I -X utf8 tools/qwen3_8b_board_facts.py --selftest`：合成页表、合成 `/proc/meminfo` 上断言全过，退出码 0 |
| S10 | 交叉版后端二进制 | `chipdoctor/ggml-fpga/build_cross.sh`、`check_cross.sh`；`build/qwen3-8b/aarch64/bin/` 下带 ggml-fpga 的 `llama-bench`/`llama-perplexity`/`llama-completion` 三件静态 aarch64；md5 登记进 `chipdoctor/models/MANIFEST.md` | `bash chipdoctor/ggml-fpga/check_cross.sh`：三件均为 `ARM aarch64 … statically linked` |
| S11 | FSBL 重放（条件触发） | `tools/qwen3_8b_fsbl_replay.sh`；`build/qwen3-8b/boot/fsbl.elf` | `bash tools/qwen3_8b_fsbl_replay.sh --check`：用现役 XSA 的 `psu_init` 重放，去调试段后的 FSBL 与现役分区 sha256 相同；换新 XSA 的 `psu_init` 后只多出新增从口相关的 AFIFM 写。重放流程本会话没做过；裸机链带 printf 链 newlib 至今失败（§9.3 第 9 条） |

S11 的依据：FSBL 的完整编译配方在 PetaLinux 工程的 `build/tmp/work/…/fsbl-firmware/2026.1+git/temp/log.do_compile`（🟢 读到编译旗标与链接行，编译器 `aarch64-none-elf-gcc` 即 XSCT 自带裸机链），源码在 `build/tmp/work-shared/embeddedsw-2026.1/git/`。

### 6.2 只能上板的（板卡恢复后，按先后）

| # | 名称 | 交付物 | 上板验收 |
|---|---|---|---|
| S12 | 链路恢复与板上事实包 | `bench/RESULTS-QWEN3-8B.md` §B0：QB1 OS 预留、QB2 两种加载模式下的内存闭合、QB3 常驻、QB4 段数、QB5 控制面吞吐（WC DDR 环写/读、Device BRAM 读、`dc civac`）；`scripts/qwen3_8b_bringup.sh facts` 的输出 | **进入条件**：第二张 SD 卡到位（`PROGRESS.md:46` 备卡待办）。`bash tools/board_ssh.sh 'uname -a'` 通；在板上跑 `bash /mnt/sd/qwen3_8b_bringup.sh facts`：`/proc/meminfo` 空载值、`/proc/config.gz` 复核、pagemap 对 root 可读且 `-lm mlock` 下按真实分配形态量的段数 ≤ 4,096、`ulimit -l` 可提到 unlimited、QB5 各项有数；全部写入 §B0 后裁决 J2 |
| S13 | 纯 PS 基线（两种加载模式；用现成静态四件，不依赖 S10） | `bench/RESULTS-QWEN3-8B.md` §B1 | `llama-bench -m <GGUF> -p 128 -n 128 -d 0 -b 128 -ub 128 -ctk q8_0 -ctv q8_0 -lm mlock -t 4 -r 3` 与 `-lm mmap` 各一遍（n_ctx＝n_prompt＋n_gen＋n_depth，`tools/llama-bench/llama-bench.cpp:1308`；`llama-bench` 没有 `-c`，`test-plan:216` 自己写着；`-b/-ub` 必须显式给，见 §2.3 QB2）；另跑现成静态 `llama-cli -m <GGUF> -c 1024 -b 128 -ub 128 -n 256 -t 4 -st --simple-io -v -lm mlock` 与 `-lm mmap` 各一遍，抄 `-v` 输出的缓冲四行与加载前后 MemAvailable、`VmHWM`、`dmesg` 无 oom-killer、decode 前后 `pgpgin` 增量。实测余量 < 0 则按阶梯降档重跑 |
| S14 | 探针比特流：HP 口可用性与吞吐 | `bench/RESULTS-QWEN3-8B.md` §B2 | 加载 `build/export/llm_k_probe.bit`（经 JTAG、U-Boot `fpga load` 或 S8 的 `BOOT_Q8B_PROBE.BIN` 之一）：ssh 可达；4 口合计读带宽 ≥ 9.4 GB/s（55%）为通过、≥ 13.6 GB/s（80%）为目标（4 个只读主通道同时读 1 GiB，低 2 GiB 与高 2 GiB 各一遍，周期计数器计时）；写通道量 PL→DDR 写 1 MiB 的吞吐；Device 映射读 BRAM 1 MiB 的吞吐；WC 映射 DDR 环 1 MiB 的写与读吞吐；用户态 `dc civac` 能否执行（出口 C）。同时判定 HP1–3 在现役 FSBL 下是否可用（J3） |
| S15 | 最终比特流上板：加载与单算子 | `bench/RESULTS-QWEN3-8B.md` §B3 | 加载 `build/export/llm_k.bit` 后，用 `chipdoctor/tools/regio.py` 读 0xA000_0000 的 ID 寄存器等于期望值；对 Q2_K/Q3_K/Q4_K/Q6_K 各取一个真实张量切片（主机黄金随 SD 卡带上板）：块整数和逐位相同、行结果相对误差 ≤ 1e-5；`MUL_CNT` 每调用加 1；用 v5 核的权重流口扫 口数{1,2,4} × BTT{2^11..2^16 B} × 交织方式 × {低 2 GiB, 高 2 GiB}，每点 3 次取中位数；三个出口各读回一遍，结果相同 |
| S16 | 后端端到端（0.6B 先行） | `bench/RESULTS-QWEN3-8B.md` §B4 | `Qwen3-0.6B-Q4_K_M.gguf`：Q-G3 的三个条件全过（`llama-perplexity -ub 1 -c 512 -b 512 --chunks 2 -t 4 --no-repack`，1024 个 decode token；后端 `GGML_FPGA=0` 与 `=1` 是同一个交叉版二进制）；执行计数 197/token、同步 113、候选数＝执行数；`llama-bench -m <GGUF> -p 128 -n 128 -d 0 -b 128 -ub 128 -ctk q8_0 -ctv q8_0 -t 4 -r 3` 的 decode tok/s、`T_PS`（token 时间 − PL 忙时间 − T_CP）入表；连续 3 次 256 token 无崩溃 |
| S17 | 8B 端到端 decode | `bench/RESULTS-QWEN3-8B.md` §B5 | 所选 8B GGUF：Q-G3 的三个条件全过（执行计数 253/token、同步 145）；`llama-bench -m <GGUF> -p 128 -n 128 -d 0 -b 128 -ub 128 -ctk q8_0 -ctv q8_0 -lm mlock -t 4 -r 3` 的 decode ≥ 2.7 tok/s 为通过、≥ 3.5 为目标（🟡，含 T_CP 与 T_PS）；10 条 prompt 过 Q-G1；连续 3 次 256 token 无 OOM（G4）；利用率按实测 tok/s × 每 token 字节 ÷ 实测带宽报告。板上耗时（🟡）：CPU 路径 1,024 个 decode token 约 17–34 分钟（按 0.5–1.0 tok/s），PL 路径约 4–6 分钟 |
| S18 | 调优与 v2 增强 | `bench/RESULTS-QWEN3-8B.md` §B6 | 逐项单独测：固定 S15 选出的交织与 BTT；PL prefill（P＝4）；读回通路改造、注意力进 PL 各自出数 |

---

## 7 上板流程与回退

1. **恢复链路**：主机有线网卡配 192.168.137.1/24，板端 192.168.137.50（`quickstart:15`）；`ipconfig` 先确认适配器已连接。不通则走串口 J83（`quickstart:41-44`）。
2. **只读事实包**（S12）：不改任何文件、不换比特流。
3. **纯 PS 基线**（S13）：现成静态四件＋GGUF 拷到 SD 卡（FAT32 单文件上限 4 GiB，Q2_K 级 3.28 GB 合规；Q8_0 参照模型只留主机）。**原 SD 卡不动，用第二张卡（8 GB 以上）；这张卡到现在还是待办（`PROGRESS.md:46`），是 S12 的进入条件。**
4. **比特流上线，三级由轻到重**：① JTAG 运行时加载（不持久；J2 为纯 JTAG，`quickstart:42`；线缆驱动与 `hw_server` **未验证**）；② U-Boot 提示符 `fpga load`（不持久；U-Boot 是否编入 `fpga` 命令**未验证**；打断与 `fatload`/`bootm` 的做法 2026-10-27 实测可用，`quickstart:90-108`）；③ `bootgen` 重出 BOOT.BIN（持久，S8）。
5. **新 BOOT.BIN 的构造与自证**：分区顺序照 `images/linux/bootgen.bif`（FSBL、PMU 固件、比特流、BL31、设备树、U-Boot）。除比特流外全部用现役分区：FSBL、BL31、U-Boot 取 `~/zcu102/plnx/zcu102_llm/images/linux/` 下的文件；设备树分区用 `bootgen -dump` 从现役 BOOT.BIN 里抽出的 `system.dtb.0.bin`（40,812 B）——盘上的 `system.dtb` 是 11-12 重出的 41,044 B 版本，与现役分区不同（🟢）。
6. **每级的通过判据**：启动到登录、`uname -a` 与原卡一致、`ssh` 通、`/dev/mem` 读 0xA000_0000 的 ID 寄存器等于期望值。
7. **回退**：任一级失败，换回原 SD 卡即回到现状（现役 BOOT.BIN `99e90c77…` 不被覆盖，新件另存 `build/qwen3-8b/boot/`）。启动失败卡在 pxelinux，是 `extlinux.conf` 没拷（`quickstart:81-82`）。
8. **HP 口与 PS 初始化**：现役镜像的 PS 配置没有使能任何 PL→PS 从口（🟢，§9.3 第 3 条），所以新比特流接出的 HP1–3 在现役 FSBL 下能否工作未知。顺序是：先按现役 FSBL 测（S14 第一轮）→ 不通则从 Linux 补写 AFIFM 的 QoS 寄存器再测 → 仍不通才用 S11 的新 FSBL 重出 BOOT.BIN。
9. **收工**：`sync` → `poweroff` → 断电拔卡（`quickstart:77`）；结果写回 `bench/RESULTS-QWEN3-8B.md`，环境元组随行。

---

## 8 风险与未决项

按「可能性 × 后果」排序。

| # | 风险 | 征兆 | 对策 |
|---|---|---|---|
| QR1 | **Q2_K 级质量过不了门**（最可能让整件事失去意义） | S2 的 Q-G1 或 Q-G2 不过 | 先试「同一后端跑 4B」（零增量）；再试逐张量位宽表 + imatrix 重压；都不行则转备选路线 B（J1） |
| QR2 | 内存余量薄，两个减项都是估算 | S13 实测余量比账面更紧 | 阶梯降到 L1/L4/L5；compute buffer 靠 `-b` 压小；裸 shell 启动省常驻进程（`quickstart:99-108`） |
| QR3 | **现役 FSBL 没初始化新增从口** | S14 中新增口不可用或带宽异常 | §7 第 8 步的三级顺序；S11 的重放有确定性验收 |
| QR4 | 四口带宽利用率未知（55%–94% 都有可能） | S15 最优值 < 55% | 交织方式、BTT 全部寄存器可编程；时钟 250/300 MHz 两版；仍不够则 A 线路的收益要重估 |
| QR5 | 物理连续性不够 | S12 的段数 > 4,096 | CF2/CF3（§3.6），最后才是 CF4 |
| QR6 | **控制面吞吐不够**：7.2 MB/token，`v_CP` 未测 | QB5 的实测吞吐 < 361 MB/s | 出口 A（DDR 环，默认）；不够再上出口 C（可缓存缓冲＋用户态缓存维护）；出口 B（BRAM 邮箱）只作对照 |
| QR7 | `write_bitstream` 从未成功、协同仿真从未运行 | S7 或 S4 失败 | 两个都排进主机里程碑（S4、S7），板卡时间只用来加载和测；S4 首次跑通时把步骤名与报告字段定稿 |
| QR8 | prefill 在 A53 上不可交互 | 256 token 至少 7.3 分钟 | v1 明确接受；v2 的 PL prefill 在 S18 |
| QR9 | PS 串行段比估计的大 | S16 的 `T_PS` 占 token 时间 > 15% | 把注意力与标量算子搬进 PL（Hummingbird 的 SPU），那是 v2 的工作量 |
| QR10 | 交叉工具链的目标 glibc 与板上不同 | 动态链接的程序起不来 | 全静态链接（`BUILD-INFO.md:15-21` 的做法） |
| QR11 | 板卡不通 | `ping` 不通 | 主机侧 S1–S11 全部不依赖板卡 |
| QR12 | 与既有结论冲突未裁决 | — | §9.2 |
| QR13 | `llama-server`/`llama-cli` 现在编不出来 | Web UI 资源步骤失败（A 附录 A-6，本会话未复验） | 8B 线只用 bench / perplexity / completion；依赖 llama-server 的应用层暂不接 8B |
| QR14 | ggml-fpga 后端需要两处构建胶水补丁（CMake 开关与后端注册表），「源码一行不动」只对内核、调度器、图构建文件成立；补丁随上游漂移的维护成本没估 | 补丁对 `f5027fb` 干净应用；首次跑通后登记维护成本 | `check_emulation.sh` 的第一项判据 |

**未决项**：Q-G2 的线（25% 是自定）；G1 的 512 MiB 门怎么给 8B 改写；0.6B 的 M2 是否改走同一后端（J4）；PS DDR 峰值带宽 17.06 还是 19.2 GB/s；URAM 总量（`test-plan:62` 写 27.6 Mb，`rpt:66` 写可用 0，原因未查，本方案不依赖 URAM）；Si570 输入频率、HP 口 AXI 时钟上限、JTAG 线缆驱动都没核实；控制面三个出口的吞吐、CF1 的实际段数、4.4 GMAC/s 之外的板上数字都只是推断；B 路线的裸机启动链到 J1 为止没有任何里程碑验证过。

**评审意见处理**（十条必改全部照改；七条建议也都采纳）：

| 评审条目 | 处理 |
|---|---|
| 必改 1 等价性门测不到 PL | 照改。Q-G3 换成 decode 口径（`-ub 1` 的困惑度＋10 条 prompt 逐 token 对比），命令带 `--no-repack`，以后端执行计数为准入条件；§3.2 的条件改成「src1 是 F32 且只有 1 行」（§3.2、§3.3、§4.3、S5、S16、S17） |
| 必改 2 控制面的映射属性与数据量 | 照改。写明非 RAM 地址恒为 MT_DEVICE_nGnRnE；每 token 7,224,896 B 进性能模型；v5 从 S4 起做三个出口，默认走 DDR 环（§3.4、§3.7、§5、QR6、S12 的 QB5） |
| 必改 3 `llama-bench` 的 `-c` | 照改。用 `-p/-n` 控制上下文，显式给 KV 类型；`-ctv q8_0` 在主机 CPU 后端上生效（KV buffer 76.50 MiB），板上复核（§2.3、S13、S16、S17） |
| 必改 4 最终比特流没有主机里程碑 | 照改。新增 S7（v5 IP 进 BD，综合、实现、`write_bitstream`、时序、资源），S15 只负责加载与单算子 |
| 必改 5 带宽探针的拓扑 | 照改。探针改成 4 个独立只读通道加 1 个只写通道（S6），交织与 BTT 的细扫描改用 v5 核的权重流口（S15） |
| 必改 6 连续性梯子 | 照改。改名 CF1–CF4；CF1 加 `-lm mlock` 与每 token 复核；CF2 写明只配 L1 及以下；CF3 的窗口按 L0 的 3,124.0 MiB 重算 |
| 必改 7 质量不过门时没有退路 | 照改。J1 加「同一后端跑 4B」为第二选项，§9.1 单列；4B 的文件、类型、速度已核出 |
| 必改 8 prefill 的 8.8 GMAC/s | 照改。按唯一板上点重算为 1.71–1.89 s/token、256 token 至少 7.3 分钟；S17 的板上耗时补上估算 |
| 必改 9 INT4-g128 的字段引用 | 照改。单池口径 −855.2 MiB、分层口径 −243.2 MiB 分开写；`UD-IQ2_XXS` 改为文件 2.545 bit/权重 |
| 必改 10 协同仿真没进 S4 的验收 | 照改。S4 加协同仿真与 AR 突发计数判据；步骤名与报告字段以首次跑通为准 |
| 建议 ① 运行时开销用主机读数 | 采纳。§2 按主机读数重算，闭合条件放宽到 OS 预留 ≤ 609 MiB（板上 `-t 4` 待复核） |
| 建议 ② `T_PS`＝20 ms 在乐观端 | 采纳。§5 写明没有逐算子分解的手段，改由仿真后端计时与板上反推 |
| 建议 ③ 权重缓冲的分配形态 | 采纳。§3.6 与 QB4 按约 37 个独立缓冲的真实形态量段数；段数超限时再议加载器对齐开关 |
| 建议 ④ 第二张 SD 卡 | 采纳。写进 S12 的进入条件（`PROGRESS.md:46`） |
| 建议 ⑤ P0–P3 撞号 | 采纳。改名 CF1–CF4 |
| 建议 ⑥ 253 次与 145 次不一致 | 采纳。§3.5 统一为 253 个 `MUL_MAT`、145 个同步点 |
| 建议 ⑦ MEADOW 的 1.72× 不是实测 | 采纳。§1 改为「论文报告、没交代测法」 |

**第二轮评审意见处理**（五条必改照改，四条建议照改，一处复核异议）：

| 评审条目 | 处理 |
|---|---|
| 必改 1 悬空流测不出带宽 | 照改。每个 DMA 的 `M_AXIS_MM2S` 接自己的 `S_AXIS_S2MM`（流回环有消费者），`M_AXI_S2MM` 写各自的 scratch BRAM（废料不落 DDR，DDR 上是纯读）；写吞吐用「读源改指 BRAM、S2MM 写 HP0」的模式测；拓扑核对加「4 条 MM2S 流都有消费者」的断言（S6） |
| 必改 2 v5 规格段被删、S7 引用落空 | 照改。规格段恢复进 §3.4（K、行数、256 路、包络 DSP ≤ 630 / BRAM_18K ≤ 365 / LUT ≤ 68,520），S7 的「§3.4 的包络」重新有出处 |
| 必改 3 4B 少算绑定 lm_head | 照改。4B 无 `output.weight`（398 张量，嵌入表 Q6_K 319,065,600 B），每 token 读改为 2,491,323,904 B、权重流 182.5 ms、decode 约 4.8 tok/s；0.6B 同口径（390,753,280 B、197/113）；§2.1、§5、§9.1 三处同步 |
| 必改 4 bench 命令缺 `-b/-ub` | 照改。S13/S16/S17 全部显式 `-b 128 -ub 128`；QB2 写明默认 `-b 2048 -ub 512` 在 ctx 1024 下把 compute buffer 推到 337.85 MiB（实测）；S13 改用现成静态 `llama-cli`（四件里在），不依赖 S10 |
| 必改 5 S2↔S3 成环 | 照改。S2 拆两轮：第一轮测现成件（L0/I2/4B）→ S3 出位宽表并生成 L1–L5 → 第二轮补测；依赖行照此改写，J1 移到第二轮之后 |
| 建议 ① `.config` 行号写反 | 采纳。IKCONFIG_PROC 在 `.config:149`，`:7489` 是 `PROC_PAGE_MONITOR` |
| 建议 ② 出口 C 的 UCI 位 | 采纳。`sysreg.h:876` 的 `SCTLR_EL1` 初始值含 UCI，用户态 `dc civac` 大概率可执行，S14 实测 |
| 建议 ③ mlock 不可迁移的出处 | 采纳。补 `mm/migrate.c:311`、`mm/compaction.c:1098-1102`（含「CMA takes them」的警告），每 token 复核保留 |
| 建议 ④ 4B/0.6B 执行计数写进 §9.1 | 采纳。4B 253/145（绑定的 lm_head 仍是 1 个）、0.6B 197/113 |
| 复核异议：`llama-bench -v` 不打印缓冲四行 | **部分不成立**。实测它打印（4,418 行里 10 处命中），但日志带 ANSI 色码，直接 grep 会漏——评审的 grep 大概率因此落空。S13 仍用 `llama-cli`（理由是四件里现成），QB2 注明 bench `-v` 也可用、须先剥色码（§9.3 第 24 条） |

---

## 9 备选路线与引用

### 9.1 备选路线（被放弃的做法与回头条件）

| 路线 | 内容 | 什么条件下回头 |
|---|---|---|
| **同一后端跑 4B**（零增量工程） | `chipdoctor/models/Qwen3-4B-Instruct-2507-Q4_K_M.gguf`，2,497,281,120 B，已在库；热张量 Q4_K ×216、Q6_K ×36，其余 F32 norm；嵌入表与 lm_head 绑定（无 `output.weight`），每 token 读 2,491,323,904 B（权重流 U＝80% 约 182.5 ms，decode 约 4.8 tok/s 🟡）；`MUL_MAT` 253 个/token、同步 145（绑定的 lm_head 仍是 1 个）；按主机读数口径余量约 1,007 MiB | **J1 的第二选项**：8B 的 Q-G1/Q-G2 过不了而 4B 的能过。K＝2560/9728 都在 v5 的运行时范围内，类型集相同，后端代码不改；`survey:115` 本来就把 4B 定为 agent 栈主模型 |
| B：裸机 + W4 全 PL | PS 裸机只做调度/分词/采样，W4 权重 3,903,533,056 B＋KV＋运行时 32 MiB 在物理 4 GiB 口径下闭合（余 264.8 MiB），decode 模型值 3.41 tok/s | ① 8B 与 4B 都过不了质量门；② 裸机启动链（`bootelf`、SD 驱动、newlib 链接）在板上验证可行——这条分支到 J1 为止没有任何里程碑验证过，§9.3 第 9 条还记着裸机链带 printf 链 newlib 失败 |
| C：W4-g256 + PL DDR 分池 + 嵌入表留 SD | 常驻 3,844,407,296 B，PS DDR 余 11.2 MiB | ① 同 B 的条件 ①；② PL DDR 通路（MIG、PS 访问窗口）在板上启用并测出带宽；③ SD 卡每 token 随机读一行的延迟 < 10 ms。代价同样是全 PL 数据通路 |
| 论文式 Hummingbird 复现（LLaMA3-8B） | `hb-plan` 原样 | 维持为独立并行线（`PROGRESS.md:60-61`），本方案不改它 |
| 自定义权重格式 + 自研运行时 | C 的 S-k 格式与量化器 | 仅当 GGUF 现成类型表达不了所需的位宽表（例如需要非 2/3/4/6 bit 的档）时 |
| LlamaF 的中转调度 | 权重 `memcpy` 进 device buffer 与 kernel 重叠 | 不回头：权重每 token 在 DDR 走两遍，Qwen3-8B 下约 1.4 tok/s 以下（A §4.6） |
| MEADOW weight packing、TPHS | 见 §1 | 论文报告的整层收益没交代测法（`meadow.md:148`、`:195`）；不回头，除非在 Qwen3-8B 量化码上测出 ≥ 1.3× 的无损压缩 |
| v2 增强（不是备选，是后续） | PL prefill、注意力进 PL、PL DDR 作第二带宽池、嵌入表进 PL DDR | S17 通过之后按 S18 逐项评估 |

### 9.2 与既有结论的关系（⑤）

| 既有结论（出处） | 本方案的处理 | 依据 |
|---|---|---|
| 「≥7B 全排除」（`survey:75`、`:115`、`:231`、`:111`） | **修正**：前提「Q4」成立——Q4_K_M 余量 −1,621.4 MiB、INT4-g128 单池 −855.2 MiB（分层口径 −243.2 MiB），确实放不进；被推翻的只是「一切 ≥7B」：Q2_K 级在任务口径下放得下 | `budget.largestFitting`；§2.1。附带条件：质量只有小样本探针、OS 预留按主机读数 ≤ 609 MiB |
| 「8B 必须走论文式卸载」（`hb-plan:93`） | **修正**：装得下并不需要卸载嵌入表；卸载路线保留为备选 | §2.1 |
| 「lm_head 进 PL DDR」（`hb-plan:75`） | **不采用**：lm_head 每 token 整读一遍，需要 PS DDR 的带宽；PL DDR 是 16 位宽窄存储（`bringup:416`） | 与 B §1.4 同一判断 |
| G1「加载后 MemAvailable ≥ 512MB」（`test-plan:23`） | **做不到，待裁决**：叠加后可给权重的只有 2,790,785,024 B（C §2.6） | `budget.sensitivity`。建议给 8B 线另立 G1-8B：256 token 不 OOM 且 `pgpgin` 不增长 |
| 「不改 llama.cpp 内核，自写只支持 0.6B 结构的 decode 循环」（`survey:50`） | 8B 线**不写** decode 循环，改为加后端；内核、调度器、图构建文件零改动，构建胶水两处补丁 | 0.6B 的「结构极简单、约 1k 行」的理由对 8B 不成立；且没有 CPU 回退的自研循环每一步都要板卡 |
| 「已入库 8 件 GGUF 为唯一测试对象」（`survey:5`） | **不改**；8B 登记为并行研究线 | 勘察 §6-2；需仓库所有者登记 |
| M2/M3 验收线 >8 / ≥15 tok/s（`test-plan:32`、`survey:219-220`） | **维持**为 0.6B 口径；8B 线用 G2 的 ≥ 2 tok/s（`test-plan:30`）加本方案的通过/目标线 | §6.2 |
| 「INT8 流入做保底，INT4 作优化项」（`survey:239`） | **维持**：v4 仍是保底；8B 线读 K-quant 位切片 | §3.1 |
| 「单文件 < 4GiB 不构成约束」（`bringup:89`） | **修正**：只对 ≤ 4B 成立；8B 线只有 Q2_K 级文件上卡，Q8_0 参照模型只留主机 | §7 第 3 步 |
| 「无法为板卡新编 C/C++ 程序」（`探针` §5） | **被本会话推翻**：Arm GNU 工具链免 sudo 可用 | §9.3 第 9 条 |
| 「Vivado 许可是否有效未验证」（`探针` §1.2） | **已验证有效**；`write_bitstream` 仍未验证 | §9.3 第 1 条 |
| 「CMake 工程要么绝对路径工具要么放进 WSL」（`探针` §10） | **补充**：Git Bash＋Vivado 自带 cmake/ninja＋MSYS gcc 可原生构建 llama.cpp | §9.3 第 8 条 |

### 9.3 本会话实跑记录（🟢；临时产物都在被忽略的 `build/` 与 WSL `/tmp` 下）

| # | 命令（要点） | 结果 |
|---|---|---|
| 1 | `vivado.bat -mode batch -source disc.tcl`（建工程、套 ZCU102 预设、列板接口） | 日志首部 `A valid Vivado Design Suite CORE license has been detected… will expire on 09-sep-2027`；`BOARD_PART=xilinx.com:zcu102:part0:3.4`；接口含 `user_si570_sysclk`、`reset`；预设 PL0 时钟 100 MHz |
| 2 | 同上，逐个置 `PSU__USE_S_AXI_GPx=1` | GP0→`S_AXI_HPC0_FPD`、GP1→`HPC1`、GP2→`HP0`、GP3→`HP1`、GP4→`HP2`、GP5→`HP3`、GP6→`LPD`（IP `zynq_ultra_ps_e:3.5`）；`PSU__USE_S_AXI_HP0` 这类参数名不存在 |
| 3 | WSL 只读：解析 `~/zcu102/plnx/zcu102_llm/project-spec/hw-description/system.xsa`（1,041,401 B）与 `psu_init.tcl`（18,212 行） | `PSU__USE__S_AXI_GP0–6` 全为 0；`PSU__USE__M_AXI_GP0=1`、GP1=0；`M_AXI_HPM0_FPD` 接 `hw_health_0`（0xA0000000）；`PSU__USE__IRQ0=1`；FPD 的 AFIFM 写只有 AFIFM0（0xFD360008/1C） |
| 4 | 读构建树内核 `.config`、`rootfs.cpio` | `CONFIG_STRICT_DEVMEM` 未设、`DEVMEM=y`、`PROC_PAGE_MONITOR=y`、`TRANSPARENT_HUGEPAGE=MADVISE`、`READ_ONLY_THP_FOR_FS` 未设、`HUGETLBFS=y`、`CMA_SIZE_MBYTES=256`、`IKCONFIG_PROC=y`、`FPGA_MGR_ZYNQMP_FPGA=y`；`rootfs.cpio` 154,387,968 B。**口径**：这是构建树里的配置，没有从 `image.ub` 里提取核对 |
| 5 | `md5sum` 启动件 | `BOOT.BIN` `99e90c77…`、`image.ub` `feed0633…`，与 `quickstart:125-126` 一致 |
| 6 | `bootgen.bat -image repro.bif -arch zynqmp -o BOOT_repro.BIN -w` | `Bootimage generated successfully`，28,475,760 B |
| 7 | `bootgen.bat -arch zynqmp -dump <BIN> -dump_dir <已存在的目录>`，对新旧两件逐分区 `sha256sum` | FSBL、BL31 两段、U-Boot 四个分区的 sha256 相同（`c140d074…`、`5b374fef…`、`fcdfdf17…`、`1ba047e5…`）；比特流分区同为 `98519534…`（现役 BOOT.BIN 用的就是盘上的 `system.bit`）；只有设备树分区不同（现役 40,812 B，盘上 41,044 B） |
| 8 | Windows 原生构建：Vivado 自带 cmake 4.0.1＋ninja＋MSYS gcc 15.2.0，`-DLLAMA_CURL=OFF -DLLAMA_BUILD_SERVER=OFF -DLLAMA_BUILD_UI=OFF`，目标 quantize / perplexity / imatrix / bench / completion | 全部编过；`llama-bench --version` → `version: 0.7.0-dev (build 1, commit f5027fb)`、`built with GNU 15.2.0 for Windows AMD64` |
| 9 | 下载 Arm GNU Toolchain 13.3.Rel1（144,689,292 B，sha256 `322f0b44…1eb5`，经代理），WSL 内解到 `/tmp`，交叉构建 llama.cpp（旗标照 `BUILD-INFO.md:15-21`，加 `-static`） | `llama-bench`、`llama-perplexity`、`llama-quantize`、`llama-completion` 四件均 `ELF 64-bit LSB executable, ARM aarch64, version 1 (GNU/Linux), statically linked`；222 s（-j 10）。裸机链 `aarch64-none-elf-gcc` 带 printf 链接 newlib 仍失败（缺 `_getpid`），无 libc 的 ELF 可链 |
| 10 | 下载 `unsloth/Qwen3-8B-Q2_K.gguf`（hf-mirror 直连） | 3,281,733,440 B（与 `budget` 相同），sha256 `7226e018…a5cf`，20.3 MB/s |
| 11 | 下载语料 `datasets/ggml-org/ci/wikitext-2-raw-v1.zip` | 4,721,645 B；`wiki.test.raw` 1,290,590 B |
| 12 | `llama-perplexity -m <模型> -f wiki.test.raw -c 512 -b 512 -ub 512 --chunks 16`，Q2_K（`-t 8`）与 Q8_0（`-t 8`）各一遍 | 最终估计：Q2_K `PPL = 13.2900 +/- 0.64966`，Q8_0 `PPL = 11.4484 +/- 0.55880`（完整输出在 `build/qwen3-8b/plan-scratch/ppl/`）。`UD-IQ2_M`（`-t 24`，主机空闲）`PPL = 13.2680 +/- 0.63641`，文件 3,110,897,472 B、sha256 `1dfd67f3…68b2`。比值：Q2_K/Q8_0＝1.161，UD-IQ2_M/Q8_0＝1.159。10 条 prompt 的粗探针（`llama-completion -n 64 --temp 0 -no-cnv`，裸补全口径，`-t 8`）：输出在 `build/qwen3-8b/plan-scratch/ppl/g3/` |
| 13 | `python build/qwen3-8b/plan-scratch/plan_numbers2.py` | §2 的两种口径、§3.4 的控制面字节、§5 的 T_CP 表与 prefill 外推都出自它；L0 的任务口径三项与 `budget` 对账为 True。v1.0 用的 `plan_numbers.py` 里 4.0 与 8.8 GMAC/s 只是输入，不是外推，本版不再引用 |
| 14 | `build_hp4.tcl` 四次（PS＋4×HP＋2×DMA＋SmartConnect＋Clocking Wizard，到 `write_bitstream`），另有五次只读探查 | **没有一次走到综合**：依次卡在差分时钟输入是接口脚（两次）、`PRIM_SOURCE` 取值名、SmartConnect 的时钟脚名；随后的探查被中止，未再重试。`write_bitstream` 在本机是否可用仍然未知；这个脚本的拓扑（2 个 DMA 回环，读口只有 HP0/HP2）也不能当带宽探针用，S6 重新设计 |
| 15 | 本轮复核（只读）：`sed -n` 读 `tools/perplexity/perplexity.cpp:366-374`、`ggml/src/ggml-cpu/repack.cpp:5006-5009`、`:5201`、`:5248`、`ggml/src/ggml-backend.cpp:221-226`、`ggml/src/ggml-cpu/ggml-cpu.c:392-393`、`:1328-1331`、`tools/llama-bench/llama-bench.cpp:1308`、`common/common.h:348-349`、`common/arg.cpp:2705-2707`、`include/llama.h:207-214` | 与评审意见逐条一致 |
| 16 | host 版 `llama-completion.exe -m <Q2_K> -c 1024 -b 128 -ub 128 -t 8 -n 1 -no-cnv --no-warmup -v -p hi`（默认） | `CPU_Mapped model buffer size`：35 个 65.59 MiB、1 个 52.14 MiB、1 个 695.07 MiB（共 37 个缓冲）；`CPU_REPACK model buffer size = 81.00 MiB`；KV（F16 默认）144.00 MiB；output 0.58 MiB；compute 84.44 MiB；日志 `load_mode = mmap` |
| 17 | 同上，加 `-lm mlock -ctk q8_0 -ctv q8_0 --no-repack` | 日志 `load_mode = mlock`；`CPU model buffer size = 3124.02 MiB`；KV 76.50 MiB；output 0.58 MiB；compute 84.52 MiB；内存明细 `Host 3285 = 3124 + 76 + 84` |
| 18 | `llama-bench.exe -m <0.6B> -c 1024 -b 128 -ub 128 -t 4 -p 8 -n 4 -r 1` | `error: invalid parameter for argument: -c`，exit 1 |
| 19 | `llama-perplexity.exe -m <0.6B> -f wiki.test.raw -c 64 -b 64 -ub 1 --chunks 1 -t 4 --no-repack` | 可运行：`PPL = 20.9756 +/- 11.72347`（64 token）；同一条语料 `-ub 64` 时 `PPL = 21.2926 +/- 11.85568` |
| 20 | WSL 只读：`sed -n` 读内核源 `arch/arm64/mm/mmu.c:106-114`、`arch/arm64/include/asm/pgtable.h:786-789`、`drivers/char/mem.c:351-353`、`mm/memblock.c:1964-1970`、`mm/khugepaged.c:2744` | `phys_mem_access_prot`：非 RAM 页帧 → `pgprot_noncached`（MT_DEVICE_nGnRnE），RAM 页帧带 `O_SYNC` → `pgprot_writecombine`（MT_NORMAL_NC）；与评审意见一致 |
| 21 | 解析 `Qwen3-4B-Instruct-2507-Q4_K_M.gguf` 的头部与张量目录 | 36 层、hidden 2560、FFN 9728、32 个 Q 头、8 个 KV 头、head_dim 128；398 个张量；热张量 Q4_K ×216（1,765,048,320 B）、Q6_K ×36（406,425,600 B）、F32 ×145（784,384 B），除嵌入表外合计 2,172,258,304 B；嵌入表 Q6_K 319,065,600 B。当时误把「除嵌入表外合计」当成每 token 读（4B 绑定嵌入表，见第 25 行），v1.2 已改 |
| 22 | 读 `budget.json` 的 `custom/INT4-g128` 等 | `psDdrMarginBytes`＝−896,765,952 B（−855.2 MiB，单池口径）；`psDdrMarginLayeredBytes`＝−254,988,288 B（−243.2 MiB，分层口径）；`unsloth/Qwen3-8B-Q2_K` 的 `tensorBytes`＝3,275,776,000 B（3,124.0 MiB）；`UD-IQ2_XXS` 的文件 2.545 bit/权重 |

| 23 | host 版 `llama-completion.exe -m <Q2_K> -c <ctx> -b <b> -ub <ub> -t 8 -n 1 -no-cnv --no-warmup -v -p hi -lm mlock -ctk q8_0 -ctv q8_0 --no-repack`，三档批形状 | compute buffer：ctx 1024＋`-ub 512` → **337.85 MiB**；ctx 1024＋`-ub 128` → **84.52 MiB**；ctx 256＋`-ub 256` → **168.59 MiB**（model 3,124.02、KV 76.50、output 0.58 三项不变）。bench 默认 `-b 2048 -ub 512`（`--help` 实读），所以板上命令必须显式 `-b/-ub` |
| 24 | host 版 `llama-bench.exe -m <0.6B> -p 128 -n 128 -d 0 -b 128 -ub 128 -ctk q8_0 -ctv q8_0 -lm mlock -t 4 -r 1 -v` | exit 0；结果 pp128 292.72 t/s、tg128 22.42 t/s；`-v` 日志 4,418 行里缓冲四行**有**（10 处命中），但被 ANSI 色码包住，剥掉后可见 `CPU model buffer 167.90`＋`CPU_REPACK 204.75`＋`KV 14.88`＋`compute 76.83` MiB——直接 grep 会漏 |
| 25 | 解析 4B/0.6B/8B 三个 GGUF 的张量目录 | 4B：398 张量、**无 `output.weight`**（绑定），`token_embd` Q6_K 319,065,600 B → 每 token 读 2,491,323,904 B；0.6B：310 张量、无 `output.weight`，`token_embd` Q6_K 127,626,240 B → 每 token 读 390,753,280 B，`MUL_MAT` 197/token、同步 113；8B（Q2_K）：399 张量、**有** `output.weight`，除嵌入表外合计 3,071,574,016 B＋嵌入 1 行 1,344 B＝3,071,575,360 B，与 `budget.bytesPerToken` 相等 |
| 26 | WSL 只读：内核源与 `.config` 的行号核对 | `.config:148-149`＝IKCONFIG/IKCONFIG_PROC、`:7489`＝PROC_PAGE_MONITOR；`arch/arm64/include/asm/sysreg.h:876` 的 `SCTLR_EL1` 初始值含 `SCTLR_EL1_UCI`；`mm/migrate.c:311` 一带排除 mlocked 页；`mm/compaction.c:1098-1102` 跳过 unevictable 并注释「CMA takes them」；`arch/arm64/mm/mmap.c:60-62`：`STRICT_DEVMEM` 未设时 `/dev/mem` 只查 PHYS_MASK |

**本会话没做的**：板上一项都没测；HLS 没跑；协同仿真没跑；FSBL 没重放；`llama-server`/`llama-cli` 没尝试构建；中文语料没取；`extlinux.conf` 加 `append` 的做法没在板上验证；困惑度全集没跑；10 条 prompt 没按仓库 G3 的对话口径跑；控制面三个出口的吞吐一个数都没有；最终比特流没产出。

**留下的临时产物**（都不入库，可随时删除）：`build/qwen3-8b/plan-scratch/`（`host-build/`、`dl/q2_k/` 3.28 GB、`dl/iq2_m/` 3.11 GB、`toolchain/` 145 MB、`bootgen_repro/`、`vivado_hp/`、`ppl/`、各探针脚本与日志）；WSL `/tmp/planprobe-toolchain/` 与 `/tmp/planprobe-xbuild/`。

### 9.4 引用

- 候选方案：`docs/archive/qwen3-8b/proposals/a-cpu-fpga-coprocessing.md`、`b-pl-dataflow.md`、`c-compression-and-tiering.md`。
- 报告：`docs/archive/qwen3-8b/surveys/repo-survey.md`、`toolchain-probe.md`；内存账 `build/qwen3-8b/budget.json`、`tools/qwen3_8b_budget.py`、`tools/qwen3_8b_facts.json`。
- 论文笔记：`docs/archive/qwen3-8b/papers/` 下 `llamaf.md`、`hummingbird.md`、`on-device-qwen2.5.md`、`embda.md`、`meadow.md`、`supp-date25-llama2-7b-kv260.md`（论文数字全部转引自笔记，原文未在本会话复核）。
- llama.cpp `f5027fb`：`ggml/src/ggml-common.h`、`ggml/src/ggml-backend.cpp`、`ggml/src/ggml-backend-reg.cpp`、`ggml/src/ggml-blas/ggml-blas.cpp`、`ggml/src/ggml-cpu/repack.cpp`、`ggml/src/ggml-cpu/ggml-cpu.c`、`src/llama-context.cpp`、`src/llama-model-loader.cpp`、`tools/quantize/quantize.cpp`、`tools/perplexity/perplexity.cpp`、`tools/llama-bench/llama-bench.cpp`、`common/common.h`、`common/arg.cpp`、`include/llama.h`（行号本会话读过）。
- 板卡与镜像：`docs/archive/zcu102-os-quickstart-2026.md`、`docs/archive/zcu102-board-bringup-guide.md`、`docs/archive/hummingbird-zcu102-llm-deployment.md`、`hls/gemv/RESULTS.md`、`hls/gemv/reports/csynth_v4.rpt`、`scripts/create_bd_llm_top.tcl`、`chipdoctor/deploy/out/aarch64-master/BUILD-INFO.md`；WSL `~/zcu102/plnx/zcu102_llm/`（`project-spec/hw-description/`、`images/linux/bootgen.bif`、内核 `.config` 与源码树）。
- 工具链：Arm GNU Toolchain 13.3.Rel1（`armkeil.blob.core.windows.net/developer/Files/downloads/gnu/13.3.rel1/binrel/`，经代理）。

*引用口径：🟢 为 2026-11-25 至 26 本会话在 `F:\FPGA` 与 WSL archlinux 内实跑命令所得；📖 为论文笔记与仓库文档原文；🟡 为本文件的估算与推断。板上实测值为零，所有 tok/s 都是模型值。*
