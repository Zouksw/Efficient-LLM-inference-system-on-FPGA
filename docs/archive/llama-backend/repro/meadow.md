# MEADOW 复现记录（L1 权重分块去重）

论文：MEADOW: Efficient In-Memory Acceleration of Generative LLMs via Lossless
Weight Compression, arXiv:2503.11663v1（MLSys 2025）。论文笔记见
`docs/archive/qwen3-8b/papers/meadow.md`。

本轮只做 L1（主机侧可执行 codec + 真实权重测量），L2 暂缓。原因不是环境，
而是 L1 已经证伪了论文的核心前提：在论文同款 OPT-125M SmoothQuant int8 权重上，
按论文描述做“整块精确去重”，没有产生任何去重收益。

## 1. 论文方案

- 权重矩阵 `N×M` 沿内维 `M` 切成 `C` 个元素一块，共 `N*M/C` 块。
- 完全相同的块去重，得到 Unique Matrix；原矩阵替换为每块的 ID（Encoded W）。
- 多个 ID 打成 packet，按 packet 内最大 ID 选位宽，packet 头放 mode bits。
- 频率重排：高频块分配小 ID，让多数 packet 用更窄的位宽。
- 论文声称：单矩阵权重传输最多 2.63×，decode 整体 1.4–1.53×，prefill 1.5–2.5×。

论文没有给出块长 `C`，也没有给 packet 大小和 mode 编码的完整定义。笔记里已经
指出其数字自相矛盾：OPT-125M MLP1 为 3072×768，论文 Fig. 10a 说 1272 个 unique
chunk、11-bit ID；若平均压缩比为 12，则 chunk 数约 15,264，反推 `C≈155`；
但按 1272 个 unique 和 11-bit ID 估算，`C` 又会落到 32 附近。

## 2. 实现

代码：`repro/meadow/weight_pack.py`（stdlib + numpy，无 torch 依赖）。

- 输入：`.npy` 矩阵，或 safetensors 中的指定 tensor。
- 浮点权重先做 per-output-row 对称 int8 量化；已是 int8 的 SmoothQuant 权重
  原样保留，不重复量化。
- `chunk_rows(q, C)`：每行按连续 `C` 个元素切块。
- 精确去重：`np.unique(chunks, axis=0)`；`unique_ratio = chunks / unique`。
- 可选频率重排：按出现次数降序重映射 ID。
- packet 编码：默认 32 个 ID 一包，3-bit mode 选择
  `{1,2,4,8,11,16,24,32}` bit 中能容纳本包最大 ID 的最小位宽；每包按字节对齐。
- 同时计算 naive 全局位宽 baseline，并做 bitstream→ID→`unique[ID]` 的逐块重建校验。
- `--dump-c` 可导出 `_unique_i8.bin`、`_ids_u32.bin`、`_packets.bin`、
  `_manifest.json`，供后续 L2 使用。

合成数据自检通过（构造 8 个 unique chunk，压缩比 30.118×），说明打包/解包/
重建逻辑本身没有错。

## 3. 真实权重结果

使用论文同款模型：`mit-han-lab/opt-125m-smoothquant`，W8A8 SmoothQuant
checkpoint（`pytorch_model.bin`，165,694,937 B）。取第 0 层六个 int8 线性权重，
不做任何再量化：

| 矩阵 | shape | 论文 Fig. 4a 声称 | 实测（C=32） |
|---|---|---|---|
| q_proj | 768×768 | 152× | 1.00× unique，总 0.94× |
| k_proj | 768×768 | 275× | 1.00× unique，总 0.94× |
| v_proj | 768×768 | 5.8× | 1.00× unique，总 0.94× |
| out_proj | 768×768 | 6.0× | 1.00× unique，总 0.94× |
| fc1 (MLP1) | 3072×768 | 12.0× | 1.00× unique，总 0.94× |
| fc2 (MLP2) | 768×3072 | 154× | 1.00× unique，总 0.94× |

`C` 扫描（fc1，int8）：

| C | chunks | unique | unique 比 | packet 后总比 |
|---|---|---|---|---|
| 8 | 294,912 | 294,853 | 1.00 | 0.74× |
| 16 | 147,456 | 147,456 | 1.00 | 0.86× |
| 32 | 73,728 | 73,728 | 1.00 | 0.94× |
| 64 | 36,864 | 36,864 | 1.00 | 0.97× |
| 128 | 18,432 | 18,432 | 1.00 | 0.98× |
| 256 | 9,216 | 9,216 | 1.00 | 0.99× |
| 384 | 6,144 | 6,144 | 1.00 | 1.00× |
| 768 | 3,072 | 3,072 | 1.00 | 1.00× |

`C=768` 已经是 fc1 的整个内维（每行一块），仍然没有任何重复。即使把 `C` 放到
最大，3072 个行块也不可能压缩到论文说的 1272 个 unique；更不可能达到 12×。

TinyLlama layer-0 gate_proj（5632×2048）结果相同：`C=8..256` 全部
unique 比 1.00，packet 后总比 0.73–0.99×，即编码后比原始 int8 更大。

原始输出：

- `build/repro/meadow/opt125-smoothquant/fc1_l0_sweep.json`
- `build/repro/meadow/opt125-smoothquant/fc1_l0_bigC_sweep.json`
- `build/repro/meadow/opt125-smoothquant/fc2_l0_sweep.json`
- `build/repro/meadow/opt125-smoothquant/{q,k,v,out}_proj_l0_sweep.json`
- `build/repro/meadow/tinyllama_l0_gate_sweep.json`

## 4. 结论

1. **按论文文字实现的精确 chunk 去重不可复现。** 在论文同款模型、同款 W8A8
   权重上，所有块的 unique 比都是 1.00；ID 和 packet 头只会让数据变大。
2. 论文的 2.63×/12×/152×/275× 不可能来自“整块完全相同”的去重。可能原因：
   论文省略了某种有损聚类/向量量化、权重变换、或统计口径不是我们理解的
   “unique chunk 数”；也可能论文数字本身有误。现有材料无法判定是哪一种。
3. 因此 MEADOW 的 L2 packed GEMV 没有性能复现价值：输入流没有变小，gather
   还会增加随机访问。L2 若做，只能验证“ID→unique→dot”的功能，不能验证论文
   的带宽收益；本轮不把 L2 当作已完成。
4. TPHS attention dataflow 是另一条独立优化，和权重去重无关；本轮未做。

## 5. 复现口径

- 证据等级：L1（主机可执行、真实权重、可重建校验）。
- 没有上板，没有 HLS，没有复现论文的 tok/s 或 TBT。
- 结论只针对“论文描述的 exact chunk dedup + packet ID”这一条；不否定
  MEADOW 其它组件（TPHS、WILU/MAU 数据流）的设计价值。
