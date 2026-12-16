# 基于 FPGA 的高效大模型推理系统（ZCU102）

在 Xilinx ZCU102（Zynq UltraScale+ XCZU9EG：4×A53 + 4 GiB PS DDR4 + 512 MiB PL DDR4）
上部署 LLaMA2-7B AWQ 4-bit 的 EdgeLLM 裸机推理系统。PS 侧负责模型加载、分词、
AXI-Lite 控制与串口输出，PL 侧单核 `DataPath_xN` 整网数据流完成矩阵乘、注意力、
KV cache 管理与贪心采样。

> 本仓库已精简为当前主线核心：**应用源码、构建脚本、主机工具与最终技术报告**。
> 历史侧线（Qwen3-8B、ReAct、HLS 算子原型、Hummingbird/LlamaF 复现、hls4ml、DPU
> 等）已从当前工作树移除，如需查阅可在 Git 历史提交 `c91710a` 中找到。

## 核心结果（2026-12-15，`LLAMA300` 开发板，300 MHz）

| 项目 | 结果 | 证据 |
|---|---|---|
| 实现与修复 | 完成 EdgeLLM LLaMA2-7B AWQ 4-bit 裸机部署；定位并修复复位极性/AND 合并、`AxiDatamover128b40` 32 位地址截断（改 40 位）及 PS prefill 写流控（64 深 `tokenIndex` 队列溢出） | `docs/report/REPORT.md` §8、§10.2；`zcu102_app/src/zcu102_sdk.c` |
| E1 上下文扫描 | 15/15 有效；纯 decode **4.299–4.468 tok/s**（中位 4.436）；prefill 近似线性约 217 ms/token（R²=0.99997） | `docs/report/experiments/results_e1.csv` |
| E2 主结果 | 60/60 有效；纯 decode 中位 **4.458 tok/s**（范围 4.341–4.485），四类中位 4.369–4.472；长文摘要类 TTFT 中位 **58.78 s** | `docs/report/experiments/results_e2.csv` |
| E3 300 MHz 稳定性 | 四类各连续 15 轮，decode CV 0.18–0.60%，无挂死/LOAD 错误 | `docs/report/experiments/results_e2.csv` |
| 有效带宽（反推） | 15.35–15.67 GB/s（中位 15.58，按 `W(n)` 口径） | `docs/report/REPORT.md` §10.4 `[估算]` |
| 未测项 | 290/280 MHz 降频、板级功耗、ReAct 正式实验 `⬜` | `docs/report/REPORT.md` §10.5、`PROGRESS.md` |

## 目录结构

| 路径 | 内容 |
|---|---|
| `zcu102_app/` | 主线裸机应用：`src/zcu102_sdk.c`、链接脚本、平台/应用/BOOT 构建脚本、`bif/` 与移植记录 |
| `scripts/` | Vivado 2026.1 的 EdgeLLM BD / FP IP 重建脚本与三套 AMD 环境 bat |
| `tools/` | 主机侧工具：tokenizer 校准、计时日志解析、自动串口 bench、串口采集与 CP210x/FTDI 驱动脚本 |
| `docs/` | 核心文档：架构与构建、上板手册、板卡规格、技术报告、实验记录/结果与 LaTeX 源码 |
| `build/` | 本地构建产物（`*.bit`/XSA/`BOOT.bin`、模型包、外部 RTL clone 等，**不入库**） |

## 快速开始

```powershell
# 1. 阅读入口
Get-Content docs\README.md
Get-Content docs\report\REPORT.md
Get-Content docs\edgellm-zcu102.md

# 2. 主机侧自检（不需要 Vivado/板卡）
uv run --no-project python tools\parse_timing_log.py --selftest
uv run --no-project python docs\report\make_feishu.py
```

**重建与上板的环境前提**（详见 `docs/edgellm-zcu102.md` 与 `docs/board-guide.md`）：

- Windows + PowerShell；Vivado + Vitis-for-HLS 2026.1 在 `E:\Vivado\2026.1`
  （`scripts\vivado_env.bat`），Vitis Unified 2026.1.1 在
  `G:\BaiduNetdiskDownload\2026.1.1`（`scripts\vitis_app_env.bat`）；默认工作区为
  `F:\FPGA`，可通过脚本参数/环境变量调整。
- 上游 RTL：克隆 `https://github.com/adamgallas/llama-fpga`（commit `bdd9020`）到
  `build\tmp\repos\llama-fpga`。BD 脚本从此处读取 `DataPath_xN.v`。
- 模型包：`llama0.bin`（2,109,472,768 B）、`llama1.bin`（1,915,437,056 B）、
  `tkz.bin`（433,869 B），约 3.8 GB，不入库；SHA256/MD5 见
  `docs/report/sources.md`，或由 LLaMA2-7B AWQ 权重经上游 `model2bin.py` 生成。
- 板卡：ZCU102、不小于 16 GB 的 FAT32 SD 卡（根目录四件：`BOOT.bin`、`llama0.bin`、
  `llama1.bin`、`tkz.bin`）、J83 串口（CP2108 port0，115200 8N1）、SW6[4:1]=`1110`、
  12V 电源 J52。**无 Linux、无板上网络**。

## 复现边界

克隆仓库即可获得全部源码、脚本、报告和实验数据，但**不包含**大体积二进制产物：
比特流/XSA/`BOOT.bin`/ELF（`build/` 与 `zcu102_app/out/` 被忽略）、模型包（约
3.8 GB）和上游 RTL clone（`build/tmp/repos/llama-fpga`）。完整构建/上板复现需自备
上述工具链、模型与上游代码，并重新核对 `docs/report/sources.md` 中的哈希。
