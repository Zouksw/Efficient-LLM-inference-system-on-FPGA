# Efficient LLM Inference System on FPGA

**基于 FPGA 的高效大模型推理系统（ZCU102）**

仓库地址：<https://github.com/Zouksw/Efficient-LLM-inference-system-on-FPGA.git>

在 Xilinx ZCU102 评估板（Zynq UltraScale+ MPSoC，XCZU9EG）上构建的边缘大模型推理加速系统：以 roofline 量化分析为牵引，用 PL 侧（FPGA）实现权重流式 INT8/INT4 解码加速，目标将 Qwen3-0.6B 量化模型（Q4_K_M，379MB）的解码速度从 CPU 基线（预期 2–8 tok/s）推向内存带宽 roofline 上限（28–34 tok/s）。仓库涵盖自研 HLS 加速算子、Vivado Block Design 平台底座、PetaLinux 系统镜像与 llama.cpp 交叉编译部署的完整工具链。研究论证见[方案书 v2.0](docs/llm-on-zcu102-proposal.md)。

## 当前状态

| 里程碑 | 内容 | 状态 |
|--------|------|------|
| M0 | 工具链、PetaLinux 系统与 SD 启动镜像 | ✅ 完成（BOOT.BIN + image.ub 就绪，待上板验证） |
| M1 | HLS INT8 GEMV 流式加速算子 | ✅ v4 完成（C 仿真逐位一致；综合 II=1、7.95 GB/s ≈ 端口理论上限 99%；待 cosim/上板） |
| M2 | 自研 decode 引擎（单层 → 28 层全网络） | ⬜ 计划中 |
| M3/M4 | 调优（目标 ≥15 tok/s）、评估与论文 | ⬜ 计划中 |

## 目录结构

```
F:\FPGA\
├── docs\                        # 方案书 v2.0（roofline/工作包/里程碑/风险）
├── hls\gemv\                    # M1 加速算子：INT8 GEMV 源码/测试/配置/实验记录
│   ├── gemv_int8.{hpp,cpp}      #   v4：双 128bit 宽读 + 扁平化段循环（II=1）
│   ├── gemv_tb.cpp              #   LCG 确定性黄金参考测试平台
│   ├── run_hls.py               #   Vitis HLS 2026.1 命令行驱动脚本
│   └── RESULTS.md               #   v1→v4 迭代记录（0.1→7.95 GB/s，79.5×）
├── rtl\                         # Verilog（LED 示例遗留；M1 算子 RTL 由 HLS 导出）
├── sim\                         # SystemVerilog 测试平台
├── constraints\                 # 引脚/时序约束（zcu102_led.xdc）
├── scripts\                     # Vivado/HLS 自动化：环境加载、BD 平台生成、烧写
│   ├── vivado_env.bat           #   一键加载 Vivado 2026.1 + 许可环境
│   ├── create_bd_llm_top.tcl    #   BD 平台底座（纯 PS → bitstream → XSA；M1 挂算子）
│   └── build_bitstream.tcl / program_fpga.tcl 等
├── chipdoctor\                  # 板端部署与控制面工具（regio 寄存器读写、意图路由框架，16/16 单测）
│   ├── deploy\                  #   llama.cpp WSL 交叉编译脚本 + aarch64 静态产物
│   └── models\                  #   Qwen3-0.6B-Q4_K_M.gguf（不入库）
├── bench\                       # WP0 基线测量清单（tok/s、DDR 带宽、功耗）
├── petalinux\ sw\               # PetaLinux 构建与裸机流程说明
├── PROGRESS.md                  # 项目进度看板（实时更新）
└── build\                       # 生成产物（已 gitignore）
```

## 依赖与环境要求

- **硬件**：ZCU102 评估板（XCZU9EG-2FFVB1156；PS：4×Cortex-A53 + 4GB DDR4；PL：2520 DSP48E2、27Mb URAM）
- **FPGA 工具**：Vivado / Vitis / Vitis HLS 2026.1（需含 Zynq UltraScale+ 器件库的完整安装）+ CORE 档许可（XCZU9EG，经环境变量 `XILINXD_LICENSE_FILE` 指定，详见 `scripts\vivado_env.bat`）
- **嵌入式构建**：WSL2 Ubuntu 22.04 + PetaLinux 2026.1（与 gcc-multilib 互斥，安装顺序见 `chipdoctor\docs\stage0-board-bringup.md`）；aarch64 交叉工具链
- **推理框架**：llama.cpp（`chipdoctor\deploy\build_llama_wsl.sh` 静态交叉编译）
- **其他**：Python 3.10+（板端控制面/演示层框架）、Git

## 基本使用示例

```bat
:: 1. 加载 Vivado 环境（含许可变量）
call scripts\vivado_env.bat

:: 2. 生成 BD 硬件平台底座（纯 PS → bitstream → 导出 XSA）
vivado -mode batch -source scripts\create_bd_llm_top.tcl

:: 3. HLS GEMV 算子：C 仿真（黄金参考比对）+ 综合出报告
chcp 65001 & set PYTHONUTF8=1
E:\Vivado\2026.1\Vitis\bin\vitis.bat -s hls\gemv\run_hls.py
```

```bash
# 4. llama.cpp 交叉编译（WSL，产出 aarch64 静态单文件）
cd ~/llm_build/llama.cpp && cmake -B build-arm-static -DCMAKE_TOOLCHAIN_FILE=toolchains/aarch64-linux-gnu.cmake \
    -DBUILD_SHARED_LIBS=OFF -DLLAMA_CURL=OFF && cmake --build build-arm-static -j
```

## 部署说明（上板）

1. **制作启动卡**：将 PetaLinux 构建产物 `BOOT.BIN`（FSBL+bitstream+U-Boot）与 `image.ub`（内核+根文件系统）拷入 SD 卡 FAT 分区（≥1GB）；构建流程见 `petalinux\README.md`；
2. **启动**：ZCU102 拨码开关 SW6 设为 SD 启动模式，串口 115200 登录（默认 root/root）；
3. **运行推理**：板上执行 `./llama-cli -m Qwen3-0.6B-Q4_K_M.gguf -p "你好"` 实测解码速度；
4. **基线测量**：按 `bench\README.md` 四项清单（decode/prefill tok/s、DDR 带宽、功耗）完成 WP0 基线并校准 roofline。

## 文档索引

- [研究方案书 v2.0](docs/llm-on-zcu102-proposal.md) — roofline 论证、四个工作包、里程碑与风险
- [进度看板](PROGRESS.md) — 各里程碑实时状态与证据位置
- [GEMV 实验记录](hls/gemv/RESULTS.md) — v1→v4 迭代（0.10→7.95 GB/s）：宽读、双端口、循环扁平化的瓶颈-对策全过程
- [板端部署与控制面工具](chipdoctor/README.md) — llama.cpp 部署、regio 寄存器读写框架与离线测试
