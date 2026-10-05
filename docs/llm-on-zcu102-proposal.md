# ZCU102 高效大模型推理加速：方案书 v2.0

> 日期：2026-10-05 · 研究主题：**高效大模型推理系统**
> 平台：ZCU102（XCZU9EG-2FFVB1156，PS: 4×A53 @1.3GHz + 4GB DDR4；PL: 2520 DSP48E2、
> 32Mb BRAM + 27Mb URAM、4× S_AXI_HP 到 PS DDR）
> 环境已就绪：Vivado 2026.1 + CORE 许可（bitstream 已跑通）、WSL2-Ubuntu22.04、
> Qwen3-0.6B-Q4_K_M.gguf（379MB）、llama.cpp 部署脚本全套。

---

## 0. v1 → v2 变更说明（为什么重构）

v1（ChipDoctor 板载硬件医生）的核心贡献在 **Agent 应用层**（意图路由/工具调用），
LLM 推理本身只是"把 llama.cpp 跑起来"，与"高效大模型推理系统"的研究主题不匹配。

v2 把推理效率提为主轴，v1 的全部产出转为基础设施（见 §6 复用清单）；
ChipDoctor 保留为**演示层**（答辩展示用），不再是研究贡献点。

---

## 1. 研究问题与一句话贡献

**研究问题**：在边缘 MPSoC 上，batch=1 LLM 解码的瓶颈是什么？
能否用 PL（FPGA）把解码从 CPU 算力受限推进到内存带宽受限的 roofline 上限？

**一句话贡献**：在 ZCU102 上实现权重流式（weight-streaming）的 INT4/INT8
解码加速引擎，把 0.6B 模型解码速度从 CPU 基线（预期 2-8 tok/s）提升到
**15-25 tok/s**（带宽 roofline 的 50-80%），并给出完整的 roofline/能效分析。

**定位**：FlightLLM、DFX 等工作在 Alveo/V70 级数据中心卡上验证了 FPGA LLM 推理；
SJTU 等工作在 Zynq 级平台做过探索。本工作填补"**边缘级 MPSoC + 极小模型 + 精细
roofline 分析**"这个位置——平台弱到极致（4GB DDR、19GB/s），正好放大
"CPU 距 roofline 差 4-8×"这个问题本身。可在 arXiv 检索 FlightLLM / DFX 对照。

---

## 2. Roofline 分析（核心量化论证）

> 以下为文献/手册推算值，**M0 里程碑将全部实测校准**（这是论文 motivation 章节的原始数据）。

### 2.1 解码（decode，batch=1，访存受限）

| 量 | 值 | 依据 |
|----|----|----|
| PS DDR4 峰值带宽 | 19.2 GB/s | DDR4-2400 × 64bit |
| 实际可用带宽 | ~10-13 GB/s | 经验值 55-70%，待实测 |
| 每 token 权重读取 | 0.38 GB | Q4_K_M 文件大小（0.6B 参数） |
| **带宽 roofline** | **~28-34 tok/s** | 11GB/s ÷ 0.38GB |
| A53 + llama.cpp 预期 | **2-8 tok/s** | 同架构（A53）树莓派实测代理 |
| CPU 距 roofline | **仅 10-30%** | 瓶颈=NEON 反量化+GEMV 算力 |

→ **加速空间 4-8×，且上界明确可测**：这是干净的量化故事。

### 2.2 预填充（prefill，算力受限）

| 量 | 值 | 依据 |
|----|----|----|
| 每 token 计算量 | ~1.2 GOP（2×0.6B） | 模型参数量 |
| 四核 A53 INT8 有效算力 | ~10-20 GOPS | NEON 估算 |
| A53 prefill 预期 | **10-15 tok/s**（128 token 约 8-12s） | 待实测 |
| PL DSP 阵列 INT8 | ~3-4 TOPS @300-400MHz | 2520 DSP48E2 × 2 INT8 MAC |
| PL prefill 理论 | >1000 tok/s（算力）/ ~30 tok/s（串行带宽） | 128-token batch 摊薄访存 |

→ prefill 潜在加速 30-50×；最终系统做成 **CPU prefill + PL decode 异构流水**，
或 PL 全包（M2 后按数据决策）。

### 2.3 能效故事

ZCU102 整板 10-25W 量级 → 目标 **~1 tok/J** 级能效；对比 A53 基线与文献 GPU 能效，
形成"边缘-效率曲线"上的一个实测点。

---

## 3. 技术路线（4 个工作包）

### WP0：基线与测量（一切结论的地基）

1. WSL 交叉编译 llama.cpp → 板上跑通 Qwen3-0.6B-Q4_K_M；
2. 基线测试矩阵：decode tok/s（ctx=128/1024/2048）、prefill tok/s、首 token 延迟；
3. DDR 实测带宽（板端流写测试程序），校准 roofline 曲线；
4. 功耗/电流（板载 XADC 采样，hw_health IP 已有传感器读取代码可复用）；
5. 产出：`bench/` 目录 + 一张"CPU 实测 vs roofline"motivation 图的数据。

### WP1：HLS 流式 GEMV/GEMM 算子（研究核心）

- 目标算子：**batch=1 GEMV**（decode 主热点）与小 batch GEMM（prefill 复用）；
- 数据通路：PS DDR → S_AXI_HP → AXI DMA 突发读 → URAM 行缓冲 → DSP MAC 阵列；
- 量化：权重以 INT4/INT8 packed 存 DDR，**流入 PL 时硬件展开/反量化**（省带宽与 DSP）；
- 方法：Vitis HLS C++，寄存器级调优（II=1 流水、DSP 例化约束），
  C-sim → RTL-sim（复用 F:\FPGA 的 xsim 流程）→ 上板；
- 验收：单算子 GOPS、DSP 利用率、达到的等效带宽（GB/s）——对标 §2 的 roofline。

### WP2：自研极简 decode 引擎（系统集成）

**关键决策：不改 llama.cpp 内核，自写只支持 Qwen3-0.6B 结构的 decode 循环。**
理由：0.6B 单层结构极简单（28 层 Transformer + GQA），代码量 ~1k 行 C，
研究透明度远高于在 llama.cpp 里挖洞；权重直接解析 GGUF（格式公开），
tokenizer 复用 llama.cpp 导出。FlightLLM/DFX 同样走自研 runtime 路线。

- 控制面：A53 裸机/Linux 程序经 AXI-Lite 配置引擎（复用 hw_health 演化出的
  控制寄存器接口：启动/忙闲/层号/性能计数器）；
- 数据面：权重常驻 DDR 流式过 PL，激活/KV 在 PS DDR 与 URAM 间分派；
- 里程碑：单层在板上跑通 → 28 层全网络 → 端到端 tok/s 超过 CPU 基线。

### WP3：评估与论文

- 指标：decode/prefill tok/s（各上下文长度）、加速比、roofline 逼近度、
  功耗与 tok/J、资源占用（LUT/FF/URAM/DSP）；
- 对照组：A53 llama.cpp 基线（WP0）、文献值（FlightLLM-U280、DFX、SJTU-Zynq）；
- 消融：INT4 vs INT8、有无 URAM 缓冲、DMA 突发长度、batch 影响；
- 演示（ChipDoctor 演示层）：同一 Agent 应用在 CPU 基线 vs 加速引擎上的响应速度对比。

---

## 4. 里程碑与排期（单人，~10-12 周）

| 里程碑 | 周期 | 内容 | 验收标准（可测） |
|--------|------|------|------------------|
| **M0** | 1-2 周 | PetaLinux 上板 + WP0 基线全套 | 基线数据表 + roofline 校准图 |
| **M1** | 2-3 周 | WP1 算子：C-sim/RTL-sim 通过并上板 | GEMV 等效带宽 ≥ 8 GB/s |
| **M2** | 2-3 周 | WP2 单层→全网络 decode 循环 | 端到端 decode > 8 tok/s（超 CPU） |
| **M3** | 2 周 | 调优（II/突发长度/量化）+ prefill 异构 | decode ≥ 15 tok/s（roofline 50%+） |
| **M4** | 2 周 | WP3 评估 + 论文/报告 + ChipDoctor 演示 | 完整数据表与图 |

依赖链：M0 ∥（PetaLinux 安装包需 AMD 账号下载，可提前启动）；
M1 与 M0 可部分并行（HLS C-sim 不需要板子）。

---

## 5. 风险与对策

| 风险 | 概率 | 对策 |
|------|------|------|
| HLS INT4 支持弱，反量化吃掉 DSP | 中 | 权重以 INT8 流入做 M1 保底，INT4 作为优化项；或 DMA 侧查表展开 |
| URAM/BRAM 不够放 KV/缓冲 | 低 | 0.6B KV 极小（28 层 × ctx2048 ≈ 数十 MB → 放 PS DDR，URAM 只做行缓冲） |
| AXI HP 实际带宽上不去 | 中 | M1 先测 HP 口裸带宽（DMA 回环），必要时双 HP 口并发 |
| llama.cpp 基线比预期好（差距小） | 低-中 | 这本身是有效实验结果；转向 prefill 加速与能效叙事 |
| PetaLinux/驱动折腾超时 | 中 | v1 已备好全套路线文档；WSL 环境已就绪 |

---

## 6. v1 遗产复用清单

| v1 资产 | v2 去向 |
|---------|---------|
| llama.cpp 交叉编译/部署脚本、模型 GGUF | WP0 基线，原样复用 |
| hw_health AXI-Lite IP + TB 流程 | 演化为加速器**控制/状态寄存器接口**（启停、忙闲、性能计数器） |
| regio.py（/dev/mem 白名单访问） | 引擎用户态驱动 |
| ChipDoctor Agent 全套 | 演示层（M4） |
| Vivado 工程流/板卡许可修复 | 所有 PL 开发 |
| PetaLinux on WSL 路线文档 | M0 |

---

## 7. 参考与工具

- Vitis AI DPU 无 LLM 路径的结论（本工作自研算子的依据）：
  [Vitis AI 3.5 Release Notes](https://xilinx.github.io/Vitis-AI/3.5/html/docs/release_notes_3_5.html)
- Zynq 级 FPGA LLM 加速先例：[SJTU 论文（ZCU102）](https://dai.sjtu.edu.cn/my_file/pdf/a43c4dc7-6132-49cb-b737-311eefde646f.pdf)
- FlightLLM、DFX（FPGA LLM 推理引擎，数据中心卡）：arXiv 可检索
- A53 同架构量化 LLM 实测参考：[RPi Zero 2W 部署记录](https://github.com/Gilzone/Installing-a-LLM-on-Raspberry-Pi-Zero-2-W)
