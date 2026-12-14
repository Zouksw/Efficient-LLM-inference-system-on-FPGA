# Qwen3-8B EdgeLLM 上板方案（ZCU102，270 MHz）

> 状态：2026-12-14。范围只有 `qwen/edgellm` 这条 Qwen3-8B fork，不改 LLaMA2-7B
> 主线。270 MHz 比特流（复位 bug 版）、五件套卡和首次上板已完成；板上停在
> `axi_base=0x1000000000`，根因是 `softReset` 极性。BD 修复已写好，增量重建
> 脚本已修正但**尚未重跑**。当前没有有效 token、吞吐或精度数据。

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
| 平台 | `zcu102_qwen270`（`qwen/baremetal/ws/zcu102_qwen270`） |
| 应用 ELF | 680,040 B（`qwen/baremetal/ws/zcu102_qwen270/qwen_dp/build/qwen_dp.elf`） |
| `BOOT.bin` | 26,961,864 B，MD5 `BC517F78DFA67DB4100505AAE1D87E25`；分区 `fsbl.elf.0`、`qwen_270mhz.bit.0`、`qwen_dp.elf.0` |
| 卡五件 | `BOOT.bin` 26,961,864 B + `qwen_core0.bin` 2,032,594,944 B / `qwen_core1.bin` 2,032,594,944 B / `qwen_embed_fp16.bin` 1,244,659,712 B / `tokenizer.bin` 4,263,377 B；2026-12-14 20:1x 写入 `ZCU102` 16 GB FAT32 卡，五件 MD5 复核通过 |

规范副本在 `build/sd_candidate/qwen_dp/`。**不要**使用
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
only be specified once`，未进综合；脚本已改为 `disconnect_bd_net <net> <pin>`，
**尚未重跑**。

## 6. 当前状态

| 项 | 状态 |
|---|---|
| 主机打包数值 | ✅ `QWEN_PACK_NUMERIC_OK`，layer-0 与 GGUF 最大 logit 误差 6.7e-6 |
| 单层 RTL smoke | ✅ phases 6/13，KV 写回 32/32，stray=0 |
| 270 MHz 比特流 | ✅ 已产出（但不含复位修复） |
| 卡五件 | ✅ 已写入并复核 MD5 / `bootgen -read` 分区 |
| 板上启动 | 🟡 到 `QWEN_RT_BOOT`；`axi_base` 后 AXI-Lite 挂死 |
| 复位修复版 | ⬜ 脚本已修正，未重跑；`qwen_270mhz_resetfix.bit/.xsa` 未产出 |
| 36 层端到端 | ⬜ 未跑 |
| token / 吞吐 / 精度 | ⬜ 无有效数据 |

## 7. 恢复步骤（需用户授权后执行）

1. 确认没有其他 Vivado 构建占用内存（本脚本约需 8 GB）。
2. 运行：

   ```powershell
   vivado -mode batch -source qwen\edgellm\scripts\rebuild_reset_fix_qwen.tcl
   ```

   期望日志：`QWEN_PATCH bd_validated`、`QWEN_TIMING_MET=1`、
   `QWEN_RESULT=OK`；输出 `qwen_270mhz_resetfix.bit/.xsa`。
3. 若时序不收敛，先降 260/250 MHz 重跑，不要超频；300 MHz 已确认 WNS 为负。
4. 用 `make_boot_bin_dp.ps1` 重出 `BOOT.bin`，必须显式
   `-Bit ...qwen_270mhz_resetfix.bit`，禁止回退到 LLaMA 比特流。
5. 写 `ZCU102` 卡并逐件复核 MD5；`bootgen -read` 确认 bit 分区。
6. 上板按 `qwen/baremetal/docs/board-test.md` 采集完整串口日志，先确认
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

- **不要**把 12-12 的 `qwen_270mhz.bit` 当最终版：它没有复位修复，板上必挂。
- **不要**用 300 MHz 版（WNS −0.167）或 `zcu102_qwen40` 平台。
- 4 GiB PS DDR 被两个 1.89 GiB 镜像占满；PS 代码/栈只剩约 113.8 MiB，
  不能再加第二个模型或大 KV。
- 复位修复只改 BD，不改 RTL；若重跑后仍挂，先查
  `proc_sys_reset_0/peripheral_aresetn`、`datapath_0/S00_ARESETN` 和
  AXI-Lite 基址，不要先怀疑 tokenizer/权重。
- 没有板级 token/吞吐数据前，不能把 Qwen3-8B 写成“已部署”。
