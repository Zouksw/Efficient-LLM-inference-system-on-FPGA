# AGENTS.md

ZCU102（XCZU9EG）LLM 加速。主线：PS 的 4×A53 跑**裸机**控制程序（无 Linux、
无 llama.cpp），PL 跑 EdgeLLM 的 `DataPath_xN` 整网数据流；当前模型是
LLaMA2-7B AWQ 4-bit。进度以 [PROGRESS.md](PROGRESS.md) 为准，架构与内存图见
[docs/edgellm-zcu102.md](docs/edgellm-zcu102.md)。旧 llama.cpp 线已删除并归档到
[docs/archive/llama-backend/](docs/archive/llama-backend/)，只作历史，不要当当前事实。

## 先读

- `docs/README.md`：文档总地图、按角色阅读路径与历史审计归档说明。
- `PROGRESS.md`：里程碑、下一步、已知阻塞。
- `docs/edgellm-zcu102.md`：EdgeLLM 架构、寄存器、内存/SD 布局、构建与风险。
- `docs/board-guide.md`：制卡、SW6、J83 串口、正常输出与排障。
- `docs/board-reference.md`：ZCU102 官方规格与出处。
- `edgellm/zcu102_app/REPORT.md`：KV260→ZCU102 移植报告（路径是旧工作区，历史记录）。
- `hls/gemv_k/`：v5 GEMV 与 tiled GEMM 算子资产，**未接进 EdgeLLM 数据流**。

## 主机环境（Windows，最容易踩的四处）

- **没有可用的 `python`/`python3`**：PATH 里是 Windows Store 占位（退出码 9009）。
  Python 一律走 `uv`：
  `uv run --frozen --no-sync --project hls4ml python <script>`。
- **PowerShell 里的 `bash` 是 WSL**（`C:\Windows\System32\bash.exe`）。仓库脚本依赖
  Git Bash：`& 'C:\Program Files\Git\usr\bin\bash.exe' <script>`；`VAR=value cmd`
  只在 bash 里有效，PowerShell 里先 `$env:VAR='value'`。
- **两套 AMD 树不要混用**：
  - `E:\Vivado\2026.1` = Vivado + Vitis-for-HLS；cmd 里
    `call scripts\vivado_env.bat`（CORE 许可），HLS 用 `scripts\vitis_env.bat`。
  - `G:\BaiduNetdiskDownload\2026.1.1` = Vitis Unified 2026.1.1（含 Embedded /
    `aarch64-none-elf-gcc`）；裸机 app 用 `scripts\vitis_app_env.bat`。
- **Vitis 工作区不能共享/残留**：平台和应用默认都用 `edgellm/zcu102_app/ws`；
  应用构建要独占，残留 `java` 进程或 `ws\_ide\.wsdata\.lock` 会报 workspace in use。
  需要并行时给应用独立 `ZCU102_WS`，并用 `ZCU102_XPFM` 指到平台 `.xpfm`。

## 已验证命令

2026-12-10 实跑的是算子主机检查；EdgeLLM 构建命令来自旧工作区的文档记录，
迁到 `edgellm/` 后**尚未重跑**。

```powershell
# v5 GEMV + tiled GEMM 主机检查（几秒，不需要 Vivado）
& 'C:\Program Files\Git\usr\bin\bash.exe' hls/gemv_k/run_checks.sh
# 期望 GEMV_K_CHECKS PASSED（含 ⑤ tiled 154 例）
# ① 的参照源码快照在 build/third_party/llama.cpp-fpga；缺失时用 LLAMA_SRC 指定

& 'C:\Program Files\Git\usr\bin\bash.exe' hls/gemv_k/run_gemm_tiled_check.sh
# 期望 GEMM_TILED_Q2K cases=154 failures=0 / PASSED
```

| 目的 | 命令 | 前置 |
|---|---|---|
| 建平台/BSP/FSBL/PMUFW | `call G:\BaiduNetdiskDownload\2026.1.1\Vitis\settings64.bat` 后 `vitis -s edgellm\zcu102_app\scripts\create_platform.py` | `build/export/edgellm_bd.xsa`；期望 `PLATFORM_SETUP_OK` |
| 建应用 ELF | 同上环境，`vitis -s edgellm\zcu102_app\scripts\create_app.py` | 平台已建；期望 `APP_BUILD_OK` |
| 出 `BOOT.bin` | `pwsh -File edgellm\zcu102_app\scripts\make_boot_bin.ps1 -Elf <elf> -Bit build\export\edgellm_300mhz.bit` | FSBL/PMUFW 默认取平台导出件 |
| 重建 EdgeLLM BD | `vivado -mode batch -source scripts\create_bd_edgellm_zcu102.tcl` | 上游 RTL clone `build/tmp/repos/llama-fpga` |
| 重建 FP IP | `vivado -mode batch -source scripts\create_fp_ips_zcu102.tcl` | 同上；目标 `xczu9eg-ffvb1156-2-e` |
| chipdoctor 离线单测 | `uv run --frozen --no-sync --project hls4ml python chipdoctor/tests/test_offline.py` | 期望 16/16 OK（2026-11-28 结果） |
| ReAct 离线测试 | `uv run --frozen --no-sync --project hls4ml python react/zcu102/run_tests.py` | 期望 105 例 0 失败（2026-11-28 结果） |

## 结构要点

- `edgellm/zcu102_app/`：主线应用。`src/zcu102_sdk.c` 是 PS 控制程序，
  `src/lscript.ld` 是 2 GiB 低 DDR + 高 2 GiB 预留的链接脚本；`scripts/` 是
  Vitis 2026.1 Python API；`bif/BOOT.bif` 是模板；`checks/stubs/` 只用于主机编译检查。
  这里**不放** `ws/`、`out/` 等构建产物。
- `build/export/`：`edgellm_bd.xsa` 1,081,664 B、`edgellm_300mhz.bit`
  26,510,998 B；另有 125/137 MHz 的 v5 比特流，保留但不在主线。
- `build/tmp/edgellm/`：旧构建工作区、`REPORT.md`、3.8 GB KV260 模型包
  （`kv260_sd/llama_sd_k260/`）和上游 `llama-fpga` clone。gitignored，但重建 BD
  和上板都需要，删之前先确认能重新获取。
- `scripts/`：`create_bd_edgellm_zcu102.tcl`、`create_fp_ips_zcu102.tcl` 与三套
  环境 bat（`vivado_env.bat` / `vitis_env.bat` / `vitis_app_env.bat`）。
- `hls/gemv_k/`：v5 K-quant GEMV（decode）与 `gemm_tiled_q2k*`（prefill 原型，
  v1–v3f，最佳 v3e@200 MHz）。`gemv_k_regs.h` 由工具生成，不要手改；改 ABI 改
  `gemv_k_abi.h`。这些算子与 EdgeLLM 数据流不兼容，不要擅自接线。
- `chipdoctor/`：`models/` 14 件 GGUF（约 14.6 GB，不入库）+ `agent/` 工具框架；
  原 `ggml-fpga/`、`deploy/` 已删除。
- `hls/gemv/` 是 M1 v4 历史；`hls4ml/`、`vitisai/` 已移出测试范围；`react/` 独立并行线。
- `专业实践文件/` 含个人信息，禁止提交或外传。

## 数据与忽略规则

- `chipdoctor/models/*.gguf` 约 14.6 GB，是唯一副本（清单/md5 见 `models/MANIFEST.md`），
  **不要删除或提交**；缺失模型按 MANIFEST 重新获取。
- EdgeLLM 模型包 `llama0.bin` / `llama1.bin` / `tkz.bin` 约 3.8 GB，在
  `build/tmp/edgellm/kv260_sd/`；上板必需，不要当缓存清理。
- `.zcode/` 是 ZCode 的项目工作目录，不是缓存；清理时移走，不要直接删。
- 不要用 `git add -A`；模型、`build/`、`.zcode/`、`专业实践文件/` 都在 `.gitignore` 里。
  `.gitattributes` 强制 `.sh/.py/.tcl` 用 LF、`.bat` 用 CRLF；不要手改行尾。

## 板上与测量纪律

- **没有 Linux/网络**：不要找 `ssh`/`ping`/`192.168.137.50`；唯一控制台是 J83
  （CP2108 port0，115200 8N1，不是 J2）。
- 启动：卡在 **J100**，SW6[4:1] = `1110`（仅 1 号 ON），12V J52。
- SD 根目录四件：`BOOT.bin`、`llama0.bin`、`llama1.bin`、`tkz.bin`；FAT32 单分区。
- FSBL 清零 1.79 GiB `.bss`，`Hello World` 前停顿数十秒是正常现象。
- `llama0.bin` 必须落进高 2 GiB：FSBL 保留 `PSU_DYNAMIC_DDR_CONFIG_EN=1`。
- 300 MHz 时序余量薄（修复版探针 WNS +0.013 ns、WHS +0.010 ns）；不稳先降
  280/270 MHz，不要超频。225 MHz 降频曾经试验，不作为修复手段。
- 写结论标注来源：**实测 / 文档记录 / 估算**。2026-12-15 修复版探针已板级验证
  输出通顺英文（`argmax=74af`、`decodeTk=29871`、串口 `tps ≈ 4.64` 为探针粗口径）；
  40 位生产版比特流完成后再做正式 decode/TTFT/带宽/功耗测量，**不要把探针串口
  `tps` 当正式性能结论**。每次换卡记录 `BOOT.bin`/比特流 MD5、SW6 位置、板卡 rev。
- 不要把旧 llama.cpp 卡（`image.ub` + `bin-fpga/`）与 EdgeLLM 卡混用。

## 工作区状态

2026-12-15：LLaMA EdgeLLM **已修复并板级验证通过**。根因：BD 的 datamover IP
默认 32 位地址、截断 `0x8_0000_0000` 起的模型高段，logits 成 fp16 qNaN；
脚本已改 `c_addr_width=40` 并加 xci 校验。修复版探针上板后
`[dbg logits c407 c38f 444d c107 argmax=74af]`、`decodeTk=29871`、输出通顺英文、
串口 `tps ≈ 4.64`（探针版粗口径）；40 位生产版比特流已在
`build/llama2-7b/vivado/edgellm_rst_bd` 重建完成（`1DCCEFA6…`，WNS +0.015 /
WHS +0.010），生产 BOOT `F370EEAC…` 已写 `LLAMA300` 卡并完成板级验证（两轮
通顺英文对话，生成约 4.1–4.2 tok/s 粗口径，串口 tps 含 prompt 计数）；`[timing]`
分项计时首轮实测纯 decode **4.454 tok/s**（prefill 4.867 s，BOOT `31B7E2B8…` 已写
`LLAMA300` 卡）；确认 `maxToken=1024` 上下文上限；正式实验设计/记录/工具已就绪
（`docs/report/experiments/DESIGN.md`、`prompts_e1/e2.csv`、`E-2026-12-15-timing-split.md`、
`tools/tkz_tokenize.py`、`tools/parse_timing_log.py`、`tools/zcu102_bench.ps1`）；发现并修复 RTL 64 深 `tokenIndex` 队列连写 >64 prefill token 卡死（app 每 token 等 `reg04[15:0]` tokenCnt 递增），BOOT `8A64A523…` 已写 `LLAMA300` 卡并完成 E1 15 轮与 E2 60 轮主结果（E1 中位 4.436 tok/s；E2 中位 4.458 tok/s、范围 4.341–4.485、四类中位 4.369–4.472、long_summary TTFT 中位 58.78 s；全部 `flag=ok`/`eos=1`）；E3 300 MHz 稳定性由 E2 四类各连续 15 轮验证（CV ≤0.60%）；仅 290/280 MHz 降频、功耗与 ReAct 正式实验待做。
仓库已整理并推送至 GitHub `main`（2026-12-16，含远端初始 MIT LICENSE）；
2026-12-14 的约 123 项改动与此后报告/文档整理均已提交。大体积
工作区/模型包由 `.gitignore` 忽略并保留在本地。开始前先 `git status` 看清；
不要用 `git checkout`/`reset`/`clean` 清掉未跟踪的本地产物；
只 stage 自己改的文件，提交需用户明确要求。
