# DATE25：LLaMA2-7B 在 KV260 上的 W4/KV8 加速器（组件级复现）

- 论文：arXiv:2502.10659v1，DATE 2025，CASIA。
- 笔记：`docs/archive/qwen3-8b/papers/supp-date25-llama2-7b-kv260.md`。
- 平台：KV260，4 GB 64-bit DDR4-2400（19.2 GB/s），4×128-bit AXI @300 MHz，裸机。
- 模型：LLaMA2-7B，AWQ W4A16 g128（16-bit scale + 4-bit zero 交错），KV8 线性量化。
- 论文：4.9 tok/s，理论 5.8 tok/s，84.5% 带宽利用率；VPU 128 个 FP16 MAC，266 DSP，
  34K LUT，300 MHz。

本记录只覆盖可独立验证的 L1/L2 组件，**不是整篇加速器复现**：没有 MemCtrl、SPU、
裸机运行时，也没有 7B 端到端精度或 tok/s。

## 1. L1：AWQ g128 布局与 KV8

代码：`repro/date25/awq_kv8.py`（stdlib + numpy，复用 `repro/qwen25/awq_macro.py`
的 safetensors/AutoAWQ 解包）。

### 1.1 W4A16 g128 打包体积

在 Qwen2.5-0.5B AWQ 检查点上统计线性层：

| 指标 | 数值 |
|---|---|
| 线性层参数 | 357,826,560 |
| qweight + qzeros + scales 字节 | 185,902,080 |
| 有效位宽 | 4.15625 bit/weight |

按 LLaMA2-7B 的线性层规模投影为 **3,500,817,488 B（3338.64 MiB）**；论文写
3556 MB。差异约 1.6%，可能来自是否计入 embedding/额外缓冲或参数口径不同，不能
据此说论文数字错误。

### 1.2 KV8

对真实 Qwen2.5-0.5B AWQ 的 K/V 投影输出做 per-(token, head) 对称 int8：

| 张量 | max_abs | mean_abs | SQNR | cosine |
|---|---:|---:|---:|---:|
| K | 0.072596 | 0.0149615 | 40.094 dB | 0.999951 |
| V | 0.00508684 | 0.00153614 | 42.835 dB | 0.999974 |

注意：这是随机 hidden state 下的数值误差，不是论文的精度结果；论文没有给 KV8
的精度表。JSON：`build/repro/date25/awq_kv8.json`。

## 2. L2：128-lane FP16 DOT/GEMV

代码：`repro/date25/fp16_dot4.{h,cpp}`，测试平台
`repro/date25/tb_fp16_gemv4_128.cpp`，HLS 工程 `repro/date25/hls/`。

### 2.1 迭代过程

| 版本 | 接口 | C-sim | 300 MHz 综合 | 主要问题 |
|---|---|---|---|---|
| `fp16_dot4` | 1 个 x 端口 + 4 个权重端口，标量 half | 通过 | 369.09 MHz，II=128 | 每行重读 128 个 activation，单端口串行 |
| `fp16_gemv4` | x 缓存一次，4 个权重端口仍标量 | 通过 | 366.17 MHz，II=32 | 每个端口每行 32 次 16-bit 读，HLS 下界 II=32 |
| `fp16_gemv4_128` | x/w0..w3 全部 `ap_uint<128>`，8 half/beat | 通过，`max_abs=0` | 352.96 MHz，II=4 | 达到 32 MAC/cycle；仍低于论文 VPU |

最终版每个 row 读 16 个 x beat（只读一次）和 4 个 weight beat/端口，共 128 个
FP16 乘加；四个 FP32 累加器按端口分组，最后两级相加。目标 `II=4`，综合满足。

### 2.2 最终综合（`fp16_gemv4_128`）

工作区：`build/repro/date25/hls/ws_date25_20261128_130121`。

| 指标 | 本实现 | 论文 VPU |
|---|---:|---:|
| 目标时钟 | 3.333 ns（300 MHz） | 300 MHz |
| 估计 Fmax | 352.96 MHz | 300 MHz |
| 行循环 II | 4 | 未给 |
| 有效吞吐 | 32 MAC/cycle | 128 MAC/cycle（目标） |
| DSP | 104 | 266 |
| LUT | 49,292 | 34K |
| FF | 49,949 | — |
| BRAM_18K | 40 | — |
| URAM | 0 | 10（整加速器） |

顶层 latency/interval 是 `?`，因为 `rows` 是运行时 AXI-Lite 标量；只能确认内层
row 循环 II=4。128 个 `half_to_float` 展开是当前 LUT 偏高的主因；论文的 VPU 用
原生 FP16 MAC，DSP 映射更好。

## 3. 与论文的差距

- 只复现了 VPU 的 128-lane DOT 数据通路，没有 MemCtrl（4 端口→512-bit）、SPU
  （RoPE/RMSNorm/softmax/SiLU/KV 量化）、裸机调度。
- 没有 7B 权重、KV cache 或端到端精度；论文本身也缺 lm_head/精度细节。
- 32 MAC/cycle 低于论文 VPU 的 128 MAC/cycle 目标；要进一步提高，需要让 HLS
  把 FP16 乘加映射到 DSP（例如 `ap_fixed`/原生 DSP 宏），而不是先转 FP32。
- 没有上板，不能声明 4.9 tok/s 或 84.5% 带宽。

## 4. 结论

DATE25 的**格式与 DOT 组件**可复现：AWQ g128 的 4.15625 bit/weight、KV8 的
40–43 dB SQNR、128-lane FP16 DOT 的 II=4/352.96 MHz 都有可执行证据。整篇
SpinalHDL 加速器 + 裸机 + 7B 端到端属于数月级工作，本轮不做，也不把它写成
“已复现”。
