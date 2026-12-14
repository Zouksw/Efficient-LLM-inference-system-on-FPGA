# ZCU102：以“PL 算力利用率”为目标的验证路线

日期：2026-12-03。本文把评价标准从“tok/s”改成“PL 计算资源是否真的忙起来”。
结论先说：**继续用 8B decode 做主负载，永远用不满 PL**；要发挥全部算力，必须换成
计算受限的 GEMM/预填充/注意力/卷积，并且重做数据流，不能把现有 v5 GEMV 简单复制四份。

## 1. 目标定义

不再看 tok/s，改看以下指标：

| 指标 | 目标 | 说明 |
|---|---:|---|
| DSP 占用 | 2,520 / 2,520 | Vivado 资源报告 |
| DSP MAC 发频率 | ≥80% of peak | 性能计数器统计 valid MAC/cycle |
| BRAM 占用 | ≥70% | 不含被拆成寄存器的“假 BRAM” |
| LUT / FF | ≥60% | 留布线余量 |
| Fmax | ≥300 MHz | 所有 corner 无负 slack |
| 持续运行 | ≥10 min | 无热降频、无协议超时 |
| 功耗/温度 | 板上记录 | 不把估算写成实测 |

“全部算力”指 **计算阶段的 MAC 发射率**，不是让每个 DSP 在任何时刻都翻转。
内存等待、配置、中断这些空闲周期要单独统计，不能混进“利用率”。

## 2. 现有设计的资源账

ZCU102 / XCZU9EG：274,080 LUT、548,160 FF、912 BRAM、**0 URAM**、2,520 DSP。

| 设计 | DSP | BRAM | LUT | 占 DSP |
|---|---:|---:|---:|---:|
| v5 GEMV | 630 | 365 | 68,520 | 25% |
| attention | 131 | — | 40,600 | 5% |
| SPU scale_resid G=32 | — | 872 | — | — |

关键算术：

```text
v5 四份 = 2,520 DSP（100%）+ 1,460 BRAM（160%）+ 274,080 LUT（100%）
```

**四份 v5 放不下**：BRAM 超 60%，LUT 刚好打满。ZCU102 的 DSP:BRAM 比例是
2.76:1，而 v5 是 1.73:1；要填满 2,520 DSP，数据流必须做到 ≤0.362 BRAM/DSP，
也就是更多寄存器/分布式 RAM 复用，不能靠“多实例”。

## 3. 应该验证的负载（按优先级）

### P0：DSP 饱和微基准（synthetic MAC array）

目的：证明 2,520 个 DSP 能在目标频率下同时工作，且不被 BRAM 端口卡住。

- 2,520 路 INT8 MAC，操作数来自小尺寸 BRAM/寄存器，结果累加；
- 统计 `valid_mac`、`stall`、`mac/cycle`；
- 综合/实现报告必须给出真实 DSP、BRAM、LUT、WNS/Fmax；
- 目标：≥1 MAC/DSP/cycle（若器件支持 2 INT8/DSP，则按实际峰值折算）。

这是“能不能用满”的底线测试，不代表真实模型性能。

### P1：计算受限 INT8 GEMM（核心）

用 weight-stationary 或 output-stationary  systolic array，把 2,520 DSP 组织成
例如 42×60 或 48×48 的 MAC 阵列；A/B tile 放 BRAM，C 累加在寄存器。

- 规模：1024×1024×1024 或 2048×2048×2048，分块流式；
- 目标：DSP ≥80%，BRAM ≥70%，计算阶段 MAC 发频率 ≥80%；
- 统计：总 MAC、有效 MAC/cycle、DDR 等待周期、BRAM 冲突；
- 这是 CNN/ViT/Transformer 预填充的共同底层。

### P2：Transformer 预填充（真实 LLM 的计算受限阶段）

Decode 每读一个权重只做 1 次 MAC；prefill 一次读权重、对 T 个 token 做 T 次 MAC。

- T=64/128/256，QKV/O/FFN 全部走 GEMM；
- 目标：DSP 利用率随 T 增大逼近 GEMM 基准；
- 统计：每层 MAC 数、有效 MAC/cycle、attention 与 GEMM 的切换开销；
- 不看 tok/s，只看 **计算阶段 DSP 是否持续有活**。

这是 ZCU102 最适合的 LLM 验证任务：prefill 是计算受限，decode 是带宽受限。

### P3：Attention tile（QK^T / PV）

- KV tile 放 BRAM，QK^T 和 PV 用 DSP 阵列；
- 目标：长 ctx 下 DSP 利用率、BRAM 带宽、softmax 插入造成的流水气泡；
- 统计：每个 tile 的 MAC/cycle、softmax 等待周期、KV 复用率。

### P4：多内核并发（填满剩余资源）

单个 GEMM 可能用不满 LUT/BRAM，可让 GEMM + attention + SPU/softmax 并行：

- 按资源分区，避免共享 BRAM 端口冲突；
- 统计：各内核有效 MAC/cycle、总 DSP 占用、互相阻塞周期；
- 目标：总算力利用率 > 单内核，且没有内核饿死。

### P5：板级持续验证

- 用 AXI 性能计数器/ILA 统计 MAC 发射、stall、BRAM 冲突、DDR 等待；
- 连续跑 ≥10 min，记录温度、功耗、频率、错误；
- 只有板上计数器的数字才算“实测”。

## 4. 不应该作为主验证任务的负载

| 负载 | 原因 |
|---|---|
| 8B 单流 decode | 3.232 GB/token，带宽先满；DSP 只用 25%，再优化也算力闲置 |
| 把 8B 权重放 PL DDR/BRAM | PL DDR 4.8 GB/s、BRAM 4 MB，容量和带宽都不够 |
| 复制四份 v5 GEMV | 1,460 BRAM（160%）、274k LUT（100%），放不下 |
| 只报 tok/s | 不能说明 DSP/BRAM 是否真的忙；改为报 MAC/cycle 与资源占用 |

## 5. 推荐的数据流改造

要填满 2,520 DSP，优先做 **weight-stationary systolic GEMM**：

- 权重 tile 驻留寄存器/BRAM，激活沿阵列流动；
- 每个权重参与多个输出/多个 token 的 MAC，降低 BRAM 端口压力；
- C 累加器放寄存器，按 tile 写回；
- 用 LUTRAM/分布式 RAM 存小 tile，弥补 0 URAM；
- 先做 1,024³ 的 INT8 GEMM 收敛，再扩到 2,048³ 和 Transformer prefill。

如果坚持 LLM decode，只能做 **batch-broadcast**：一次读权重，对 B 个 token 做
B 次 MAC。B 越大算术强度越高，但 KV 内存和带宽仍是上限；这不是“全部算力”的
最短路径。

## 6. 执行顺序

1. 写 DSP 饱和微基准，综合/实现，拿到真实 DSP/BRAM/LUT/Fmax；
2. 写 1,024³ INT8 GEMM，仿真对拍 + 综合，统计 MAC/cycle；
3. 把 GEMM 扩到 Transformer prefill（T=128），统计每层利用率；
4. 加 attention tile，测 softmax 气泡；
5. 板上用计数器/ILA 验证持续利用率、温度、功耗；
6. 只有以上通过后，才谈把 Hummingbird/其他论文的算子映射到这套数据流。

## 7. 证据与边界

- 资源数字来自 ZCU102/XCZU9EG 文档与已有综合报告；
- v5/attention/SPU 的资源数字来自本仓库已有综合结果；
- 本文是验证路线，不是板上实测；板卡仍不可达（`PING=False`、`SSH22=False`、
  无串口，SD `I:` 为 exFAT），因此没有 L3 数据；
- “全部算力”在本文中指计算阶段的 MAC 发射率，不把内存等待算成算力。
