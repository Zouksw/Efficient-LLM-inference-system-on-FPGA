# 核心算法复现审计（2026-12-03）

本文件只回答一个问题：六篇论文的**核心算法**是否在仓库里有可执行的实现和证据。
证据级别沿用 [`plan.md`](plan.md)：L0 只读、L1 主机可执行、L2 仿真/综合、L3 上板。
当前没有任何 L3 数据。结论按 实测 / 文档记录 / 估算 标注来源。

## 汇总

| 论文 | 核心算法 | 实现路径 | 结论 | 关键缺口 |
|---|---|---|---|---|
| LlamaF | 双 GEMV 核 + 256 组 W8A8 checkpoint | 源已回收到 `repro/llamaf/`，报告仍在 build | 部分复现（L1/L2） | 综合/C 仿真日志仍在 build；无 SQuAD/板级 |
| On-Device Qwen2.5 | AWQ_MACRO 编码 + 4×8×8 MACRO PE | `repro/qwen25/` | 部分复现（L1/L2） | 四口 200 MHz 时序失败（38.86 MHz）；HLS 报告已丢失 |
| MEADOW | chunk 去重/压缩/预取 | `repro/meadow/` | **未复现（核心假设被否定）** | 真实权重上 unique_ratio=1.0，精确去重无压缩；缺有损/变换步骤 |
| DATE25 | AWQ g128 + KV8 + 128-lane FP16 DOT | `repro/date25/` | 部分复现（L1/L2 组件） | 只有 DOT/GEMV 组件；MemCtrl/SPU/7B 全模型/板级未做 |
| Hummingbird | 4 口 MMU、softmax、VPU、W4 GEMV、SPU/SwiGLU | `repro/hummingbird/` | 部分复现（L2 块级 + 单层集成） | 单层集成 `hb_layer0_top` 在缩减几何（H=128/QH=4/KVH=2/I=256/CTX=2）xsim 通过：`INTEGRATED_PASS checked=13056 cos=1.000000`，15 stage×2、4608 GEMV dot 全对；未做 4096/12288 真实权重、集成 top 综合、36 层 RTL 数值循环、真实 DDR/驱动/板级；PL 控制面 xsim 已通过 |
| Lembda | 摘要级方案 | 无 | 不可判定 | 全文付费墙；无代码/权重/细节 |

## 1. LlamaF

**核心算法**：两个并行的 GEMV 核（matmul1/matmul2）流式读取 256 组量化的
LLaMA-7B checkpoint；离线把权重按 256 组打包，在线按组反量化并累加。

**实现**：2026-12-03 把 `matmul1.cpp`、`matmul2.cpp`、两个 testbench、
`run_hls.py` 和 `.cfg` 从 `build/repro/LlamaF/hls/` 复制到 `repro/llamaf/`，
未改内容；checkpoint 和综合报告仍在 `build/repro/LlamaF/`（已忽略）。

**证据**（文档记录）：`docs/repro/llamaf.md` 记录 checkpoint 大小/头部/tensor
顺序/256 组量化与论文一致，SHA256
`a8df6c39606932456c566e67ef75a0622a9187d83dfcbbad5394bdd31194c111`；
matmul1 C 仿真 256,024 项、matmul2 45,056 项 bit-exact；Vitis 150 MHz 综合完成，
估算 Fmax 205.47/183.22 MHz。综合报告只在
`build/repro/LlamaF/hls/ws_*/csynth.rpt`。

**结论**：算法实现已入库，C 仿真/综合通过；但 checkpoint、仿真日志和综合报告
仍只在 `build/`，清理后无法复跑；SQuAD 精度和板上运行未做。因此只能算部分复现。

## 2. On-Device Qwen2.5

**核心算法**：AWQ_MACRO 把每个 64/128 组内的权重拆成共享宏 + 低比特残差；
4×8×8 的 MACRO PE 阵列一次处理一个 block，配合单口/四口权重加载。

**实现**：`repro/qwen25/`（`awq_macro.py`、`awq_macro_gemv.cpp`、
`awq_macro_gemv4x.cpp`、HLS 源）。全模型打包
`build/repro/qwen25-awq/qwen25_awq_macro_g64.bin` 存在；q_proj 896×896、g64
的校验 JSON：1,568 个 macro、451,584 B、max_abs_err 0.0716064、
mean_abs_err 0.00206158（实测，`macro_q0_g64_check.json`）。

**证据**（文档记录）：`docs/repro/qwen25.md` 记录单口 C 仿真通过、200 MHz
目标综合估算 261.25 MHz（内层 II=32）；四口 C 仿真 blocks=8/groups=2
max_abs=0，但 200 MHz 四口综合失败：先 394.773 ns，改 II=8 后 25.733 ns，
即 38.86 MHz。`build/repro/qwen25-hls/` 现在只剩
`tb_awq_macro.exe`、`tb_awq_macro_gemv4x.exe`，HLS workspace 和报告已不存在。

**结论**：编码器和单口 PE 部分复现；四口版本没有达到目标频率，且综合证据
已丢失，只能按文档记录引用。没有 KV/lm_head/板级。

## 3. MEADOW

**核心算法**：对 weight chunk 做精确去重（字典/索引），配合压缩和预取，
声称在 OPT 上达到 152×/275× 等压缩率。

**实现**：`repro/meadow/weight_pack.py` 等；真实 OPT-125M SmoothQuant int8
权重在 `build/repro/meadow/opt125-smoothquant/`。

**证据**（实测）：per-layer C=32/128/768 的 `unique_ratio` 全部为 1.0，
`ratio_packet` 分别为 0.938/0.985/0.998；cross-layer C=64/768 也是 1.0，
0.957/0.997；column-layer0 C=64/768 为 1.0，0.970/0.998。小 chunk
（C=8）`fc1_l0` 1.0002、`fc1_l1` 1.00006、`fc2_l0` 1.0076、
`out_proj_l0` 1.0476。精确去重没有产生压缩，packet 开销反而经常让体积变大。

**结论**：核心的“精确 chunk 去重”在真实权重上**不成立**；论文的压缩率必然
依赖未公开的有损/变换步骤。当前只能作为负结果，不能声明复现。

## 4. DATE25

**核心算法**：AWQ g128 权重 + KV8 量化；128-lane FP16 DOT 作为 7B 加速器的
计算核心，配合 MemCtrl/SPU 做端到端 decode。

**实现**：`repro/date25/`（`awq_kv8.py`、`fp16_dot4.cpp`、
`tb_fp16_gemv4.cpp`、`tb_fp16_gemv4_128.cpp`）。

**证据**：`build/repro/date25/awq_kv8.json`（实测）：g128、4.15625
bits/weight、linear packed 185,902,080 B、LLaMA2-7B 投影 3,338.64 MiB；
KV8 K max_abs 0.072596、mean 0.014961、SQNR 40.09 dB、cosine 0.999951；
V max_abs 0.005087、mean 0.001536、SQNR 42.83 dB、cosine 0.999974。
`docs/repro/date25.md` 记录 fp16_dot4 369.09 MHz II=128、gemv4 366.17 MHz
II=32、gemv4_128 352.96 MHz II=4、C 仿真 max_abs=0；但
`build/repro/date25-hls/` 为空，报告已丢失。

**结论**：量化格式和 128-lane DOT 组件复现；MemCtrl、SPU、完整 7B 加速器和
板级都没有。352.96 MHz 目前只是文档记录，不能从现有产物复核。

## 5. Hummingbird

**核心算法**：4 口列对齐 MMU、整数 softmax、128-lane VPU（DOT/AXPY）、
W4 GEMV、Q16.16 的 RMSNorm/RoPE/SiLU/SwiGLU/scale+residual，以及 8 个 KV
head 时分复用的 attention layer。

**实现**：`repro/hummingbird/rtl/` 下全部 SystemVerilog 块 + `run_*.ps1`；
host 模型在 `repro/hummingbird/host/`；36 层数据流和 C++ 调度在
`repro/hummingbird/baremetal/`；C++ 数值路径在 `repro/hummingbird/cpp/`；
PL 控制面在 `repro/hummingbird/rtl/pl/`。

**证据**（实测，脚本可重跑）：MMU 24/24；softmax 256/256；VPU 16 DOT +
8 AXPY、0 mismatch；attention 512/512；M3 layer 8192/8192；M3 qkv
8192/8192；`hb_attention_layer` 300 MHz WNS +0.192 ns、131 DSP、65,309 LUT、
49,369 FF、134 BRAM；`hb_gemv` 300 MHz WNS +1.742 ns、128 DSP、6,250 LUT、
24,765 FF。host 36 层 2 token：203.386 s、top1 2/2、cosine
0.999998/0.983172、INT8 KV 311,427,072 B、峰值 510,484,480 B。
独立 C++17 数值路径 `repro/hummingbird/cpp/`：12.66 s、峰值 RSS 411.3 MiB，
pos0/pos1 top1 与 Python 一致，cosine 0.99999913/0.99950271，`CPP36_PASS`。

**结论**：块级算法复现充分，`layer0` 已有单一 `hb_layer0_top`（早期版本跑到
done、y cosine 1.0；缩减几何 xsim 已通过，INTEGRATED_PASS checked=13056 cos=1.0），
M3e/M3f 的块组合 co-sim 仍然是块级证据；SPU 五块已在 ZU9EG 综合（0 errors），
但 3.333 ns 全部不收敛：rmsnorm -0.214、norm_rope -0.997、silu -1.831、
swiglu -2.330、scale_resid G=32 -4.230 ns；G=96 占 872 BRAM（95.6%），
WNS -4.349 ns。因此只有 attention/GEMV 达到 300 MHz。36 层目前是
Python/numpy 模型 + C++ 数值路径 + PL 控制面（xsim 72 event/864 job/
576 KV/72 IRQ），不是 RTL 数值 token loop，也没有板级。

## 6. Lembda

**核心算法**：只有摘要，声称 prefill 187.9195 tok/s、decode 9.7857 tok/s。
全文在付费墙后，仓库没有代码、权重或可执行模型。

**结论**：不可判定；不做任何“已复现”声明。

## 文档与证据不一致

1. **LlamaF 证据仍依赖 build**：HLS 源和 TB 已复制到 `repro/llamaf/`，但
   checkpoint、C 仿真日志和综合报告只在被忽略的 `build/repro/LlamaF/`；
   `plan.md`/`llamaf.md` 的 SHA、C 仿真计数、150 MHz 综合仍无法只靠 tracked
   仓库复跑。
2. **Qwen2.5 四口综合**：`docs/repro/qwen25.md` 的 394.773 ns / 25.733 ns /
   38.86 MHz 只有文字记录，HLS workspace 已删除，只剩两个 `.exe`。
3. **DATE25 频率**：`docs/repro/date25.md` 的 352.96 MHz/II=4 没有对应报告，
   `build/repro/date25-hls/` 为空。
4. **Hummingbird “layer0”**：文档多处写“整条 layer0”，实际是分立块按 host
   脚本串起来；`hb_attention_layer` 只是 attention 部分。`H36` 在
   `hummingbird-8b-scope.md` 明确标为 Python/numpy，不是部署。
5. **SPU 频率口径**：`hb_rmsnorm`、`hb_norm_rope`、`hb_silu`、`hb_swiglu`、
   `hb_scale_resid` 已综合，但 3.333 ns 均不收敛（WNS -0.214 到 -4.230 ns）。
   后续文档不得把整层写成 300 MHz；300 MHz 只适用于 attention 和 GEMV。
6. **无板结论**：六篇都没有 L3、tok/s、板级带宽或功耗；`plan.md` 的
   4.0578 tok/s 是带宽估算，不是实测。

## 不可判定/缺输入

- Lembda 全文与官方实现。
- MEADOW 缺失的有损/变换步骤（否则无法解释论文压缩率）。
- DATE25 完整 MemCtrl/SPU/7B 加速器源码或足够细节。
- Qwen2.5 四口版本的原始 HLS 工程与报告。
- Hummingbird 论文的完整 8B 加速器实现细节（当前是按论文 + 自定 ABI 重建）。

## 复核命令

```powershell
# Hummingbird 块级回归
powershell -NoProfile -File repro\hummingbird\rtl\run_mem.ps1
powershell -NoProfile -File repro\hummingbird\rtl\run_softmax.ps1
powershell -NoProfile -File repro\hummingbird\rtl\run_vpu.ps1
powershell -NoProfile -File repro\hummingbird\rtl\run_attention.ps1
powershell -NoProfile -File repro\hummingbird\rtl\run_m3_layer.ps1
powershell -NoProfile -File repro\hummingbird\rtl\run_m3_qkv.ps1
# MEADOW 去重统计
uv run --frozen --no-sync --project F:\FPGA\hls4ml python repro\meadow\weight_pack.py --help
```
