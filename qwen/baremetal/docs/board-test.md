# Qwen3-8B EdgeLLM 板上测试（270 MHz）

> 状态：2026-12-14 20:1x 已把五件套写入 `ZCU102` 16 GB 卡（FAT32，读卡器 `I:`），
> 卡上 MD5 与 `bootgen -read` 分区均已复核；20:5x 首次上板，FSBL/应用启动到
> `axi_base=0x1000000000` 后挂死（`softReset` 极性，见 §4.1）。修复版
> `qwen_270mhz_resetfix.bit/.xsa` 已于 2026-12-15 产出（WNS +0.186 / WHS +0.010），
> 并已生成 resetfix `BOOT.bin`（MD5 `79E907BB…`）写入 `I:`（`ZCU102`）卡，待上板。
> **尚无有效 token 输出。**

## 1. 卡上内容

| 文件 | 字节 | MD5 |
|---|---:|---|
| `BOOT.bin` | 26,961,864 | `BC517F78DFA67DB4100505AAE1D87E25` |
| `qwen_core0.bin` | 2,032,594,944 | `AFE3C45B376B73370FC4E99215D0D9BD` |
| `qwen_core1.bin` | 2,032,594,944 | `3D2BD60CF8A6B166C26B09BCF3BDF207` |
| `qwen_embed_fp16.bin` | 1,244,659,712 | `64A4DCD8BACDF39C8149D9CDEB1173AE` |
| `tokenizer.bin` | 4,263,377 | `8EE49E4CD24801E8A0942E9E56B318C0` |

`bootgen -read BOOT.bin` 的分区：

```text
PARTITION HEADER TABLE (fsbl.elf.0)        partition_num 0
PARTITION HEADER TABLE (qwen_270mhz.bit.0) partition_num 1  checksum fecf786b
PARTITION HEADER TABLE (qwen_dp.elf.0)     partition_num 2  checksum 0d49ea70
```

卡根目录另有 `llama0.bin` / `llama1.bin` / `tkz.bin`；Qwen app 只打开自己的
五件，不会读它们。

## 2. 板上设置

- 卡插 **J100**；SW6[4:1] = `1110`（仅 1 号 ON）；12 V 接 J52。
- 串口 **J83 port0**（CP2108 interface 0，`COM9`），115200 8N1。
- 不需要键盘输入：app 自动跑固定 prompt
  `Give me a short introduction to FPGA.`，生成到 EOS 或上限。

## 3. 期望输出（按顺序）

```text
QWEN_RT_BOOT
link_base=0x79270000
core0_ddr=0x00000000 core1_ddr=0x800000000
axi_base=0x1000000000
magic=77(0x4d) test=0x5a5a1234
sd=mounted
SD_LOAD_OK core0=2032594944 core1=2032594944 ms=<t>
QWEN_RT_LOAD core0=2032594944 core1=2032594944 embed=1244659712 tokz=4263377 ms=<t>
prompt_tokens=<n>
  p[0]=... p[1]=...
QWEN_RT_STEP n=0 token=<id> ms=<t>
QWEN_RT_STEP n=1 token=<id> ms=<t>
...
QWEN_RT_TEXT <生成文本>
QWEN_RT_DONE tokens=<n> ms=<t> reason=<eos|limit>
```

记录：完整串口日志、`ms=`（prefill 与每 token）、`QWEN_RT_TEXT`、是否
`reason=eos`。`ms` 是 PS 侧 `XTime` 计时，包含 UART 打印；正式 tok/s 要
用 `QWEN_RT_DONE` 的 `ms` 和 `tokens` 另算，并注明口径。

## 4. 失败对照

| 现象 | 先查 |
|---|---|
| 无任何输出 | J83 port0/COM9、115200、SW6、J100、12 V |
| 停在 FSBL/`High DDR probe OK` 前 | 比特流 270 MHz 是否装进 BOOT、FSBL 是否 qwen270 平台 |
| 打印 `axi_base=0x1000000000` 后卡死 | **2026-12-14 实测**：Qwen 网表 `softReset` 高有效，BD 却按低有效 AND；`proc_sys_reset_0` 一直复位 AXI-Lite。修复版 `qwen_270mhz_resetfix.bit` 已于 2026-12-15 产出；用 `finalize_card.ps1` 显式 `-Bit/-Xsa/-Platform/-BitLog` 出卡（见 `qwen/edgellm/docs/bringup-plan.md` §7）。若仍挂，先确认 BOOT 里的 bit 确是 resetfix（`bootgen -read`） |
| `QWEN_RT_FAIL reason=axi_probe` | PL 未配置/时钟未起/AXI-Lite 基址 `0x1000000000` |
| `reason=fatfs_mount` | 卡是否 FAT32 单分区、根目录五件 |
| `reason=load_core0/1` | 文件名/LFN、`qwen_core0/1.bin` 大小、FAT 读错误 |
| `embed size=... want=1244659712` | 卡上 `qwen_embed_fp16.bin` 不对 |
| `reason=tokenizer_init` | `tokenizer.bin` 不对 |
| `prefill_timeout` / `decode_timeout` | 数据面、270 MHz 时序、`0x88` argmax 路径 |
| 输出乱码/重复 | 串口回显、波特率、GND |

### 2026-12-14 首次板上运行（失败，已定位）

```text
Zynq MP First Stage Boot Loader
Release 2026.1   Dec 12 2026  -  19:57:14

QWEN_RT_BOOT
link_base=0x79270000
core0_ddr=0x00000000 core1_ddr=0x800000000
axi_base=0x1000000000          <- 停在这里，magic 不出现
```

根因不是 SD/PS，而是 Qwen 网表的 `softReset` 极性：

- `qwen/edgellm/scala/.../EdgeLLMInst.scala:70` 用
  `resetLowPolarity = false`，生成 `DataPath_xN.v:3623`
  `assign resetOut = resetDly;` → `softReset` 空闲 0、0xC0 时脉冲 1（高有效）。
- Qwen BD 原先照抄 LLaMA：`softReset AND pl_resetn0` 直接进
  `proc_sys_reset_0/ext_reset_in`（低有效）。空闲 AND=0，复位一直有效，
  `datapath_0/S00_ARESETN=0`，AXI-Lite 不响应。
- 修复：BD 加 `util_vector_logic_1`（NOT）再 AND；RTL 不动。
  重建脚本 `qwen/edgellm/scripts/rebuild_reset_fix_qwen.tcl`。首跑
  （2026-12-14 21:00–21:23）在 `disconnect_bd_net -net ...` 上报
  `ERROR: [Common 17-158] 'net' can only be specified once`；第二次启动的
  shell 30 s 超时被杀，Vivado 残留卡在 `wait_on_run synth_1`（NOT 的 OOC
  run 停在 `Queued...`）。脚本改为幂等并 reset 该 OOC run 后，2026-12-15
  11:54–14:05 跑完：`QWEN_RESULT=OK`、`QWEN_TIMING_MET=1 wns=0.186
  whs=0.010`，输出 `qwen_270mhz_resetfix.bit`（MD5 `AE9EAECA…`）与
  `.xsa`（MD5 `2084B4BE…`）；日志
  `build/qwen3-8b/baremetal/qwen_bit270_resetfix.log`。

### 修复版重建与验收（bit/XSA 已出并写卡，待上板）

重建脚本约需 8 GB 内存，不要和其他 Vivado 构建并行：

```powershell
vivado -mode batch -source qwen\edgellm\scripts\rebuild_reset_fix_qwen.tcl
```

已见日志：`QWEN_PATCH_ALREADY_APPLIED`、`QWEN_PATCH_RSTPOL ... =0`、
`QWEN_SYNTH/IMPL ... 100%`、`QWEN_TIMING_MET=1`、`QWEN_RESULT=OK`；
已输出 `qwen_270mhz_resetfix.bit/.xsa`。

2026-12-15 已出卡并写卡：`finalize_card.ps1` → 平台 `zcu102_qwen270_resetfix`、
ELF 680,880 B、`BOOT.bin` 26,961,864 B MD5 `79E907BB34FBF8061503CD790BEA9F8A`
（`bootgen -read` 分区 `fsbl.elf.0`、`qwen_270mhz_resetfix.bit.0`、
`qwen_dp.elf.0`）、暂存 `build/sd_candidate/qwen_dp_resetfix`；`I:` 卡上
`BOOT.bin` 已替换并复核 MD5，其余四件卡上 MD5 与新暂存一致。
重出 `BOOT.bin` 时必须显式传 `-Bit/-Xsa/-Platform/-BitLog`（见
`qwen/edgellm/docs/bringup-plan.md` §7），不能回退到旧 bit 或 LLaMA 比特流。

板上先看 `magic`：

1. `magic=77(0x4d) test=0x5a5a1234` 必须出现。仍不出现就查
   `proc_sys_reset_0/peripheral_aresetn`、`datapath_0/S00_ARESETN`、AXI-Lite
   基址 `0x1000000000` 和 270 MHz 时钟。
2. `sd=mounted`、`SD_LOAD_OK`、`QWEN_RT_LOAD` 的 core/embed/tokz 字节数。
3. `prompt_tokens`、`QWEN_RT_STEP`、`QWEN_RT_TEXT`、`QWEN_RT_DONE`；
   `ms=` 按 §3 口径记录，不把 UART 打印时间当纯 decode。

## 5. 采集命令

PuTTY 关闭后，在仓库根目录：

```powershell
pwsh -File tools\serial_capture.ps1 -Port COM9 -Seconds 0
# Ctrl+C 结束；日志写到 F:\FPGA\logs\serial-<timestamp>.log
```

先开采集，再上电/复位，避免漏掉 FSBL 和 `QWEN_RT_BOOT`。
