# 论文复现线（独立于 Qwen3-8B 主线）

本线只做 `docs/archive/qwen3-8b/papers/` 下六篇论文的复现，不改 Qwen3-8B 主线、
`hls/gemv_k/` 或 ZCode 留下的未提交改动。构建产物一律放 `build/repro/`（已忽略）。
最终缺口与无板收尾清单见 [`final-audit.md`](final-audit.md)。

## 进度快照（2026-11-29）

| 论文 | 当前证据 | 结论 |
|---|---|---|
| LlamaF | L1 checkpoint SHA 与论文一致；L2 两核 C 仿真通过，150 MHz 综合完成 | 完成 L1/L2，L3 待板卡 |
| On-Device Qwen2.5 | L1 AWQ_MACRO 全模型打包/校验；L2 单口 4×8×8 PE C 仿真/200 MHz 综合；四口 128-bit 版综合失败（38.86 MHz） | L1/L2 完成，四口时序未达标；L3 不做 |
| MEADOW | L1 在 OPT-125M SmoothQuant 真实 int8 权重上扫描 C | 精确 chunk 去重不成立，见 `meadow.md` |
| DATE25 | L1 AWQ g128 + KV8；L2 128-lane FP16 GEMV C 仿真/300 MHz 综合 | 组件级完成，见 `date25.md` |
| Hummingbird | L1 地址模型；L2 RTL 四口 MMU 24/24、softmax 256/256、VPU 16 DOT + 8 AXPY、attention 512/512；M3 真实 W4 layer0 全部 8 KV head 两位置 8192/8192；q/k/v + o_proj + FFN 七个投影接 `hb_gemv`（AXPY，保留 g128），3,014,656 个 group dot 逐位通过，layer cosine 0.99997/0.99903；softmax/attention/8-head layer 300 MHz 综合均达标（WNS +0.192 ns，layer 65,309 LUT/131 DSP）；`hb_gemv` 300 MHz 达标（WNS +1.742 ns，6,250 LUT/128 DSP/24,765 FF）；M3d SPU 四块（RMSNorm/norm+RoPE/SiLU/scale+residual）在真实 layer0 数据上 Q16.16 误差 ≤5/≤3838/2/2 LSB，cos 1.0；M3e 用 RTL SPU 激活重跑整条 layer0，q/k/v GEMV 196,608 dot/case 0 mismatch，attention 8192/8192，o_proj/gate/up/down scale+residual 0 LSB，layer cosine 0.999964/0.999032（未综合、非单一 RTL top）；M3f RTL SwiGLU 4/2 LSB，layer 不变；H36 36 层 INT8-KV Python/numpy 数据流跑通 2 token（203.386 s，top1 2/2），非部署裸机；C++ PS/PL job ABI + scheduler 生成 864 job/72 event，只计划不执行；另有独立 C++17 数值路径（36 层 × 2 token，12.66 s，cosine 0.999999/0.999503，`CPP36_PASS`）；host M2 36 层 2 token（kv_len=2，RTN W4 pos1 cosine 0.556） | L2 功能与时序通过；SPU 五块已在 ZU9EG 综合（0 errors，3.333 ns 下 WNS -0.214 ~ -4.349 ns，未达 300 MHz），M3e/M3f 已有单一 hb_layer0_top，但缩减几何 xsim 通过（checked=13056 cos=1.0）；H36 是 Python/numpy 36 层数据流模型，不是部署 RTL/裸机；host M2 精度未对齐；见 `hummingbird.md`、`hummingbird-8b-scope.md` |
| Lembda | 仅摘要，付费墙 | 阻塞，见 `lembda.md`，不做论文级声明 |

每篇的复现记录在 `docs/repro/<paper>.md`；本文件只保留评级、验收口径和全局状态。
ZCU102 上 10 tok/s 的板卡 roofline、模型选型与论文优化点映射见
[`zcu102-10tps.md`](zcu102-10tps.md)（估算，非板级实测）。

## 0. 复现口径

“完整复现”按证据级别拆开，避免把仿真写成上板：

| 级别 | 含义 | 可接受的证据 |
|---|---|---|
| L0 | 读懂论文/公式/格式，核对数字 | 笔记、公式推导、格式检查 |
| L1 | 主机可执行 | 量化/打包 codec、参考模型、逐位或容差对拍 |
| L2 | HLS 可执行 | C 仿真、综合报告、可选 C/RTL 协同仿真 |
| L3 | 板上端到端 | xclbin/BOOT.BIN、串口日志、tok/s、功耗/带宽 |

当前板卡 `root@192.168.137.50:22` 超时；Vitis 2026.1 已装，但未确认 2022.2
平台/XRT。因此本轮先交付 L1/L2；L3 只在板卡恢复后做，且单独标注。

## 1. 难度评级（易 → 难）

| 顺序 | 论文 | 代码/平台 | 主要难点 | 本轮目标 | 难度 |
|---|---|---|---|---|---|
| 1 | LlamaF | MIT 代码；ZCU102，与手头同板 | 需要 Vitis 2022.2 平台/XRT 才能上板；HLS 核本身可独立仿真 | L2：两个 GQMV 核 C 仿真 + 150 MHz 综合；L1：W8A8 checkpoint 校验 | ★☆☆☆☆ |
| 2 | On-Device Qwen2.5 | 无代码；KV260 | 无代码；论文自己只给协同仿真；KV cache/lm_head 未交代 | L1：AWQ_MACRO 打包/解包；L2：8×8 PE 的 GEMV | ★★☆☆☆ |
| 3 | MEADOW | 无代码；ZCU102 | 无代码；chunk 长度 C 等关键参数缺失；完整 84+12 PE 数据流工作量大 | L1：无损 weight packing codec（在真实权重上量压缩比）；L2：packed W8A8 GEMV | ★★★☆☆ |
| 4 | DATE25 | 无代码；KV260 | 全 SpinalHDL + 裸机；7B 模型；lm_head/精度细节缺失 | L1：AWQ g128 + KV8 格式；L2：128 MAC FP16 DOT 单元 | ★★★★☆ |
| 5 | Hummingbird | 无代码；KV260/ZCU104/U250 | 全 RTL；8B 模型；group size/scale/精度缺失 | L1：四口列对齐地址规划；L2：GQA K/V 缓冲复用 + 四口访存仿真 | ★★★★★ |
| 6 | Lembda | 仅摘要；Springer 付费墙 | 无全文、无代码，无法核对任何公式 | 只做“概念复现”，不声明论文级复现 | 阻塞 |

说明：4/5 的“完整加速器”是数月级 RTL 工作，且没有代码可对拍；本轮不把
“复现某个优化点”说成“复现整篇”。第 6 篇没有全文，不能假装复现。

## 2. 逐篇验收标准

### LlamaF（先做）
- L1：`scripts/verify_bin.py` 校验 W8A8 checkpoint 的 header/layout/大小；若下载
  原模型，记录 sha256 与导出命令。
- L2：`matmul1`、`matmul2` 各写一个 C 测试平台，覆盖 `d=1/7/64/全尺寸`，与
  C 黄金模型按论文的“组内 int32 累加 → 乘组 scale → 块末浮点累加”对拍；通过
  标志 `CSIM PASSED`。再跑 150 MHz 综合，记录 LUT/FF/DSP/BRAM 与 WNS。
- L3（待板）：xclbin + XRT + TinyLlama，记录 tok/s；论文值 1.328–1.478 tok/s
  只作为对照，不预设能复现。

### On-Device Qwen2.5
- L1：实现 `AWQ_MACRO` 的 128-bit beat 布局（GS=64：8 个 INT4 权重 + 8 个
  FP16 scale + 8 个 INT4 zero，96-bit padding），在合成矩阵上验证解包。
- L2：8×8 PE、8 输入加法树、`p_sum=(q−zero)×(act×scale)` 的 HLS C 仿真；
  与去量化参考对拍。论文的 5.1 tok/s 是协同仿真，不作为板上目标。

### MEADOW
- L1：按论文描述实现 chunk 去重 + packet ID + 频率重排；在 OPT-125M/1.3B 的
  真实权重上量压缩比，复算论文的 2.63×/1.72×/1.29×/1.22× 口径；明确 C 的取值
  假设并做敏感性分析。
- L2：packed W8A8 GEMV 的 HLS C 仿真；TPHS 只在低带宽场景有意义，ZCU102 的
  ~17 GB/s 下不作为首版目标。

### DATE25
- L1：复现 AWQ g128 的 16-bit scale + 4-bit zero 交错布局、KV8 量化/反量化，
  在合成数据上对拍。
- L2：128 个 FP16 MAC 的 DOT 单元 HLS C 仿真 + 综合；完整 MemCtrl/SPU/裸机
  不排进本轮。

### Hummingbird
- L1：四口列对齐地址规划器（同一 row/bank、列对齐基址、BTT 8–16 KiB），用
  合成地址序列验证四口不跨行。
- L2：GQA 的 K/V 缓冲时分复用（16 URAM + 2 softmax URAM）与四口读数据流
  C 仿真；已补 layer0 的 q/k/v + attention + o_proj/FFN RTL 原型（3,014,656
  个 group dot 与 attention 8192/8192 均逐位通过），并补了 SPU 四块
  （RMSNorm/norm+RoPE/SiLU/scale+residual）、M3e 全 RTL SPU 激活的
  layer0 端到端和 M3f RTL SwiGLU；H36 另有 Python/numpy 的 36 层
  INT8-KV 数据流模型（2 token，top1 2/2），另有 C++ 36 层数值路径
  （`CPP36_PASS`，pos0/pos1 cosine 0.999999/0.999503），都不是部署 RTL/裸机。
  SPU 五块已在 ZU9EG 综合（0 errors），但 3.333 ns 均不收敛：
  rmsnorm -0.214、norm_rope -0.997、silu -1.831、swiglu -2.330、
  scale_resid G=32 -4.230 ns；G=96 占 872 BRAM（95.6%），WNS -4.349 ns。
  300 MHz 只适用于 attention/GEMV。PL 控制面已在 xsim 跑通 72 event/864 job/
  576 KV/72 IRQ，但 36 层 RTL 数值集成、真实 DDR/驱动和板级 DMA 仍未做。

### Lembda
- 只记录可核实的信息（KV260、Qwen2.5-0.5B、W4A8、摘要数字）；不实现“注意力
  稀疏/多项式拟合”并冒充论文复现。需要全文或作者代码后才能升级。

## 3. 执行顺序与状态

1. [x] 读完六篇笔记，建立本表。
2. [x] 克隆 LlamaF 到 `build/repro/LlamaF`（HEAD `88ffdf1`）。
3. [x] LlamaF HLS 测试平台 + 两个 GEMV 核 C 仿真；checkpoint SHA 与论文一致。
4. [x] LlamaF 150 MHz 综合，记录资源/时序（见 `llamaf.md`）。
5. [x] 使用 LlamaF 官方 W8A8 checkpoint 校验，未另下 TinyLlama。
6. [x] 第 2–5 篇推进到 L1/L2（MEADOW 记录负结果，DATE25/Hummingbird 组件级）；
   第 6 篇 Lembda 仍因付费墙阻塞。
7. [x] 8B Q2_K 上板准备：资产校验、内存账、`scripts/board_qwen3_8b.sh`；
   板卡仍不可达，见 `board-8b-deploy.md`，无 L3。

## 4. 当前环境事实

- 板卡 SSH 超时；不能做 L3。
- `E:\Vivado\2026.1\Vitis\bin` 有 `v++`、`vitis`；HLS 可用 Vitis Python API
  （`vitis.bat -s`）建 component，仓库 `hls/gemv_k/run_hls.py` 已验证这条路径。
- 未发现 `xilinx_zcu102_base_202220_1` 平台；LlamaF 的 `build_hw.sh` 需要
  Vitis 2022.2 + PetaLinux sysroot + XRT，本轮不假设可用。
- 磁盘：F: 29.7 GB、E: 65.6 GB、C: 50.2 GB 可用；LlamaF FP32 模型约 4.4 GB，
  W8A8 checkpoint 约 1.1 GB。
- 论文笔记中的数字均来自 ZCode 笔记，未在本轮逐条复核原文；本文件只把它们
  当作待验证的论文口径。
