# On-Device Qwen2.5 复现记录（L1 + L2）

论文：*On-Device Qwen2.5: Efficient LLM Inference with Low-Bit Quantization*,
arXiv:2504.17376v1（SUTD，5 页 preprint，无代码）。

本轮目标是把论文的 `AWQ_MACRO` 权重布局和 `MACRO_MAC` 计算单元做成可执行
的 L1/L2 复现；不声称复现整篇加速器。论文自己的 5.1 tok/s 是协同仿真，
不是板上实测。

## 1. 论文口径

| 项 | 值 |
|---|---|
| 平台 | KV260 / K26 |
| 模型 | Qwen2.5-0.5B：hidden 896，intermediate 4864，24 层，14 heads，2 KV heads，vocab 151936，tied embedding |
| 量化 | AWQ INT4，GS=64，FP16 scale，INT4 zero，非对称 |
| 权重 | 988 MB → 443.81 MB |
| 精度 | WNLI 64.79 → 61.97 |
| 吞吐 | 2.8 → 5.1 tok/s（论文明确写 co-simulation） |
| 资源 | 96,553 LUT / 110,405 FF / 384 DSP；所有 MAC 为 FP32 |
| 访存 | 4×128-bit AXI @200 MHz |

`AWQ_MACRO` 布局：一个 macro 覆盖 8 个输出通道 × GS 个输入；beat 0 是 8 个
FP16 scale（16 B），beat 1 是 8 个 INT4 zero（32 bit）+ 96 bit 零填充（16 B），
随后 GS/4 个 128-bit qweight beat（每 beat 4 个 uint32；每个 uint32 在同一个
输入下标上打包 8 个输出通道的 INT4）。GS=64 时 18 beat = 288 B = 4.5 bit/weight，
零填充开销 4.17%。

## 2. L1：AWQ_MACRO codec

代码：`repro/qwen25/awq_macro.py`（stdlib + numpy，无 torch/transformers）。

- 直接解析 safetensors；支持 AutoAWQ 的
  `qweight=[in,out/8]`、`qzeros=[in/gs,out/8]`、`scales=[in/gs,out]`。
- 支持原样 GS=128 打包，也支持在反量化值上做非对称 RTN 重量化到 GS=64；
  后者不是论文的 AWQ 校准，只用于把公开 g128 checkpoint 转成 g64 做格式/数值
  验证。
- 输出 group-major macro 流：`macro = group*(out/8)+output_block`；每 8 个
  输出通道一个 macro；尾部不足 4 个 block 也安全。
- 合成数据 pack/unpack + GEMV：GS=64、GS=128 各 5 组随机试验全部通过。

真实 tensor 验证（`model.layers.0.self_attn.q_proj`，896×896，GS=64）：

| 指标 | 值 |
|---|---|
| packed 大小 | 451,584 B |
| macro 数 | 1,568 |
| bit/weight | 4.5 |
| max_abs_err | 0.0716064 |
| mean_abs_err | 0.00206158 |

全模型打包完成：`build/repro/qwen25-awq/qwen25_awq_macro_g64.bin` 为
201,277,440 B（168 个 tensor，4.5000 bit/weight），manifest 同目录
`qwen25_awq_macro_g64.bin.json`；`repro/qwen25/verify_pack.py` 校验通过。
导出器只写 macro 流，FP16 embedding（272,269,312 B）只记在 manifest，不追加到
文件；按“macro 流 + embedding”口径总占用 473,546,752 B（451.61 MiB），比论文
443.81 MB 高约 6.7%。论文没有说明 443.81 MB 是否包含 FP16 embedding、是否按
4.5 bit/weight 计，因此不强行让两个数字相等。

## 3. L2：MACRO_MAC GEMV

文件：`repro/qwen25/awq_macro_gemv.h`、`awq_macro_gemv.cpp`、
`tb_awq_macro.cpp`、`hls/awq.cfg`、`hls/run_hls.py`。

结构：

- 4 个 `MACRO_MAC`，每个 8×8 PE + 8 输入加法树；一次外层迭代覆盖 32 个输出
  通道。
- 每 macro 读 4 个 scale word、1 个 zero word + 3 个 pad word、64 个 qweight
  word；`acc += (q-zero)*(x*scale)`，最后走显式 8 输入加法树。
- `acc[4][8][8]`、scale/zero/base/active 全部 partition；lane 循环展开 8，
  `i0` 顺序，复用 4×8×8 = 256 个乘法器。
- 可移植的手写 FP16→FP32，不依赖 Xilinx FPO link。
- 当前接口是 `packed/x/y` 各一个 32-bit `m_axi`，还没有实现论文的 4 个
  128-bit 权重通道；这是下一轮资源/带宽实验要补的。

Vitis HLS 2026.1 C 仿真在 200 MHz 目标下通过（工作区
`repro/qwen25/hls/ws_awq_20261128_124009`）：

| 用例 | max_abs | max_rel |
|---|---|---|
| 1 macro，out=8，in=64 | 0.046875 | 1.59e-6 |
| 3 blocks，out=24，in=128 | 0.03125 | 2.95e-7 |
| q_proj 896×896（1568 macros） | 0.25 | 5.39e-5 |
| MLP gate 4864×896（8512 macros） | 0.375 | 4.79e-5 |

0 个错误输出，`CSIM PASSED`。

### 综合（200 MHz 目标）

Vitis HLS 2026.1 综合完成（工作区
`repro/qwen25/hls/ws_awq_20261128_124043`）：

| 指标 | 结果 |
|---|---|
| 目标时钟 | 5.000 ns |
| 估计时钟 | 3.828 ns（261.25 MHz） |
| BRAM_18K | 4 |
| DSP | 122 |
| FF | 56,381（10%） |
| LUT | 37,397（13%） |
| 流水内层 II | 32 |

顶层 latency/interval 显示 `?`，因为 `num_macros`/`out_features` 是运行时
AXI-Lite 标量，HLS 无法给循环定界；这不是综合失败，但也意味着不能从报告里
直接读出一个固定矩阵的周期数。内层只生成了 8 个 FP32 乘和 8 个加，122 个 DSP
说明四个 MACRO_MAC 单元在资源上被部分复用/时分，而不是四个完全并行实例；这
与论文“4 个 MACRO_MAC 同时吃 4 路 AXI”的目标还有差距。

### 四口 128-bit 版本（awq_macro_gemv4x）

文件：`repro/qwen25/awq_macro_gemv4x.{h,cpp}`、`tb_awq_macro_gemv4x.cpp`、
`hls/awq4x.cfg`、`hls/run_hls4x.py`。

- 四个独立 `ap_uint<128>` 权重端口，每口喂一个 MACRO_MAC；macro 仍是 18 个
  128-bit beat（1 scale、1 zero、16 qweight），端口 p 在 group g 内负责输出块
  `b=4j+p`。
- x 每 group 缓存 64 个 float；4×8×8 PE，`acc += (q-zero)*(x*scale)`；y 跨
  group 累加（g==0 赋值，否则 `+=`）。
- Vitis C 仿真 `blocks=8 / groups=2`：`max_abs=0`、`max_rel=0`、0 bad，
  `CSIM PASSED`（`ws_awq4x_20261128_130826`）。
- 200 MHz 综合初版把 8 输入加法树放在单周期，关键路径 394.773 ns（2.53 MHz）。
  II=8 重跑仍失败：估计 25.733 ns（38.86 MHz），关键路径为两级串行 FP32
  `fadd`（各 12.653 ns）；资源 36 BRAM_18K、273 DSP、55,443 FF、50,250 LUT、
  0 URAM。虽然工具把 loop constraint 标成 satisfied，时钟目标并未满足。
  论文的 4×128-bit/8×8 PE/384 DSP 是全加速器口径，本核只对齐数据通路，
  不能声明复现了 200 MHz 四口 PE。

## 4. 与论文的差距

- 未做 KV cache、softmax、lm_head、完整 decode 循环；论文本身也没交代这些。
- 量化用公开 AWQ g128 checkpoint 重量化到 g64，精度不等价于论文的 AWQ 校准；
  WNLI 数字未复现。
- 单口 32-bit 版本综合 261.25 MHz，但内层 II=32；四口 128-bit 版本 C 仿真逐位
  通过，200 MHz 综合失败（38.86 MHz）。两者都没有同时达到论文的四路
  128-bit、200 MHz、满吞吐 PE。
- 没有做四路 AXI 的实际带宽实验；论文的 5.1 tok/s 是协同仿真，本轮没有板上
  tok/s，也不应拿综合频率外推。
- 论文 Table I 内部有矛盾（见笔记），本轮只把可执行的布局/PE 作为复现对象。

## 5. 复现命令

```powershell
# L1：单 tensor 验证
uv run --python 3.12 --no-project --with numpy python repro/qwen25/awq_macro.py `
  build/repro/qwen25-awq/header.bin --tensor model.layers.0.self_attn.q_proj `
  --gs 64 --out build/repro/qwen25-awq/macro_q0_g64_check.bin

# L1：满模型打包
uv run --python 3.12 --no-project --with numpy python repro/qwen25/awq_macro.py `
  build/repro/qwen25-awq/header.bin --gs 64 `
  --out build/repro/qwen25-awq/qwen25_awq_macro_g64.bin --sha256

# L2：单口 C 仿真 / 综合
$env:AWQ_STEPS='csim'   # 或 'synth'
cmd /c "call E:\Vivado\2026.1\Vitis\settings64.bat >nul 2>&1 && E:\Vivado\2026.1\Vitis\bin\vitis.bat -s F:\FPGA\repro\qwen25\hls\run_hls.py"

# L2：四口 128-bit C 仿真 / 综合
$env:AWQ4X_STEPS='csim'   # 或 'synth'
cmd /c "call E:\Vivado\2026.1\Vitis\settings64.bat >nul 2>&1 && E:\Vivado\2026.1\Vitis\bin\vitis.bat -s F:\FPGA\repro\qwen25\hls\run_hls4x.py"
```
