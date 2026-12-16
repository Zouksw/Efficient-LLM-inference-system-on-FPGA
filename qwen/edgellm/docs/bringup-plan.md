# Qwen3-8B EdgeLLM 上板方案（ZCU102，270 MHz）

> 状态：2026-12-15。范围只有 `qwen/edgellm` 这条 Qwen3-8B fork，不改 LLaMA2-7B
> 主线。270 MHz 旧比特流（复位 bug 版）、五件套卡和首次上板已完成；板上停在
> `axi_base=0x1000000000`，根因是 `softReset` 极性。BD 修复已写好，复位修复版
> `qwen_270mhz_resetfix.bit/.xsa` 已于 2026-12-15 产出（WNS +0.186 / WHS +0.010），
> **尚未出卡/上板**。当前没有有效 token、吞吐或精度数据。

## 1. 目标与边界

- 目标：在 ZCU102（XCZU9EG，4 GiB PS DDR4）上用同一套 `DataPath_xN` 外壳跑
  36 层 Qwen3-8B AWQ 4-bit，`numOfCore=2`，PS 裸机控制，PL 直读 PS DDR。
- 不在本轮：替换 LLaMA2-7B 主线；300 MHz 超频；PL DDR 权重池；CPU 回退；
  为复位问题改 RTL。
- 当前只证明到“PS/PL 能启动、AXI-Lite 可访问”之前；`QWEN_RT_BOOT` 之后
  的 `magic=77` 还没出现。

## 2. 模型与双核拆分

模型配置以 `qwen/edgellm/config/Qwen3_8B.json` 为准：

| 项 | LLaMA2-7B | Qwen3-8B |
|---|---|---|
| 层数 | 32 | **36** |
| hidden / FFN | 4096 / 11008 | 4096 / **12288** |
| Q 头 / KV 头 | 32 / 32 | 32 / **8（GQA）** |
| head_dim | 128 | 128 |
| vocab | 32,000 | **151,936** |
| QK-Norm | 无 | **有** |
| RoPE θ | 10,000 | **1,000,000** |
| 量化 | AWQ 4-bit | Q2_K/Q3_K/Q4_K/Q6_K 混合（见 JSON） |

双核语义见 `qwen/edgellm/docs/cross-core-reduction.md`：QKV/KV 按 head 拆，
`attnO`、`mlpDenseG`、`mlpDenseU`、`lgDenseHead` 按列拆并 AllReduce，
`mlpDenseD` 按输出行拆；全维 RMSNorm 在 `NormSubModNew.scala` 里拼回 4096 个
平方和。AllReduce 只求和、不除，靠 `AllGatherNode` 的 beat 交错保证顺序。

## 3. 地址与内存布局（40 位，两 bank）

当前网表不是旧的 32 位 PL 窗口，而是 **40 位地址 + 每核 AddressRemap**：

- `qwen/edgellm/scala/src/main/scala/top/EdgeLLMInst.scala:65-68`：
  `baseAddr = List(0L, 0L)`、`cmdAddrWidth = List(40, 40)`、
  `splitBaseAddr = List((0,0), (1<<35, 0))`、`numOfCore = 2`。
- `qwen/edgellm/scala/src/main/scala/top/DataPath.scala:312-329`：core 0 的
  32 位打包偏移原样输出；core 1 加 `0x8_0000_0000`。
- `qwen/edgellm/scala/DataPath_xN.v`：`M00_AXI_araddr[39:0]`、
  `M01_AXI_araddr[39:0]`。
- BD 把两个 40 位 master 恒等映射到各自 HP 口，不做地址翻译：
  `M00_AXI -> HP0_DDR_LOW`（`0x0_0000_0000..0x0_7FFF_FFFF`），
  `M01_AXI -> HP2_DDR_HIGH`（`0x8_0000_0000..0x8_7FFF_FFFF`）。
  `qwen_270mhz.xsa` 的 `qwen_bd.hwh` 里两条 `MEMRANGE` 分别是
  `BASEVALUE=0x00000000` 和 `0x800000000`。

| | core 0 | core 1 |
|---|---|---|
| 镜像大小 | 2,032,594,944 B (`0x7926_F000`) | 同左 |
| PS 物理基址 | `0x0_0000_0000` | `0x8_0000_0000` |
| PL 40 位地址 | `0x0_0000_0000` | `0x8_0000_0000` |
| 最后字节 | `0x0_7926_EFFF` | `0x8_7926_EFFF` |

PS 应用链接在 core 0 之后的 `0x7927_0000`，可用窗口
`0x0_7927_0000..0x0_7FEF_FFFF` = 113,836,032 B；`lscript_dp.ld` 的 16 MiB
cap 不变。AXI-Lite 控制窗仍在 `0x1000_0000_0000`。

> 2026-12-14 更正：`qwen/baremetal/docs/ddr-map.md` 旧版按 32 位 PL 窗口 +
> `0x7_8000_0000` 桥接描述，和 12-12 构建的 `qwen_270mhz.bit` 不一致；该文档
> §1/§3/§4/§6 已同步为 40 位恒等映射。

## 4. 产物与卡

| 项 | 身份 |
|---|---|
| 网表 | `DataPath_xN.v` 4,253,230 B，sha256 `698D5BA4…B90A7` |
| 270 MHz 比特流 | 26,510,995 B，MD5 `A9EB73BFE50FC57292B625ED1DDAE2E9`；WNS +0.186 / WHS +0.010 |
| 270 MHz XSA | 7,468,798 B，MD5 `E83C4A662D16CB6BE4E58ACCC3EC4D58` |
| **复位修复 bit**（2026-12-15） | `qwen_270mhz_resetfix.bit` 26,510,995 B，MD5 `AE9EAECAA445EF8638C149EB708E5210`，SHA256 `204CE9C9…ECC1`；WNS +0.186 / WHS +0.010（`QWEN_TIMING_MET=1`） |
| **复位修复 XSA**（2026-12-15） | `qwen_270mhz_resetfix.xsa` 7,468,940 B，MD5 `2084B4BE395ECCF1AA3FB0F487371376`；hwh 含 `util_vector_logic_1`（NOT），`C_EXT_RESET_HIGH=0` |
| **复位修复平台** | `zcu102_qwen270_resetfix`（`qwen/baremetal/ws/zcu102_qwen270_resetfix`） |
| **复位修复应用 ELF** | 680,880 B（`qwen/baremetal/ws/zcu102_qwen270_resetfix/qwen_dp/build/qwen_dp.elf`） |
| **复位修复 `BOOT.bin`** | 26,961,864 B，MD5 `79E907BB34FBF8061503CD790BEA9F8A`；`bootgen -read` 分区 `fsbl.elf.0`、`qwen_270mhz_resetfix.bit.0`、`qwen_dp.elf.0` |
| **复位修复暂存/写卡** | `build/sd_candidate/qwen_dp_resetfix`（5 件 + `MD5SUMS.txt`）；2026-12-15 已把新 `BOOT.bin` 写入 `I:`（`ZCU102`）卡并复核卡上 MD5；其余四件卡上 MD5 与新暂存一致（未重写） |
| 平台（旧卡） | `zcu102_qwen270`（`qwen/baremetal/ws/zcu102_qwen270`） |
| 应用 ELF（旧卡） | 680,040 B（`qwen/baremetal/ws/zcu102_qwen270/qwen_dp/build/qwen_dp.elf`） |
| `BOOT.bin`（旧卡） | 26,961,864 B，MD5 `BC517F78DFA67DB4100505AAE1D87E25`；分区 `fsbl.elf.0`、`qwen_270mhz.bit.0`、`qwen_dp.elf.0`；已被 resetfix BOOT 覆盖 |
| 卡五件 | `BOOT.bin` 26,961,864 B + `qwen_core0.bin` 2,032,594,944 B / `qwen_core1.bin` 2,032,594,944 B / `qwen_embed_fp16.bin` 1,244,659,712 B / `tokenizer.bin` 4,263,377 B；2026-12-14 20:1x 写入 `ZCU102` 16 GB FAT32 卡，2026-12-15 替换 `BOOT.bin` 后卡上 MD5 复核通过 |

规范副本在 `build/sd_candidate/qwen_dp_resetfix/`（resetfix 卡）；`build/sd_candidate/qwen_dp/`
是 2026-12-14 的旧卡。**不要**使用
`qwen_300mhz.bit`（WNS −0.167）、`qwen_300mhz.xsa`、平台 `zcu102_qwen40` 或
pre-synthesis 的 `qwen_bd.xsa`。

## 5. 复位极性修复

板上首次运行停在：

```text
QWEN_RT_BOOT
link_base=0x79270000
core0_ddr=0x0 core1_ddr=0x800000000
axi_base=0x1000000000          <- 停在这里，magic=77 不出现
```

根因链（静态确认）：

1. `EdgeLLMInst.scala:70` 用 `resetLowPolarity = false`；
   `DataPath_xN.v:3623` 是 `assign resetOut = resetDly;`，所以 `softReset`
   **高有效、空闲 0**，写 `0xC0` 时脉冲 1。
2. Qwen BD 原先照抄 LLaMA：`softReset AND pl_resetn0` 直接进
   `proc_sys_reset_0/ext_reset_in`（低有效）。空闲时 AND=0，`proc_sys_reset_0`
   一直复位，`datapath_0/S00_ARESETN=0`，第一次 AXI-Lite `magic` 读就挂死。
3. 修复只在 BD：`create_bd_qwen_zcu102.tcl:187-201` 加
   `util_vector_logic_1`（NOT），先取反再 AND；RTL 不动。

增量重建脚本 `qwen/edgellm/scripts/rebuild_reset_fix_qwen.tcl` 复用
`qwen_bd_datapath_0_0_synth_1` 的 DCP，只重跑 BD 顶层 synth/impl，输出
`qwen_270mhz_resetfix.bit/.xsa`。2026-12-14 21:00–21:23 首跑在
`disconnect_bd_net -net <net> <pin>` 上报 `ERROR: [Common 17-158] 'net' can
only be specified once`；2026-12-14 23:52 第二次启动的 shell 30 s 超时被杀，
Vivado 残留卡在 `wait_on_run synth_1`（新 NOT IP 的 OOC run 停在 `Queued...`，
没有 `runme.log`）。2026-12-15 11:54 再次启动（脚本已幂等：检测到
`QWEN_PATCH_ALREADY_APPLIED`、reset 了 `Queued` 的 NOT OOC run），13:51
impl 完成、14:02 写出 bit，`QWEN_RESULT=OK`；日志
`build/qwen3-8b/baremetal/qwen_bit270_resetfix.log` 含
`QWEN_PATCH_RSTPOL ...=0`、`QWEN_SYNTH/IMPL ... 100%`、
`QWEN_TIMING_MET=1 wns=0.186 whs=0.010`。XSA 内嵌 bit 与独立 bit 仅差
5 字节头部时间戳（payload 相同；XSA 内 MD5 `B9D39769…`）；出卡用独立
`qwen_270mhz_resetfix.bit`。**尚未出卡/上板。**

### 5.1 2026-12-14 审计：其他会让重跑/出卡出错的缺陷（已修）

复位极性不是唯一问题。下面这些都不改 RTL，但会让“再跑一次”得到错误产物、
选不中修复版，或让文档与 40 位地址图冲突：

| # | 位置 | 缺陷 | 证据 | 修复 |
|---|---|---|---|---|
| A1 | `qwen/edgellm/scripts/rebuild_reset_fix_qwen.tcl` 旧网表断开段 | 旧网表 `datapath_0_softReset` 同时连接 `datapath_0/softReset` 与 `util_vector_logic_0/Op1`；旧脚本只断开 `Op1`，随后 `connect_bd_net` 仍看到 `softReset` 已连接，重跑会再次失败 | `qwen_bd.bd` 的 `datapath_0_softReset.ports` 有两项 | `disconnect_bd_net $n {*}$old_pins` 断开全部 pin |
| A2 | 同上 impl 段 | `reset_run impl_1` 会删掉 `impl_1/qwen_bd_wrapper_routed.dcp`；脚本在 reset 之后才 `file exists`，增量 checkpoint 永远不存在，退化为全量 place+route | Vivado run 目录语义 | reset 前 `file copy` 到 `archive_pre_resetfix/`，再设 `incremental_checkpoint` |
| A3 | 同上 BD 补丁段 | 只假设 `util_vector_logic_0` 是 AND、`C_EXT_RESET_HIGH=0`，没有读回校验；`C_EXT_RESET_HIGH` 在 2026.1 是只读（BD 41-737），`set_property` 被忽略 | `qwen_bd_build.log` 的 `CRITICAL WARNING: [BD 41-737]`；hwh `C_EXT_RESET_HIGH=0` | 读回 `C_OPERATION=and`、`C_SIZE=1`、`C_EXT_RESET_HIGH=0`，不符即 `error` |
| A4 | `qwen/baremetal/scripts/finalize_card.ps1` 参数段 | 只按 `-Mhz` 拼 `qwen_270mhz.bit/.xsa`，没有 `-Bit/-Xsa` 覆盖；复位修复版 `qwen_270mhz_resetfix.bit` 永远选不中，脚本会围绕旧坏 bit 重出卡 | 旧实现第 42-43 行 | 加 `-Bit/-Xsa/-Platform`；复位修复卡显式传 resetfix 路径 |
| A5 | 同上 timing gate | 只看日志里有没有 `QWEN_TIMING_MET=1`，旧 `qwen_bit270.log` 可给新 bit 放行 | 旧实现 | 日志 mtime 必须 ≥ bit mtime，否则 fail（`-Force` 仅用于已知坏实验） |
| A6 | `qwen/baremetal/scripts/create_platform_dp.py` 默认值 | 默认 XSA 是 `build/export/edgellm_bd.xsa`（LLaMA 网表），平台名/工作区是旧的 `zcu102_qwen_dp`；不带 `ZCU102_XSA` 会建出 LLaMA 平台 | 脚本第 9-10、32-34 行旧默认 | 默认改为 `qwen_270mhz.xsa` + `zcu102_qwen270` |
| A7 | `qwen/baremetal/scripts/create_app_dp.py` 默认值 | 文档/默认平台仍是 `zcu102_qwen_dp` 与 `edgellm_bd.xsa` | 脚本第 5-6、35-36 行旧默认 | 同步为 `zcu102_qwen270` / `qwen_270mhz.xsa` |
| A8 | `lscript_dp.ld`、`qwen_dp_main.c`、`make_boot_bin_dp.ps1` 注释 | 仍写“PL 32 位窗口 / BD offset 0x7_8000_0000”，与 40 位恒等映射冲突 | 当前 XSA hwh：`M01 -> HP2_DDR_HIGH 0x8_0000_0000` | 全部改成 40 位恒等 |
| A9 | `qwen/edgellm/scala/.../AttnSubMod.scala` | 注释仍写 `TODO: consume io.qkNorm`，但 `if (useQkNorm)` 块已经实现并逐头回放权重；读注释会误判 QK-Norm 未接 | `AttnSubMod.scala` 的 `if (useQkNorm)` 块（`qkPair`/`replay`） | 改注释，并注明 `wCnt` 依赖 LnScale 4096 % 256 == 0 |
| A10 | `qwen/baremetal/src/qwen_dp_main.c` | 没有 LLaMA 那样的高 bank 探测，也没有 soft reset 后的 AXI-Lite 复读；若 `0x8_0000_0000` 未被 DDR 初始化，加载 2 GB 会直接挂死且没有明确失败标记 | LLaMA app 有 `region1_probe()`，Qwen app 无 | **未改**（需重编 ELF/BOOT）；建议在 `load_image(core1)` 前加 64-bit 读写探测，并在 `usleep` 后复读 `magic` |

> A6/A7 是最危险的两个：文档命令不带环境变量时会静默用 LLaMA XSA 建 Qwen 平台。
> A4/A5 则会让“复位修复版”卡实际装回旧 bit，或让旧日志替新 bit 通过时序门。

## 6. 当前状态

| 项 | 状态 |
|---|---|
| 主机打包数值 | ✅ `QWEN_PACK_NUMERIC_OK`，layer-0 与 GGUF 最大 logit 误差 6.7e-6 |
| 单层 RTL smoke | ✅ phases 6/13，KV 写回 32/32，stray=0 |
| 270 MHz 比特流 | ✅ 已产出（旧版，不含复位修复；**不要用它出卡**） |
| 卡五件 | ✅ 2026-12-15 已用 resetfix `BOOT.bin` `79E907BB…` 覆盖 `I:` 卡；卡上 MD5 复核通过 |
| 板上启动 | 🟡 旧 bit 到 `QWEN_RT_BOOT`；`axi_base` 后 AXI-Lite 挂死；resetfix 已写卡、未上板 |
| 复位修复版 | ✅ 2026-12-15 已产出 `qwen_270mhz_resetfix.bit/.xsa` 并写卡；WNS +0.186 / WHS +0.010；待上板 |
| 36 层端到端 | ⬜ 未跑 |
| token / 吞吐 / 精度 | ⬜ 无有效数据 |

## 7. 恢复步骤（需用户授权后执行）

1. 确认没有其他 Vivado 构建占用内存（本脚本约需 8 GB）。
2. **已完成（2026-12-15 11:54–14:05）**：运行
   `vivado -mode batch -source qwen\edgellm\scripts\rebuild_reset_fix_qwen.tcl`；
   日志 `build/qwen3-8b/baremetal/qwen_bit270_resetfix.log` 已见
   `QWEN_PATCH_ALREADY_APPLIED`、`QWEN_PATCH_RSTPOL ... =0`、
   `QWEN_SYNTH/IMPL ... 100%`、`QWEN_TIMING_MET=1 wns=0.186 whs=0.010`、
   `QWEN_RESULT=OK`；输出 `qwen_270mhz_resetfix.bit/.xsa`。
3. 若时序不收敛，先降 260/250 MHz 重跑，不要超频；300 MHz 已确认 WNS 为负。
4. **已完成（2026-12-15）**：出卡走显式路径（禁止按 `-Mhz` 默认值回退到旧 bit）：

   ```powershell
   pwsh -File qwen\baremetal\scripts\finalize_card.ps1 `
     -Bit   build\qwen3-8b\vivado\qwen_bd\qwen_270mhz_resetfix.bit `
     -Xsa   build\qwen3-8b\vivado\qwen_bd\qwen_270mhz_resetfix.xsa `
     -Platform zcu102_qwen270_resetfix `
     -BitLog build\qwen3-8b\baremetal\qwen_bit270_resetfix.log `
     -Stage build\sd_candidate\qwen_dp_resetfix
   ```

   输出 `FINALIZE_PLATFORM_OK zcu102_qwen270_resetfix`、`FINALIZE_APP_OK`
   （ELF 680,880 B）、`FINALIZE_BOOT`（`BOOT.bin` 26,961,864 B，MD5
   `79E907BB34FBF8061503CD790BEA9F8A`）、`QWEN_SD_STAGE_OK`（5 件
   5,341,074,841 B，暂存 `build/sd_candidate/qwen_dp_resetfix`）。
5. **已完成（2026-12-15）**：`I:`（`ZCU102`）卡上 `BOOT.bin` 已替换为
   `79E907BB…` 并复核卡上 MD5；其余四件卡上 MD5 与新暂存一致（未重写）；
   `bootgen -read` 分区为 `fsbl.elf.0`、`qwen_270mhz_resetfix.bit.0`、
   `qwen_dp.elf.0`。卡根目录仍保留 LLaMA 的 `llama0/1.bin`、`tkz.bin`，
   Qwen app 不打开。
6. **待上板**：按 `qwen/baremetal/docs/board-test.md` 采集完整串口日志，先确认
   `magic=77(0x4d) test=0x5a5a1234`，再往下看加载、prompt、step、text。
7. 只有出现有效 token 后，才记录 `QWEN_RT_DONE` 的 `tokens` / `ms` 并计算
   prefill/decode；UART 打印时间不能当纯 decode 时间。

## 8. 验收门槛

| 门槛 | 判据 | 现状 |
|---|---|---|
| 打包数值 | `QWEN_PACK_NUMERIC_OK` | ✅ |
| 单层 RTL smoke | phases 6/13；KV 32/32，stray=0 | ✅ |
| AXI-Lite bring-up | `magic=77(0x4d)` + `test=0x5a5a1234` | ⬜ |
| SD / 权重加载 | `sd=mounted`、`SD_LOAD_OK`、`QWEN_RT_LOAD` 字节数正确 | ⬜ |
| 36 层执行 | 36 层跑完，无 timeout | ⬜ |
| token 有效性 | `QWEN_RT_TEXT` 不是 `<unk>` 循环 | ⬜ |
| 吞吐 | `QWEN_RT_DONE tokens= ms=` 口径可复算 | ⬜ |
| 精度 | 与主机参考的逐 token/文本对照 | ⬜ |

## 9. 风险与禁止项

- **不要**把 12-12 的 `qwen_270mhz.bit` 当最终版：它没有复位修复，板上必挂；
  最终版是 2026-12-15 的 `qwen_270mhz_resetfix.bit`（MD5 `AE9EAECA…`，
  WNS +0.186 / WHS +0.010）。
- **不要**用 `finalize_card.ps1 -Mhz 270` 的默认 bit 出卡；必须显式
  `-Bit/-Xsa/-Platform` 指向 resetfix，否则会装回旧 bit（A4/A5）。
- **不要**用 `create_platform_dp.py` 的旧默认 XSA（LLaMA
  `edgellm_bd.xsa`）；当前默认已改为 `qwen_270mhz.xsa`，仍建议显式
  `ZCU102_XSA`（A6/A7）。
- **不要**用 300 MHz 版（WNS −0.167）或 `zcu102_qwen40` 平台。
- 4 GiB PS DDR 被两个 1.89 GiB 镜像占满；PS 代码/栈只剩约 113.8 MiB，
  不能再加第二个模型或大 KV。
- 复位修复只改 BD，不改 RTL；若重跑后仍挂，先查
  `proc_sys_reset_0/peripheral_aresetn`、`datapath_0/S00_ARESETN` 和
  AXI-Lite 基址，不要先怀疑 tokenizer/权重。
- 没有板级 token/吞吐数据前，不能把 Qwen3-8B 写成“已部署”。
