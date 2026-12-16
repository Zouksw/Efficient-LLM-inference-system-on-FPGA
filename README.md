# 基于 FPGA 的高效大模型推理系统（ZCU102）

**代码仓库**：<https://github.com/Zouksw/Efficient-LLM-inference-system-on-FPGA>

## 项目名称与简介

本项目在 Xilinx **ZCU102**（Zynq UltraScale+ XCZU9EG：4×Cortex-A53 + 4 GiB PS DDR4 +
512 MiB PL DDR4）上部署 **LLaMA2-7B AWQ 4-bit** 大模型推理系统。系统采用 **EdgeLLM
裸机整网数据流** 架构：

- **PS 侧（4×A53，裸机、无 Linux）**：负责 SD 卡 FATFS 加载、tokenizer、AXI-Lite
  寄存器控制、UART 串口输出与分项计时；
- **PL 侧（单核 `DataPath_xN`）**：完成 AWQ 权重解包与反量化、QKV/FFN 矩阵乘、
  head-wise 注意力、RoPE、RMSNorm、Softmax、KV8 量化/反量化、KV cache 管理与
  硬件贪心采样；
- **工程修复**：完成 ZCU102 适配，定位并修复复位极性/AND 合并错误、
  `AxiDatamover128b40` 32 位地址截断（改为 40 位）以及 64 深 `tokenIndex` 无背压
  队列导致的 >64 prefill token 挂死（PS 侧写流控）。

本仓库是精简后的主线核心：**应用源码、构建脚本、主机工具、核心文档、技术报告与
实验记录**。历史侧线（Qwen3-8B、ReAct、HLS 算子原型、Hummingbird/LlamaF 复现、
hls4ml、DPU 等）已从当前工作树移除，可在 Git 历史提交 `c91710a` 查阅。

### 核心结果（2026-12-15，`LLAMA300` 开发板，300 MHz）

| 项目 | 结果 | 证据 |
|---|---|---|
| E1 上下文扫描 | 15/15 有效；纯 decode **4.299–4.468 tok/s**（中位 4.436）；prefill 约 217 ms/token（R²=0.99997） | `docs/report/experiments/results_e1.csv` |
| E2 主结果 | 60/60 有效；纯 decode 中位 **4.458 tok/s**（范围 4.341–4.485），四类中位 4.369–4.472；长文摘要类 TTFT 中位 **58.78 s** | `docs/report/experiments/results_e2.csv` |
| E3 300 MHz 稳定性 | 四类各连续 15 轮，decode CV 0.18–0.60%，无挂死/LOAD 错误 | `docs/report/experiments/results_e2.csv` |
| 反推有效带宽 | 15.35–15.67 GB/s（中位 15.58，按 `W(n)` 口径） | `docs/report/REPORT.md` §10.4 `[估算]` |
| 未测项 | 290/280 MHz 降频、板级功耗、ReAct 正式实验 `⬜` | `docs/report/REPORT.md` §10.5、`PROGRESS.md` |

## 目录结构

```text
F:\FPGA\
├── README.md                     # 本文件（项目总览、使用、部署）
├── LICENSE                       # MIT License
├── AGENTS.md / PROGRESS.md       # 开发约定 / 当前状态与产物哈希
├── zcu102_app/                   # 主线裸机应用（PS 侧）
│   ├── src/
│   │   ├── zcu102_sdk.c          # PS 控制程序（加载/分词/寄存器/计时）
│   │   ├── lscript.ld            # 低 2 GiB + 高 2 GiB 预留链接脚本
│   │   └── platform.c / .h       # 平台初始化
│   ├── scripts/                  # Vitis 2026.1 构建脚本（平台/应用/BOOT/SD 包）
│   ├── bif/BOOT.bif              # BOOT.bin 的 BIF 模板
│   ├── checks/stubs/             # 主机编译检查用的头文件桩
│   ├── README.md                 # 应用构建与寄存器说明
│   └── REPORT.md                 # KV260→ZCU102 移植报告
├── scripts/                      # Vivado 构建与环境脚本
│   ├── create_bd_edgellm_zcu102.tcl
│   ├── create_bd_edgellm_debug.tcl
│   ├── create_fp_ips_zcu102.tcl
│   ├── vivado_env.bat / vitis_env.bat / vitis_app_env.bat
│   └── README.md
├── tools/                        # 主机侧核心工具
│   ├── tkz_tokenize.py           # 主机 tokenizer 校准（复现 PS encode）
│   ├── parse_timing_log.py       # 串口日志 → per-turn CSV
│   ├── zcu102_bench.ps1          # COM9 自动串口 bench
│   ├── serial_capture.ps1        # 串口日志采集
│   ├── install-cp210x.bat / install-ftdi-driver.bat / restart-ftdi.bat
│   ├── putty.exe                 # 本地工具（不入库）
│   └── README.md
├── docs/                         # 核心文档与技术报告
│   ├── README.md                 # 文档地图
│   ├── edgellm-zcu102.md         # 架构、寄存器、内存/SD 布局、构建与风险
│   ├── board-guide.md            # 上板手册（制卡、SW6、J83、排障）
│   ├── board-reference.md        # ZCU102 官方规格速查
│   ├── zcu104-pspl-to-zcu102.md  # 复位极性与 40 位地址排障记录
│   └── report/
│       ├── REPORT.md             # 技术报告（v1.1，学术论文体例）
│       ├── REPORT.feishu.md      # 飞书展示稿（由脚本生成）
│       ├── claim-ledger.csv      # 结论台账（数值/证据/来源）
│       ├── sources.md            # 来源、版本与产物哈希
│       ├── make_feishu.py        # 飞书稿生成与格式校验
│       ├── experiments/          # 实验设计、记录、prompt 与结果 CSV
│       └── latex/                # LaTeX 源码（REPORT.tex）与编译说明
├── build/                        # 本地构建产物（gitignored，不入库）
├── logs/                         # 本地串口/工具日志（gitignored，不入库）
└── archive/                      # 本机历史侧线归档（gitignored，不入库）
```

> `build/`、`logs/`、`archive/` 以及模型包（`llama0.bin`、`llama1.bin`、`tkz.bin`、
> `*.gguf`）、比特流/XSA/`BOOT.bin`/ELF 均在 `.gitignore` 中，不会上传到仓库。

## 环境要求与依赖

| 类别 | 要求 | 说明 |
|---|---|---|
| 操作系统 | Windows + PowerShell 7（`pwsh`） | 构建/制卡脚本为 `.ps1`/`.bat`；Python 命令用 `uv` 驱动 |
| Python 工具 | [uv](https://docs.astral.sh/uv/) | 使用 `uv run --no-project python ...`，不依赖系统 `python`/`python3` |
| Vivado | Vivado + Vitis-for-HLS 2026.1 | 本机默认 `E:\Vivado\2026.1`；由 `scripts\vivado_env.bat` 加载（CORE 许可） |
| Vitis | Vitis Unified 2026.1.1（含 Embedded/`aarch64-none-elf-gcc`） | 本机默认 `G:\BaiduNetdiskDownload\2026.1.1`；由 `scripts\vitis_app_env.bat` 加载；**不要与 Vivado 树在同一 cmd 混用** |
| 上游 RTL | `adamgallas/llama-fpga`，commit `bdd9020` | 需放在 `build\tmp\repos\llama-fpga`（BD 脚本读取 `DataPath_xN.v`） |
| 模型包 | `llama0.bin`（2,109,472,768 B）、`llama1.bin`（1,915,437,056 B）、`tkz.bin`（433,869 B） | 约 3.8 GB，不入库；本机默认在 `build\tmp\edgellm\kv260_sd\llama_sd_k260\`，哈希见 `docs/report/sources.md`；可由 LLaMA2-7B AWQ 权重经上游 `model2bin.py` 生成 |
| 硬件 | ZCU102（XCZU9EG rev1.0/1.1，4 GiB PS DDR4） | 电源 12V 接 J52；SD 卡插 J100；SW6[4:1]=`1110`（仅 1 号 ON） |
| SD 卡 | ≥16 GB，MBR，单分区 FAT32 | 根目录只放四件：`BOOT.bin`、`llama0.bin`、`llama1.bin`、`tkz.bin` |
| 串口 | J83 CP2108 **port0**（通常 COM9），115200 8N1 | 板卡无 Linux、无网络；控制台仅此串口 |
| 可选 | TeX Live 2026（XeLaTeX、`latexmk`、ctex 等） | 仅在重编译 `docs/report/latex/REPORT.tex` 时需要 |

> **路径约定**：脚本默认仓库位于 `F:\FPGA`，且部分脚本硬编码 `E:\Vivado\2026.1`、
> `G:\BaiduNetdiskDownload\2026.1.1`。如路径不同请修改对应脚本或使用环境变量
> `ZCU102_WS`、`ZCU102_XSA`、`ZCU102_XPFM`、`ZCU102_PLATFORM`。

## 基本使用示例

### 1. 主机侧离线使用（不需要板卡与 Vivado）

```powershell
# 解析器自检
uv run --no-project python tools\parse_timing_log.py --selftest
# -> PARSE_TIMING_LOG_SELFTEST PASSED

# tokenizer 渲染与板级日志校准（需要本地 tkz.bin）
uv run --no-project python tools\tkz_tokenize.py --render --text "你好"
# -> n_tokens=11
uv run --no-project python tools\tkz_tokenize.py --check
# -> TKZ_TOKENIZE_CHECK PASSED

# 重新生成并校验飞书展示稿
uv run --no-project python docs\report\make_feishu.py
# -> FEISHU_TABLES bad=0
# -> FEISHU_PROBLEMS none
```

### 2. 解析串口日志 / 自动串口实验

```powershell
# 把已有串口日志转换为 CSV（不指定 --out 时输出到 stdout）
uv run --no-project python tools\parse_timing_log.py logs\serial-bench-20261215-182202.log

# 打开串口自动按 CSV 发送 prompt（先关闭 PuTTY 等其他串口程序）
pwsh -File tools\zcu102_bench.ps1 -Port COM9 `
  -PromptCsv docs\report\experiments\prompts_e1.csv -Repeats 3

# 运行后解析生成的日志到结果 CSV
uv run --no-project python tools\parse_timing_log.py logs\<run>.log `
  --out docs\report\experiments\results_e1.csv
```

### 3. 板端交互示例

把 `BOOT.bin`、`llama0.bin`、`llama1.bin`、`tkz.bin` 写入 FAT32 SD 卡根目录后上电，
等待串口出现 `Turn: 0, User Prompt:`，输入一条 prompt（如 `你好，介绍一下你自己`），
预期看到类似输出（具体数字随 BOOT/卡状态有差异）：

```text
Turn: 0, User Prompt: 你好，介绍一下你自己
...
LLM Response: Hello! I'm LLaMA, an AI assistant developed by Meta AI ...
</s>
Elapsed PS 59653423 us, tps 4.492617, total token: 268
[timing] encode_us=363 prefill_us=4867148 decode_us=54786275 prompt_tokens=23 gen_tokens=245 decode_steps=244 prefill_tps=4.726 decode_tps=4.454
Finish Decoding!
```

## 部署说明

### 步骤 1：准备源码与外部依赖

```powershell
git clone https://github.com/Zouksw/Efficient-LLM-inference-system-on-FPGA.git F:\FPGA
# 上游 RTL（不入库）
git clone https://github.com/adamgallas/llama-fpga build\tmp\repos\llama-fpga
git -C build\tmp\repos\llama-fpga checkout bdd9020
```

将 LLaMA2-7B AWQ 模型包放到 `build\tmp\edgellm\kv260_sd\llama_sd_k260\`
（`llama0.bin`、`llama1.bin`、`tkz.bin`），并按 `docs/report/sources.md` 核对 MD5/SHA256。

### 步骤 2：重建 BD 与比特流（如无现成产物）

```powershell
call E:\Vivado\2026.1\Vivado\settings64.bat
vivado -mode batch -source scripts\create_bd_edgellm_zcu102.tcl `
  -tclargs F:/FPGA/build/llama2-7b/vivado/edgellm_rst_bd bit
```

脚本使用上游 `DataPath_xN.v` 重建 ZCU102 BD/FP IP，并在 `.xci` 中校验
`C_M_AXI_MM2S/S2MM_ADDR_WIDTH = 40`（避免高 2 GiB 模型地址被截断）。将生成的
`edgellm_300mhz.bit`/`.xsa` 放到 `build\export\`（或通过 `ZCU102_XSA` 指定路径）。

### 步骤 3：构建平台/BSP 与应用 ELF

```bat
call F:\FPGA\scripts\vitis_app_env.bat
vitis -s zcu102_app\scripts\create_platform.py
vitis -s zcu102_app\scripts\create_app.py
```

期望分别输出 `PLATFORM_SETUP_OK` 与 `APP_BUILD_OK`。若报 workspace 被占用，先停掉
残留 Vitis `java` 进程并删除 `zcu102_app\ws\_ide\.wsdata.lock`；也可通过 `ZCU102_WS`
给应用指定独立工作区并用 `ZCU102_XPFM` 指向平台 `.xpfm`。

### 步骤 4：组装 BOOT.bin 与 SD 卡文件

```powershell
# 仅生成 BOOT.bin（默认 FSBL/PMUFW 取平台导出件，必须与 EdgeLLM XSA 同源）
pwsh -File zcu102_app\scripts\make_boot_bin.ps1 `
  -Elf zcu102_app\ws\zcu102_edgellm_app\build\zcu102_edgellm_app.elf `
  -Bit build\export\edgellm_300mhz.bit

# 或一键组装 SD 卡包（BOOT.bin + 三件模型）
pwsh -File zcu102_app\scripts\make_sd_pkg.ps1 -Bit build\export\edgellm_300mhz.bit
```

### 步骤 5：制卡、启动与上板验证

1. 将 FAT32 单分区 SD 卡根目录写入四件：`BOOT.bin`、`llama0.bin`、`llama1.bin`、`tkz.bin`；
2. SD 卡插 **J100**，SW6[4:1]=`1110`（仅 1 号 ON），电源接 **J52**，串口接 **J83 CP2108 port0**；
3. 打开 115200 8N1 串口监视器后上电；FSBL 清零约 1.79 GiB `.bss` 期间停顿数十秒属正常，不要断电；
4. 串口出现 `Hello World` → `High DDR probe OK` → `77 / 77 / 77` → `Loading LLama2-7B...` → `Load Finish!` → `Init Finish!` → `Sort Finish!` → `Turn: 0, User Prompt:` 即为启动成功；
5. 运行 E1/E2 实验时按 `docs/report/experiments/DESIGN.md` 与上节 bench 命令采集，日志保存在 `logs/`。

详细排障（无输出、`High DDR probe` 失败、`77` 读回错误、挂死等）见
[`docs/board-guide.md`](docs/board-guide.md)。

### 产物校验（当前主线参考哈希）

| 产物（本地路径，不入库） | 字节数 | MD5 |
|---|---:|---|
| `build\export\edgellm_300mhz.bit` | 26,510,998 | `1DCCEFA65092BE4E8746F5E0302423EE` |
| `build\export\edgellm_300mhz.xsa` | 4,641,969 | `4B3E2BF49B4FF7AF45ECF5AB67AECAE5` |
| `zcu102_app\out\BOOT.bin`（当前实验 BOOT） | 27,006,920 | `8A64A523B75E9BDC0F209BCE2DCF95AD` |
| `zcu102_app\out\BOOT.bin`（历史生产 BOOT） | 27,002,824 | `F370EEAC49A95C679B40F077692F96EC` |

模型文件哈希与更多历史产物见 [`docs/report/sources.md`](docs/report/sources.md)。

## 文档与复现说明

- 文档总地图：[docs/README.md](docs/README.md)
- 技术报告：[docs/report/REPORT.md](docs/report/REPORT.md)（LaTeX 源码：`docs/report/latex/REPORT.tex`）
- 架构与构建：[docs/edgellm-zcu102.md](docs/edgellm-zcu102.md)
- 上板手册：[docs/board-guide.md](docs/board-guide.md)
- 实验设计/记录/数据：[docs/report/experiments/](docs/report/experiments/)
- 当前进度与产物清单：[PROGRESS.md](PROGRESS.md)

**复现边界**：克隆仓库即可获得全部源码、脚本、报告与实验数据；但约 3.8 GB 模型包、
比特流/XSA/`BOOT.bin`/ELF 和上游 RTL clone 不入库，需要按上述步骤自备或重新生成。
板级 300 MHz 时序余量较薄（生产版 WNS +0.015 ns / WHS +0.010 ns），不稳定时优先考虑
重建 290/280 MHz 版本，不超频。

## 许可证

MIT License，见 [`LICENSE`](LICENSE)。

**代码仓库**：<https://github.com/Zouksw/Efficient-LLM-inference-system-on-FPGA>
