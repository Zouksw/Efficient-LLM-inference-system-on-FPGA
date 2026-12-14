# EdgeLLM on ZCU102（当前主线）

PS 跑裸机控制程序，PL 跑 EdgeLLM 的整网数据流（`DataPath_xN`）。没有 Linux、
没有 llama.cpp：控制面只有 AXI-Lite 寄存器和 UART。当前主线模型是 LLaMA2-7B
AWQ 4-bit；Qwen3-8B 已独立成 `qwen/edgellm` fork（270 MHz，已上板到
`QWEN_RT_BOOT`；AXI-Lite 因 `softReset` 极性挂死，修复脚本待重跑），
不再靠改 LLaMA 硬编码。

来源：KV260 `llama-fpga` 的 EdgeLLM 应用移植。RTL 来自
`build/tmp/repos/llama-fpga/`（gitignored 的上游 clone），BD 与 FP IP 重建脚本在
`scripts/`。移植报告见 [edgellm/zcu102_app/REPORT.md](../edgellm/zcu102_app/REPORT.md)。

## 架构

| 侧 | 内容 |
|---|---|
| PS（4×A53，裸机） | 读 SD 上的权重/tokenizer，写控制寄存器，轮询输出 token，UART 打印 |
| PL | `DataPath_xN`：QKV/FFN 的 4-bit 权重矩阵乘、KV 管理、LayerNorm/RoPE/softmax 等按 EdgeLLM 原设计 |
| 控制 | `S00_AXIL`（M_AXI_HPM0_FPD），基址 `0x100_0000_0000`，64 KiB |
| 权重通道 | `S_AXI_HP0..HP3_FPD`，4×128-bit，低 2 GiB + 高 2 GiB DDR |
| PL 时钟 | `clk_wiz_0` 299.970015 MHz（输入 PS `pl_clk0` 99.990005 MHz；旧板载 Si570 100 MHz 差分输入已弃用，避免 MMCM 不锁把数据面按在复位）；时序结果以 2026-12-11 复位修正版为准 |

寄存器协议（与 KV260 相同）：

| 偏移 | 访问 | 含义 |
|---|---|---|
| `0x00` | W | `0x0003_0000 \| tok` prefill；`0x0005_0000 \| tok` 最后一个 prefill；`0x0009_0000 \| tok` decode |
| `0x04` | R | bit31 = token ready，bits 30..16 = token id |
| `0x0c` | RW | scratch（写 77 读回） |
| `0x80` | W | 1 = 对 `0x00` 的 token 启动 decode |
| `0xC0` | W | 1 = 重置/开始一轮 |

## 内存与 SD 布局

| 范围 | 用途 |
|---|---|
| `0x0000_0000 - 0x7FFF_FFFF` | 向量、text/data、1.79 GiB `.bss`（含 `region_0` = `llama1.bin`） |
| `0x8_0000_0000 - 0x8_7FFF_FFFF` | `llama0.bin` 原始镜像，运行时 `f_read` 写入 |
| `0x100_0000_0000 + 0..0xFFFF` | EdgeLLM AXI-Lite |

SD 卡（FAT32，单分区，建议 ≥16 GB），根目录：

```
BOOT.bin          FSBL + PMUFW + edgellm bitstream + app ELF
llama0.bin        2,109,472,768 B   sha256 45bb125d…c2c093
llama1.bin        1,915,437,056 B   sha256 7e947c15…294afe
tkz.bin           433,869 B         sha256 50a52ef8…ece361
```

三件模型在 `build/tmp/edgellm/kv260_sd/llama_sd_k260/`（约 3.8 GB，不入库）。
`llama0.bin` 必须落在高 2 GiB：FSBL 必须开 `PSU_DYNAMIC_DDR_CONFIG_EN=1`，
否则高 DDR 可能没训练完。

## 目录

| 路径 | 内容 |
|---|---|
| `edgellm/zcu102_app/src/` | `zcu102_sdk.c`、`lscript.ld`、平台桩 |
| `edgellm/zcu102_app/scripts/` | `create_platform.py`、`create_app.py`、`make_boot_bin.ps1` |
| `edgellm/zcu102_app/bif/BOOT.bif` | BIF 模板（脚本会生成绝对路径版本） |
| `build/export/edgellm_bd.xsa` | BD 导出（1,081,664 B） |
| `build/export/edgellm_300mhz.bit` | 300 MHz 比特流（26,510,998 B） |
| `scripts/create_bd_edgellm_zcu102.tcl` | 用上游 RTL 重建 BD（300 MHz） |
| `scripts/create_fp_ips_zcu102.tcl` | 为 `xczu9eg-ffvb1156-2-e` 重建 KV260 FP IP/DataMover |
| `build/tmp/edgellm/` | 旧构建工作区与报告（gitignored，仅作证据） |

## 构建

### 0. 环境

```bat
call F:\FPGA\scripts\vitis_app_env.bat
```

只用 G: 的 Vitis Unified 2026.1.1（含 `aarch64-none-elf-gcc`）。E:\Vivado\2026.1
是 Vivado + Vitis-for-HLS，没有嵌入式工具链，不要混用。

### 1. 平台 + BSP + FSBL/PMUFW

```bat
vitis -s F:\FPGA\edgellm\zcu102_app\scripts\create_platform.py
```

期望 `PLATFORM_SETUP_OK`。平台 `zcu102_edgellm` 来自 `build/export/edgellm_bd.xsa`，
domain `standalone_psu_cortexa53_0`，UART0 作 stdout/stdin，`xilffs.fs_interface=SD`。

### 2. 应用

```bat
vitis -s F:\FPGA\edgellm\zcu102_app\scripts\create_app.py
```

期望 `APP_BUILD_OK` 和 `ELF=…`。若报 workspace 被占用，先停掉残留的 Vitis
`java` 进程并删除 `ws\_ide\.wsdata\.lock`；也可以给应用单独的工作区，但要用
`ZCU102_XPFM` 指到平台的 `.xpfm`。

### 3. BOOT.bin

```powershell
pwsh -File F:\FPGA\edgellm\zcu102_app\scripts\make_boot_bin.ps1 `
  -Elf F:\FPGA\edgellm\zcu102_app\ws\zcu102_edgellm_app\build\zcu102_edgellm_app.elf `
  -Bit F:\FPGA\build\export\edgellm_300mhz.bit
```

FSBL/PMUFW 默认取平台导出的件，必须与 EdgeLLM XSA 同源，不要拿 Qwen 的 FSBL 混用。
`bootgen` 用 G: 树里的 2026.1.1。

## 启动

| 项 | 设置 |
|---|---|
| SD 槽 | J100 |
| 启动模式 | SW6[4:1] = 1110：**仅 1 号 ON**，2/3/4 OFF |
| 串口 | J83 micro-USB，CP2108 port0 = PS UART0，115200 8N1（不是 J2） |

预期串口：

```
Hello World
Successfully ran Hello World application
EdgeLLM ZCU102: EDGELLM_BASE_ADDR = 0x1000000000
region_0: 0x..., 1915437056 B
region_1: 0x800000000, 2109472768 B
High DDR probe OK
77 / 77 / 77
Loading LLama2-7B...
Load Finish!
Init tokenizer...
Init Finish!
Sort Finish!
Turn: 0, User Prompt:
```

FSBL 要清零 1.79 GiB `.bss`，`Hello World` 之前会有明显停顿，不是死机。

## 当前状态（2026-12-14）

- 生产版 300 MHz：`build/export/edgellm_300mhz.bit` 26,510,998 B，
  MD5 `36F244B5E6D07EE92FD407B133AC5473`；XSA 4,625,037 B，MD5
  `6E5A1B23CFC9DA5157F5B634FE24A97B`；WNS +0.014 / WHS +0.009。
- 应用/BOOT：基线 ELF 673,168 B；clock-test ELF 674,256 B；探针 ELF
  674,280 B（MD5 `39F52C36…`）。clock-test `BOOT.bin` 27,002,824 B，
  MD5 `A56390D57282B342F07AF7D6F7B4A8A7`，已写新卡 `ZCU102`；探针
  `BOOT.bin` 27,002,824 B，MD5 `242DD8E932BEC94BC783139C9335EC38`，
  已写旧 `LLAMA300` 卡。
- 调试探针：`DataPath_xN_debug.v` + `create_bd_edgellm_debug.tcl`，
  AXI-Lite `0x28..0x38` 抓前 4 个 tag-35 logits 和 `sample_argmax`；
  `edgellm_dbg_300mhz.bit` 26,510,998 B，MD5 `7298DFCA…`，WNS +0.020 /
  WHS +0.004；XSA 4,779,402 B，MD5 `3F31171B…`。
- 上板：已到 `Turn: 0`。`LOAD0/1` 读满、`BANK0/1_SUM` 与主机一致、
  prompt 编码合法、`maxLayer=31`；但 argmax 恒 0（token 0 = `<unk>`）。
  225 MHz 降时钟试验同样为 0。
- **根因（2026-12-14 定位）**：BD 重建 `AxiDatamover128b40` 时漏设
  `c_addr_width`，IP 5.1 默认 32 位；网表是 40 位寻址（第一段模型在
  `0x8_0000_0000`，命令字 `[71:32]` 是地址），`[39:32]` 被截断后所有高段
  读都别名回低 DDR，模型前 16 层和 embedding 全部读错，最终 tag-35 logits
  为 fp16 qNaN（探针实测 `7e00 7e00 7e00 7e00`），argmax 恒 0。
  KV260 原版 `.xci` 的 `c_addr_width=40`、生成值 MM2S/S2MM 都是 40。
  数据/布局已复核：first half `0x7DBC0000`、second half `0x722B4000` 与
  `llama0.bin`/`llama1.bin` 字节数逐字节相等。
  `create_bd_edgellm_zcu102.tcl` / `create_bd_edgellm_debug.tcl` 已加
  `CONFIG.c_addr_width {40}` 和 xci 生成值校验，修复版重建中。未到正常文本，
  **无 tok/s、带宽、功耗数据**。

## 风险与待办

1. **修复版比特流**：`c_addr_width=40` 后重建 `edgellm_dbg_bd`（探针版，
   校验日志应出现 `EDGELLM_DATAMOVER_ADDR_WIDTH_40=1`），重打探针 BOOT，
   确认 `[dbg logits]` 不再是 `7e00` 且输出不再是 `<unk>`；随后重建生产版。
2. **板上输出仍为 0 的排查已结束**：探针实测 logits 为 NaN，根因是
   datamover 地址截断，不是 sampler/RMSNorm/lm_head 算术。修复后若仍有
   异常，再沿 residual → final RMSNorm → lm_head 查。
3. **300 MHz 余量薄**：生产版 WNS +0.014 / WHS +0.009；探针版 WNS +0.020 /
   WHS **+0.004**。PL 时钟由 PS `pl_clk0` 经 clk_wiz 提供（不是板载 Si570）。
   225 MHz 降频试验未改善，但若后续需要时序余量，先重建 280/270 MHz，不要超频。
4. **LLaMA2-7B 硬编码**：32 层、32 头、32000 vocab、无 GQA；Qwen3-8B 走
   `qwen/edgellm` fork（270 MHz；上板/复位状态见
   `qwen/edgellm/docs/bringup-plan.md`），不要直接换 LLaMA 权重。v5 GEMV /
   tiled GEMM 与 EdgeLLM 数据流不兼容，不能混着接。
5. **模型/卡**：KV260 LLaMA2-7B AWQ 包四件已在新卡 `ZCU102` 和旧
   `LLAMA300` 探针卡验证。新卡是干净 clock-test 卡（在板上）；旧卡已清成
   干净的 LLaMA 探针卡（四件，probe BOOT `242DD8E9…`，MD5 全验）。
   Qwen 的旧卡副本已删除，规范副本在 `build/sd_candidate/qwen_dp`。
