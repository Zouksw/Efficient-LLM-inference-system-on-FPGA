# ggml-fpga —— llama.cpp 的 FPGA 后端

给 llama.cpp 挂一个「加速器后端」：decode 阶段里权重是 K-quant（Q2_K/Q3_K/Q4_K/Q6_K）、激活只有一行的
`MUL_MAT` 交给 PL 里的 v5 GEMV 核；其余算子（注意力、采样等）照旧留在 CPU。条件不满足会自动落回 CPU。

## 文件

| 文件 | 作用 |
|---|---|
| `ggml-fpga.cpp` | 后端本体：设备注册、`supports_op`（抢哪些算子）、执行计数、逐算子计时 |
| `fpga_engine.h` | 执行路径接口（一次 GEMV 的描述） |
| `fpga_emulate.cpp` | 仿真模式：进程内调用 v5 核的可移植 C 模型（hls/gemv_k/gemv_k.cpp），不碰硬件 |
| `fpga_board.cpp` | 板上路径：按 `hls/gemv_k/gemv_k_abi.h` 的寄存器 ABI 经 /dev/mem 下发描述符、读回结果 |
| `0001-ggml-fpga-backend.patch` | 打在 llama.cpp f5027fb 源码拷贝上的构建胶水（CMake 开关 + 后端注册） |
| `make_glue_patch.py` | 生成/维护上面补丁的脚本 |
| `CMakeLists.txt` | 后端库的构建定义（由补丁从 ggml/src 引用） |
| `check_emulation.sh` / `qg3_eval.py` | 仿真模式验收（方案 S5）：对拍、等价性、执行计数 |
| `build_cross.sh` / `check_cross.sh` | 交叉构建带后端的 aarch64 二进制并验收（方案 S10） |
| `prompts.txt` | 等价性验收用的 10 条固定 prompt |

## 状态

- 仿真模式可构建、可跑（主机）；aarch64 静态交叉版可构建（`build/qwen3-8b/aarch64/bin/`）。
- 板上路径 `fpga_board.cpp` **还没在真板上跑过**（板卡此前网络不通）；上板第一件事是按方案 S15 做单算子对拍。
- 设计细节（算子归属、数据通路、控制面出口）在 `docs/archive/qwen3-8b/deployment-plan.md` §3–§4。

## 构建与验收（概要）

```bash
bash chipdoctor/ggml-fpga/check_emulation.sh            # 主机仿真模式全套检查
bash chipdoctor/ggml-fpga/check_cross.sh                # aarch64 交叉构建 + 验收
```

两者都会在工作区的 `build/qwen3-8b/` 下重新克隆源码、构建产物；第一次跑需要网络与模型（见脚本头部注释）。
