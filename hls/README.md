# hls —— 自研 HLS 算子

| 目录 | 内容 | 状态 |
|---|---|---|
| `gemv/` | M1：INT8 GEMV v4（固定 1024×1024，双 128bit 读 + 段循环扁平化）。源码、LCG 测试平台、`run_hls.py`、综合报告、迭代记录 `RESULTS.md` | 综合口径 32,877 cycles @250 MHz = 7.95 GB/s（双口理论上限 99.4%）；协同仿真/上板未做 |
| `gemv_k/` | v5：Qwen3-8B 用的 K-quant GEMV（Q2_K/Q3_K/Q4_K/Q6_K，可变 K，4 个权重读口 + 结果环）。可移植 C 黄金模型、HLS 实现、主机逐位对拍、C 仿真测试平台、寄存器 ABI | 主机对拍可跑；HLS C 仿真/综合/协同仿真与上板未做 |

v5 的寄存器 ABI 见 `gemv_k/gemv_k_abi.h`；后端怎么用它见 `chipdoctor/ggml-fpga/README.md`；
设计出处见 `docs/archive/qwen3-8b/deployment-plan.md` §3.4、§4.1。
