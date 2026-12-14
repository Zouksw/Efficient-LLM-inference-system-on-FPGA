# ZCU102 上的 10 tok/s：板卡 roofline 与论文优化点映射

日期：2026-12-03。本文回答一个具体问题：ZCU102 性能很好，能不能把
Qwen3 推理做到 **单流 10 tok/s 以上**？结论先说：

- **8B 单流 10 tok/s 在 ZCU102 上物理不可能**。不是 RTL 或量化没做好，
  是 PS DDR4 带宽不够。8B Q2_K 每 token 要读 3.232 GB，10 tok/s 就是
  32.3 GB/s，而板卡上限是 17.06–19.2 GB/s。
- **单流 10 tok/s 的现实目标是 Qwen3-4B Q2_K（1.425 GB/token）**：
  在 17.06 GB/s×90% 下，attention 不重叠是 9.27 tok/s，重叠后 10.78；
  在 19.2 GB/s×94% 下是 10.64 / 12.67。**attention 与 GEMV 重叠是临门一脚。**
- **要稳超 10 tok/s，选 Qwen3-1.7B Q4_K_M**：0.971 GB/token，
  13.15–15.01 tok/s（不重叠），15.81–19.8（重叠），代价是知识容量小。
- **8B 的 10 tok/s 只能做聚合吞吐**：batch 2 的 Q2_K ctx1024 是
  8.87–10.30 tok/s，IQ2_M 是 9.51–11.04；单流延迟仍约 4–5 tok/s。
  投机解码要求 draft 也在 PL 上跑；0.6B draft 在 PS 上只有 4.8 tok/s，
  γ=4 要 ~833 ms，会把收益吃光。

所有 tok/s 都是 **估算**，不是板级实测；PPL 是主机 x86 实测，不是板卡。
板卡仍不可达（`PING=False`、`SSH22=False`、无串口，SD `I:` 为 exFAT）。

## 1. 先看板卡的真实上限

| 资源 | ZCU102 / XCZU9EG | 对 decode 的意义 |
|---|---|---|
| PS DDR4 | 4 GB，2133 MT/s ×64-bit = **17.06 GB/s**；1-rank 2400 上限 **19.2 GB/s** | 权重流式读取的唯一主通道；decode 的硬上限 |
| PL DDR4 | 512 MB，16-bit，**4.8 GB/s**（需 MIG） | 比 PS 慢，**不能**给热权重加速；只适合 KV/冷数据/容量 |
| PS-PL | 4×S_AXI_HP 128-bit + 2×HPC；AXI 333 MHz | 4 HP 在 266 MHz 即 17.06 GB/s，300 MHz 即 19.2 GB/s |
| PL | 274,080 LUT / 548,160 FF / 912 BRAM / **0 URAM** / 2,520 DSP | 权重放不进 BRAM；DSP 不是瓶颈 |
| PS | 4×A53 + 2×R5F + Mali-400 | attention/采样/控制；4 核可用 NEON |
| 现役 M0 | 只开 GP0，HP 未使能 | 上板前必须换成 HP0–HP3 的 bitstream |

关键不是“DSP 很多”，而是 **19.2 GB/s 能搬多少权重**。Decode 每 token
必须把非 embedding 权重读一遍；KV 再读一遍。10 tok/s 的流量预算：

```text
17.06 GB/s / 10 = 1.706 GB/token
19.20 GB/s / 10 = 1.920 GB/token
```

8B Q2_K 单流 ctx2048 = 3.072 + 0.160 = **3.232 GB/token**，已经超过预算
1.7–1.9 倍。即使假设一个 2-bit 的 8B 只有 1.74 GB 权重，加 KV 也约
1.90 GB/token，正好等于 19.2 GB/s 的 10 tok/s 上限，且不允许任何 CPU
开销、任何带宽浪费——现实中不可达。

## 2. 实际 GGUF 字节与 roofline

数据来自 `repro/performance/gguf_budget.py` 扫描 GGUF 头部，不是估算：

| 模型 | 文件 | decode/token（排除 token_embd） | 参数/token | KV/token@2048 |
|---|---:|---:|---:|---:|
| Qwen3-8B Q2_K | 3.282 GB | **3.072 GB** | 7.568 B | 0.160 GB |
| Qwen3-8B IQ2_M | 3.111 GB | **2.838 GB** | 7.568 B | 0.160 GB |
| Qwen3-4B Q4_K_M | 2.497 GB | **2.172 GB** | 3.634 B | 0.160 GB |
| Qwen3-4B Q2_K* | 1.669 GB | **1.344 GB** | 3.634 B | 0.160 GB |
| Qwen3-1.7B Q4_K_M | 1.107 GB | **0.846 GB** | 1.409 B | 0.125 GB |
| Qwen3-0.6B Q4_K_M | 0.397 GB | **0.263 GB** | 0.440 B | 0.125 GB |

\* 4B Q2_K 是用 host `llama-quantize --allow-requantize` 从 4B Q4_K_M 转的，
只代表尺寸/带宽，**不是**官方 Q2_K 质量件；原生 Q2_K 需要从 F16 重转。

单流估算（`t_mem = 权重+KV / (BW×效率)`，再加 PS attention 与 5 ms 控制）：

| 模型 | ctx | bytes/token | 17.06×0.90 不重叠 | 17.06 重叠 | 19.2×0.94 不重叠 | 19.2 无 CPU 上限 |
|---|---:|---:|---:|---:|---:|---:|
| 8B Q2_K | 2048 | 3.232 GB | 4.24 | 4.75 | 4.90 | 5.94 |
| 8B IQ2_M | 2048 | 2.998 GB | 4.54 | 5.12 | 5.23 | 6.40 |
| **4B Q2_K*** | **1024** | **1.425 GB** | **9.27** | **10.78** | **10.64** | **13.48** |
| 4B Q2_K* | 2048 | 1.505 GB | 8.12 | 10.20 | 9.22 | 12.76 |
| 4B Q4_K_M | 2048 | 2.333 GB | 5.65 | 6.58 | 6.48 | 8.23 |
| 1.7B Q4_K_M | 2048 | 0.971 GB | 13.15 | 15.81 | 15.01 | 19.77 |
| 0.6B Q4_K_M | 2048 | 0.388 GB | 26.25 | 39.58 | 29.14 | 49.50 |

模型假设：q8_0 KV（1.0625 B/elem）、PS attention 60 GFLOP/s（4×A53 NEON
的保守有效值）、每 token 5 ms 采样/框架开销；重叠指 attention 与 PL GEMV
并行。完整表在 `build/repro/performance/roofline.txt` / `roofline.json`。

**读法**：4B Q2_K 在 2133 MT/s 下不重叠只有 9.27，差 7%；把 attention
移进 PL 或与 GEMV 重叠就过 10。ctx2048 时，2133 的重叠值是 10.20，刚好；
2400 才舒服。1.7B Q4 无论是否重叠都过 10，是最稳的方案。

## 3. 质量—速度曲线（主机 PPL，不是板卡）

WikiText-2，16×512 chunks，host x86 `llama-perplexity`：

| 模型 | PPL | 相对 8B Q8 | 估算单流 tok/s（2133/2400） |
|---|---:|---:|---:|
| 8B Q8_0 | 11.45 | 1.00 | ~1.8–2.1 |
| **4B Q4_K_M** | **12.58** | 1.10 | **5.65–6.48** |
| 8B Q2_K | 13.29 | 1.16 | 4.24–4.90 |
| 1.7B Q4_K_M | 19.71 | 1.72 | 13.15–15.01 |
| 4B Q2_K*（requant） | 21.81 | 1.90 | 9.27–10.64 |

这张表有一个反直觉结果：**4B Q4_K_M 的 PPL 比 8B Q2_K 更好**
（12.58 vs 13.29），速度还快约 30%。PPL 不等于任务能力，8B 的世界知识
通常更强；但在“质量/速度”平衡上，4B Q4 是强候选。4B Q2_K 的 21.81 是
**从 Q4 再量化的下界**，原生 Q2_K 可能明显更好，但在实测前不能假设。

因此 10 tok/s 的选择不是“无脑 4B Q2_K”：

- 要 **保质量**：4B Q4（6.5 tok/s）或 8B Q2_K（4.2–4.9），10 达不到。
- 要 **10 tok/s 且质量可接受**：4B Q2_K 原生件，必须先测中文/任务质量；
  当前 requant 的 21.81 只是尺寸模型，不是最终质量。
- 要 **稳超 10 且不赌质量**：1.7B Q4（19.71，13–15 tok/s），接受知识容量下降。
- 要 **8B 且 10**：只能 batch/投机做聚合吞吐，见第 5 节。

## 4. 六篇论文的优化点，哪些能用在 ZCU102

| 论文 | 核心优化 | 对 ZCU102 的结论 |
|---|---|---|
| **Hummingbird** | 4 口列对齐 MMU、W4 GEMV、128-lane VPU、融合 SPU、8 KV head 时分复用 | 4 HP + 128 lane×300 MHz 正好喂满 19.2 GB/s；论文 8B W4 在 KV260 19.2 GB/s 是 **4.8 tok/s**，与本文 8B Q2_K 4.24–4.90 一致。**论文自己也没到 10**；10 必须换 4B/1.7B 或 batch |
| **DATE25** | AWQ W4A16 g128、KV8、128-lane FP16 DOT | 7B 在 19.2 GB/s 是 **4.9 tok/s**、84.5% 带宽；再次证明 7–8B 的 10 不可能。KV8 省 KV 带宽，可用 q8_0 KV 近似 |
| **LlamaF** | 两个 GQMV 核、W8A8 GS=256 | ZCU102 单 HP 150 MHz 只有 2.4 GB/s，论文 1.48 tok/s、带宽利用率 8%；**教训是必须 4 HP 全开**，单口会浪费板卡 |
| **On-Device Qwen2.5** | AWQ_MACRO 4.5 bit/weight、4×8×8 PE、4×128-bit AXI @200 MHz | 0.5B 协同仿真 5.1 tok/s，说明小模型也可能被控制/计算拖住；4B/1.7B 必须把每层 GEMV 调用合并、减少 PS 控制 |
| **MEADOW** | chunk 去重/压缩、TPHS | 精确去重在真实权重上 `unique_ratio=1.0`，论文 2.63×/152× 无法由文字复现；**不能把压缩当作突破 19.2 GB/s 的手段** |
| **Lembda** | W4A8、0.5B、KV260 | 摘要 0.5B decode 9.79 tok/s，说明 0.5B 级 10 tok/s 合理；无全文/代码，不能作为设计依据 |

Hummingbird 的 Table V 是最有力的外部证据：同一份 8B W4 模型，
19.2 GB/s 的 KV260 是 4.8 tok/s，34.1 GB/s 的 ZCU104 是 8.6，
76.8 GB/s 的 U250 是 19.4。**tok/s 几乎随带宽线性增长**；ZCU102 的
19.2 GB/s 决定了 8B 的天花板就是 ~5，不是实现问题。

## 5. 8B 的 10 tok/s：只有聚合吞吐，不是单流

| 场景 | 每步字节 | 2133×0.90 聚合 | 2400×0.94 聚合 | 单流延迟 |
|---|---:|---:|---:|---:|
| 8B Q2_K batch2 ctx1024 | 3.232 GB | 8.87 | 10.30 | ~4.5 |
| 8B Q2_K batch2 ctx2048 | 3.392 GB | 8.13 | 9.39 | ~4.1 |
| 8B IQ2_M batch2 ctx1024 | 2.998 GB | 9.51 | 11.04 | ~4.8 |
| 8B IQ2_M batch3 ctx1024 | 3.078 GB | 13.60 | 15.74 | ~4.9 |
| 8B Q2_K spec γ4 α0.7 ctx1024 | 4.454 GB | 9.09 | 10.59 | — |
| 8B IQ2_M spec γ4 α0.7 ctx1024 | 4.220 GB | 9.57 | 11.14 | — |

要点：

- batch 2 的 10 tok/s 是 **两个流加起来**，每个流仍 ~5 tok/s；交互式单用户
  不会觉得“10 tok/s”。
- batch 3 的 13.6–15.7 是三个流聚合，单流 ~5；而且 8B IQ2_M + 3×KV
  在 3.9 GiB 可见内存里很紧，ctx 只能 1024。
- 投机解码的 draft **必须也在 PL 上**。0.6B Q4 在 PS 上历史实测 4.8 tok/s，
  γ=4 就是 ~833 ms，比 target 的 ~200 ms 还长；CPU draft 方案直接否决。
  draft 在 PL 上时，0.6B 的 0.263 GB/token 也要走同一条 DDR，收益被
  draft 流量抵消一部分；上表已计入。
- 8B Q2_K + 0.6B draft + 两个 KV 的常驻内存约 4.17 GB（3.9 GiB 可见上限
  是 4.187 GB），**刚好压线**；IQ2_M 版本 4.00 GB，稍安全。

## 6. 怎么“完美使用”这块板卡

不是把 2,520 个 DSP 填满，而是让 **数据搬运、计算、控制、attention 四件事
同时忙且不互相等**。

### 6.1 带宽：4 HP，266–300 MHz，别用 PL DDR 搬热权重

- 4×128-bit × 266 MHz = 17.06 GB/s，正好对应 2133 MT/s；×300 MHz =
  19.2 GB/s，对应 2400。先按 266 MHz 收敛，再尝试 300；不要为了 333 MHz
  AXI 牺牲时序，DDR 才是上限。
- **PL DDR 的 4.8 GB/s 比 PS 慢**。把 512 MB 权重放 PL DDR 会拉低平均带宽：
  例如 4B 的 1.34 GB 权重，512 MB 放 PL、0.83 GB 放 PS，并行理想时间
  `max(0.512/4.8, 0.83/17.06)=106.7 ms`，比全部放 PS 的 78–93 ms 更慢。
  PL DDR 只适合 KV 扩容、冷权重、embedding 行缓存；**不要当热权重池**。
- BRAM 912（32.1 Mb = 4 MB）也放不下 3 GB 权重；它的正确用途是
  activation tile、softmax、KV tile、descriptor ring，不是权重。

### 6.2 计算：256 MAC/cycle 已经够，别再加 DSP

- v5 是 4×64=256 路整数乘，300 MHz = 76.8 GMAC/s；W4 的 19.2 GB/s
  只需要 38.4 GMAC/s，**算力是带宽的 2 倍**。
- 单流 8B 只需约 120 MAC/cycle，4B 10 tok/s 约 149 MAC/cycle；256 路对
  4B 刚好，对 8B 单流过配。多出的算力留给 batch 2、draft、SPU，不要
  再堆 DSP。
- 资源账：GEMV 约 630 DSP / 365 BRAM / 68.5k LUT；attention 约 131 DSP /
  40.6k LUT；SPU 五块另计。ZU9EG 有 2,520 DSP，占用不到一半；**瓶颈
  从来不是 DSP**。

### 6.3 Attention：10 tok/s 的临门一脚

8B/4B 的 attention 在 ctx2048 约 1.21 GFLOP/token；按 4×A53 有效
60 GFLOP/s 约 20 ms。对 4B 的 10 tok/s（100 ms/token）是 20% 开销：

- 不重叠：4B Q2_K ctx1024 在 2133 是 **9.27**，差一点。
- 重叠/搬到 PL：**10.78**，过线。
- ctx2048 不重叠 8.12，重叠 10.20；所以 **ctx1024 + 重叠** 是 2133 下
  最稳的 10 tok/s 组合。

实现上，PL 的 GEMV 与 PS 的 attention 可以按层流水：第 L 层 GEMV 在 PL
跑时，PS 算第 L−1 层的 attention/采样；用双缓冲 hidden/KV。不要等一层
全部 GEMV 完成再算 attention。

### 6.4 控制面：252 次 GEMV 调用/token，必须合并

36 层 × 7 个投影 = **252 次 GEMV/token**。如果每次 `/dev/mem` 写寄存器 +
轮询要 50 µs，就是 12.6 ms/token，占 10 tok/s 预算的 12.6%。做法：

- 每层 7 个 job 写进 DDR descriptor ring，PL 用 doorbell 一次取走；
  PS 只在层边界等中断（36 次/token），把 252 次降到 36 次。
- 更好的做法是每 token 一次 doorbell，PL 自己按层调度；PS 只喂
  KV/attention 结果。
- 现有 PL 控制面 xsim 已支持 72 event / 864 job / 576 KV append / 72 IRQ，
  双缓冲 DMA overlap；把它接到 v5 GEMV，而不是每次 syscall。

### 6.5 KV 与内存

- q8_0 KV 是 1.0625 B/elem；4B ctx1024 只有 80 MB，ctx2048 160 MB，
  占流量 5–6%，不是主矛盾。q4_0 KV 可再省一半，但要先测质量；
  `-fa`（flash attention）可减少 KV 读写，值得在板上 A/B。
- 8B Q2_K + 2048 KV + OS 约 3.79 GB（3.53 GiB），在 3.9 GiB 内；
  4B/1.7B 很宽松。8B 不要开 4096 ctx，KV 311 MB 会把余量吃光。
- 权重用 mmap + `mlock`/预热，避免首 token 页错误；但 4 GB 板卡上
  `mlock` 全部 3 GB 可能失败，需测 `MemAvailable` 与 `mlock` 限制。

### 6.6 模型与量化：用“每 token 字节”选型

| 目标 | 模型 | ctx | 估算 tok/s（2133/2400） | PPL | 备注 |
|---|---|---:|---:|---:|---|
| 单流 10，质量待验 | 4B Q2_K 原生 | 1024 | 9.27/10.64（不重叠）；10.78/12.67（重叠） | requant 21.81 下界 | 需原生件 + 中文/任务评测 |
| 稳超 10 | 1.7B Q4_K_M | 2048 | 13.15/15.01（不重叠）；15.81/19.8（重叠） | 19.71 | 最稳，知识容量小 |
| 质量优先 | 4B Q4_K_M | 2048 | 5.65/6.48 | 12.58 | PPL 优于 8B Q2_K |
| 8B 单流上限 | 8B Q2_K | 2048 | 4.24/4.90 | 13.29 | 物理天花板 ~5 |
| 8B 聚合 10 | 8B IQ2_M batch2 | 1024 | 9.51/11.04 聚合 | 未测 | 单流 ~5，内存紧 |
| 8B 投机 | IQ2_M + 0.6B Q4 draft（PL） | 1024 | 9.57/11.14 聚合 | — | draft 不能放 CPU |

## 7. 上板验证清单（板卡回来后执行）

板卡当前不可达，以下是待执行命令，不是已得结果：

```bash
# 1) SD 必须是 FAT32；I: 现在是 exFAT，需格式化或换卡
bash scripts/make_sd.sh I: smoke

# 2) 启动后确认 DDR 频率、内存、CPU
cat /proc/meminfo
dmesg | grep -i -E 'ddr|memory|cpufreq'
cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq

# 3) 纯 PS 基线（先不上 PL），记录真实 tg/pp
./llama-bench -m /mnt/sd/Qwen3-4B-Instruct-2507-Q4_K_M.gguf \
  -p 128 -n 64 -c 1024 -t 4 -ctk q8_0 -ctv q8_0
./llama-bench -m /mnt/sd/Qwen3-1.7B-Q4_K_M.gguf \
  -p 128 -n 64 -c 2048 -t 4 -ctk q8_0 -ctv q8_0

# 4) 4B Q2_K / 1.7B Q4 / 8B Q2_K 的 ctx/线程/FA 矩阵
#    每个配置重复 3 次，记录 tok/s、MemAvailable、dmesg、温度
```

PL 路径用现成的 `scripts/board_qwen3_8b.sh quick` 先跑 8B 基线；4B/1.7B
需要把模型路径和 `-c/-b/-ub/-ctk/-ctv` 写进同一脚本的 sweep 表。**只有
板上 `llama-bench` 的 tg 数字才算实测**；本文所有 tok/s 都是估算。

## 8. 证据与边界

- `repro/performance/gguf_budget.py` + `build/repro/performance/gguf_budget*.json`：
  真实 GGUF 字节。
- `repro/performance/zcu102_roofline.py` + `build/repro/performance/roofline.{json,txt}`：
  本文 roofline 表。
- `docs/repro/algorithm-audit.md`、`docs/repro/hummingbird.md`：
  论文数字与已有块级/集成证据。
- `hls/gemv_k/`：v5 4 HP / 256 MAC ABI 与综合上限。
- PPL：host x86 `llama-perplexity`，16×512 WikiText-2；不是板卡。
- 未验证：板级 tok/s、DDR 实际频率、PL bitstream、4B 原生 Q2_K 质量、
  4B/1.7B 的 PL 端到端、batch/投机的实际接受率、功耗/温度。
- 结论边界：本文是 **设计分析 + 主机估算**，不是 L3 板级复现；在 ZCU102
  真正跑出 `llama-bench` 之前，不声明 10 tok/s 已达成。
