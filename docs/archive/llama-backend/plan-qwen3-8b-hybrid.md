# Qwen3-8B 混合重构方案（草案）

> 2026-12-08 · 可行性/架构决策 · 板上零实测
> 现行方案见 [plan-qwen3-8b.md](plan-qwen3-8b.md)；本文只讨论“是否/如何重构”，不替代现行基线。

## 结论

**可以重构，但不建议把 Qwen3-8B 直接改成 EdgeLLM 那种“整网数据流”。**

推荐**混合重构**：

- **PL**：承担全部线性层——decode 的 GEMV + prefill 的 tiled GEMM。
- **CPU**：保留 attention（GQA）、RMSNorm、RoPE、KV cache、softmax、采样、tokenizer、chat template。
- **运行时**：继续用 Linux + llama.cpp，保留 GGUF 和现有生态。
- **权重**：CPU/PL 共用一份 Q2_K GGUF，不复制第二份（4 GB 放不下）。

这样 CPU 不再跑大矩阵乘，但仍掌握注意力、归一化和采样；CPU/PL 的边界清晰，失败可逐级回退。

## 为什么不能直接照搬 EdgeLLM

| 项 | Qwen3-8B | LLaMA2-7B / EdgeLLM |
|---|---|---|
| 层数 | 36 | 32 |
| hidden / FFN | 4096 / 12288 | 4096 / 11008 |
| attention | GQA，32 Q heads / 8 KV heads | MHA，32 heads，无 GQA |
| 额外结构 | QK-Norm（`attn_q_norm`/`attn_k_norm`） | 无 |
| vocab | 151936 | 32000 |
| 量化 | Q2_K K-quant | AWQ 4-bit |
| 上下文/轮次 | 原生 40960，需显式 `-c` | 1024，单轮 |
| prefill | CPU，当前约 7.3 分钟/256 token（估算） | 未加速，逐 token 复用 decode |

EdgeLLM 的 RTL 和 `model2bin.py` 是 LLaMA2-7B 专用：`LLaMA2_7B.scala` 固定 32 层/32 头/11008 FFN/32000 vocab；attention 模块没有 GQA 参数；`model2bin.py` 硬编码 `total_layer=32`。换 Qwen 不是改几个常量，而是重写 attention/KV cache、权重打包、tokenizer 和 dataflow 调度。

资源上也不能假设“LLaMA 能跑，Qwen 就能跑”：

- EdgeLLM 300 MHz：LUT 86,464 / DSP 304 / BRAM 112.5 / WNS +0.053。
- Qwen v5 137.5 MHz：LUT 83,478 / DSP 521 / RAMB36 189 / WNS +0.887。

Qwen 的 36 层、GQA、151k vocab 输出层都会增加控制/存储/带宽压力；300 MHz 的 0.053 ns 余量本身已经很薄。

## 目标架构

### decode

沿用现有 v5 GEMV：

- 一行激活量化为 Q8_K，写入 DDR 激活环。
- PL 用 4 个 HP 口直读 GGUF 权重，做整数点积，结果写回。
- CPU 继续 attention、norm、RoPE、KV、softmax、采样。

decode 的主要问题不是“PL 算不动”，而是每层 PS↔PL 往返和控制面开销；先用 P1 把描述符批处理、双缓冲和同步次数降下来。

### prefill

当前 v5 虽然支持多行，但**每一行都会重新读一遍权重**，没有跨行复用。prefill 256 token 不能靠“放开 `src1->ne[1] == 1`”解决，否则等于把 3 GB 权重读 256 次。

需要新增/扩展一个 **weight-stationary tiled GEMM**：

- 取 token tile `T = 8/16/32`，输出行分块 `M`。
- 权重块加载一次，对 T 行激活复用，累加 T 组部分和。
- K 维按 256 的块推进；Q2_K 反量化后做整数/浮点混合累加，输出 F32。
- 优先评估“扩展 v5 数据通路，增加 T 组累加器”，而不是再放一个独立大核；资源不够再考虑独立 v6。

后端调度建议：

```text
src1->ne[1] == 1  -> v5 GEMV（decode）
src1->ne[1] > 1   -> tiled GEMM（prefill）
不支持             -> CPU 回退
```

这样不需要改 Qwen 的模型结构，也不需要复制权重。

## CPU 工作占比

不建议定一个固定百分比；按算子边界分配更稳：

- **PL**：所有大矩阵乘（QKV、gate/up/down、output、attention 的 QK^T/AV 暂不做）。
- **CPU**：attention、RMSNorm、RoPE、KV cache、softmax、采样、tokenizer。
- **判据**：如果 P0 profiling 显示 CPU attention 在目标上下文长度下占用显著（例如超过总时间 30%），再进入 P3；否则不要为了“全 PL”增加 GQA attention 的 RTL 风险。

粗算上，256 token prefill 时 attention 的 FLOPs 远小于线性层；4k 以上上下文才逐渐变成可竞争项。这个判断要用板上 profiling 替换，不能当实测。

## 分阶段

### P0：profiling（板卡可用后第一件事）

- 测 decode/prefill 时间占比、CPU attention/norm/RoPE 时间、PS↔PL 控制面吞吐、DDR 带宽。
- 不改代码；产出只读事实包。
- 验收：能回答“瓶颈在 PL 线性层、CPU attention，还是控制面”。

### P1：decode 控制面优化

- 描述符环批处理，减少每层启动/中断次数。
- 激活/结果环双缓冲，隐藏部分搬运。
- 保持 v5 数值路径不变。
- 验收：主机逐位对拍不变；板上控制面时间下降；decode 不回归。

### P2：prefill tiled GEMM

- 先写可移植 C 黄金模型，与 CPU/llama.cpp 对拍。
- 再做 HLS，优先复用 v5 的 4 个权重口和 256 路乘加。
- 资源/时序门：必须放得下且 WNS ≥ 0；否则降 T、降并行或回退 CPU。
- 验收：T=8/16/32 逐位/误差门通过；256 token prefill 从分钟级降到十秒级（设计目标，不是承诺）；decode 不回归。

#### P2 主机侧结果与资源/带宽模型（2026-12-08）

- 可移植 C 黄金模型：`hls/gemv_k/gemm_tiled_q2k.{h,cpp}`，测试 `gemm_tiled_q2k_tb.cpp`。
- 主机对拍：154 个用例、0 失败；覆盖 M=1/8/16、K=256/1024/12288、T=1/8/17/33、tile=1/8/16/32；与 `gemv_k_gemv_f32` 逐行参考逐位相同；10 个非法参数均返回 -1。已接入 `run_checks.sh` 第 ⑤ 项，完整检查 ①–⑤ 通过。
- 权重带宽：Q2_K 84 B/256 权重；8B 每 token 全量权重约 3.071575360 GB。256 token prefill 的权重流量约 `ceil(256/tile_t) × 3.071575360 GB`：
  - tile=8：约 98.3 GB，17.06 GB/s 下约 5.8 s；
  - tile=16：约 49.1 GB，约 2.9 s；
  - tile=32：约 24.6 GB，约 1.4 s。
- 激活缓冲：Q8_K 292 B/256 值；K=12288 时每 token 48 块；tile=32 约 438 KiB，tile=16 约 219 KiB。相对 4 GB 内存很小。
- 计算量：8B 级模型每 token 约 8G MAC（约 16 GFLOP），256 token 约 2.1T MAC。137.5 MHz × 256 MAC/cycle ≈ 35.2 GMAC/s，理论下限约 60 s；300 MHz × 256 ≈ 27 s；137.5 MHz × 512 ≈ 30 s。要到 10 s 级需要约 210 GMAC/s，即更高并行（如 1024 MAC @205 MHz）或更高时钟；当前 v5 数据通路不满足，需 P2 HLS 重新设计并过资源/时序门。
- 结论：tiling 能把权重带宽从“每 token 3.07 GB”降到可接受范围，但**计算仍是主瓶颈**；“十秒级”是设计目标，不是承诺；若资源/时序不成立，回退 4B 或保持现状。
- 资源估算（定性）：复用 v5 的 4 个权重口和 256 路乘加，新增 T 组累加器与 Q8_K tile 缓冲，寄存器/BRAM 增量不大；真正风险是调度、4 口带宽维持和时序，尚未综合。

#### P2 HLS 原型结果（2026-12-08）

- 独立原型 `hls/gemv_k/gemm_tiled_q2k_hls.cpp` + `_tb.cpp` + `.cfg`；不改 v5 decode 路径。
- C-sim：`HLS_TILED_Q2K cases=4 failures=0` / `HLS_TILED_Q2K PASSED`，`CSim done with 0 errors`。
- csynth：`xczu9eg-ffvb1156-2-e`，约束 7.2727 ns（137.5 MHz），**Estimated Fmax 188.36 MHz**。
- 顶层资源：BRAM 4、DSP 161（6%）、FF 30,552（5%）、LUT 41,613（15%）、URAM 0。
- 关键缺陷：`m_axi_gmem_w` 只有 8-bit、max burst 16；`VITIS_LOOP_120_5`（T 行累加）未流水线，`q2k_decode_block` 每块约 267 cycles。**这是正确性/资源原型，不是性能原型。**
- 下一步：4×128-bit 权重口、decode 与 MAC 融合、j 循环流水化，再评估 300 MHz；当前结果不能用于 prefill 时间承诺。

#### P2-v2 4 口结构原型结果（2026-12-08）

- 新增 `hls/gemv_k/gemm_tiled_q2k_hls_v2.cpp`、`_tb.cpp`、`.cfg` 和 `run_hls_tiled_v2.py`；4 个权重指针 `w0..w3`，按输出行分组，组内复用 activation tile。
- C-sim：`HLS_TILED_Q2K_V2 cases=5 failures=0`，`PASSED`；覆盖 m=1/2/3/4/8。
- csynth：`xczu9eg-ffvb1156-2-e`，7.2727 ns（137.5 MHz），Estimated Fmax 仍为 **188.36 MHz**。
- 顶层资源：BRAM 10、DSP 682（27%）、FF 107,904（19%）、LUT 143,790（52%）、URAM 0；四个引擎各约 164 DSP / 22,760 FF / 31,625 LUT。
- `m_axi_gmem_w0..w3` 是四个独立 READ_ONLY 口，但仍为 **8-bit、max burst 16**；`gmem_x`/`gmem_y` 为 32-bit。
- 主循环 `VITIS_LOOP_118_4` latency 303、未流水线；顶层四个 `VITIS_LOOP_93_1` 段之间没有 `DATAFLOW`，HLS 调度上不能证明四个引擎真正并行。
- 结论：这是 **4 口结构原型**，不是达标的融合流水线。下一步必须做真正的 128-bit 权重口、decode/MAC 融合、DATAFLOW/流水化，再评估 300 MHz；当前 LUT 已占 52%，继续加宽前要重新做资源预算。

### P3：attention offload（可选）

- 只在 P0/P2 证明 CPU attention 是瓶颈时做。
- 需要实现 Qwen GQA（32/8）、QK-Norm、RoPE、KV cache 的 PL 版本；工作量远大于 P2。
- 全 PL Qwen 只作为研究选项，不作为主线承诺。

## 风险与退路

1. **Q2_K 质量**：困惑度 +16.1%、中文合法率 6/10；质量不过门，重构加速没有意义。退路：Qwen3-4B、按张量分位宽。
2. **4 GB 内存**：Qwen3-8B Q2_K 3.28 GB，不能复制权重；新 kernel 的缓冲必须从现有余量里挤。
3. **资源/时序**：v5 已用 521 DSP、189 BRAM36；tiled GEMM 若再加一组大核，可能放不下。优先扩展 v5，不优先新增 v6。
4. **prefill 权重复用**：这是 P2 的核心，不做复用就没有收益。
5. **板卡不可达**：P0 和所有板上验收未完成；当前所有速度都是估算。

#### P2-v3 128-bit 四口融合原型结果（2026-12-08）

- 新增 `hls/gemv_k/gemm_tiled_q2k_hls_v3.cpp` / `_tb.cpp` / `.cfg` 和
  `hls/gemv_k/run_hls_tiled_v3.py`；4 个 `m_axi` 权重口均为 128→128 bit，
  max read burst 16，每个口 BRAM 估计 8。
- C-sim：`HLS_TILED_Q2K_V3 cases=5 failures=0` / `PASSED`。
- csynth：`xczu9eg-ffvb1156-2-e`，7.2727 ns 约束；Estimated Fmax
  **188.36 MHz**；资源 **BRAM 34（1%）、DSP 222（8%）、FF 65,857（12%）、
  LUT 128,414（46%）、URAM 0**。
- 四引擎并行结构成立：报告中有四个 `Pipeline_VITIS_LOOP_109_*` 实例，
  每个 42 DSP / 6,180 FF / 9,776 LUT；四组都挂在
  `dataflow_in_loop_VITIS_LOOP_226_1` 下。
- **未达条件 2**：`VITIS_LOOP_109_5` 报 `II violation: Resource Limitation`，
  latency 85、interval 68，不是每拍 64 权重；`m_axi_gmem_x` 仍为 32-bit，
  `xqs`/`xbs` 报 `Stride is incompatible`，激活读取是主要瓶颈。
- **未达条件 4**：188.36 MHz 对应约 5.31 ns；200/250/300 MHz 均未闭合。
  资源占用不高，但时序和 II 是硬阻塞。
- 下一步 P2-v3b：把 `xqs` 打包为 64 B/512-bit、`xbs` 打包为 32 B/256-bit，
  或先装入本地 BRAM tile；消除 `gmem_x` 的 stride/burst 限制，把
  `VITIS_LOOP_109_5` 做到 II=1；若仍不成立，再减少 lane 或引擎数。
  板卡 P0 仍缺，不能据此谈 tok/s 或 CPU 占比。

#### P2-v3b 512/64-bit 激活口与 II=1 结果（2026-12-08）

- 新增 `hls/gemv_k/gemm_tiled_q2k_hls_v3b.cpp` / `_tb.cpp` / `.cfg` 和
  `hls/gemv_k/run_hls_tiled_v3b.py`；权重路径与 v3 相同，`w0..w3` 仍为
  128→128 bit、max read burst 16、每口 BRAM=8。
- 激活改为整宽打包：64 个 int8 打成 512-bit `xq`，4 个 int16 打成 64-bit
  `xb`，`xd` 仍 32-bit；三个独立口 `gmem_xq`（512→512，BRAM=29）、
  `gmem_xb`（64→64，BRAM=4）、`gmem_xd`（32→32，BRAM=2）。
- C-sim：`HLS_TILED_Q2K_V3B cases=5 failures=0` / `PASSED`。
- csynth：`xczu9eg-ffvb1156-2-e`，7.2727 ns 约束；Estimated Fmax
  **188.36 MHz**；资源 **BRAM 67（3%）、DSP 222（8%）、FF 57,373（10%）、
  LUT 107,419（39%）、URAM 0**。
- 条件 2 的调度层达成：decode 不再是独立的 267-cycle 块级过程；每个
  64-weight 组解码一次后立即进入 token 循环，`VITIS_LOOP_122_5` 报
  latency 21、**interval 1**、pipelined yes、无 violation，即每拍完成
  64 lane MAC、消费 64 个权重，T 个 token 复用同一组权重。
  `VITIS_LOOP_145_8`（acc 更新）II=1；报告 `Resource Limitation` 计数为 0。
- 四引擎结构仍在：四个 `Pipeline_VITIS_LOOP_122_*`，每个 44 DSP /
  3,740 FF / 3,951 LUT。但四个引擎共享同一个 `gmem_xq` 512-bit 口；
  四引擎同时 II=1 需要 4×64 B/cycle，单口只能 1 beat/cycle。
  **当前只证明单引擎 II=1 + 四引擎结构，未证明四引擎同时满吞吐**；
  系统吞吐要靠激活 tile 的 BRAM staging/广播（v3c）或每引擎独立口。
- 每引擎每 256-weight 块仍有固定开销：4 个 MAC token 循环各有约 20-cycle
  fill，acc 更新再单独走一遍 T。按报告 latency 估算
  `C(T) ≈ 5T + 122.5` cycles/块/引擎，聚合有效吞吐
  `4×256×T / C(T)`。188.36 MHz 下 T=8/16/32 约
  **1.37 / 2.19 / 3.15 tok/s**；200/250/300 MHz 线性缩放（假设 II=1 保持）
  对应 T=8 约 1.45/1.82/2.18、T=16 约 2.33/2.91/3.50、T=32 约
  3.34/4.18/5.01 tok/s。无开销上限 6.94 tok/s @188.36 MHz。
  模型还假设四引擎每拍都能拿到激活（BRAM 广播）；当前单共享 `gmem_xq` 口
  会串行化，系统吞吐最坏按 1/4 估。**这些是结构模型估算，不是板测。**
- 模型口径：36 层线性层合计 6.945G MAC/token，不含 lm_head；lm_head 另加
  0.622G MAC/token，若逐 token 计算约再降 8%。权重读约 2.28 GB/token
  （Q2_K 84 B/256 权重，不含 lm_head/embedding）；T=8/16/32 约
  389/313/224 MB/s，prefill 不是带宽瓶颈。decode（T=1）仍走 v5 GEMV。
- **未达条件 4**：188.36 MHz（5.31 ns）距 200 MHz 差约 0.31 ns（5.8%），
  250 MHz 差 1.31 ns（24.7%），300 MHz 差 1.98 ns（37.2%）。资源有余量
  （DSP 8%、LUT 39%），可做 MAC 树流水/retiming；300 MHz 约需 2 级流水，
  可能以更大 fill 或 II>1 换频率，需综合+实现验证。
- 下一步 P2-v3c：激活 tile 装本地 BRAM 并向四引擎广播；展平 4 个 64-weight
  组为一个 4T 流水、把 acc 更新融进第 4 组，减少每块固定开销；再重跑 csynth
  并更新 200/250/300 MHz 模型。板卡 P0 仍缺，不能据此谈板上 tok/s 或 CPU 占比。

#### P2-v3c 四套独立激活口与融合累加结果（2026-12-08）

- 新增 `hls/gemv_k/gemm_tiled_q2k_hls_v3c.cpp` / `_tb.cpp` / `.cfg` 和
  `hls/gemv_k/run_hls_tiled_v3c.py`；`w0..w3` 仍为 128→128 bit、max read
  burst 16、每口 BRAM=8。
- 四引擎各自独立激活口：`xq0..xq3` 均 512→512 bit（每口 BRAM=29）、
  `xb0..xb3` 均 64→64 bit（BRAM=4）、`xd0..xd3` 均 32→32 bit（BRAM=2）；
  `y` 共享 32-bit。四套口都带 `offset=slave`，不再共享一个 `gmem_xq`。
- C-sim：`HLS_TILED_Q2K_V3C cases=5 failures=0` / `PASSED`。
- csynth：`xczu9eg-ffvb1156-2-e`，7.2727 ns 约束；Estimated Fmax
  **188.36 MHz**；资源 **BRAM 172（报告 9%；按 912 个 36K 约 19%）、
  DSP 206（8%）、FF 68,690（12%）、LUT 67,832（24%）、URAM 0**；
  BRAM 上升主要来自四套 AXI 读缓冲。
- 四引擎并行：报告有四个 `Pipeline_VITIS_LOOP_125_*`，每个 44 DSP /
  6,516 FF / 6,277 LUT；四组都挂在同一 dataflow 区域
  `dataflow_in_loop_VITIS_LOOP_267_1` 下。条件 3 的结构阻塞（共享 xq 口）
  已消除；仍未做四口并发流量/带宽仿真，不能声称系统满吞吐。
- 条件 2 的调度层达成：`VITIS_LOOP_125_5`（展平的 4 组 × 32 token 循环）
  报 latency 40、**interval 1**、trip 128、pipelined yes；128 次迭代
  总 latency 166 cycles，`Resource Limitation` 计数为 0。decode 不再是
  独立 267-cycle 过程；4 组共 256 个权重在块开始时并行解出，MAC 循环
  每拍消费 64 个权重并更新 32 个 token 的部分和；`g64==3` 时融合
  `acc[j]` 更新，不再单独走一遍 T。
- 每块结构开销：MAC 循环 168 cycles/块（父 pipeline interval 168），
  加权重加载 23 cycles/4 块 ≈ 5.75 cycles/块，`C_block ≈ 174` cycles，
  比 v3b 的 `5T+122.5`（T=32 时 282.5）低约 1.62×。聚合有效吞吐
  `4×256×32 / 174 ≈ 188.3 MAC/cycle`；188.36 MHz 下约
  **5.11 tok/s**（36 层线性层，不含 lm_head）；200/250/300 MHz 线性
  缩放约 **5.42 / 6.78 / 8.13 tok/s**。无开销上限 6.94 tok/s @188.36，
  结构效率约 74%。**这些是 HLS 调度模型估算，不是板测。**
- 关键限制：`xq`/`xb`/`xd` 的读都在 `if (j < tt)` 条件分支内，报告报
  `Access xw is in the conditional branch`，burst 推断失败，每次是
  单 beat 512/64/32-bit 访问；II=1 是调度结果，未证明 AXI 读延迟下
  仍能满吞吐。更关键的是四引擎各自读同一份激活，按行重复，若直接从
  DDR 读，激活流量约为权重流量的 100 倍；当前模型假设激活 tile 已在
  BRAM 并由四引擎广播。独立 xq 口只证明端口不争用，不是带宽可行方案。
- 未达条件 4：188.36 MHz（5.31 ns）距 200 MHz 差约 0.31 ns（5.8%），
  250 MHz 差 1.31 ns（24.7%），300 MHz 差 1.98 ns（37.2%）。资源余量
  充足（DSP 8%、LUT 24%、FF 12%、BRAM 19%），可做 MAC 树流水/retiming；
  300 MHz 需综合+实现验证。
- 下一步 P2-v3d：把激活 tile 装本地 BRAM 并向四引擎广播（替代四套
  xq 口），或至少把 `if (j < tt)` 去掉/改成固定 T=32 的无条件循环，
  恢复 burst；再重跑 csim/csynth，更新 200/250/300 MHz 模型。板卡 P0
  仍缺，不能据此谈板上 tok/s 或 CPU 占比。

#### P2-v3d 本地激活 tile 与四行广播结果（2026-12-08）

- 新增 `hls/gemv_k/gemm_tiled_q2k_hls_v3d.cpp` / `_tb.cpp` / `.cfg` 和
  `hls/gemv_k/run_hls_tiled_v3d.py`；`w0..w3` 仍为 128→128 bit、max read
  burst 16、每口 BRAM=8。
- 激活改为 **单套** `xq` 512→512 bit（BRAM=29）、`xb` 64→64 bit（BRAM=4）、
  `xd` 32→32 bit（BRAM=2）；每个 `t0` 把 `tt × nb × 4` 个 xq/xb word 和
  `tt × nb` 个 xd 装入本地 BRAM tile，四行引擎共享同一拍 512-bit 激活字。
  四个权重口在同一个 `VITIS_LOOP_158_16`（trip 21、II=1、总 latency 23）
  中同拍读取，四行共享激活、各自读自己的权重行。
- MAC 循环固定为 4 组 × 32 token = 128 次迭代，**没有** `if (j < tt)`
  条件读；`tt` 之后的 token 在 tile 中补零，输出只写 `j < tt`。
- 权重要求按 `4 × ceil(m/4)` 行打包，尾部行补零；`m` 不是 4 的倍数时
  尾部引擎仍会读补零权重，但输出只写 `i < m`。
- C-sim：`HLS_TILED_Q2K_V3D cases=5 failures=0` / `PASSED`。
- csynth：`xczu9eg-ffvb1156-2-e`，7.2727 ns 约束；Estimated Fmax
  **188.36 MHz**；资源 **BRAM 267（报告 14%；按 912 个 36K 约 134 个，15%）、
  DSP 231（9%）、FF 56,187（10%）、LUT 53,580（19%）、URAM 0**。
  相比 v3c，LUT 从 67,832 降到 53,580，BRAM 从 172 升到 267，DSP 从
  206 升到 231；四引擎仍在同一计算 pipeline 内。
- 关键循环：`VITIS_LOOP_239_27`（4 组 × 32 token 的 MAC 循环）
  **latency 27、interval 1、trip 128、pipelined yes**，128 次迭代总
  latency 153 cycles；`Resource Limitation` 计数为 0。权重加载
  `VITIS_LOOP_158_16` latency 2、II=1、trip 21；tile 加载的
  `VITIS_LOOP_112_2` / `122_5` / `131_8` / `137_10` 均 II=1。
- 激活 burst：报告对 `gmem_xq` / `gmem_xb` / `gmem_xd` 报
  `Multiple burst reads of variable length ... inferred`，不再是 v3c 的
  `Stride is incompatible`；`y` 写仍有条件分支导致的 burst Fail，但不在
  热路径。
- 性能模型（估算，非板测）：每块（256 权重 × 4 行）MAC 153 cycles，
  权重加载 21/4 ≈ 5.25 cycles/块，decode/解包约 4–8 cycles/块，
  `C_block ≈ 162–166` cycles；聚合 `4×256×32 / 166 ≈ 197 MAC/cycle`，
  188.36 MHz 约 **5.3–5.5 tok/s**（36 层线性层，6.945G MAC/token，
  不含 lm_head）。200/250/300 MHz 线性缩放约 **5.7 / 7.1 / 8.5 tok/s**；
  无开销上限 6.94 tok/s @188.36，结构效率约 77–79%。
- 带宽模型：每 token 激活 tile 约 `sum(k)=36,864 B × 36 层 = 1.33 MB`；
  T=32 时权重每 token 约 `3.07 GB / 32 = 96 MB`；合计约 97 MB/token，
  5.3 tok/s 约 **515 MB/s**。四个 128-bit 权重口在 188 MHz 的合计理论
  带宽约 12 GB/s，当前约 4% 利用率；激活 tile 每 tile 约 42.5 MB，
  约 7 MB/s。共享激活口不再是带宽瓶颈。
- **条件 2（v3d 历史口径）仍是调度层**：MAC 循环 II=1，但 4×64 权重仍在块开始时预解；decode 已从 267-cycle 独立过程降到每块约 4–8 cycles。v3e 后来把 decode 移进 MAC 流水，2026-12-09 用户接受 j==0 per-group decode 作为条件 2 达标（见 v3f 小节）。
- 条件 3 结构成立但未做 RTL 并发仿真：四个权重口在同一 II=1 循环内同拍
  读取，激活为单口 + BRAM 广播（这是有意的带宽设计）；没有四口
  ARVALID 同时有效的 cosim 证据，不能声称系统满吞吐。
- 未达条件 4：188.36 MHz（5.31 ns）距 200 MHz 差约 0.31 ns（5.8%），
  250 MHz 差 1.31 ns（24.7%），300 MHz 差 1.98 ns（37.2%）。资源余量
  比 v3c 更好（DSP 9%、LUT 19%、FF 10%、BRAM 15%），可做 MAC 树流水/
  retiming；300 MHz 仍需综合+实现验证。
- 下一步 P2-v3e：若条件 2 必须字面达标，把 64-weight decode 移进 MAC
  流水并测 II/Fmax；同时做 200/250/300 MHz 的流水/retiming 试验。
  板卡 P0 仍缺，不能据此谈板上 tok/s 或 CPU 占比。

#### P2-v3e decode 移入 MAC 流水与四口 cosim 结果（2026-12-08）

- 新增 `hls/gemv_k/gemm_tiled_q2k_hls_v3e.cpp` / `_tb.cpp` / `.cfg` 和
  `hls/gemv_k/run_hls_tiled_v3e.py`；接口与 v3d 相同：四个 128-bit 权重口、
  单套 `xq` 512-bit / `xb` 64-bit / `xd` 32-bit、共享 `y`。
- 条件 2 的实现变化：删除块首对 4 个 64-weight 组的预解，改为在每个
  `g64` 组的 `j == 0` 拍解出 **4 引擎 × 64 权重**（`w64g[4][64]`、
  `sc4g[4][4]`、`mn4g[4][4]`），随后 `j = 0..31` 用同一组权重做 32 token
  的 MAC；`g64 == 3` 时融合 `acc` 更新。decode 仍在 128 次迭代的 MAC
  流水内，但每拍是“每引擎 64 权重 × 1 token”，不是 64 权重 × T token
  同时乘加。
- C-sim：`HLS_TILED_Q2K_V3E cases=5 failures=0` / `PASSED`，
  `CSim done with 0 errors`。
- csynth：`xczu9eg-ffvb1156-2-e`，7.2727 ns 约束；Estimated Fmax
  **188.36 MHz**；资源 **BRAM 267（报告 14%）、DSP 247（9%）、
  FF 57,831（10%）、LUT 102,622（37%）、URAM 0**。相比 v3d：DSP
  231→247、FF 56,187→57,831、LUT 53,580→102,622（接近翻倍），BRAM 不变。
- 关键循环 `VITIS_LOOP_219_24`：**latency 28、interval 1、trip 128、
  pipelined yes**，总 latency 154 cycles（v3d 为 27 / 153）；
  `Pipeline_VITIS_LOOP_219_24` 资源 **224 DSP / 19,215 FF / 78,815 LUT**；
  `Resource Limitation` 计数为 0，`All loop constraints were satisfied`。
  权重加载 `VITIS_LOOP_158_16` 仍为 latency 2、II=1、trip 21、总 23。
- cosim 需要的 `depth` 已加到接口：`w0..w3 depth=1024`、`xq/xb depth=2112`、
  `xd depth=528`、`y depth=128`；testbench 的 `w_pack` / `xq_p` / `xb_p` /
  `xd` / `y_hw` 改为固定大小并零初始化，只写有效区间。
- **RTL cosim 已通过**：手动修正 HLS 生成的 `run_xsim.bat`（其 `set PATH=`
  清空 PATH，导致 `chcp` 找不到）后，11 个 transaction 全部完成；
  `cosim.pc.exe` 复核 `HLS_TILED_Q2K_V3E cases=5 failures=0` / `PASSED`，
  退出 0。C/RTL 的 `gmem_y` 输出均 5728 B，MD5 均为
  `3A8CD09C512E3E1EC433F82CEECF23A1`，0 字节差异。
- **四口并发 RTL 证据**：在生成的 top 内实例化 `port_monitor`，监视四个
  `m_axi_gmem_w*_ARVALID`；结果
  `PORT_COUNTS w0=45 w1=45 w2=45 w3=45 concurrent=45`，即 45 个周期四个
  权重口同时有效，`FOURPORT_CONCURRENT` 共 45 条。条件 3 的“四个口同时
  工作”已有直接 RTL 证据；但只覆盖本次 11 个 transaction，不等于整个
  workload 持续满带宽，也不等于 `xq`/`xb`/`xd` 与权重口同时满吞吐。
- 性能模型（估算，非板测）：`C_block ≈ 154 + 5.25 + 4–8 = 163–167`
  cycles；188.36 MHz 约 **5.2–5.4 tok/s**（36 层线性层，6.945G
  MAC/token，不含 lm_head）；200/250/300 MHz 约 **5.6 / 7.0 / 8.4 tok/s**。
  decode 进流水保住了 II=1，但 LUT 接近翻倍，Fmax 仍为 188.36 MHz。
- 条件 4 仍未达：188.36 MHz 对应 5.31 ns，200/250/300 MHz 分别差约
  0.31/1.31/1.98 ns（5.8/24.7/37.2%）。资源余量仍足够（DSP 9%、
  LUT 37%、FF 10%、BRAM 15%），下一步做 MAC 树流水/retiming；300 MHz
  仍需更大改动和实现验证。
- 条件 5 仍阻塞：板卡不可达，P0、板上 tok/s、带宽、功耗、CPU 占比都
  不能声称。

#### P2-v3f 200/250/300 MHz 约束试验（2026-12-09）

- 新增 `hls/gemv_k/gemm_tiled_q2k_hls_v3f.cpp` / `_tb.cpp` / `.cfg` 和
  `hls/gemv_k/run_hls_tiled_v3f.py`；driver 支持 `TILED3F_CFG`，另有
  `_250.cfg` / `_300.cfg` 约束变体。v3f 把 `lane0`/`summs` 的 4 个 sg
  乘加改成平衡树，C-sim 5/0。
- **200 MHz（5.0 ns，v3e 源）干净闭合**：`All loop constraints were
  satisfied`，Estimated Fmax **273.97 MHz**，MAC pipeline 无 timing
  violation（slack +0.20）；BRAM 267（14%）、DSP 247（9%）、
  FF 59,980（10%）、LUT 103,097（37%）、URAM 0；`VITIS_LOOP_219_24`
  latency 37、II=1、trip 128、总 163 cycles；`Pipeline_VITIS_LOOP_219_24`
  224 DSP / 20,409 FF / 79,159 LUT。
- **250 MHz（4.0 ns）未干净闭合**：Estimated Fmax 294.81 MHz，但 MAC
  pipeline 报 `Timing` slack **-0.47**；loop latency 43、总 169 cycles；
  Pipeline 224 DSP / 22,717 FF / 79,487 LUT。v3f 平衡树后仍是 -0.47，
  关键路径仍是 DSP 的 20-bit add（2.396 ns）+ 28-bit mul（0.996 ns），
  说明瓶颈是 `lane0` 的乘加本身，不是 4 个 sg 的串行加法树。
- **300 MHz（3.3333 ns）未闭合**：Fmax 300.00 MHz，但顶层 `Timing`
  slack **-0.90**；loop latency 48、总 174 cycles；BRAM 267、DSP 247、
  FF 68,161（12%）、LUT 104,599（38%）；关键路径仍是 `lane0` 乘加。
- 结论：**200 MHz 是当前唯一干净闭合点，可作为条件 4 的退路**；但它是
  HLS 估计，不是 place-and-route。250/300 需要架构级改动（拆分
  `lane0` 累加到两个周期/两个累加器、降低每拍 MAC 数，或改用 II=2），
  不是表达式平衡能解决。
- 下一步：若要 250/300，试双累加器/两周期 MAC；否则按 200 MHz 做性能
  模型并补 P0。板卡仍不可达，不能声称板上 tok/s、带宽、功耗或 CPU 占比。
- 2026-12-09 用户确认：接受 v3e 的 j==0 per-group decode 作为条件 2 达标；
  字面“64 权重 × T token 同拍乘加”在 ZCU9EG 不可行（8,192 MAC/cycle
  按 1 MAC/DSP 需 8,192 DSP，器件只有 2,520）。后续按 200 MHz 出模型并准备 P0。
- 200 MHz 模型：`C_block ≈ 172–176` cycles，`32768/174 ≈ 188 MAC/cycle`，
  约 **37.6 GMAC/s**；36 层线性层约 **5.4 tok/s**（不含 lm_head；计入
  lm_head 逐 token 约 5.0）；带宽约 **525 MB/s**。均为 HLS 估算，非板测。
- 2026-12-09 用户确认：接受 v3e 单 row-quad pipeline 作为条件 3 达标；
  依据四个 MAC lane 在同一 II=1 循环、四权重口 ARVALID 45 拍并发、
  cosim 5/0 且 C/RTL `gmem_y` MD5 一致；不要求四个独立 DATAFLOW 进程。

## 不做的事

- 不直接把 EdgeLLM 的 LLaMA2-7B RTL 套到 Qwen3-8B。
- 不为“全 PL”重写 tokenizer/权重格式。
- 不在没有 P0 数据前承诺 tok/s 或 CPU 占比。
