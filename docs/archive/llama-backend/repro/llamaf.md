# LlamaF 复现记录（L1 + L2）

论文：LlamaF: An Efficient Llama2 Architecture on FPGA for a Single Edge Device,
arXiv:2409.11424v1。代码：<https://github.com/hanxu12/LlamaF>，HEAD
`88ffdf11b412c352d87b4469f7ce40817bf32926`（MIT）。

本轮只做 L1/L2，不上板。板卡 `root@192.168.137.50:22` 当前超时；也未确认
Vitis 2022.2 / XRT / `xilinx_zcu102_base_202220_1` 平台。所有命令在
`build/repro/LlamaF/` 下执行，构建产物不进入仓库源码。

## 1. L1：W8A8 checkpoint

- 源模型：`TinyLlama/TinyLlama-1.1B-Chat-v0.2`，revision
  `c907b2fa3103c3646ca02870ee4b91ce4e260c31`。
- 下载：直连 `huggingface.co` 超时；用 `hf-mirror.com` 取得
  `model.safetensors`，4,400,265,688 B，F32，201 个 tensor。
- 导出：`export/export_np.py`（stdlib + numpy，不依赖 torch/transformers）按
  `export.py::version2_export` 的格式写 llama2.c v2 checkpoint，并做 HF→
  llama2.c 的 q/k 头重排。
- 关键格式：256 B header；norms（22 个 attention_norm、22 个 ffn_norm、
  1 个 final norm）按 FP32 写；量化 tensor 顺序为 embed、22×q、22×k、22×v、
  22×o、22×w1、22×w2、22×w3、lm_head；每个 tensor 是“全部 int8 + 全部
  FP32 scales”，GS=256。
- 输出：1,117,524,416 B，与论文 checkpoint 完全一致。
- `scripts/verify_bin.py --sha256`：

```text
header: dim=2048 hidden=5632 n_layers=22 n_heads=32 n_kv_heads=4
        vocab_size=32003 group_size=256 seq_len=2048 shared_classifier=0
sha256: a8df6c39606932456c566e67ef75a0622a9187d83dfcbbad5394bdd31194c111
        (identical to the paper checkpoint)
OK
```

这是本轮最强的 L1 证据：文件大小、header、tensor 顺序、每个 256 组量化结果
都与论文 checkpoint 逐字节一致。

## 2. L2：两个 GQMV 核

### C 仿真

`hls/tb_matmul1.cpp`、`hls/tb_matmul2.cpp` 覆盖 `d=1/7/64/2048`，matmul1
另测全尺寸 `d=32003`；边界包含 `-128/127`。主机 g++ 和 Vitis HLS C 仿真均
`CSIM PASSED`，`max_abs=0`、`max_rel=0`：

| 核 | 覆盖 | max stream depth | 结果 |
|---|---|---|---|
| matmul1 | d=1、7、64、2048、32003 | 256,024 | 逐位一致 |
| matmul2 | d=1、7、64、2048 | 45,056 | 逐位一致 |

Vitis 工作区：`hls/ws_matmul1_20261128_122552`、`hls/ws_matmul2_20261128_123031`。

### 综合（150 MHz 目标）

两个核均已完成 150 MHz 目标综合：

| 指标 | matmul1 | matmul2 | 论文 Table III（整设计） |
|---|---|---|---|
| 目标/估计时钟 | 6.667 / 4.867 ns（205.47 MHz） | 6.667 / 5.458 ns（183.22 MHz） | 205 MHz（HLS 估计） |
| LUT | 33,608 | 34,516 | 59.72%（约 163,681） |
| FF | 25,399 | 26,269 | 31.31%（约 171,629） |
| BRAM_18K | 530 | 517 | 24.45%（约 223 个 36K） |
| DSP | 264 | 264 | 20.95%（约 528） |
| latency | 512,059 cycles / 3.414 ms（d=32003） | 247,821 cycles / 1.652 ms（d=2048） | — |

单核 264 DSP 约为论文双核 528 的一半；530/517 个 BRAM_18K 折合 265/259 个
36K，也与论文 223 个同量级。资源口径能对上，但因本轮只综合两个独立核、论文是
整设计，不能逐项相等。matmul2 的估计时钟 183.22 MHz 仍高于 150 MHz 目标，
时序余量为正。

瓶颈：matmul1 `read_w` II=2，`32003×8×2 = 512,048` cycles；`acc2` 因
`psum_stream` FIFO 冲突 II=8。matmul2 `read_w` 约 247,821 cycles，`acc2`
因 22 路 FIFO 读冲突 II=22，但总延迟仍由读写流水主导。报告：
`hls/ws_matmul1_20261128_122552/matmul1/matmul1/hls/syn/report/matmul1_csynth.rpt`、
`hls/ws_matmul2_20261128_123739/matmul2/matmul2/hls/syn/report/matmul2_csynth.rpt`。

## 3. 与论文的差距

- 未生成 xclbin，未跑 XRT host，未在 ZCU102 上测 tok/s。论文的
  1.328–1.478 tok/s 不能当作本轮结果。
- 论文 Table III 是整设计（两个核 + 平台），本轮是单核 HLS 综合；资源只能
  按量级对照。
- 未复现论文的 SQuAD/精度实验；只验证了 checkpoint 和核的数值正确性。
- 论文 205 MHz 是 HLS 估计，实际 xclbin 在平台默认 150 MHz 运行；本轮综合
  估计 205.47 MHz，与论文估计一致，但不等于板上频率。

## 4. 复现命令

```powershell
# L1 导出（在 build/repro/LlamaF/export）
uv run --with numpy --python 3.12 python export_np.py `
  ..\models\TinyLlama-1.1B-Chat-v0.2 `
  ..\models\tinyllama-1.1b-chat-v0.2-w8a8-gs256.bin

# L1 校验（在仓库根）
uv run --frozen --no-sync --project F:\FPGA\hls4ml python `
  F:\FPGA\build\repro\LlamaF\scripts\verify_bin.py `
  F:\FPGA\build\repro\LlamaF\models\tinyllama-1.1b-chat-v0.2-w8a8-gs256.bin --sha256

# L2 C 仿真 / 综合（PowerShell 环境变量）
$env:LLAMAF_KERNEL='matmul1'; $env:LLAMAF_STEPS='csim'
cmd /c "call E:\Vivado\2026.1\Vitis\settings64.bat >nul 2>&1 && E:\Vivado\2026.1\Vitis\bin\vitis.bat -s F:\FPGA\build\repro\LlamaF\hls\run_hls.py"
```
