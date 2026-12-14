# 真实 layer-0 权重：q 投影通过，全层不可行（2026-12-03）

本文件记录 Hummingbird 单层 RTL 在**真实 Qwen3-8B layer-0 权重**上的最后一组
本机实验。结论分两部分：q 投影本身可以逐位对上；把整层按当前共享
`hb_scale_resid` 结构铺到 4096/12288 在 ZU9EG 上不可行，瓶颈是 BRAM，不是时序。

## 1. 真实 q 投影

- 权重：`build/repro/hummingbird/m2/layer0/attn_q.weight.w4.npz`，4096×4096，
  g128，真实 W4。
- 激活：真实 layer-0 RMSNorm 输出 h（m3 向量），Q16.16。
- 数据通路：`hb_gemv`（AXPY，128 lane）+ `hb_scale_resid`（q 阶段参数
  N=4096、G=96，零组 32..95）。
- 结果：INT48 dot 131,072 个，0 mismatch，max_abs 0；Q16.16 y 4,096 个，
  0 mismatch，max_abs 0 LSB。
- 对 host `W4Tensor.linear` 浮点：cosine `0.9999999639755095`，
  max_abs `1.5256e-05`，mean_abs `7.5536e-06`。
- 定点：e_act=27、W=23、E=50；max|scq|=659,968；max|dot|=253,403,136。
- 仿真：1,724,555 cycles，204.918 s（8,415.8 cycles/s，xsim）。
- 标记：`REAL_PROJECTION_PASS checked_dots=131072 checked_y=4096 cos_host=0.999999964`。
- 证据：`build/repro/hummingbird/full_layer/real_layer.json`、`vectors/`、`sim/`。

## 2. 全层不可行

把 `hb_layer0_top` 拉到完整几何时，共享 `hb_scale_resid` 的存储按
`NMAX=12288 × GMAX=96` 展开：

- Vivado 2026.1 综合 `hb_scale_resid`（N=12288、G=96）：
  `RAMB36/FIFO*` 2614 / 912 = **286.62%**；Block RAM Tile 2615 / 912 = 286.73%。
  `synth_design` 完成，利用率有效；timing report 因规模 OOM。
- 仅 q 阶段 N=4096、G=96 已用 872/912 RAMB36 = 95.61%，只剩 40 个 tile。
- 解析：dot+scl 94,371,840 bit（11.25 MiB），是 32.1 Mb BRAM 的 2.81×；
  加 r/y 为 95,158,272 bit（2.83×）；加激活为 101,818,368 bit（3.03×）。
  ZU9EG 没有 UltraRAM。
- 仅 7 个投影阶段的 scale_resid + GEMV 就需 16,646,542 cycles
  （GEMV 1,507,328 beats；scale_resid 7,510,030）。按 xsim 8,415.8 cycles/s
  约 1,978 s（33 min），还没算 RMSNorm/attention/SwiGLU。
- 标记：`REAL_LAYER_BLOCKED full_layer_infeasible: hb_scale_resid N=12288/G=96
  synth 2614 RAMB36 = 286.62% of 912; real-weight q projection passed`。

这是**架构层面的存储账**，不是再改几行 RTL 能解决：要么把 scale/residual
改成按 group 流式累加、不存全量 `dot_mem[N*G]`，要么把大层拆到多块/多板，
要么降低几何。当前 reduced-geometry `hb_layer0_top` 仍然通过
（`INTEGRATED_PASS checked=13056 cos=1.0`），但全宽真实层没有通过，也不能
声称通过。

## 3. 复核命令

```powershell
& 'F:\FPGA\repro\hummingbird\full_layer\run.ps1' -Reuse
# 期望 REAL_PROJECTION_PASS，退出 0

uv run --frozen --no-sync --project F:\FPGA\hls4ml python `
  repro\hummingbird\full_layer\feasibility.py
# 期望 REAL_LAYER_BLOCKED，退出 0
```

边界：L2 仿真/综合；没有 36 层 RTL 数值 token loop，没有真实 DDR/驱动/位流，
没有板级或 tok/s。
