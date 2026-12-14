# LlamaF HLS 核（从 build 回收）

这两个核原先只存在于被 `.gitignore` 忽略的 `build/repro/LlamaF/hls/`；2026-12-03
把源文件复制到这里，避免 `build/` 清理后证据完全不可重建。复制未改内容。

- `matmul1.cpp`：GS=256、NGROUPS=8，对应 dim=2048 的 GEMV。
- `matmul2.cpp`：GS=256、NGROUPS=22，对应 hidden=5632 的 GEMV。
- `tb_matmul1.cpp`、`tb_matmul2.cpp`：覆盖 d=1/7/64/2048（matmul1 另含 32003）。
- `run_hls.py`、`*.cfg`：Vitis HLS 2026.1 工程脚本。

已记录的证据（原始报告仍在 `build/repro/LlamaF/hls/ws_*`）：

- checkpoint：dim=2048、hidden=5632、22 层、32 heads、4 KV heads、vocab 32003、
  group_size=256；SHA256 `a8df6c39606932456c566e67ef75a0622a9187d83dfcbbad5394bdd31194c111`。
- C 仿真：matmul1 256,024 checks、matmul2 45,056 checks，逐位一致。
- 150 MHz 综合：matmul1 估计 205.47 MHz，matmul2 183.22 MHz；单核资源约
  36K LUT 量级。论文 Table III 是整设计，不能逐项等同。

重建方式（需要 Vitis HLS 2026.1 与原始权重）：

```powershell
cd repro\llamaf
E:\Vivado\2026.1\Vitis\bin\vitis.bat -s run_hls.py
```

边界：只有两个独立 GEMV 核；没有整设计、SQuAD 精度实验、板级 L3 或 tok/s。
