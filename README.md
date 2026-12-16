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
│   └── REPORT.md                 # ZCU102 移植报告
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
├── build/                        # 本地构建产物与模型包（gitignored，不入库）
│   ├── models/                   # 本地量化/打包的 llama0.bin、llama1.bin、tkz.bin
│   └── export/                   # edgellm_300mhz.bit/.xsa 等构建产物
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
| 上游 RTL | `adamgallas/llama-fpga`，commit `bdd9020` | 需放在 `build\tmp\repos\llama-fpga`（BD 脚本读取 `DataPath_xN.v`，打包时使用 `python/model2bin.py`；仓库本身不含模型权重） |
| 模型包 | `llama0.bin`（2,109,472,768 B）、`llama1.bin`（1,915,437,056 B）、`tkz.bin`（433,869 B） | 约 3.8 GB，不入库；推荐放在 `build\models\`，由完整精度 LLaMA2-7B-chat 经 AWQ 量化与打包生成（见部署步骤 2），哈希见 `docs/report/sources.md` |
| 模型量化（可选） | 支持 CUDA 的 NVIDIA GPU + Python 3.10 环境 | 仅从完整精度模型自行生成模型包时需要；预先安装 CUDA 版 PyTorch，再安装 `autoawq[eval]==0.2.9`、`transformers==4.51.3`、`datasets==2.21.0`、`sentencepiece` |
| 硬件 | ZCU102（XCZU9EG rev1.0/1.1，4 GiB PS DDR4） | 电源 12V 接 J52；SD 卡插 J100；SW6[4:1]=`1110`（仅 1 号 ON） |
| SD 卡 | ≥16 GB，MBR，单分区 FAT32 | 根目录只放四件：`BOOT.bin`、`llama0.bin`、`llama1.bin`、`tkz.bin` |
| 串口 | J83 CP2108 **port0**（通常 COM9），115200 8N1 | 板卡无 Linux、无网络；控制台仅此串口 |
| 可选 | TeX Live 2026（XeLaTeX、`latexmk`、ctex 等） | 仅在重编译 `docs/report/latex/REPORT.tex` 时需要 |

> **路径约定**：脚本默认仓库位于 `F:\FPGA`，且部分脚本硬编码 `E:\Vivado\2026.1`、
> `G:\BaiduNetdiskDownload\2026.1.1`。如路径不同请修改对应脚本或使用环境变量
> `ZCU102_WS`、`ZCU102_XSA`、`ZCU102_XPFM`、`ZCU102_PLATFORM`。

## 基本使用示例

### 板端交互示例

按部署说明制卡并上电，等待串口出现 `Turn: 0, User Prompt:` 后，输入一条 prompt
（如 `你好，介绍一下你自己`），预期看到类似输出（具体数字随 BOOT/卡状态有差异）：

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

### 步骤 1：准备源码与上游 RTL

```powershell
git clone https://github.com/Zouksw/Efficient-LLM-inference-system-on-FPGA.git F:\FPGA
# 上游仓库仅提供 RTL 与打包脚本（DataPath_xN.v、model2bin.py），不包含模型权重
git clone https://github.com/adamgallas/llama-fpga build\tmp\repos\llama-fpga
git -C build\tmp\repos\llama-fpga checkout bdd9020
```

### 步骤 2：从完整精度模型生成量化模型包

模型请从完整精度权重自行量化，不要从上游仓库寻找或克隆模型文件。本流程与上游
`python/gen_bin.ipynb` 一致，并使用 `python/model2bin.py` 打包为 ZCU102 所需的
`llama0.bin` 与 `llama1.bin`。

1. **获取完整精度模型**：从 Meta / Hugging Face 获取
   `meta-llama/Llama-2-7b-chat-hf`（FP16/BF16，需接受 Llama 2 许可），放到
   `models\Llama-2-7b-chat-hf\`。
2. **准备量化环境**：使用带 CUDA 的 Python 环境（建议 Python 3.10，并预先按 PyTorch
   官方说明安装与本机 CUDA 匹配的 CUDA 版 PyTorch），再安装上游 notebook 固定的依赖版本：

   ```powershell
   pip install "autoawq[eval]==0.2.9" "transformers==4.51.3" "datasets==2.21.0" sentencepiece
   ```

3. **AWQ 量化并打包为 `llama0.bin` / `llama1.bin`**：将以下脚本保存为
   `quantize_and_pack.py` 并运行 `python quantize_and_pack.py`。参数对应 ZCU102
   单核 4 路 DMA 配置：`num_core=1`、`dma_split=[4,1]`、`SCALE_UP=4`、
   `QUANT_GROUP=128`、最大上下文 1024。

   ```python
   from pathlib import Path
   import sys

   from awq.quantize.quantizer import AwqQuantizer

   # AutoAWQ 0.2.9 会在校准输入收集前过滤 excluded linear；把 mlp.down_proj
   # 补回校准集合，保持后续量化/导出行为不变（与上游 gen_bin.ipynb 一致）。
   if not hasattr(AwqQuantizer, "_get_input_feat_unfiltered"):
       AwqQuantizer._get_input_feat_unfiltered = AwqQuantizer._get_input_feat

   def _get_input_feat_with_excluded(self, layer, named_linears):
       calibration_linears = dict(named_linears)
       calibration_linears.setdefault("mlp.down_proj", layer.mlp.down_proj)
       return self._get_input_feat_unfiltered(layer, calibration_linears)

   AwqQuantizer._get_input_feat = _get_input_feat_with_excluded

   from awq import AutoAWQForCausalLM
   from transformers import AutoTokenizer

   ROOT = Path(r"F:\FPGA")
   model_path = str(ROOT / "models" / "Llama-2-7b-chat-hf")
   quant_path = str(ROOT / "models" / "Llama-2-7b-chat-hf-awq")
   out_dir = ROOT / "build" / "models"
   out_dir.mkdir(parents=True, exist_ok=True)

   quant_config = {
       "zero_point": True,
       "q_group_size": 128,
       "w_bit": 4,
       "version": "GEMV",
       "modules_to_not_convert": ["mlp.down_proj"],
   }

   model = AutoAWQForCausalLM.from_pretrained(model_path, device_map="cuda:0")
   tokenizer = AutoTokenizer.from_pretrained(model_path, trust_remote_code=True)
   model.quantize(tokenizer, quant_config=quant_config)
   model.save_quantized(quant_path)
   tokenizer.save_pretrained(quant_path)

   # 重新加载 AWQ 模型，并调用上游打包器生成 ZCU102 权重包
   sys.path.insert(0, str(ROOT / "build" / "tmp" / "repos" / "llama-fpga" / "python"))
   from model2bin import LlamaModelFromAWQ

   model = AutoAWQForCausalLM.from_quantized(
       quant_path,
       fuse_layers=False,
       device_map={"": 0},
       max_memory={0: "18GiB"},
   )
   tokenizer = AutoTokenizer.from_pretrained(model_path, trust_remote_code=True)

   quant_model = LlamaModelFromAWQ(model.model, 128, 1, [4, 1], 4)
   with open(out_dir / "llama0.bin", "wb") as f:
       f.write(quant_model.gen_model_bin_first_half(1024, 0))
   with open(out_dir / "llama1.bin", "wb") as f:
       f.write(quant_model.gen_model_bin_second_half(1024, 0))
   ```

   > 首次量化会加载校准集（AutoAWQ 默认 `pileval`），需联网或预先缓存。`mlp.down_proj`
   > 不参与 AWQ 转换，而由 `model2bin.py` 做 min-max 伪量化并打包为稀疏行；`lm_head`
   > 与 embedding 也在打包阶段处理。输出大小必须为 `llama0.bin` 2,109,472,768 B、
   > `llama1.bin` 1,915,437,056 B，否则不要上板。

4. **生成 tokenizer 文件 `tkz.bin`**：`tkz.bin` 是 llama2.c 格式的词表文件，不是
   模型权重。可从同一个完整精度模型的 `tokenizer.model` 用
   [llama2.c `tokenizer.py`](https://github.com/karpathy/llama2.c/blob/master/tokenizer.py)
   导出（需 `sentencepiece`），再把生成的 `tokenizer.bin` 复制为
   `build\models\tkz.bin`：

   ```powershell
   python tokenizer.py --tokenizer-model=models\Llama-2-7b-chat-hf\tokenizer.model
   Copy-Item models\Llama-2-7b-chat-hf\tokenizer.bin build\models\tkz.bin
   ```

   也可直接使用已有的兼容 `tkz.bin`，但需核对大小 433,869 B 与
   `docs/report/sources.md` 中的 SHA256。

生成后 `build\models\` 应包含 `llama0.bin`、`llama1.bin`、`tkz.bin` 三件模型文件；
后续组装 SD 卡包时通过 `-Model build\models` 指定该目录。

### 步骤 3：重建 BD 与比特流（如无现成产物）

```powershell
call E:\Vivado\2026.1\Vivado\settings64.bat
vivado -mode batch -source scripts\create_bd_edgellm_zcu102.tcl `
  -tclargs F:/FPGA/build/llama2-7b/vivado/edgellm_rst_bd bit
```

脚本使用上游 `DataPath_xN.v` 重建 ZCU102 BD/FP IP，并在 `.xci` 中校验
`C_M_AXI_MM2S/S2MM_ADDR_WIDTH = 40`（避免高 2 GiB 模型地址被截断）。将生成的
`edgellm_300mhz.bit`/`.xsa` 放到 `build\export\`（或通过 `ZCU102_XSA` 指定路径）。

### 步骤 4：构建平台/BSP 与应用 ELF

```bat
call F:\FPGA\scripts\vitis_app_env.bat
vitis -s zcu102_app\scripts\create_platform.py
vitis -s zcu102_app\scripts\create_app.py
```

期望分别输出 `PLATFORM_SETUP_OK` 与 `APP_BUILD_OK`。若报 workspace 被占用，先停掉
残留 Vitis `java` 进程并删除 `zcu102_app\ws\_ide\.wsdata.lock`；也可通过 `ZCU102_WS`
给应用指定独立工作区并用 `ZCU102_XPFM` 指向平台 `.xpfm`。

### 步骤 5：组装 BOOT.bin 与 SD 卡文件

```powershell
# 仅生成 BOOT.bin（默认 FSBL/PMUFW 取平台导出件，必须与 EdgeLLM XSA 同源）
pwsh -File zcu102_app\scripts\make_boot_bin.ps1 `
  -Elf zcu102_app\ws\zcu102_edgellm_app\build\zcu102_edgellm_app.elf `
  -Bit build\export\edgellm_300mhz.bit

# 或一键组装 SD 卡包（BOOT.bin + 三件模型）
pwsh -File zcu102_app\scripts\make_sd_pkg.ps1 `
  -Bit build\export\edgellm_300mhz.bit `
  -Model build\models
```

### 步骤 6：制卡、启动与上板验证

1. 将 FAT32 单分区 SD 卡根目录写入四件：`BOOT.bin`、`llama0.bin`、`llama1.bin`、`tkz.bin`；
2. SD 卡插 **J100**，SW6[4:1]=`1110`（仅 1 号 ON），电源接 **J52**，串口接 **J83 CP2108 port0**；
3. 打开 115200 8N1 串口监视器后上电；FSBL 清零约 1.79 GiB `.bss` 期间停顿数十秒属正常，不要断电；
4. 串口出现 `Hello World` → `High DDR probe OK` → `77 / 77 / 77` → `Loading LLama2-7B...` → `Load Finish!` → `Init Finish!` → `Sort Finish!` → `Turn: 0, User Prompt:` 即为启动成功；
5. 运行 E1/E2 实验时按 `docs/report/experiments/DESIGN.md`，使用 `tools/zcu102_bench.ps1` 采集，日志保存在 `logs/`。

详细排障（无输出、`High DDR probe` 失败、`77` 读回错误、挂死等）见
[`docs/board-guide.md`](docs/board-guide.md)。

### 产物校验（当前主线参考哈希）

| 产物（本地路径，不入库） | 字节数 | MD5 |
|---|---:|---|
| `build\export\edgellm_300mhz.bit` | 26,510,998 | `1DCCEFA65092BE4E8746F5E0302423EE` |
| `build\export\edgellm_300mhz.xsa` | 4,641,969 | `4B3E2BF49B4FF7AF45ECF5AB67AECAE5` |
| `zcu102_app\out\BOOT.bin`（当前实验 BOOT） | 27,006,920 | `8A64A523B75E9BDC0F209BCE2DCF95AD` |
| `zcu102_app\out\BOOT.bin`（历史生产 BOOT） | 27,002,824 | `F370EEAC49A95C679B40F077692F96EC` |
| `build\models\llama0.bin` | 2,109,472,768 | `D79DA1E385CD161EBE546D4C2483175A` |
| `build\models\llama1.bin` | 1,915,437,056 | `7FC8F0AC489B80B131268889A531D677` |
| `build\models\tkz.bin` | 433,869 | `C5A4F2F24B728689A3C4F9E4F79D5112` |

模型包哈希为相同模型与固定依赖版本下的参考值；更多历史产物与 SHA256 见
[`docs/report/sources.md`](docs/report/sources.md)。

## 文档与复现说明

- 文档总地图：[docs/README.md](docs/README.md)
- 技术报告：[docs/report/REPORT.md](docs/report/REPORT.md)（LaTeX 源码：`docs/report/latex/REPORT.tex`）
- 架构与构建：[docs/edgellm-zcu102.md](docs/edgellm-zcu102.md)
- 上板手册：[docs/board-guide.md](docs/board-guide.md)
- 实验设计/记录/数据：[docs/report/experiments/](docs/report/experiments/)
- 当前进度与产物清单：[PROGRESS.md](PROGRESS.md)

**复现边界**：克隆仓库即可获得全部源码、脚本、报告与实验数据；但约 3.8 GB 模型包、
比特流/XSA/`BOOT.bin`/ELF 和上游 RTL clone 不入库。模型包需按步骤 2 从完整精度
LLaMA2-7B-chat 量化打包，或使用已有兼容文件并按哈希核对；其余产物需按步骤 3–5 重新生成。
板级 300 MHz 时序余量较薄（生产版 WNS +0.015 ns / WHS +0.010 ns），不稳定时优先考虑
重建 290/280 MHz 版本，不超频。

## 许可证

MIT License，见 [`LICENSE`](LICENSE)。

**代码仓库**：<https://github.com/Zouksw/Efficient-LLM-inference-system-on-FPGA>
