# ZCU102 大模型部署与优化：调研总纲（2026-10）

> **唯一选型依据**（六份合一：方案书 v2.0 + 模型层/推理算法层/智能体系统层三份调研 + ReAct 板上复现方案 + 原总纲）。读者：选题决策与论文写作。
> 项目目标：将大模型相关算法部署到 ZCU102 FPGA 验证板，进行性能评测与优化；选定工作须**有意思（算法层面）、火/主流、可在板上跑出 baseline**。
> 上板操作手册：[zcu102-board-bringup-guide.md](zcu102-board-bringup-guide.md)；实验判据与测量纪律：[zcu102-edge-inference-test-plan-2026.md](zcu102-edge-inference-test-plan-2026.md)。**2026-10-26 计划收窄（用户决定）**：本测试窗口只测 Qwen 家族 LLM——已入库 8 件 GGUF 为唯一测试对象（Qwen3-0.6B Q4_K_M/Q5_K_M/Q8_0、Qwen3-1.7B Q4_K_M、Qwen3-4B-Instruct-2507 Q4_K_M、Qwen2.5-0.5B/1.5B/3B 各 Q4_K_M）；Llama 家族（作为被测模型）、DPU CNN 路线（Vitis AI 镜像与 xmodel）、hls4ml Jet-Tagger 与 FINN KWS-MLP 移出测试窗口，磁盘文件一律保留不删（清单以 `chipdoctor/models/MANIFEST.md` 为准）。本文为调研历史记录：调研结论、候选表与文献锚点保留，仅「本窗口测什么」的口径随收窄更新；llama.cpp 为推理框架名（非 Llama 家族），不随移出。

## 1. 研究定位

### 1.1 研究问题、贡献与定位

- **研究问题**：在边缘 MPSoC 上，batch=1 LLM 解码的瓶颈是什么？能否用 PL（FPGA）把解码从 CPU 算力受限推进到内存带宽受限的 roofline 上限？
- **一句话贡献**：在 ZCU102 上实现权重流式（weight-streaming）的 INT4/INT8 解码加速引擎，把 0.6B 模型解码速度从 CPU 基线（预期 2–8 tok/s）提升到 **15–25 tok/s**（带宽 roofline 的 50–80%），并给出完整 roofline/能效分析。
- **v1→v2 转向**：v1（板载硬件医生 Agent）的核心贡献在 Agent 应用层，LLM 推理只是"把 llama.cpp 跑起来"，与"高效大模型推理系统"主题不匹配；v2 把推理效率提为主轴（2026-10-15 起健康监测链移除，意图路由/工具白名单/regio 框架保留为 M2 控制面与 M4 演示层基础设施）。
- **文献定位**：FlightLLM、DFX 在 Alveo/V70 级数据中心卡上验证 FPGA LLM 推理；SJTU 等在 Zynq 级平台做过探索——**同板先例**：[SJTU ZCU102 论文](https://dai.sjtu.edu.cn/my_file/pdf/a43c4dc7-6132-49cb-b737-311eefde646f.pdf)。本工作填补"**边缘级 MPSoC + 极小模型 + 精细 roofline 分析**"：平台弱到极致（4GB DDR、≈17–19 GB/s），正好放大"CPU 距 roofline 差 4–8×"这个问题本身。
- **工具链分工决策**：ZCU102 的 Vitis AI 冻结于 3.0（[Vitis AI 3.5 Release Notes](https://xilinx.github.io/Vitis-AI/3.5/html/docs/release_notes_3_5.html)：3.5+ 仅 Versal AI Edge/VEK280/Alveo V70）；DPUCZDX8G 官方分类"DPU CNN"，无 transformer/LLM 算子，LLM flow 面向数据中心卡。**CNN 走 Vitis AI（DPU xmodel 基线）已随 2026-10-26 收窄移出本测试窗口（镜像与 xmodel 磁盘保留）；LLM 的 FPGA 加速走自研 M1/M2（Vitis HLS）不变**——自研算子的立项依据。

### 1.2 decode roofline（batch=1，访存受限；WP0 实测校准）

| 量 | 值 | 依据 |
|----|----|----|
| PS DDR4 峰值带宽 | 19.2 GB/s（文献，按 DDR4-2400×64bit 假设）vs **≈17.1 GB/s（UG1182 p24 实读**：出厂条 Kingston KVR21SE15S8/4 为 PC4-2133） | 两说矛盾，**一律以 WP0-2 板上 dd 实测为准**；引理论值须注明假设 |
| 实际可用带宽 | ~10–13 GB/s | 经验值 55–70%，待实测 |
| 每 token 权重读取 | 0.38 GB | Q4_K_M 文件大小（0.6B 参数） |
| **带宽 roofline** | **~28–34 tok/s** | 11 GB/s ÷ 0.38 GB |
| A53 + llama.cpp 预期 | **2–8 tok/s** | 同架构（A53）树莓派实测代理 |
| CPU 距 roofline | 仅 10–30% | 瓶颈＝NEON 反量化 + GEMV 算力 |

→ **加速空间 4–8×，上界明确可测**：干净的量化故事。PL 侧（csynth 综合口径，板上实测数据暂为零，待上板验证）：M1 GEMV v4 双 HP 口 **7.95 GB/s**（端口理论上限 99.4%）→ PL 参考线 INT8 596MB→13.3 tok/s、Q4 397MB→~20 tok/s（由 7.95 GB/s 推导）。

### 1.3 prefill 算力分析（算力受限）

| 量 | 值 | 依据 |
|----|----|----|
| 每 token 计算量 | ~1.2 GOP | 2×0.6B 参数 |
| 四核 A53 INT8 有效算力 | ~10–20 GOPS | NEON 估算 |
| A53 prefill 预期 | **10–15 tok/s**（128 token 约 8–12s） | 待实测 |
| PL DSP 阵列 INT8 | ~3–4 TOPS @300–400MHz | 2520 DSP48E2 × 2 INT8 MAC |
| PL prefill 理论 | >1000 tok/s（算力）/ ~30 tok/s（串行带宽） | 128-token batch 摊薄访存 |

→ **prefill 潜在加速 30–50×**。最终系统做成 **CPU prefill + PL decode 异构流水**或 PL 全包，M2 后按数据决策——test-plan 的 **P-long 长输入测量点**（十条 prompt 拼接 ≈300–500 token，记录 prefill tok/s 与首 token ms；短 prompt ≈10 token 样本过小噪声大）正服务于该决策的依据链。

### 1.4 能效叙事

ZCU102 整板 10–25W 量级 → 目标 **~1 tok/J** 级能效；对比 A53 基线与文献 GPU 能效，形成"边缘-效率曲线"上的一个实测点（功耗经板上 XADC/sysfs 采样）。

### 1.5 四工作包技术路线

- **WP0 基线与测量**（一切结论的地基）：交叉编译 llama.cpp → 板上跑通 Qwen3-0.6B-Q4_K_M；基线矩阵（decode tok/s @ctx=128/1024/2048、prefill tok/s、首 token 延迟）；DDR 实测带宽校准 roofline；XADC 功耗/电流采样；产出 `bench/` + "CPU 实测 vs roofline" motivation 图数据。
- **WP1 HLS 流式 GEMV/GEMM 算子**（研究核心）：batch=1 GEMV（decode 主热点）与小 batch GEMM（prefill 复用）；数据通路 PS DDR → S_AXI_HP → AXI DMA 突发读 → URAM 行缓冲 → DSP MAC 阵列；权重 INT4/INT8 packed 存 DDR、流入 PL 时硬件展开/反量化（省带宽与 DSP）；Vitis HLS C++ 寄存器级调优（II=1 流水、DSP 例化约束）；验收＝单算子 GOPS、DSP 利用率、等效带宽对标 roofline。**已定稿**：v4 双 128bit 端口 + 扁平化段循环，II=1，7.95 GB/s。
- **WP2 自研极简 decode 引擎**（系统集成）。**关键决策：不改 llama.cpp 内核，自写只支持 Qwen3-0.6B 结构的 decode 循环。**理由：0.6B 单层结构极简单（28 层 Transformer + GQA），代码量 ~1k 行 C，研究透明度远高于在 llama.cpp 里挖洞；权重直接解析 GGUF（格式公开），tokenizer 复用 llama.cpp 导出；FlightLLM/DFX 同走自研 runtime 路线。控制面＝A53 程序经 AXI-Lite 配置引擎（复用 regio.py 白名单读写库：启动/忙闲/层号/性能计数器）；数据面＝权重常驻 DDR 流式过 PL、激活/KV 在 PS DDR 与 URAM 间分派；里程碑＝单层跑通 → 28 层全网络 → 端到端 tok/s 超 CPU 基线。
- **WP3 评估与论文**：指标＝decode/prefill tok/s（各上下文长度）、加速比、roofline 逼近度、功耗与 tok/J、资源占用（LUT/FF/URAM/DSP）；对照组＝A53 llama.cpp 基线 + 文献值（FlightLLM-U280、DFX、SJTU-Zynq、KV260）；消融＝INT4 vs INT8、有无 URAM 缓冲、DMA 突发长度、batch 影响；演示＝同一 Agent 应用在 CPU 基线 vs 加速引擎上的响应速度对比（ChipDoctor 演示层）。

## 2. 总体框架：三层正交优化轴 + 硬件约束

```
┌─ 智能体系统层（省 token 总数）───────────────┐
│  agent / skill / memory：工具调用、技能库、  │
│  记忆系统、prompt 压缩、端侧 RAG             │
├─ 推理算法层（省每 token 成本）───────────────┤
│  推测解码、KV 压缩/驱逐、稀疏化、新架构      │
├─ 模型层（换载体）───────────────────────────┤
│  Qwen3-0.6B/1.7B/4B、Llama-3.2、Gemma、     │
│  RWKV-7、MiniCPM5 …                         │
├─ 硬件层（本项目主线：PL 加速）──────────────┤
│  M1 INT8 GEMV 7.95GB/s → M2 decode 引擎     │
└──────────────────────────────────────────────┘
```

**核心叙事**：算法层每省一个 token / 每省一次权重扫描，板上就省一份带宽与能耗；硬件层每快一倍，推理与 agent 每一轮都快一倍。**三条轴相乘**构成"性能评测与优化"的完整实验矩阵——任意两轴交叉都是一张实验表。

### 2.1 ZCU102 资源预算（选型硬约束）

| 资源 | 数值 | 含义 |
|---|---|---|
| DDR4（PS 侧） | 4 GB（板上 MemTotal ~3.9GB 是硬门，低于先修系统再测） | 权重+KV+系统 ≤ ~3.5 GB → Q4 下参数量 ≤ ~4B，**≥7B 全排除** |
| PL 访存带宽（M1 csynth 综合，待上板实测） | 7.95 GB/s（双 HP 口，端口理论上限 99.4%） | 解码访存受限：tok/s ≈ 带宽 ÷ 每 token 权重读量 |
| DSP48E2 | 2520 | INT8 约 3–4 TOPS 量级，覆盖 ≤4B 模型足够 |
| BRAM / URAM | 32.1Mb / 27.6Mb | KV 放 PS DDR，片上只做行缓冲 |
| 工具链 | llama.cpp 已交叉编译（GGUF） | **优先有 GGUF 生态的工作**，基线零成本 |

### 2.2 资产与环境现状（等板期终检 2026-10-23）

| 资产 | 状态 |
|---|---|
| 板上二进制 | llama.cpp master `f5027fb` 静态交叉编译四件（llama-cli/server/bench/quantize；`-DGGML_NATIVE=OFF`、`armv8-a`、`-static`）→ `chipdoctor/deploy/out/aarch64-master/`；旧 10-05 动态双件留 `out/aarch64/` 备用 |
| 模型库 | **14 份 GGUF + 3 份 DPU xmodel** 全部入库，md5/字节数/元数据终检通过，唯一权威清单＝`chipdoctor/models/MANIFEST.md`；其中 Qwen 家族 8 件为测试对象，其余 6 件仅存档 |
| 量化对比轴 | 实际为 **Q4_K_M / Q5_K_M / Q8_0**（仅 0.6B 三连，Llama 侧档位存档）；Q4_0_4_4 dtype 已从 master 移除，板上大概率拒载 |
| DPU 路线材料 | 镜像 `xilinx-zcu102-dpu-v2022.2-v3.0.0.img.gz`（balenaEtcher 直接烧写）+ MobileNetV2/ResNet-50/SSDLite .xmodel（Vitis AI 3.0 模型库 zcu102 版，已落 `vitisai/xmodels/`）；2026-10-26 起移出测试窗口，仅存档 |
| HLS dataflow 对照 | hls4ml 0.8.1 Jet-Tagger **csim 通过**（定点 0.7651 vs 浮点 0.7644，argmax 一致率 0.9927，fixed<16,6>；记录保留 `F:\FPGA\hls4ml\`）；Vitis HLS 2026.1 **综合未启动**（Windows 安装缺 `vitis_hls.bat`）——已移出测试窗口，综合重试不再由 test-plan 承载 |
| 主机 Python | 全部收敛 uv 管理（`~/.local/bin/uv.exe`；项目环境 `F:\FPGA\hls4ml\.venv` 由 pyproject+uv.lock 锁定） |
| 上板硬口径 | SW6 SD 启动＝**仅 1 号脚 ON**（UG1182 p19，勘误旧"2/3/4 号 ON"说法）；J2 串口 115200、root/root；MemTotal ~3.9GB 硬门。操作细节见 bringup-guide |

### 2.3 通用标准与复现成本分级

- 模型：0.5B–4B、Apache-2.0/MIT 等宽松许可、有 GGUF、社区活跃。
- 算法：llama.cpp 原生支持（**P0 零成本**）→ 自研 M2 引擎可实现（**P1**）→ 离线准备+板上测量（**P2**）→ 需设计实验/训练（**P3 研究型**）。
- 统一评测维度——推理层：tok/s、加速比、（推测）接受率、KV 内存曲线、上下文上限、任务质量；系统层：任务成功率、**每任务总 token 数**、agent 轮数、端到端时延、峰值内存（能耗经板上电源监测补充）。
- 术语约定（防混淆）：**Llama 家族**＝Meta 的模型系列；**llama.cpp**＝ggml-org 的 C/C++ 推理框架（支持 qwen2/llama 等几十种架构，与 Llama 模型无绑定，仅历史得名）；GGUF 元数据 `arch=llama` 只是架构标签。

## 3. 模型层：10 个候选（载体）——候选表为调研记录；实测对象以 test-plan §3.10（Qwen-only，2026-10-26 收窄）为准

| # | 模型 | 参数 | 许可 | Q4 体积 | 定位 |
|---|---|---|---|---|---|
| 1 | **Qwen3-0.6B/1.7B/4B**（阿里 2025-04） | 0.6–4B | Apache 2.0 | 0.4–2.6GB | **主选型**：最主流、中文最强、GGUF 就绪（仓库已导入 0.6B） |
| 2 | Gemma 4 E2B（Google 2026-03） | ~2B 有效 | Apache 2.0 | ~1.5GB | 最新最热；GGUF 生态待验证，观察项 |
| 3 | Gemma 3n E2B（Google 2025） | 5B 总/2B 有效 | Gemma 条款 | ~2GB 热路径 | MatFormer 套娃+分层嵌入，与权重流式加载同构，研究点最丰富 |
| 4 | **Llama 3.2 1B/3B**（Meta 2024-09） | 1B/3B | Llama 条款 | 0.7/2.0GB | **最佳对照组**：生态最广、文献可比值最多 |
| 5 | SmolLM3-3B（HF 2025-07） | 3B | Apache 2.0 | ~2.0GB | 数据/训练全开放，量化再训练白盒素材 |
| 6 | Phi-4-mini（微软 2025-02） | 3.8B | MIT | ~2.4GB | 同规模质量上限（内存偏紧） |
| 7 | **DeepSeek-R1-Distill-Qwen-1.5B**（2025-01） | 1.5B | MIT | ~1.1GB | 长思维链放大 decode 收益，**最佳 demo 素材**；底座即 Qwen，M2 可复用 |
| 8 | MiniCPM5-1B/2B（OpenBMB 2026） | 1B/2.6B | Apache 2.0 | 0.7/1.7GB | 端侧 SOTA 新贵（**8B 档超内存，勿选**） |
| 9 | MobileLLM(-R1)（Meta 2024/2025） | 0.125–0.99B | Llama 条款 | ≤0.7GB | 极限边缘下限锚点；层间权重共享对 FPGA 友好 |
| 10 | Granite 3.3 2B（IBM 2025-04） | 2B | Apache 2.0 | ~1.4GB | 企业级边缘，2B 档横向对照 |

**结论**：主选型维持 **Qwen3-0.6B**；规模扩展轴收敛为 Qwen 家族内 0.5→0.6→1.5→1.7→3→4B（test-plan §3.10.1）；**agent 栈换 Qwen3-4B-Instruct-2507**（agentic/工具调用特化，Q4_K_M ~2.5GB 已入库）。排除：一切 ≥7B（MiniCPM4-8B、Llama-3.1-8B、Qwen3.5-Plus 大 MoE 等——Q4 权重即超 4GB DDR）。

## 4. 推理算法层：10 项（P0–P3 分级）

### 4.1 解码并行化

| # | 工作 | 思想 | 板上跑法 | 成本 |
|---|---|---|---|---|
| 1 | **推测解码 + EAGLE-3**（NeurIPS'25，最高 6.5×） | 小模型草拟、大模型并行验证，无损 | llama.cpp `-md` + `--spec-type draft-simple`；**Qwen3-1.7B(目标)+0.6B(draft)** 同族搭配；最稳组合 Qwen2.5-3B+0.5B（双驻 ≈3.0GiB） | P0 |
| 2 | Draft & Verify 自推测（ICML'24） | 跳过自身中间层当草稿，免独立小模型 | M2 引擎加"跳层"开关；跳层＝线性省带宽 | P1 |
| 3 | Lookahead Decoding（ICML'24, LMSYS） | 无 draft 模型，n-gram 分支池精确并行解码 | llama.cpp `examples/lookahead`；先试 ngram-simple 零内存自推测 | P0 |
| 4 | DFlash（2026-02，块扩散 drafter） | 扩散模型一次草拟整块 token，最前沿 | 需训练 drafter；related work 引用 | P3 |

**配对铁律**（tokenizer.json sha256 逐字节核验，2026-10-23）：Qwen3 四成员（0.6/1.7/4B/4B-2507）、Qwen2.5 四成员各自可配；跨代 Qwen3↔Qwen2.5 vocab 同为 151936 但哈希不同**不可配**（vocab 相同 ≠ tokenizer 相同）；TinyLlama↔Llama-3.2、Qwen3.5↔任何均不可。master 上 `-md` 必须显式配 `--spec-type`（普通小模型 GGUF 不再自动识别）。

### 4.2 KV 缓存（长上下文的内存硬上限）

| # | 工作 | 思想 | 板上跑法 | 成本 |
|---|---|---|---|---|
| 5 | **KV 量化（KIVI, ICML'24 + `-ctk/-ctv`）** | K 逐通道/V 逐 token 非对称量化，2–4bit | llama.cpp 一条参数（`-ctk` CPU 稳；`-ctv` 需 FA 支持实测，CPU 量化 KV 可能省内存不省时间） | P0 |
| 6 | KV 驱逐（H2O/SnapKV/**PyramidKV**） | 只留重要 token 的 KV，12% KV 匹配全量性能 | M2 引擎实现打分+驱逐+滑窗 | P1 |
| 7 | **StreamingLLM**（引用 2700+） | attention sink + 滑窗，无限流式生成 | 新版 llama.cpp 已有 sink 支持/M2 几十行 | P0 |

### 4.3 稀疏化、权重加载与架构对照（与 M1 同构）

| # | 工作 | 思想 | 板上跑法 | 成本 |
|---|---|---|---|---|
| 8 | Wanda / SparseGPT 剪枝 | 免再训练 50% 稀疏近无损 | PC 离线剪枝→板上测"CPU 不加速"（GGUF 不缩文件）；**FPGA 2:4 稀疏 GEMV 可 ×2**，正面对照 | P2 |
| 9 | LLM in a Flash（Apple, ICLR'24） | 激活稀疏感知、按需从慢介质加载权重 | 移植思想：权重放慢介质+PL 按需搬运；把 M1 升维为"算法感知存储分层" | P3 |
| 10 | **RWKV-7 Goose**（线性注意力） | O(1) 状态、无 KV cache | llama.cpp 原生（PR #12412）；0.19B/1.5B 直接跑，与 Transformer 架构级 A/B | P0（需 RWKV 权重，非 Qwen 件，随收窄顺延出本窗口） |

**推荐先跑四个 P0**：KV 量化(`-ctk`) → 推测解码（1.7B+0.6B）→ StreamingLLM（无限流式 demo）→ RWKV-7（架构对照，凸显"算法研究"而非"工程部署"；需 RWKV 权重，非 Qwen 件，随收窄顺延出本窗口）。

## 5. 智能体系统层：10 个工作

**部署形态**：板上 `llama-server --jinja` 提供 OpenAI 兼容 `/v1/chat/completions`（tools）与 `/v1/embeddings`（Qwen3-Embedding-0.6B）；框架层 Python 跑板上或宿主机、后端指向板上服务。
**关键实操结论**：Qwen3-0.6B 工具调用弱，agent 栈主模型换 **Qwen3-4B-Instruct-2507**（Q4_K_M ~2.5GB 已入库）；其 tok/s 明显低于 0.6B——本身构成"为什么需要 FPGA 加速"的动机实验。官方 2507 GGUF 仓不匿名开放（401），下载源锁定 unsloth。

| # | 工作 | 思想 | 板上跑法 | 成本 |
|---|---|---|---|---|
| 1 | **Tool Calling + BFCL 评测** | OpenAI 风格函数调用（agent 地基） | `--jinja` 即用；BFCL 子集测准确率×延迟×token；量化档对 JSON 合法率的影响是边缘独有研究点 | P0 |
| 2 | ReAct + smolagents/PydanticAI | 推理+行动范式；CodeAgent 以代码为行动语言（token 省费） | 框架后端指向板上 server；JSON vs Code 范式对比（ReAct 板上复现见 §6） | P1 |
| 3 | **MCP（Model Context Protocol）** | 工具接入事实标准（月 SDK 下载 9700 万） | 自写 MCP server 暴露**板卡 GPIO/传感器**——"边缘智能体控真实硬件"演示杀手锏 | P1 |
| 4 | Voyager 技能库 | 技能=代码+向量库检索复用，终身学习 | 轻量复现：技能函数+板上 embedding | P1 |
| 5 | **Agent Skills（Anthropic 开放标准，2025-12）** | SKILL.md 渐进式加载（先元数据后正文） | 几十行加载器；量化"技能检索命中率×token 节省" | P0 |
| 6 | MemGPT/Letta + Sleep-time Compute | 上下文=虚拟内存分页；空闲期重组记忆 | 轻量复现分页循环（memory_write/search/page_out 三工具）；与 KV 层驱逐构成张量级 vs 语义级分层分析 | P2 |
| 7 | **Mem0**（生产记忆层，引用 1200+） | 抽取-整合长期记忆，宣称省 90% token | pip 即用、后端指板上，跑 LoCoMo；把"省 token"兑换成板上实测时延/能耗 | P0 |
| 8 | A-MEM（Zettelkasten 自组织记忆） | 笔记构造/链接生成/记忆演化 | 改造开源实现，与 Mem0 同板同集对比 | P2 |
| 9 | **LLMLingua-2**（微软 2024） | 判别式 prompt 压缩 2–5× 近无损 | 离线压缩→板上 prefill 直接提速 | P0 |
| 10 | **端侧 RAG**（Qwen3-Embedding-0.6B） | 0.6B 嵌入模型（MTEB 多语言强）+板上检索 | 官方 GGUF+embedding 端点+faiss/numpy；与长上下文/记忆层构成三路线对比（注意 llama.cpp 转换质量坑 issue #14234） | P0 |

## 6. ReAct 板上复现要点（板上 agent 基线，源码考据版）

对象：ReAct（Yao et al., ICLR 2023, arXiv:2210.03629，Princeton；仓库 MIT）。以下基于对原仓库源码逐文件考据（wikienv.py / wrappers.py / hotpotqa.ipynb / alfworld.ipynb / prompts/ / data/）。

> **执行指针（2026-10-24 立项后）**：本节为早期源码考据记录；实际执行方案已定稿于 `docs/archive/react-zcu102-reproduction-plan-2026.md`（代码 `react/zcu102/`），端点口径与 §6.1 设想不同——板上实现走 llama-server `/v1/chat/completions` chat 模板（GGUF 全为 instruct 版，与本文「`/completion` 逐字面对接、无需 `--jinja`」的差异登记为已知偏差 RG1），以该方案与 `react/zcu102/README.md` 为准。

### 6.1 源码考据四结论（可以端侧部署，且比预期更顺）

1. **LLM 接口是纯文本补全**，不是 chat/工具调用（`Completion(temperature=0, max_tokens=100, stop=["\n"])`）→ 映射 llama-server **`/completion` 端点逐字面对接**（prompt/stop/max_tokens/temperature 原生支持），连 `--jinja` 和工具调用能力都不需要；模型门槛降为"会按 few-shot 格式续写"，1.7B/4B 都值得试。
2. **数据极小且在仓库里**：`hotpot_dev_v1_simplified.json` 仅 1.2MB（7405 题 question/answer 精简版）、FEVER `paper_dev.jsonl` 2.2MB——板上直接放。
3. **评测与统计原版全有**：EM/F1 在 `wrappers.py` 本地实现；循环自带 `n_calls/n_badcalls`（格式崩坏率）与 search 计时——设计的"格式崩坏率"指标原版就带。
4. **唯一实质改造＝`search[]` 本地化**：原版实时 HTTPS 请求 en.wikipedia.org 并用 BeautifulSoup 解析（唯一网络依赖+重依赖）。方案：一次性下载 HotpotQA dev distractor（≈40–50MB）抽成"页面库"（按标题去重 ~8–9K 页）+ BM25 索引（离线建好，索引文件随 SD 卡上板），`search_step` 重写 ≈50 行、保持"命中返回前 5 句/未命中返回相似标题"语义；`lookup[]/finish[]/think[]` 与奖励统计原样复用；**AlfWorld 无需任何工具改造**（AlfredTWEnv 纯文本引擎本地 PDDL 推理，不需要 THOR/视觉）。

### 6.2 三档部署形态

| 档 | 板上跑什么 | 适用 |
|---|---|---|
| **A 全板上（目标形态）** | llama-server（`/completion`）+ ReAct 循环 + 本地工具/环境，全在 PetaLinux | 最终交付 |
| B 混合 | 板上只跑 llama-server；循环与 AlfWorld 环境在宿主机 | AlfWorld 依赖装不进 PetaLinux 时的退路 |
| C 对照 | 循环不变，LLM 后端换宿主机大模型 | 验证"基线差异来自模型而非环境" |

### 6.3 few-shot token 预算（实测 chars÷4）

| 项 | 规模 |
|---|---|
| HotpotQA ReAct few-shot（webthink_simple6，6 条轨迹） | ≈1.5K tok（长版 simple 3.6K） |
| HotpotQA CoT 对照（cotqa_simple6，同仓库自带） | ≈0.5K tok（对照实验零额外设计） |
| AlfWorld 每任务类型示例（6 类×2 条） | ≈0.8–1.4K tok |
| 轨迹增长 | HotpotQA 8 步内 prompt 涨到 ~3–4K；AlfWorld 50 步可到 ~5K+ |
| 结论 | **4B 模型 32K 上下文绰绰有余**，KV 内存压力小 |

### 6.4 工程与性能要点

- **llama-server slot prompt cache**：ReAct 的 prompt 是递增式，**同一 slot 连续请求可复用公共前缀 KV**——每步只需 prefill 增量（新观察 ~100–200 token），大幅省时；**跑批量时保持每题占用同一 slot**。
- `llm()` 改写约 20 行（HTTP POST `/completion`），其余循环代码原样移植；temperature=0 贪婪采样，stop 序列直接透传。
- 评测口径：HotpotQA 7405 dev 池 shuffle（seed 233）取 500 题 EM/F1（GPT-3 参考 EM 30.4；步数上限 8 步）；AlfWorld `eval_out_of_distribution` 134 局按任务类型统计成功率（GPT-3 参考 78.4%；每局 ≤50 步）。
- 时间预算（按 4B-Q4 A53 约 0.5–1 tok/s）：HotpotQA 每题 5 步×~60 tok 生成+增量 prefill ≈ **5–10 分钟**；AlfWorld 每局 ~20–30 步短 action ≈ **10–20 分钟**；建议批量 HotpotQA 100 题 / AlfWorld 每类 5–10 局（30–60 局）夜跑；1.7B 约再快 2–3×；交互演示单题数分钟可接受，PL 加速后线性缩短——"agent 每轮都快 N 倍"的动机数据。
- 风险与对策：Instruct 模型纯补全可能"出戏"→ few-shot 前缀约束强通常稳，不行换 Qwen3-4B-**Base** 权重或 chat 端点把轨迹塞进 user 消息；小模型格式崩坏→ 原版自带补救重试与 `n_badcalls` 统计，可再加 GBNF 语法约束（研究加分项）；BM25 覆盖不足→ 检索质量差异计入实验结果（原版即开放检索），必要时扩库。
- 工作量（合计 ~3–3.5 天）：notebook→脚本+`llm()` 改写与 slot cache 验证 0.5–1 天；BM25 页面库+`search_step` 本地化 1 天；AlfWorld 环境 0.5 天；批量评测脚本（ReAct vs CoT × 1.7B/4B）+首批结果 1 天。前置依赖：WP0 llama.cpp 链路已通（已具备）；4B-2507-Q4_K_M GGUF（已入库）；一次性联网下载 distractor 与 AlfWorld 数据。

## 7. 统一评测框架与实验矩阵

- **推理层指标**：tok/s（decode/prefill 分列）、推测接受率、KV 内存-上下文曲线、任务质量（PPL/准确率）。
- **系统层指标**：任务成功率、每任务总 token 数（=板上推理时间乘数）、agent 轮数、端到端时延、峰值内存。
- **交叉实验示例**：① 同一任务开/关推测解码 × CPU/PL 后端（算法×硬件轴）；② LoCoMo 上 Mem0 vs RAG vs 长上下文+KV 压缩（记忆三路线轴）；③ Qwen3-0.6B/1.7B/4B/4B-2507 同算法扫描（模型轴）；④ ReAct vs CoT × 1.7B/4B（范式×模型轴，§6）。
- 测量纪律与三色标注（实测/官方/估算）见 test-plan §4。文献陷阱：KV260 5.1 tok/s＝协同仿真口径；LlamaF 0.093 tok/s＝自写 W8A8 naive 栈非 llama.cpp；Arm 25.26 tok/s＝A76 四线程（A53 折算 3–4× 为估算）。

## 8. 路线图（里程碑与验收，单人 ~10–12 周）

| 阶段 | 周期 | 做什么 | 验收标准（可测） |
|---|---|---|---|
| **M0 / WP0 基线** | 1–2 周 | PetaLinux 上板 + WP0 基线全套（三组 ctx decode/prefill、DDR 带宽、XADC、roofline 四数）+ 零成本算法开关矩阵（KV 量化、推测解码 1.7B+0.6B、Lookahead/ngram、StreamingLLM；RWKV-7 需 RWKV 权重，非 Qwen 件，随收窄顺延出本窗口） | 基线数据表 + roofline 校准图 |
| **M1 / WP1 算子** | 2–3 周 | HLS 流式 GEMV/GEMM：C-sim/RTL-sim 通过并上板 | 验收线 GEMV ≥8 GB/s；**v4 已达 7.95 GB/s＝双 HP 口理论上限 99.4%** |
| **M2 / WP2 引擎** | 2–3 周 | 自研 decode 循环：单层→28 层全网络 + 三个算法开关（层跳过 Draft&Verify、KV 驱逐 PyramidKV、attention sink） | 端到端 decode >8 tok/s（超 CPU） |
| **M3 调优** | 2 周 | 调优（II/突发长度/量化）+ prefill 异构 | decode ≥15 tok/s（roofline 50%+） |
| **M4 / WP3 论文** | 2 周 | 评估 + 论文/报告 + ChipDoctor 演示 | 完整数据表与图 |
| 系统层起步（并行） | 随 M2/M3 | llama-server --jinja + Qwen3-4B-Instruct-2507：Tool Calling+BFCL、Mem0、端侧 RAG、LLMLingua-2、Agent Skills、ReAct 板上复现（§6） | 系统层基线曲线 |
| 观察项 | 生态成熟后 | Gemma 4 E2B、DFlash、Qwen3.5（需重编译 llama.cpp，P3） | — |

依赖链：M0 ∥（PetaLinux 安装包需 AMD 账号下载，可提前启动）；M1 与 M0 可部分并行（HLS C-sim 不需板）。

## 9. 风险清单

| 风险 | 应对 |
|---|---|
| ≥7B 模型超 4GB | 已排除；任何新候选先算 Q4 体积 |
| Gemma 4/DFlash 生态未熟 | 列观察项，不进主线 |
| `-ctv` 需 CPU FA 支持 | 先实测当前构建；负优化退守 `-ctk` |
| Q4_0_4_4 已从 master 移除，板上大概率拒载 | 量化轴实际用 Q4_K_M/Q5_K_M/Q8_0；必要时宿主机 x86 `llama-quantize` 从 Q8_0 重打包 Q4_0（需 `--allow-requantize`，标注双重量化） |
| 推测解码跨代/跨家族 draft 报错 | 按 tokenizer 哈希配对（§4.1 铁律）；板上先 `--help` 对眼旗标 |
| Qwen3-Embedding llama.cpp 转换质量坑（#14234） | 小规模验证检索质量，退守 bge-small/gte |
| 0.6B 工具调用弱 | agent 栈用 Qwen3-4B-Instruct-2507；0.6B 专注推理算法层 |
| 算法工作与 FPGA 加速"两张皮" | 统一 token/带宽/能耗账本：算法省 token 数、硬件省每 token 时间，同一张表核算 |
| HLS INT4 支持弱，反量化吃 DSP | 权重以 INT8 流入做保底，INT4 作优化项；或 DMA 侧查表展开 |
| URAM/BRAM 不够放 KV/缓冲 | 0.6B KV 极小（28 层×ctx2048 ≈ 数十 MB）放 PS DDR，URAM 只做行缓冲 |
| AXI HP 实际带宽上不去 | v4 双 HP 口并发 csynth 综合 7.95 GB/s（99.4% 上限），待上板实测验证 |
| llama.cpp 基线比预期好（差距小） | 本身是有效实验结果；转向 prefill 加速与能效叙事 |
| PetaLinux/驱动折腾超时 | v1 已备全套路线文档；WSL 环境已就绪 |
| Instruct 模型做 ReAct 纯补全"出戏" | few-shot 前缀约束；换 Base 权重或 chat 端点（§6.4） |

## 10. FPGA-LLM 先行工作（论文 related work）

- **FlightLLM**（清华 NICS-EFC, FPGA'24）：FPGA LLM 完整映射流程（LUT-based softmax、复用 DSP 的 INT8、稀疏化加速），本项目对标。
- **DFX**：FPGA LLM 推理引擎（数据中心卡），自研 runtime 路线同类。
- **SJTU（ZCU102 同板）**：Zynq 级平台 LLM 加速先例（§1.1 链接）。
- **LlamaF**（arXiv:2409.11424）：同板 CPU 基线 0.093 tok/s（自写 W8A8 naive 栈，**非 llama.cpp，引用须注明**）；TinyLlama-1.1B 为其同板对照件。
- **KV260 论文**（arXiv:2504.17376）：同芯片族（4×A53+4GB DDR4）Qwen2.5-0.5B PS 基线 2.8 tok/s（llama2.c 型实现）；其 PL 5.1 tok/s 为协同仿真口径。方法学校准锚点。
- **LUT-LLM**（2025）：首个 LUT-based 计算部署 1B+ 模型的 FPGA 加速器（NVFP4/INT4 数据流）。
- **HLSTransform**（2026-01）：HLS 全 Transformer 管线，与本项目 HLS 路线同源。
- **FPGA 空间 LLM 加速建模**：给定片上资源估计性能上限，roofline 章节引用。
- 行业：ElastixAI（2025）宣称 FPGA 数据流 LLM 推理效率超 GPU——佐证选题热度。

## 11. 参考链接（合并）

**研究定位/先行工作**：Vitis AI 3.5 Release Notes <https://xilinx.github.io/Vitis-AI/3.5/html/docs/release_notes_3_5.html> ｜ SJTU ZCU102 论文 <https://dai.sjtu.edu.cn/my_file/pdf/a43c4dc7-6132-49cb-b737-311eefde646f.pdf> ｜ A53 同架构量化 LLM 实测（RPi Zero 2W）<https://github.com/Gilzone/Installing-a-LLM-on-Raspberry-Pi-Zero-2-W> ｜ LlamaF <https://arxiv.org/abs/2409.11424> ｜ KV260 论文 <https://arxiv.org/abs/2504.17376>

**模型层**：Qwen3 官方 <https://qwenlm.github.io/blog/qwen3> ｜ Gemma 4 <https://deepmind.google/models/gemma/gemma-4/> ｜ Gemma 3n <https://ai.google.dev/gemma/docs/gemma-3n> ｜ Llama 3.2 <https://ai.meta.com/blog/llama-3-2-connect-2024-vision-edge-mobile-devices> ｜ SmolLM3 <https://huggingface.co/HuggingFaceTB/SmolLM3-3B> ｜ Phi-4-mini <https://arxiv.org/abs/2503.01743> ｜ R1-Distill-1.5B <https://huggingface.co/deepseek-ai/DeepSeek-R1-Distill-Qwen-1.5B> ｜ MiniCPM <https://github.com/openbmb/minicpm> ｜ MobileLLM <https://arxiv.org/abs/2402.14905> ｜ Granite <https://ollama.com/blog/ibm-granite>

**推理算法层**：llama.cpp 推测解码 <https://github.com/ggml-org/llama.cpp/blob/master/docs/speculative.md> ｜ EAGLE-3 <https://www.emergentmind.com/topics/eagle-3> ｜ Draft&Verify <https://arxiv.org/abs/2309.08168> ｜ Lookahead <https://arxiv.org/abs/2402.02057> ｜ DFlash <https://arxiv.org/html/2602.06036v1> ｜ KIVI <https://arxiv.org/abs/2402.02750> ｜ KV 量化指南 <https://sotaaz.com/post/llamacpp-kv-cache-quantization-guide-en> ｜ PyramidKV <https://openreview.net/forum?id=ayi7qezU87> ｜ StreamingLLM <https://arxiv.org/abs/2309.17453> ｜ Wanda <https://github.com/locuslab/wanda> ｜ LLM-in-flash 解读 <https://bdtechtalks.substack.com/p/how-apple-plans-to-bring-llms-to> ｜ RWKV-7×llama.cpp <https://wiki.rwkv.com/inference/llamacpp.html>

**智能体系统层**：llama.cpp function calling <https://github.com/ggml-org/llama.cpp/blob/master/docs/function-calling.md> ｜ Qwen3-4B-Instruct-2507-GGUF（unsloth）<https://huggingface.co/unsloth/Qwen3-4B-Instruct-2507-GGUF> ｜ MCP 统计 <https://www.digitalapplied.com/blog/mcp-adoption-statistics-2026-model-context-protocol> ｜ Voyager <https://arxiv.org/abs/2305.16291> ｜ Agent Skills <https://www.anthropic.com/research/equipping-agents-for-the-real-world-with-agent-skills> ｜ MemGPT <https://arxiv.org/abs/2310.08560> ｜ Sleep-time Compute <https://arxiv.org/abs/2504.13171> ｜ Mem0 <https://arxiv.org/abs/2504.19413> ｜ A-MEM <https://arxiv.org/abs/2502.12110> ｜ LLMLingua-2 <https://arxiv.org/abs/2403.12968> ｜ Qwen3-Embedding-GGUF <https://huggingface.co/Qwen/Qwen3-Embedding-0.6B-GGUF>

**ReAct**：论文 <https://arxiv.org/abs/2210.03629> ｜ 项目页 <https://react-lm.github.io/> ｜ 原仓库 <https://github.com/ysymyth/ReAct>
