# M1 GEMV 算子 v1 结果（2026-10-05）

## 状态

- ✅ C 仿真：1024×1024 INT8 GEMV 与黄金参考**逐位一致**（确定性 LCG 数据）
- ✅ C 综合：目标器件 `xczu9eg-ffvb1156-2-e`，报告见 `reports/csynth_v1.rpt`
- ⚠️ 性能未达标（见下），进入 v2 优化迭代

## v1 关键指标

| 指标 | 值 | 说明 |
|------|-----|------|
| 总延迟 | 1,049,636 cycles @ 10ns ≈ **10.5 ms** | 1024×1024 一次 GEMV |
| ROW_COL 循环 II | **8（受限）** | UNROLL=8 被完全吃掉：8 拍读 8 字节 → 有效 1 MAC/cycle |
| 等效权重带宽 | ~0.1 GB/s @100MHz | **距目标 8 GB/s 差 80×** |
| DSP | 4（~0%） | 乘法主要落 LUT |
| LUT/FF | 5020 (1%) / 3259 | 资源极省 |
| 时钟裕量 | slack 7.3ns @10ns | 可提频 |
| M_AXI | gmem0 已自动扩宽 8→32bit，burst 1024 | 扩宽生效但不充分 |

## 诊断：为什么 II=8

`UNROLL_L` 里 8 次逐字节 `W[o*N_IN+i+u]` 加载没有被 HLS 合并成一次 64 位宽读，
每拍只能发 1 个（32 位通道）→ 8 次访问需 8 拍 → II=8，8 路并行乘法器喂不满。

## v2 优化计划（预期 II=1）

1. **显式宽读**：把 W 按 `ap_uint<64>` 视图读取（一次拿 8×int8），手工解包；
   预期 II=1 → 8 MAC/cycle，@250MHz ≈ 2 GB/s 权重带宽；
2. UNROLL 提到 16（128 位读）→ ~4 GB/s；
3. `clock=4ns`（裕量允许）；
4. 达到 ≥8 GB/s 后接入逐层数据流（M2）。

## 复现

```
cmd> chcp 65001 & set PYTHONUTF8=1
cmd> E:\Vivado\2026.1\Vitis\bin\vitis.bat -s F:\FPGA\hls\gemv\run_hls.py
（工作区为时间戳目录，勿复用；许可变量需已设置）
```
