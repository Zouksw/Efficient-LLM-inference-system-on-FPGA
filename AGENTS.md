# AGENTS.md

ZCU102（XCZU9EG）LLM 加速。主线：PS 的 4×A53 跑**裸机**控制程序（无 Linux、
无 llama.cpp），PL 跑 EdgeLLM 的 `DataPath_xN` 整网数据流；当前模型是
LLaMA2-7B AWQ 4-bit。进度以 [PROGRESS.md](PROGRESS.md) 为准，架构与内存图见
[docs/edgellm-zcu102.md](docs/edgellm-zcu102.md)。旧 llama.cpp 线已删除并归档到
[docs/archive/llama-backend/](docs/archive/llama-backend/)，只作历史，不要当当前事实。

## 先读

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
- `qwen/edgellm/`：Qwen3-8B EdgeLLM fork（36 层/GQA/QK-Norm/θ=1e6），
  270 MHz 比特流与卡暂存已具备；已上板到 `QWEN_RT_BOOT`，AXI-Lite 因
  `softReset` 极性挂死，修复脚本已修正、待重跑（方案见
  `qwen/edgellm/docs/bringup-plan.md`）；`qwen/baremetal/` 是旧 Q0 探针支线（历史）。
- `chipdoctor/`：`models/` 14 件 GGUF（约 14.6 GB，不入库）+ `agent/` 工具框架；
  原 `ggml-fpga/`、`deploy/` 已删除。
- `hls/gemv/` 是 M1 v4 历史；`hls4ml/`、`vitisai/` 已移出测试范围；`react/` 独立并行线。
- `专业实践文件/` 含个人信息，禁止提交或外传。

## 数据与忽略规则

- `chipdoctor/models/*.gguf` 约 14.6 GB，是唯一副本（清单/md5 见 `models/MANIFEST.md`），
  **不要删除或提交**。8B 的 Q2_K 在整理时删过，需要时跑 `bash tools/qwen3_8b_fetch.sh`。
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
- 300 MHz 时序余量薄（WNS +0.014 ns、WHS +0.009 ns）；不稳先降 280/270 MHz，
  不要超频。225 MHz 降频试验仍输出 0，但可作为低风险运行点。
- 写结论标注来源：**实测 / 文档记录 / 估算**。板上已到 `Turn: 0`，但 token 输出
  恒为 `<unk>`；串口打印的 `tps` 是坏输出下的循环速度，**不要当性能结论**。每次
  换卡记录 `BOOT.bin`/比特流 MD5、SW6 位置、板卡 rev。
- 不要把旧 llama.cpp 卡（`image.ub` + `bin-fpga/`）与 EdgeLLM 卡混用。

## 工作区状态

2026-12-14：LLaMA EdgeLLM 已上板到 `Turn: 0`，数据/32 层执行已验证，但 argmax
恒 0（`<unk>`）；探针确认最终 logits 是 fp16 qNaN，根因是 BD 的 datamover IP 用了
32 位地址、截断 `0x8_0000_0000` 起的模型高段；脚本已改 `c_addr_width=40` 并加
xci 校验，修复版比特流重建中。Qwen3-8B fork 已上板到 `QWEN_RT_BOOT`，AXI-Lite
因 `softReset` 极性挂死；修复脚本已修正、待重跑。2026-12-14 已将此前约 123 项
改动（含 `AGENTS.md`、`qwen/` 等）分组提交到本地 `main`（未 push）；大体积
工作区/模型包由 `.gitignore` 忽略并保留在本地。开始前先 `git status` 看清；
不要用 `git checkout`/`reset`/`clean` 清掉未跟踪的本地产物；
只 stage 自己改的文件，提交需用户明确要求。
