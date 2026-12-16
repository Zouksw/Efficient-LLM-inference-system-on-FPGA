# EdgeLLM on ZCU102（当前主线）

PS 跑裸机控制程序，PL 跑 EdgeLLM 的整网数据流（`DataPath_xN`）。没有 Linux、
没有 llama.cpp：控制面只有 AXI-Lite 寄存器和 UART。当前主线模型是 LLaMA2-7B
AWQ 4-bit；本轮只聚焦 LLaMA2-7B 在 ZCU102 上的裸机部署与验证。

来源：KV260 `llama-fpga` 的 EdgeLLM 应用移植。RTL 来自
`build/tmp/repos/llama-fpga/`（gitignored 的上游 clone），BD 与 FP IP 重建脚本在
`scripts/`。移植报告见 [edgellm/zcu102_app/REPORT.md](../edgellm/zcu102_app/REPORT.md)。

## 架构

> 重要度：★★★ 核心｜寄存器协议、4×HP/40-bit、时钟复位；细节见报告 §4、§7.4。

| 侧 | 内容 |
|---|---|
| PS（4×A53，裸机） | 读 SD 上的权重/tokenizer，写控制寄存器，轮询输出 token，UART 打印 |
| PL | `DataPath_xN`：AWQ W4A16 g128 的 4-bit 权重矩阵乘（scale/zero 解包与 FP32 跨组累加）、KV8 量化管理、RMSNorm/RoPE/FP16 softmax、FP16 embedding 旁路、硬件 greedy 采样 |
| 控制 | `S00_AXIL`（M_AXI_HPM0_FPD），基址 `0x100_0000_0000`；本地 BD range 64 KiB，RTL 只解码 `addr[9:0]`（有效 1 KiB 窗口） |
| 权重通道 | 上游 KV260 BD 映射 `S_AXI_HP0/HP2/HP3/HPC0_FPD`，本 ZCU102 适配映射 `S_AXI_HP0..HP3_FPD`；4×128-bit，40-bit 地址（4×`AxiDatamover128b40`），低 2 GiB + 高 2 GiB DDR |
| PL 时钟 | `clk_wiz_0` 299.970015 MHz（PS `pl_clk0` 99.990005 MHz 倍频；上游 KV260 无 `clk_wiz`，直接 `pl_clk0≈299.997 MHz`；旧板载 Si570 100 MHz 已弃用）；时序结果以 2026-12-15 40 位生产版为准（WNS +0.015 / WHS +0.010），修复版探针与生产版板级验证见下 |

寄存器协议（KV260 / zcu104_ps_pl 相同；本地探针 RTL 额外提供 `0x28–0x38` debug 读）：

| 偏移 | 访问 | 含义 |
|---|---|---|
| `0x00` | W | `0x0003_0000 \| tok` prefill；`0x0005_0000 \| tok` 最后一个 prefill；`0x0009_0000 \| tok` decode（写 token 即触发，不依赖 `0x80`） |
| `0x04` | R | bit31 = sticky argMaxVld，bits 30..16 = argMaxIndex（15-bit legacy，PS 取 token 用此字段）；bits 15..0 = delayed `tokenCnt`（10-bit 位置/计数，1024 回绕） |
| `0x08` | R | bit0 = prefill active |
| `0x0c` | RW | testReg（写 77 读回）；`0x44` 为只读 magic=77 |
| `0x10` | W/R | 写 `destTokenCnt` 用于硬件 timer 比较；读 `timer` |
| `0x20` | R | bits 7..0 = layerCnt（0..31 回绕） |
| `0x24` | W | bits 1..0 = `cmdSel`（LLaMA2/kv260 配置固定无效，值 0） |
| `0x28–0x38` | R | 本地 debug 探针：前 4 个 tag-35 logits 与 sampled argmax（非原始协议） |
| `0x80` | W | 1 = 清 latched argMaxVld/argMaxIndex（**不是**启动 decode；decode 由 `0x0009_0000\|tok` 触发） |
| `0xC0` | W | 1 = 软复位：约 4 周期自清脉冲 + 64 周期 delay 产生 active-low `softReset`，经 AND+`proc_sys_reset_0` 复位数据面逻辑/计数；**不擦除 DRAM 中的 KV cache** |

## 内存与 SD 布局

> 重要度：★★★ 核心｜4,024,909,824 B 布局、AddressRemap 边界与两段 DDR 落位；位级细节见报告 §5。

| 范围 | 用途 |
|---|---|
| `0x0000_0000 - 0x7FFF_FFFF` | 向量、text/data、1.79 GiB `.bss`（含 `region_0` 暂存数组；实际 `llama1.bin` 写入 `0x36000`，不是 `&region_0`） |
| `0x8_0000_0000 - 0x8_7FFF_FFFF` | `llama0.bin` 原始镜像，运行时 `f_read` 写入 |
| `0x100_0000_0000 + 0..0xFFFF` | EdgeLLM AXI-Lite |

SD 卡（FAT32，单分区，建议 ≥16 GB），根目录：

```
BOOT.bin          FSBL + PMUFW + edgellm bitstream + app ELF
llama0.bin        2,109,472,768 B = 0x7DBC0000   sha256 45bb125d…c2c093
llama1.bin        1,915,437,056 B = 0x722B4000   sha256 7e947c15…294afe
tkz.bin           433,869 B                      sha256 50a52ef8…ece361
```

三件模型在 `build/tmp/edgellm/kv260_sd/llama_sd_k260/`（约 3.8 GB，不入库）。
模型文件总计 4,024,909,824 B = `0xEFE74000`：

- `llama0.bin`：FP16 embedding（32,000×4096×2 = 262,144,000 B，未量化）+
  第 0–15 层；每层 115,458,048 B = `0x6E1C000`，含 32 头 Q/K/V 权重与
  KV8 预留（每层 8,650,752 B，全模型 264 MiB）。
- `llama1.bin`：第 16–31 层 + final norm（8,192 B）+ lm_head（68,100,096 B）。
- 权重格式：AWQ W4A16 g128；Q/K/V/O/gate/lm_head 走 dense 4-row 交错格式
  （平均 2,128 B/行），`up_proj`/`down_proj` 走 20-bit sparse pack
  （2,176 B/行）；每段按 8 KiB page 对齐并在页内做 4 路 DMA 去交织。
- `llama0.bin` 必须落在高 2 GiB：`0x8_0000_0000`；`llama1.bin` 落在低 DDR
  的 `0x36000`（`SECOND_BANK_BASE`，不是 `&region_0` 起始地址）。网表
  `AddressRemap` 硬编码逻辑边界 `0x7DBC0000`：小于它 `→ 0x8_0000_0000 + addr`，
  大于等于 `→ 0x36000 + (addr - 0x7DBC0000)`；改 bank 大小/链接布局会直接破坏该映射。
  FSBL 必须开 `PSU_DYNAMIC_DDR_CONFIG_EN=1`（本地要求），否则高 DDR 可能没训练完。
- 运行时：prefill 每写一个 token 等 `0x04[15:0]` tokenCnt 递增再写下一个（防止 64 深无背压 `tokenIndex` FIFO 溢出，>64 prompt token 必需；否则会挂死）；最后 token 写 `0x0005`。首个输出轮询 `0x04` bit31；decode 写 `0x0009_0000|tok` 触发，再写 `0x80=1` 清 argMaxVld；`[timing]` 分项计时见报告 §7.6。

## 部署优化要点（上游代码核实）

> 重要度：★★★ 核心｜与报告 §6.9 逐项对账；AWQ/KV8/精度分层速查。

| 优化 | 上游实现/证据 | 在本设计的落地 |
|---|---|---|
| 裸机独占 DDR | KV260 SDK 直接读 SD 到 PS DDR，无 Linux；`llama0/1` 占 4.02 GB 级 | `zcu102_sdk.c` + `lscript.ld`：低 2 GiB 代码/`llama1`，高 2 GiB `llama0` |
| 4×128-bit HP @300 MHz | KV260：HP0/HP2/HP3/HPC0 + 4×`AxiDatamover128b40`（40-bit 地址）；论文 19.2 GB/s 对齐 DDR | ZCU102：HP0..3 + `clk_wiz_0` 299.970 MHz；40 位 datamover 修复见上 |
| AWQ W4A16 g128 总线对齐 | `model2bin.py`：dense 4-row 交错（2,128 B/行）、`up/down` 20-bit sparse（2,176 B/行）；8 KiB page + 4 路去交织 | 直接复用 KV260 `llama0/1.bin` 与 `AddressRemap` |
| KV8 片上量化 + 16-token 打包 | `FindRange`/`GetScaleZero`/`LinearQuant` + `KvScaleZeroPacker`；1024 ctx 预留 264 MiB；前 16 token sz 走片上 FIFO | RTL 原样复用；`KvScaleZeroPacker` 按 512-bit 写回 |
| head-wise 融合 attention | `AttnSubMod`；论文 §V-A：RoPE/softmax/KV 量化藏在稠密 DOT 后；隐状态不出片 | 原样复用；prefill 有 first-token/last-layer/`noSzFromMem` 分支 |
| 128-lane FP16 DOT | `MulAddSGNew` 4×32-lane，bank 内 FP16 加法树 → `Fp32AccEngine`（FP32 scale/累加，`fp32acc22`）→ FP16 | 综合 304 DSP；`fp16acc16` 只在 QK/softmax，不在 GEMV 主链 |
| 硬件 greedy sampler | `GreedySampler` 只吃 tag-35 logits，argmax 存 AXI-Lite sticky `argMaxVldLock` | logits 不出 PL；PS 写 `0x80=1` 清锁存 |

完整代码级拆解与逐项流量账见 `docs/report/REPORT.md` §5–§6 与 §6.9。

## 目录

> 重要度：★ 参考｜路径速查。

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

> 重要度：★★ 支撑｜复现时按步骤执行；完整构建与缺陷分析见报告 §8。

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

FSBL/PMUFW 默认取平台导出的件，必须与 EdgeLLM XSA 同源，不要与其他平台/旧实验的 FSBL 混用。
`bootgen` 用 G: 树里的 2026.1.1。

## 启动

> 重要度：★★ 支撑｜制卡与串口操作；上板速查见 docs/board-guide.md。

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

## 当前状态（2026-12-15，修复版板级验证通过）

> 重要度：★★ 支撑｜当前板级事实与产物哈希；评测主结果见报告 §10。

- **板级验证（2026-12-15 实测，修复版探针 BOOT `4F825F4E…`，`LLAMA300` 卡）**：

  ```
  [dbg first reg04=0xf4af000b layerCnt=0 maxLayer=31 prefill=0 decodeTk=29871]
  [dbg logits c407 c38f 444d c107 argmax=74af]
  LLM Response:
    Hello! *smiling* It's nice to meet you. everyone! How are you today?
    Is there something I can help you with or would you like to chat?
  </s>
  Elapsed PS 10569693 us, tps 4.635896, total token: 49
  ```

  `argmax=0x74af` = 29871 = `▁Hello`，与 `decodeTk=29871` 一致；前四个 logits
  `c407 c38f 444d c107` 是有限 fp16（约 −4.03 / −3.78 / +4.30 / −2.51），不再是
  `7e00`（qNaN）；输出通顺英文，`tps ≈ 4.64`（探针版）。
- **生产版板级验证（2026-12-15 实测，生产 BOOT `F370EEAC…`，`LLAMA300` 卡）**：
  - Turn 0（`你好，介绍一下你自己`，n=23）：`reg04=0xf4af0017`、
    `decodeTk=29871`，输出“Hello! I'm LLaMA, an AI assistant developed by
    Meta AI …”通顺英文，正常在 `</s>` 结束；`Elapsed PS 59741533 us,
    tps 4.485991, total token: 268`。
  - Turn 1（`在网上搜集有关deepseek的信息`，n=24）：`reg04=0xf4af0018`、
    `decodeTk=29871`，多段英文列表回答并以 `</s>` 结束；`Elapsed PS
    146211818 us, tps 4.390890, total token: 642`。
  - `[dbg logits 0000 … argmax=0000]` 在生产网表上正常：生产 `DataPath_xN.v`
    没有 `0x28..0x38` 探针寄存器（读未映射地址为 0），正确性看输出文本和
    `reg04[30:16]=0x74af=29871`。
  - `total token` = prompt + 生成（含 EOS）；生成速率约 **4.10 tok/s**
    （245 tokens / 59.74 s）与 **4.23 tok/s**（618 tokens / 146.21 s）；串口
    `tps` = (n+gen)/elapsed 含 prompt 计数，**未拆分 TTFT/prefill/decode**，
    不是纯 decode 性能结论。
- 生产版 300 MHz（2026-12-15 16:48 重建，40 位 datamover）：
  `build/export/edgellm_300mhz.bit` 26,510,998 B，MD5
  `1DCCEFA65092BE4E8746F5E0302423EE`；XSA 4,641,969 B，MD5
  `4B3E2BF49B4FF7AF45ECF5AB67AECAE5`；`EDGELLM_RESULT=OK`，
  WNS **+0.015** / WHS **+0.010**，`All user specified timing constraints are met`，
  DRC 0 Error；xci 生成值 `C_M_AXI_MM2S/S2MM_ADDR_WIDTH=40`。12-11 旧版
  （`36F244B5…`/`6E5A1B23…`，32 位 datamover，WNS +0.014/WHS +0.009）已弃用，
  归档在 `edgellm_rst_bd/archive_20261214_pre_fix/`。
- 应用/BOOT：基线 ELF 673,168 B；clock-test ELF 674,256 B；探针/生产共用
  app ELF 674,280 B（MD5 `39F52C36…`）。clock-test `BOOT.bin` 27,002,824 B，
  MD5 `A56390D57282B342F07AF7D6F7B4A8A7`（保存在 `edgellm/zcu102_app/sd/`）；
  探针 BOOT：修复前 `242DD8E9…`、修复后 `4F825F4E2E4531035315A5520EADBC5F`
  （已板级验证）；生产 BOOT `F370EEAC49A95C679B40F077692F96EC`
  （27,002,824 B，`edgellm/zcu102_app/out/BOOT.bin`；2026-12-15 16:49 已写
  `LLAMA300` 卡并复核四件 MD5 全对，随后上板验证通过）。用探针 bit
  重打可精确复现 `4F825F4E…`、用生产 bit 重打精确复现 `F370EEAC…`，
  证明 BOOT 组装确定性且除 bitstream 外无其他变化。
  修复版探针（`LLAMA300` 卡，BOOT `4F825F4E…`）已于 2026-12-15
  板级验证通过：`argmax=74af`、`decodeTk=29871`、输出通顺英文；串口 `tps ≈ 4.64`
  是探针版粗口径。
- **计时拆分版（2026-12-15 晚）**：`zcu102_sdk.c` 加 `[timing]` 行，把
  encode / prefill / decode 分开：`encode_us`、`prefill_us`（prompt 喂入到首
  token 就绪）、`decode_us`（首 token 到结束）、`gen_tokens`、`decode_steps`
  （= gen_tokens−1）、`prefill_tps`、`decode_tps`（纯 decode）；比特流不变
  （`1DCCEFA6…`）。首版 ELF 678,776 B `840E9D4B…`、BOOT `31B7E2B8…`
  （27,006,920 B）已写 `LLAMA300` 卡并实测首轮：
  `[timing] encode_us=363 prefill_us=4867148 decode_us=54786275 prompt_tokens=23
  gen_tokens=245 decode_steps=244 prefill_tps=4.726 decode_tps=4.454`（n=1，纯
  decode **4.454 tok/s**）。同轮 Turn 1（n=31）在约 993 token 后持续输出 `\t`
  → 确认 `maxToken=1024` 上下文上限，实验须满足 `prompt+gen ≤ 1024`。
  随后 `MAX_PROMPT_LEN` 64→2048 字符重编：ELF 678,776 B `CBCA4822…`、BOOT
  `302C6699…`（27,006,920 B）。E1 首轮暴露 RTL `tokenIndex` 64 深无背压队列：连写
  >64 prefill token 溢出卡死（T128 n=127 实测）；app prefill 循环加流控（每写一个
  token 等 `reg04[15:0]` tokenCnt 递增）后为 ELF 678,880 B `D1B12617…`、BOOT
  `8A64A523…`（27,006,920 B，已写 `LLAMA300` 卡），E1 15 轮复测全部通过。
  随后在该 BOOT 上完成 E2 主结果（4 类 ×5 条 ×3=60 轮，60/60 `flag=ok`/`eos=1`）：
  纯 decode 中位 4.458 tok/s（范围 4.341–4.485，四类中位 4.369–4.472），
  long_summary（n=218–329）TTFT 中位 58.780 s；E2 四类各连续 15 轮同时验证
  E3 300 MHz 稳定性（CV 0.18–0.60%、无挂死/LOAD 错误）。
  实验设计/记录/工具/结果见 `docs/report/experiments/DESIGN.md`、
  `E-2026-12-15-timing-split.md`、`prompts_e1.csv`、`prompts_e2.csv`、`results_e1.csv`、
  `results_e2.csv`、`tools/tkz_tokenize.py`、`tools/parse_timing_log.py`、`tools/zcu102_bench.ps1`。
- 调试探针：`DataPath_xN_debug.v` + `create_bd_edgellm_debug.tcl`，
  AXI-Lite `0x28..0x38` 抓前 4 个 tag-35 logits 和 `sample_argmax`。
  修复前 `edgellm_dbg_300mhz.bit` MD5 `7298DFCA…`、WNS +0.020 / WHS +0.004；
  **修复后**（2026-12-14 22:49）`EDGELLM_RESULT=OK`，WNS **+0.013** /
  WHS **+0.010**，`All user specified timing constraints are met`；
  bit 26,510,998 B，MD5 `5FDAEA4AEBB7A26DEA6408CECF8B2F17`；XSA 4,611,810 B，
  MD5 `004F762A593EB241A7E842D98F994D92`。xci 实测
  `C_M_AXI_MM2S/S2MM_ADDR_WIDTH=40`。旧产物在
  `build/llama2-7b/vivado/edgellm_dbg_bd/archive_20261214_pre_fix/`。
- 修复前上板：到 `Turn: 0`，`LOAD0/1` 读满、`BANK0/1_SUM` 与主机一致、
  prompt 编码合法、`maxLayer=31`；但 argmax 恒 0（token 0 = `<unk>`），
  225 MHz 降时钟试验同样为 0。探针读出 `[dbg logits 7e00 7e00 7e00 7e00
  argmax=0000]`。
- **根因（2026-12-14 定位，12-15 板级确认）**：BD 重建 `AxiDatamover128b40`
  时漏设 `c_addr_width`，IP 5.1 默认 32 位；网表是 40 位寻址（第一段模型在
  `0x8_0000_0000`，命令字 `[71:32]` 是地址），`[39:32]` 被截断后所有高段
  读都别名回低 DDR，模型前 16 层和 embedding 全部读错，最终 tag-35 logits
  为 fp16 qNaN（探针实测 `7e00`），argmax 恒 0。KV260 原版 `.xci` 的
  `c_addr_width=40`、生成值 MM2S/S2MM 都是 40；生成端口对照：旧生产版
  `araddr[31:0]`/`cmd_tdata[71:0]`/`ADDR_WIDTH 32`，修复版
  `araddr[39:0]`/`cmd_tdata[79:0]`/`ADDR_WIDTH 40`。数据/布局已复核：
  first half `0x7DBC0000`、second half `0x722B4000` 与 `llama0.bin`/
  `llama1.bin` 字节数逐字节相等。`create_bd_edgellm_zcu102.tcl` /
  `create_bd_edgellm_debug.tcl` 已加 `CONFIG.c_addr_width {40}` 和 xci
  生成值校验。**带宽/功耗数据仍未测**。

## 风险与待办

> 重要度：★★ 支撑｜已知风险与后续测量边界；与报告 §11 对齐。

1. **生产版已板级验证，性能测量待补**：`build/export/edgellm_300mhz.bit`
   （`1DCCEFA6…`）与 XSA（`4B3E2BF4…`）已更新，生产 BOOT `F370EEAC…` 已写入
   `LLAMA300` 卡并完成两轮对话验证（通顺英文、`</s>` 正常结束）。计时拆分版
   BOOT `31B7E2B8…` 已写卡，上板看 `[timing]` 行取分项计时，再补带宽/功耗数据。
2. **修复已确认**：探针实测 logits 有限、`argmax=74af`、`decodeTk=29871`、
   输出通顺英文；无需再沿 residual → RMSNorm → lm_head 排查。
3. **300 MHz 余量薄**：修复版生产版 WNS **+0.015** / WHS **+0.010**；修复版探针
   WNS +0.013 / WHS +0.010。PL 时钟由 PS `pl_clk0`
   经 clk_wiz 提供（不是板载 Si570）。225 MHz 降频试验未改善坏输出，但若后续需要
   时序余量，先重建 280/270 MHz，不要超频。
4. **LLaMA2-7B 硬编码**：32 层、32 头、32000 vocab、无 GQA；本轮只部署
   LLaMA2-7B，不直接换权重。v5 GEMV / tiled GEMM 与 EdgeLLM 数据流不兼容，
   不能混着接。
5. **模型/卡**：KV260 LLaMA2-7B AWQ 包三件（`llama0.bin`/`llama1.bin`/`tkz.bin`）
   已在 `LLAMA300` 卡验证，并写入修复版探针 BOOT `4F825F4E…`；2026-12-15 已在
   该卡完成板级验证。`ZCU102` 卡是旧实验卡，正式生产测试前需按 LLaMA 四件重新
   制卡并复核 MD5。
