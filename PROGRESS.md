# 进度看板

> 更新：2026-12-14 · 主线：[docs/edgellm-zcu102.md](docs/edgellm-zcu102.md) ·
> ZCU104→ZCU102 适配：[docs/zcu104-pspl-to-zcu102.md](docs/zcu104-pspl-to-zcu102.md) ·
> 上板：[docs/board-guide.md](docs/board-guide.md) ·
> 目录整改：[docs/dir-audit-qwen.md](docs/dir-audit-qwen.md) ·
> 旧 llama.cpp 线：[docs/archive/llama-backend/](docs/archive/llama-backend/)

## 一句话

2026-12-14：LLaMA2-7B EdgeLLM 已实际上板到 `Turn: 0`；SD 读取、模型布局、
tokenizer、32 层执行全部验证通过，但硬件 argmax 恒为 0（token 0 = `<unk>`）。
根因已定位：探针读出 tag-35 logits 为 fp16 qNaN，BD 的 datamover 只有 32 位
地址，截断高 2 GiB 模型段；40 位修复版待重建。Qwen3-8B fork 已上板到
`QWEN_RT_BOOT`，AXI-Lite 因 `softReset` 极性挂死；修复脚本已修正、待重跑。

2026-12-08 的旧 `BOOT.bin` 曾在第一次 AXI-Lite 访问挂死；12-11 复位修正版
（WNS +0.014 ns）已替代。复位根因（`C_EXT_RESET_HIGH` 极性 + AND/OR）
见 [docs/zcu104-pspl-to-zcu102.md](docs/zcu104-pspl-to-zcu102.md) §8.1。

## 2026-12-14 当前状态

### LLaMA2-7B EdgeLLM（主线，上板调试中）

已实测通过（新卡 `ZCU102`，clock-test BOOT `A56390D5`）：

- `LOAD0 fr=0 br=2109472768`、`LOAD1 fr=0 br=1915437056`，两段都读满；
- `BANK0_SUM=e0700c3c`、`BANK1_SUM=3237cba3`，与主机端一致；
- `BANK0_HEAD`/`BANK1_HEAD` 与 `llama0.bin`/`llama1.bin` 首 16 B 一致；
- prompt token `1 518 25580 29962 ...` 是合法 LLaMA2 `[INST]` 编码；
- `maxLayer=31`，32 层全部执行；`layerCnt=0` 是计数器回卷，正常。

未解决：

- 每个 token 的 `reg04[30:16]`（argmax）都是 0，`decodeTk=0`，输出 20 个
  `<unk>` 后软件主动中止；`tps ≈ 4.2–4.7`，PL 确实在跑。
- 降时钟试验已确认生效：`PL0_REF_CTRL before=0x01010f00`、
  `after=0x01011400`（PL ≈ 225 MHz），但 argmax 仍为 0。因此 300 MHz
  `szPacker` +0.014 ns 路径不是唯一原因。
- 长 prompt 测试被串口回显污染（prompt 实际是 app 自己的日志）；即使
  `n=50` 仍为 0，短 prompt 的 K/V scale 窗口暂不作为主因。
- 探针已读出：`[dbg logits 7e00 7e00 7e00 7e00 argmax=0000]`，**最终 tag-35
  logits 是 fp16 qNaN（0x7e00），不是 0**；sampler 不是根因。

**根因（2026-12-14 已定位，静态证据）**：

- `scripts/create_bd_edgellm_zcu102.tcl` / `create_bd_edgellm_debug.tcl` 重建
  `AxiDatamover128b40` 时漏了 `CONFIG.c_addr_width`，IP 5.1 默认 32；生成的
  `.xci` 里 `C_M_AXI_MM2S_ADDR_WIDTH=C_M_AXI_S2MM_ADDR_WIDTH=32`。
- 网表是 40 位寻址：`m_axi_mm2s_araddr[39:0]`、命令 `[79:0]` 的地址段
  `[71:32]`；第一段模型（embedding + 前 16 层，2,109,472,768 B）在
  `0x8_0000_0000`，第二段在 `0x36000`（`AddressRemap` 常量
  `0x7DBC0000/0x8_00000000/0x36000`）。
- 32 位地址把 `[39:32]` 截掉，所有高段读都别名回低 DDR：embedding 读到
  lm_head/权重字节，按 fp16 解释后大量 NaN；32 层照跑，最终 logits 全 NaN，
  argmax 恒 0。这也解释了为什么 `BANK*_SUM`（PS 侧）全对、`maxLayer=31`、
  225 MHz 降频无效。
- 对照：KV260 原版 `AxiDatamover128b40.xci` 的 `c_addr_width=40`，生成值
  MM2S/S2MM 都是 40。
- 数据/布局本身没问题：按 `GenMemCmdLenAlign` 公式复算，
  `denseLayer_len=0x6E1C00`，first half = `0x7DBC0000`、second half =
  `0x722B4000`，与 `llama0.bin`/`llama1.bin` 字节数**逐字节相等**；
  `llama1+0x6E1C000` 是最终 norm scale（fp16≈1.0），`+0x6E1E000` 起是
  lm_head int4 权重；pack 由 notebook 用 `num_core=1, dma_split=[4,1],
  SCALE_UP=4` 生成。

调试探针（已完成，探针 BOOT 已写旧卡）：

- 网表：`build/tmp/repos/llama-fpga/kv260/.../DataPath_xN_debug.v`，在
  `DataPath` 内抓前 4 个 tag-35 `node_allReduceOut` 与
  `sample_argmax`，经 AXI-Lite `0x28/0x2c/0x30/0x34/0x38` 读出。
- BD 脚本：`scripts/create_bd_edgellm_debug.tcl`；构建目录
  `build/llama2-7b/vivado/edgellm_dbg_bd`。2026-12-14 19:49 结果：
  `EDGELLM_RESULT=OK`，WNS **+0.020 ns**、WHS **+0.004 ns**；
  `edgellm_dbg_300mhz.bit` 26,510,998 B，MD5
  `7298DFCAD427FD05981CD366E8C7F40F`；XSA 4,779,402 B，MD5
  `3F31171B5527A38F9393565C54FA3D9C`。
- App：`edgellm/zcu102_app/src/zcu102_sdk.c` 已加 `0x28..0x38` 读取；
  ELF `edgellm/zcu102_app/ws/zcu102_edgellm_app/build/zcu102_edgellm_app.elf`
  674,280 B，MD5 `39F52C36D49AFEF7E894D2EBB8DBE6E3`。
- 探针 BOOT：`build/llama2-7b/baremetal/out_dbg/BOOT.bin` 27,002,824 B，
  MD5 `242DD8E932BEC94BC783139C9335EC38`；已写 `LLAMA300` 卡（现为干净
  LLaMA 四件），板上日志已回传。
- 板级结果：`[dbg logits 7e00 7e00 7e00 7e00 argmax=0000]`、`maxLayer=31`、
  `n=11/23` prompt、`tps≈4.72`；每轮输出 20 个 `<unk>` 后软件中止。

### Qwen3-8B EdgeLLM fork（已上板，AXI-Lite 复位挂死，修复脚本待重跑）

- 36 层、dim 4096、GQA 32Q/8KV、head_dim 128、QK-Norm、RoPE θ=1e6、
  vocab 151,936；`qwen/edgellm/scala/DataPath_xN.v` 4,253,230 B，
  sha256 `698D5BA4…B90A7`。
- 270 MHz：`qwen_270mhz.bit` 26,510,995 B，MD5
  `A9EB73BFE50FC57292B625ED1DDAE2E9`；WNS +0.186 / WHS +0.010；
  XSA `qwen_270mhz.xsa` MD5 `E83C4A662D16CB6BE4E58ACCC3EC4D58`。
  300 MHz 版 WNS −0.167，禁止使用。
- **2026-12-14 20:1x 已写入 `ZCU102` 16 GB 卡**（读卡器 `I:`，FAT32，
  卷标 `ZCU102`），五件：
  - `BOOT.bin` 26,961,864 B，MD5 `BC517F78DFA67DB4100505AAE1D87E25`；
    `bootgen -read` 确认分区为 `fsbl.elf.0`、`qwen_270mhz.bit.0`
    （checksum `fecf786b`）、`qwen_dp.elf.0`（checksum `0d49ea70`）。
  - `qwen_core0.bin` 2,032,594,944 B，MD5 `AFE3C45B376B73370FC4E99215D0D9BD`
  - `qwen_core1.bin` 2,032,594,944 B，MD5 `3D2BD60CF8A6B166C26B09BCF3BDF207`
  - `qwen_embed_fp16.bin` 1,244,659,712 B，MD5 `64A4DCD8BACDF39C8149D9CDEB1173AE`
  - `tokenizer.bin` 4,263,377 B，MD5 `8EE49E4CD24801E8A0942E9E56B318C0`
  - 五件卡上 MD5 全部复核通过；根目录另有 LLaMA 的 `llama0/1.bin`、
    `tkz.bin`，Qwen app 只打开自己的五件，不会用到。
- 主机侧 `QWEN_PACK_NUMERIC_OK`、单层 RTL smoke（phases 6/13，
  KV 写回 32/32 stray=0）；无 36 层 RTL 端到端、无有效 token/吞吐证据。
- 板上测试（2026-12-14 20:5x，`ZCU102` 卡）：FSBL 正常，打印
  `QWEN_RT_BOOT`、`link_base=0x79270000`、`core0_ddr=0x0 core1_ddr=0x800000000`、
  `axi_base=0x1000000000` 后**长时间卡住**；下一行 `magic=77` 永远不出现。
- 根因（静态确认）：Qwen 网表按 `resetLowPolarity=false` 生成
  （`qwen/edgellm/scala/src/main/scala/top/EdgeLLMInst.scala:70`），
  `DataPath_xN.v:3623` 是 `assign resetOut = resetDly;`，`softReset`
  **高有效、空闲 0**；但 Qwen BD 照抄 LLaMA 的
  `softReset AND pl_resetn0 -> proc_sys_reset_0/ext_reset_in`（低有效）。
  空闲时 AND=0，`proc_sys_reset_0` 一直复位，`peripheral_aresetn=0`，
  `datapath_0/S00_ARESETN=0`，AXI-Lite 不响应，第一次 `magic` 读挂死。
- 修复：`create_bd_qwen_zcu102.tcl` 增加 `util_vector_logic_1`（NOT），
  先取反再 AND；增量重建脚本
  `qwen/edgellm/scripts/rebuild_reset_fix_qwen.tcl` 复用现有
  `qwen_bd_datapath_0_0_synth_1` 的 DCP，只重跑 BD 顶层 synth/impl，
  输出 `qwen_270mhz_resetfix.bit/.xsa`。
- 重建状态：2026-12-14 21:00–21:23 首次增量重建在
  `disconnect_bd_net -net ...` 上报 `ERROR: [Common 17-158] 'net' can only be
  specified once`，未进综合；脚本已改为 `disconnect_bd_net <net> <pin>`，
  **尚未重跑**（按用户要求暂停）。`qwen_270mhz_resetfix.bit/.xsa` 未产出；
  尚无修复版板上日志。
- 方案与恢复步骤：`qwen/edgellm/docs/bringup-plan.md`（40 位地址图、复位修复、
  重建/验收门槛）。`ddr-map.md` §1/§3/§4/§6 已按当前 40 位恒等映射更正。
- 文档已同步：`qwen/baremetal/docs/ddr-map.md` §1/§3/§4/§6/§7、
  `board-test.md`、`README.md`、`AGENTS.md`、`docs/edgellm-zcu102.md`。

### 卡与残余项

- `ZCU102` 卡：卷标 `ZCU102`、15,913,189,376 B、FAT32 单分区；2026-12-14
  20:1x 在读卡器 `I:` 写入 Qwen 五件后，根目录为：
  - `BOOT.bin` 26,961,864 B，MD5 `BC517F78…`（Qwen 270 MHz，见上节）
  - `qwen_core0.bin`、`qwen_core1.bin`、`qwen_embed_fp16.bin`、
    `tokenizer.bin`（五件 MD5 全对）
  - `llama0.bin` 2,109,472,768 B、`llama1.bin` 1,915,437,056 B、
    `tkz.bin` 433,869 B（LLaMA 旧载荷，Qwen app 不打开）
  - 剩余 6,546,718,720 B。
- 旧 `LLAMA300` 卡（32 GB）2026-12-14 20:02 记录为干净的 LLaMA 探针卡：
  探针 BOOT `242DD8E9…`、四件 MD5 全对、剩余 30.3 GB；该卡是可疑介质，
  若探针启动 `LOAD1` 短读/`BANK1_SUM` 不符，改写到 `ZCU102` 卡再试。
  两张卡当前物理位置以实际插卡为准；Qwen 板上测试必须用 `ZCU102` 卡。
- 本轮已清理：失败 Vitis 工作区 `edgellm/zcu102_app/ws_dbg3`、
  `/tmp` 下 `llama_boot_check`/`qwen_boot_check`/`kv260_boot_split`/
  `llama_boot_fix_check`、仓库根 `xelab.pb`/`xvlog.pb`。
- 禁止/易误用：`qwen_300mhz.bit`、`qwen_300mhz.xsa`、平台
  `zcu102_qwen40`、`qwen_bd.xsa`（pre-synthesis）。旧 `LLAMA300` 现在是
  干净的 LLaMA 探针卡（四件），不能当 Qwen/正式 300 MHz 卡用。
- 2026-12-14 工作区改动已分组提交到本地 `main`（未 push）；`qwen/` 整目录已入库。
  大体积工作区/模型包由 `.gitignore` 忽略、保留在本地，不要 `checkout/reset/clean`。

## 当前主线：EdgeLLM LLaMA2-7B AWQ @ ZCU102

| 阶段 | 状态 | 说明 |
|---|---|---|
| EdgeLLM BD 与比特流 | ✅ 生产版 2026-12-11 | `build/export/edgellm_300mhz.bit` 26,510,998 B（MD5 `36f244b5…`）；XSA 4,625,037 B（MD5 `6e5a1b23…`）；WNS **+0.014 ns**、WHS **+0.009 ns**；调试探针构建另见上节 |
| 平台 / BSP / FSBL / PMUFW | ✅ 已重建 | `zcu102_edgellm`；UART0 + xilffs(SD)；Vitis 应用构建已在新路径跑通 |
| 应用 ELF | ✅ 已重建 | 基线 673,168 B；clock-test 674,256 B；调试探针 674,280 B（`39F52C36…`） |
| `BOOT.bin` | ✅ 两版已出 | clock-test `A56390D5…` 已写新卡；probe `242DD8E9…` 已写旧卡；FSBL → PMUFW → bitstream → app ELF |
| SD 模型包 | ✅ 新卡已写 | 新卡 `ZCU102`：`llama0.bin` 2,109,472,768 B、`llama1.bin` 1,915,437,056 B、`tkz.bin` 433,869 B；四件 MD5 全对 |
| 上板启动 | 🟡 已到 `Turn: 0`，输出未通 | 串口过 `High DDR probe OK`/`77`，加载/布局/编码/32 层均验证；argmax 恒 0 → `<unk>`；无 tok/s |

## 资产与支线

| 线 | 状态 | 结论 / 位置 |
|---|---|---|
| v5 K-quant GEMV | ✅ 保留算子 | `hls/gemv_k/`：黄金模型 + HLS + 主机对拍 + C 仿真 25/25；未接 EdgeLLM 数据流 |
| prefill tiled Q2_K GEMM | 🔶 保留原型 | v3e@200 MHz：4×128-bit 权重口、II=1、BRAM 267 / DSP 247 / LUT 103,097；csim/cosim 5/5；未接 BD |
| Qwen3-8B EdgeLLM fork | 🟡 已上板，复位修复待重跑 | `qwen/edgellm` 36 层/GQA/QK-Norm/θ=1e6；270 MHz 比特流；卡五件；到 `QWEN_RT_BOOT` 后 AXI-Lite 挂死；方案见 `qwen/edgellm/docs/bringup-plan.md` |
| 无 llama 裸机 Qwen 探针 | 🔶 历史支线 | `qwen/baremetal/` 仍保留 FSBL/PMUFW/旧应用；主线已由 `qwen/edgellm` fork 取代 |
| 论文复现 | 📄 已归档 | 原 `docs/repro/` 15 篇移至 `docs/archive/llama-backend/repro/`；代码在 `repro/` |
| llama.cpp FPGA 后端 | 🗑️ 已删除 | `chipdoctor/ggml-fpga/`、`chipdoctor/deploy/`、host/aarch64 产物、`build/sdcard/`；文档在 `docs/archive/llama-backend/` |
| M1 INT8 GEMV v4 | ✅ 历史 | 7.95 GB/s（综合口径），未上板；`hls/gemv/` |
| ReAct 端侧复现 | 🔶 主机侧 | 离线测试 105 例 0 失败；板上 100 题未跑；`react/` |
| Qwen GGUF 矩阵 | 🔶 材料 | 14 件约 14.6 GB 在 `chipdoctor/models/`（不入库）；正式基线未测 |

## 2026-12-11 历史基线（复位修复）

- 12-08 `BOOT.bin` 串口到 `High DDR probe OK` 后第一次 AXI-Lite 访问挂死；
  根因是 `proc_sys_reset` 的 `C_EXT_RESET_HIGH` 用了高有效、且合并
  `pl_resetn0`/`softReset` 的 `util_vector_logic` 用了 `or` 而不是 `and`。
- 12-11 修正版重建完成：`EDGELLM_RESULT=OK`，WNS +0.014 / WHS +0.009；
  比特流 `36f244b5…`、BOOT `1c201a06…`；当时未上板。12-13/14 的
  clock-test 上板已经把 AXI-Lite/加载/`Turn: 0` 跑通，见上节。

## ZCU104 → ZCU102 适配（2026-12-10）

用户提供 `LLAMA_SD_ZCU104_PS_PL/` 要求适配到 ZCU102。结论：**只能走
PS-DDR-only（kv260 变体），不能照搬 ps_pl 的 2 GB + 2 GB 切分**。

| 项 | ZCU104 ps_pl | ZCU102 |
|---|---|---|
| PL 侧 DDR | 4 GB DDR4 | **512 MB / 16-bit / 4.8 GB/s** |
| 权重切分 | PS 2 GB + PL 2 GB | 放不下，PL DDR 仅占 12.5% |
| DataPath_xN.v | 4,104,813 B（84,716 行，5 个主口含 1×512b） | 用 kv260 版 2,087,775 B（4×128b → PS DDR） |
| URAM | 有 | ZU9EG **URAM = 0** |

已核实一致：`EDGELLM_BASE_ADDR 0x1000000000`、`region_1 = 0x800000000`、
`first_bank 2109472768` / `second_bank 1915437056`，与上游 `kv260_sdk.c`
逐行相同；权重包不可互换：ps_pl 用 `llmps/llmpl`，kv260 变体用
`llama0/llama1`。

目录整改：LLaMA 构建产物在 `build/llama2-7b/`，文档在 `docs/llama2-7b/`；
共享 llama.cpp 源码快照在 `build/third_party/llama.cpp-fpga`（迁出后
`run_host_check.sh` PASSED，伪 `LLAMA_SRC` 负控 FAIL）。

## 下一步（按顺序）

1. **重建 ZCU102 比特流（已修 datamover 地址位宽）**：
   `scripts/create_bd_edgellm_debug.tcl` 已加 `CONFIG.c_addr_width {40}` +
   xci 生成值校验；构建目录 `build/llama2-7b/vivado/edgellm_dbg_bd`，旧产物
   存档 `.../archive_20261214_pre_fix/`。期望日志
   `EDGELLM_DATAMOVER_ADDR_WIDTH_40=1`。
2. 新 bitstream 出来后重打探针 BOOT（同一探针 ELF `39F52C36…`），写
   `LLAMA300` 卡，确认 `[dbg logits]` 不再是 `7e00`、输出不再是 `<unk>`。
3. 通过后重建生产版（`create_bd_edgellm_zcu102.tcl`，无探针寄存器）并复测
   `tps`，再补性能/带宽数据。
4. Qwen 线：方案见 `qwen/edgellm/docs/bringup-plan.md`；270 MHz 卡已写、已上板
   到 `QWEN_RT_BOOT`；`rebuild_reset_fix_qwen.tcl` 已修正，按用户要求暂不重跑，
   重跑后按该计划 §7 重建/写卡、§8 验收。
5. 卡可靠性：`ZCU102` 新卡（clock-test）与 `LLAMA300` 探针卡都可用；若
   `LOAD1` 短读/`BANK1_SUM` 不符，换卡。

## 残余项 / 禁止项

- 已清理：`edgellm/zcu102_app/ws_dbg3`、`/tmp` 四个临时目录、仓库根
  `xelab.pb`/`xvlog.pb`。
- 禁止/易误用：`qwen_300mhz.bit`（WNS −0.167）、`qwen_300mhz.xsa`、
  平台 `zcu102_qwen40`、`qwen_bd.xsa`（pre-synthesis）。旧 `LLAMA300`
  现为干净的 LLaMA 探针卡（四件，probe BOOT `242DD8E9…`），不能当
  Qwen/正式 300 MHz 卡用。
- 构建目录区分：`build/llama2-7b/vivado/edgellm_rst_bd` = 生产 12-11；
  `build/llama2-7b/vivado/edgellm_dbg_bd` = 调试探针；
  `build/llama2-7b/vivado/edgellm_plclk_20261210` = 旧 12-10 构建，不要当当前产物。
- 文档已同步：`qwen/baremetal/docs/ddr-map.md` §3/§7、`README.md`、
  `AGENTS.md`、`docs/edgellm-zcu102.md` 状态段、`tools/serial_capture.ps1`
  头注释均已按 2026-12-14 状态更新。
- 123 项改动已于 2026-12-14 分组提交到本地 `main`；远端尚未 push，提交需用户明确要求。

## 已知阻塞 / 坑

- **板上 argmax 恒 0 → 已定位根因**：datamover IP 地址位宽 32 截断 40 位地址，
  高段权重全部读错；修复版比特流重建中。探针日志已经确认 logits 是 fp16
  qNaN；修复后需复测 `[dbg logits]` 与输出文本，无 tok/s 结论可沿用。
- **300 MHz 余量薄**：生产版 WNS +0.014 / WHS +0.009；探针版 WNS +0.020 /
  WHS **+0.004**（更薄）。225 MHz 降频试验未改善，但可作低风险运行点。
- **卡状态**：新卡 `ZCU102` 是干净 clock-test 卡（在板上）；旧 `LLAMA300`
  是干净的 LLaMA 探针卡（四件，probe BOOT `242DD8E9…`，MD5 全验）。
  若探针卡 `LOAD1` 短读/`BANK1_SUM` 不符，把探针 BOOT 写到新卡再试。
- **高 2 GiB DDR 依赖动态 SPD**：`llama0.bin` 1.965 GiB 必须整段落进
  `0x8_0000_0000`；FSBL 必须保留 `PSU_DYNAMIC_DDR_CONFIG_EN=1`。
- **模型是 LLaMA2-7B 硬编码**：32 层、32 头、32000 vocab、无 GQA；
  Qwen3-8B 走 `qwen/edgellm` fork，不直接换权重。
- **复位极性是隐性坑**：`proc_sys_reset` 的 `C_EXT_RESET_HIGH` 默认 1，
  `pl_resetn0`/`softReset` 低有效；BD 的 `[BD 41-737] read-only`
  CRITICAL WARNING 不是设置失败，必须查生成后的 xci 落盘值。
- **构建内存是硬约束**：主机 13.7 GB，单个 Vivado impl 峰值约 5.5 GB；
  调试探针构建期间不要并行第二个 Vivado。
- **Vitis 工作区锁**：应用构建要独占 `ws`；残留 `java` 或
  `ws\_ide\.wsdata\.lock` 会报 workspace in use；构建前可停空闲 Vitis
  java 进程。
- **板卡版本与 DDR 速率未确认**：rev1.0/rev1.1、静态 2133 vs 动态 SPD，
  见 [docs/board-reference.md](docs/board-reference.md)。
