# 复现收尾审计（2026-11-29）

本文件只记录**已取得的证据**和**仍然缺什么**。证据级别沿用
`plan.md`：L0 只读、L1 主机可执行、L2 HLS/RTL 仿真或综合、L3 上板端到端。
当前没有任何 L3 数据，也没有 tok/s 或板级带宽结论。

## 1. 六篇论文的状态

| 论文 | 当前级别 | 已有证据 | 主要缺口 |
|---|---|---|---|
| LlamaF | L1/L2 | checkpoint SHA 精确匹配；两个 GEMV 核 C 仿真通过，150 MHz 综合完成 | L3 需要 Vitis 2022.2 / XRT `xilinx_zcu102_base_202220_1`，当前 2026.1 环境没有；没有板上 tok/s |
| On-Device Qwen2.5 | L1/L2 | AWQ_MACRO 全模型 168 tensor 打包/校验；单口 4×8×8 PE C 仿真/200 MHz | 四口 128-bit 版 C 仿真正确但综合只有 38.86 MHz；没有完整 KV/lm_head/板级 |
| MEADOW | L1 | OPT-125M SmoothQuant int8 上实现 chunk 去重并扫描 C | 论文的 152×/275×/12×/154× 没有复现；精确 chunk 去重在真实权重上不成立，怀疑缺少有损/变换步骤 |
| DATE25 | L1/L2 | AWQ g128 + KV8 分析；128-lane FP16 DOT C 仿真/300 MHz 综合 | 完整 MemCtrl/SPU/裸机 7B 加速器没有实现；只有组件级 |
| Hummingbird | L1/L2 | 四口 MMU 24/24；softmax 256/256；VPU 16 DOT+8 AXPY；attention 512/512；layer0 全部 8 KV head 8192/8192；q/k/v+o_proj+FFN 3,014,656 dot 逐位通过；SPU 五块 + RTL SwiGLU 真实数据对拍；softmax/attention/8-head layer/GEMV 300 MHz 综合达标；SPU 五块 ZU9EG 综合 0 errors 但 3.333 ns 全部负 slack（Fmax 132–282 MHz）；PL 控制面 72 event/864 job/576 KV/72 IRQ xsim PASS；C++ 36 层数值路径 `CPP36_PASS`；单层集成 top `hb_layer0_top` 已构建，并在缩减几何 xsim 通过，INTEGRATED_PASS checked=13056 cos=1.0 | 集成 top 在缩减几何（H=128/QH=4/KVH=2/I=256/CTX=2）xsim 通过（INTEGRATED_PASS checked=13056 cos=1.0，15 stage×2、4608 dot 全对），但未做 4096/12288 真实权重，也未综合；没有真实 DDR/驱动/bitstream；没有 36 层 RTL 数值仿真；没有板级 |
| Lembda | L0 | 只有摘要和公开信息 | 全文付费墙；没有代码/权重/细节，不做论文级声明 |

## 2. Hummingbird 已完成的非板级收尾

### 2.1 36 层 host 数据流模型

`build/repro/hummingbird/baremetal/full36.json`：

- 36 层 × 2 token，`kv_len=2`，72 个 layer event。
- `seconds=203.386`（Python/numpy，不是板上时间）。
- INT8 KV 容量 `311,427,072 B`（36×8×4096×128×2 + scales，约 288 MiB）。
- 每 token 权重 `3,581,411,328 B`（3.335 GiB）；峰值驻留
  `510,484,480 B`（0.475 GiB），`fits_4gib=true`。
- 对 W4 参考 logits：pos0 top1/top5=1/5，cosine 0.999998，
  max_abs 0.030876；pos1 top1/top5=1/5，cosine 0.983172，
  max_abs 2.711906。
- 带宽估算 4.0578 tok/s（17.06 GB/s）只是估算，不是实测。

### 2.2 PS/PL 调度骨架

`repro/hummingbird/baremetal/pl_abi.h` + `scheduler.cpp`：

- g++ 15.2.0，`-std=c++17 -O2 -Wall -Wextra` 编译通过。
- 生成 36 层 × 2 token、72 个 layer event、864 个 job。
- 预算：3.335 GiB/token、288 MiB KV、0.475 GiB 峰值、4 GiB 内。
- **边界**：只生成 PS→PL job 计划；数值执行由 2.4 的 C++ 路径负责。

### 2.3 PL 控制面（xsim）

`repro/hummingbird/rtl/pl/`：`hb_pl_pkg.sv`、`hb_dma_reader.sv`、
`hb_irq_ctrl.sv`、`hb_token_loop.sv`、`hb_pl_top.sv` 与四个 testbench。

- 72 个 layer event、864 个 job、576 条 KV append、72 个完成中断。
- 两缓冲 DMA 有 overlap；KV 地址在 ctx=4096 下无别名；DDR map 总计
  3,893,100,544 B，小于 2^32。
- xsim：`TB_DMA_PASS checks=58`、`TB_IRQ_PASS events=72 job_pulses=864`、
  `TB_TOKEN_LOOP_PASS events=72 jobs=864 kv=576`、
  `TB_PL_TOP_PASS events=72 jobs=864 kv=576 irq=72`；`pl_report.json`
  的 `pl_pass=true`。
- `synth_design` 0 errors，但没有布局布线后的时序/资源结论。
- **边界**：只有控制面；`compute_done` 由 TB 驱动，没有真实 DDR/驱动/板卡。

### 2.4 C++ 数值执行路径

`repro/hummingbird/cpp/`：`export_model.py`、`hb_cpp.cpp`、`run.ps1`、
`README.md`；数据在 `build/repro/hummingbird/cpp/data/`（3.64 GiB、43 个文件）。

- g++ 15.2.0，`-std=c++17 -O3 -march=native -Wall -Wextra -lpsapi`，exit 0。
- 36 层 × 2 token，ctx 8，32 线程；12.66 s，峰值 RSS 411.3 MiB；独立复跑
  9.42 s，top1/cosine 一致。
- pos0 top1 33975 与 Python 参考一致，cosine 0.99999913，max_abs 0.01738；
  pos1 top1 198 一致，cosine 0.99950271，max_abs 0.54678；`CPP36_PASS`。
- 边界：主机 C++，不是板级/RTL；ctx>8 和跨平台 RSS 未验证。

### 2.5 回归

本轮重新跑过：

```text
test_host.py        5 tests OK
test_real_layer.py  4 tests OK
run_mem.ps1         REF_ADDR: OK 24 cases match
run_softmax.ps1     SOFTMAX_PASS checked=256
run_vpu.ps1         VPU_PASS ... mismatches=0
run_attention.ps1   ATTN_PASS checked=512
run_m3_layer.ps1    M3_LAYER_PASS checked=8192
run_m3_qkv.ps1      M3_LAYER_PASS checked=8192
```

`py_compile` 覆盖 `repro/hummingbird/host/*.py` 与
`repro/hummingbird/baremetal/*.py`，退出 0。最终断言
`FINAL_CHECK_OK`（events 72、jobs 864、cosine 0.999998/0.983172）。

## 3. 仍缺的板级无关工作（按优先级）

1. **SPU 时序收敛**：`hb_rmsnorm`、`hb_norm_rope`、`hb_silu`、`hb_swiglu`、
   `hb_scale_resid` 已在 ZU9EG 综合（0 errors），但 3.333 ns 全部不收敛：
   WNS -0.214 / -0.997 / -1.831 / -2.330 / -4.230 ns；G=96 为 -4.349 ns
   且占 872 BRAM（95.6%）。只有 attention/GEMV 达到 300 MHz。
2. **单层集成 top 验收**：`hb_layer0_top` 已把
   q/k/v → attention → o_proj → FFN 串成一个 RTL top；早期版本两位置跑到
   done、y cosine 1.0，但 stage 实时捕获不全。最新版本在 o_proj 残差写
   `r_mem` 处读到 X（job 6，`xb0` 有效但 `rmem_before=x`），未通过；
   下一步定位 residual mux/写时序，再重跑全 stage 捕获。
3. **真实 DDR/驱动/bitstream**：控制面已在 xsim 验证，但还需要接
   `hb_ddr_model` 之外的 AXI 互连、地址映射、Linux 驱动和 PL bitstream；
   板上 DMA 完成中断仍未验证。
4. **36 层 RTL 数值仿真**：4096 ctx 下 36 层 RTL 仿真不现实；需要缩减
   ctx/层数或做 RTL/host 协同仿真。
5. **跨论文缺口**：DATE25 完整加速器、MEADOW 有损步骤、Lembda 全文。

## 4. 需要板卡才能完成的工作

- 板卡 `root@192.168.137.50` 当前不可达；没有串口/SSH 证据。
- 8B Q2_K 的上板资产、内存账和 `scripts/board_qwen3_8b.sh` 已准备，
  见 `board-8b-deploy.md`；但没有板级 L3/tok/s。
- Hummingbird 的 L3：PL bitstream、DMA 驱动、SD 权重流、板上 2 token
  生成、tok/s、带宽利用率、功耗。
- LlamaF 的 L3：需要 Vitis 2022.2/XRT ZCU102 平台，当前 2026.1 环境
  不具备。
- Qwen2.5/MEADOW/DATE25 的板级对比都不应在本轮声明。

## 5. 不能声明的结论

- 不能说“36 层 RTL token loop 已完成”：已有 Python/C++ 数值模型和
  PL 控制面，但没有 36 层 RTL 数值集成。
- 不能说“单层/模型 RTL 已完成”：SPU/SwiGLU/GEMV/attention 是分立块。
- 不能说“达到论文 4.8 tok/s / 94% BW”：没有板级测量。
- 不能说“GPTQ 精度已复现”：当前是 RTN W4 g128。
- 不能说“Lembda 已复现”：只有摘要。

## 6. 复核命令

```powershell
# 36 层模型
uv run --frozen --no-sync --project F:\FPGA\hls4ml python repro\hummingbird\baremetal\run_decode.py --layers 36 --ctx 8 --tokens 151643,151644 --out build\repro\hummingbird\baremetal\full36.json
# C++ 调度骨架
g++ -std=c++17 -O2 -Wall -Wextra -I repro\hummingbird\baremetal repro\hummingbird\baremetal\scheduler.cpp -o build\repro\hummingbird\baremetal\scheduler.exe
build\repro\hummingbird\baremetal\scheduler.exe
# RTL/host 回归
powershell -NoProfile -File repro\hummingbird\rtl\run_m3_layer.ps1
powershell -NoProfile -File repro\hummingbird\rtl\run_m3_qkv.ps1
```
