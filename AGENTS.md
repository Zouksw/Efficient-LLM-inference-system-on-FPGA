# AGENTS.md

ZCU102（XCZU9EG）上的 EdgeLLM LLaMA2-7B AWQ 4-bit 裸机部署。当前仓库只保留主线核心：
PS 4×A53 裸机控制程序 + PL `DataPath_xN` 整网数据流、构建脚本、主机工具、最终报告与
实验记录。背景与结果以 `docs/report/REPORT.md` 和 `PROGRESS.md` 为准。

## 先读

- `README.md`：仓库总览、目录结构与复现前提。
- `docs/README.md`：文档地图。
- `PROGRESS.md`：当前状态、产物哈希、实验摘要与遗留项。
- `docs/edgellm-zcu102.md`：架构、寄存器、内存/SD 布局、构建步骤与风险。
- `docs/board-guide.md` / `docs/board-reference.md`：上板手册与 ZCU102 规格。
- `docs/report/REPORT.md`：技术报告（v1.1，含摘要、设计、实验与附录）。

## 目录结构

- `zcu102_app/`：主线裸机应用。`src/zcu102_sdk.c` 是 PS 控制程序，`src/lscript.ld` 是
  2 GiB 低 DDR + 高 2 GiB 预留链接脚本；`scripts/` 是 Vitis 2026.1 Python API 构建脚本；
  `bif/BOOT.bif` 是 BIF 模板；`checks/stubs/` 仅用于主机编译检查。
- `scripts/`：Vivado 2026.1 BD / FP IP 重建脚本与三套环境 bat。
- `tools/`：主机侧工具（tokenizer 校准、计时日志解析、自动串口 bench、串口采集/驱动脚本）。
- `docs/`：核心文档；`docs/report/` 是报告、来源台账、实验数据与 LaTeX 源码。

`build/`、`zcu102_app/ws/`、`zcu102_app/out/`、`zcu102_app/sd/`、`logs/`、模型包（`*.gguf`、
`llama0.bin`/`llama1.bin`/`tkz.bin`）和上游 RTL clone 都在 `.gitignore` 内且不入库。

## 主机环境与命令

- Windows，PowerShell。PATH 中没有可用的 `python`/`python3`，Python 用：
  `uv run --no-project python <script>`。
- Git Bash：`& 'C:\Program Files\Git\usr\bin\bash.exe' <script>`。
- 两套 AMD 树不要混用：
  - `E:\Vivado\2026.1` = Vivado + Vitis-for-HLS（`scripts\vivado_env.bat` / `vitis_env.bat`）
  - `G:\BaiduNetdiskDownload\2026.1.1` = Vitis Unified 2026.1.1，裸机 app 用
    `scripts\vitis_app_env.bat`
- 脚本默认仓库位于 `F:\FPGA`；Vitis 工作区默认 `zcu102_app/ws`，不可与应用构建共享/残留；
  需要并行时用 `ZCU102_WS` 另给独立目录并用 `ZCU102_XPFM` 指向平台 `.xpfm`。

| 目的 | 命令 | 前置 |
|---|---|---|
| 解析器自检 | `uv run --no-project python tools\parse_timing_log.py --selftest` | 期望 `PARSE_TIMING_LOG_SELFTEST PASSED` |
| 生成飞书展示稿 | `uv run --no-project python docs\report\make_feishu.py` | 期望 `FEISHU_TABLES bad=0` / `FEISHU_PROBLEMS none` |
| 建平台/BSP/FSBL/PMUFW | `vitis -s zcu102_app\scripts\create_platform.py` | `build\export\edgellm_bd.xsa`；期望 `PLATFORM_SETUP_OK` |
| 建应用 ELF | `vitis -s zcu102_app\scripts\create_app.py` | 平台已建；期望 `APP_BUILD_OK` |
| 出 `BOOT.bin` | `pwsh -File zcu102_app\scripts\make_boot_bin.ps1 -Elf <elf> -Bit build\export\edgellm_300mhz.bit` | FSBL/PMUFW 默认取平台导出件 |
| 重建 EdgeLLM BD | `vivado -mode batch -source scripts\create_bd_edgellm_zcu102.tcl` | 上游 RTL clone `build\tmp\repos\llama-fpga`（commit `bdd9020`） |
| 重建 FP IP | `vivado -mode batch -source scripts\create_fp_ips_zcu102.tcl` | 同上；目标 `xczu9eg-ffvb1156-2-e` |

## 板级与证据纪律

- 板上无 Linux/网络，唯一控制台是 J83（CP2108 port0，115200 8N1）；启动停在 J100，
  SW6[4:1]=`1110`（仅 1 号 ON），12V 接 J52。
- SD 卡根目录四件：`BOOT.bin`、`llama0.bin`、`llama1.bin`、`tkz.bin`；FAT32 单分区。
- FSBL 清零约 1.79 GiB `.bss`，`Hello World` 前停顿数十秒属正常；300 MHz 时序余量薄
  （生产版 WNS +0.015 / WHS +0.010 ns），不稳定先考虑降频，不超频。
- 结论标注来源：`[实测]` / `[文档]` / `[论文]` / `[估算]`；未测项用 `⬜`；改动报告数字
  同步 `docs/report/claim-ledger.csv`、`sources.md`、`REPORT.feishu.md`。
- 原始串口日志在 `logs/`（本地保留、不入库）；模型包 `build/tmp/edgellm/...` 与
  `chipdoctor/models/*.gguf` 等本地资产不要删除，也不要提交。
- 不改生成文件（如 `docs/report/REPORT.feishu.md` 必须由 `make_feishu.py` 生成），
  不提交 `build/`、`logs/`、`专业实践文件/`；大体积二进制与个人信息只留本地。
- 提交需用户明确要求；只 stage 自己改动文件，不用 `git add -A`。
