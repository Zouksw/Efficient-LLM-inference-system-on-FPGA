# 进度看板

> 更新：2026-12-15 · 主线：[docs/edgellm-zcu102.md](docs/edgellm-zcu102.md) ·
> 技术报告：[docs/report/REPORT.md](docs/report/REPORT.md) ·
> 上板：[docs/board-guide.md](docs/board-guide.md) ·
> 旧 llama.cpp 线：[docs/archive/llama-backend/](docs/archive/llama-backend/)

## 一句话

2026-12-15：LLaMA2-7B EdgeLLM **已修复并板级验证通过**。根因是 BD 重建
`AxiDatamover128b40` 时漏设 `c_addr_width`（IP 默认 32 位），把 `0x8_0000_0000`
起的模型高段截断，最终 logits 变成 fp16 qNaN（`7e00`）、argmax 恒 0。两个 BD
脚本已改为 40 位并加 xci 校验；修复版探针 bitstream/BOOT（WNS +0.013 /
WHS +0.010）上板后 `[dbg logits c407 c38f 444d c107 argmax=74af]`、`decodeTk=29871`，
能输出通顺英文（“Hello! …”），串口 `tps ≈ 4.64`（探针版粗口径）。40 位生产版
比特流已在 `build/llama2-7b/vivado/edgellm_rst_bd` 重建完成（`1DCCEFA6…`，WNS
+0.015 / WHS +0.010），生产 BOOT `F370EEAC…` 已写 `LLAMA300` 卡并完成两轮板级
对话验证（通顺英文，粗口径生成约 4.10 / 4.23 tok/s）；`[timing]` 分项、E1 15 轮与 E2 60 轮主结果完成（E1 中位 4.436、E2 中位 4.458 tok/s，长文摘要 TTFT 中位 58.78 s），E3 300 MHz 稳定性通过（四类各 15 轮 CV ≤0.60%）；仅 290/280 MHz 与功耗待测。

2026-12-08 的旧 `BOOT.bin` 曾在第一次 AXI-Lite 访问挂死；12-11 复位修正版
（WNS +0.014 ns）已替代。复位根因（`C_EXT_RESET_HIGH` 极性 + AND/OR）
见 [docs/zcu104-pspl-to-zcu102.md](docs/zcu104-pspl-to-zcu102.md) §8.1。

## 2026-12-15 当前状态（修复版板级验证）

### LLaMA2-7B EdgeLLM（主线，已修复，板级验证通过）

**修复验证（2026-12-15 实测，`LLAMA300` 卡 + 修复版探针 BOOT `4F825F4E…`）**：

```
[dbg first reg04=0xf4af000b layerCnt=0 maxLayer=31 prefill=0 decodeTk=29871]
[dbg logits c407 c38f 444d c107 argmax=74af]
LLM Response:
  Hello! *smiling* It's nice to meet you. everyone! How are you today?
  Is there something I can help you with or would you like to chat?
</s>
Elapsed PS 10569693 us, tps 4.635896, total token: 49
```

- `argmax=0x74af` = 29871 = `▁Hello`，与 `decodeTk=29871` 一致；前四个 logits
  `c407 c38f 444d c107` 是有限 fp16（约 −4.03 / −3.78 / +4.30 / −2.51），不再
  是 `7e00`（NaN）。
- 输出通顺英文，不再全是 `<unk>`；串口 `tps ≈ 4.64` 是**探针版粗口径**
  （含 debug 打印与 prefill+decode 总 token 统计），不能当正式纯 decode 性能。

**生产版板级验证（2026-12-15 实测，`LLAMA300` 卡 + 生产 BOOT `F370EEAC…`、bit `1DCCEFA6…`）**：

- Turn 0（prompt `你好，介绍一下你自己`，n=23）：
  `[dbg first reg04=0xf4af0017 layerCnt=0 maxLayer=31 prefill=0 decodeTk=29871]`；
  输出“Hello! I'm LLaMA, an AI assistant developed by Meta AI …”通顺英文并正常
  停在 `</s>`；`Elapsed PS 59741533 us, tps 4.485991, total token: 268`。
- Turn 1（prompt `在网上搜集有关deepseek的信息`，n=24）：
  `[dbg first reg04=0xf4af0018 layerCnt=0 maxLayer=31 prefill=0 decodeTk=29871]`；
  多段英文列表回答（带 4-bit 模型常见重复，非功能错误），`</s>` 正常结束；
  `Elapsed PS 146211818 us, tps 4.390890, total token: 642`。
- `[dbg logits 0000 0000 0000 0000 argmax=0000]` 在生产网表上**属正常**：生产
  `DataPath_xN.v` 不含 `0x28..0x38` 探针寄存器（读未映射地址返回 0）；正确性由
  通顺输出与 `reg04[30:16] = 0x74af = 29871`（`decodeTk=29871` = `▁Hello`）证明。
- `total token` = prompt token + 生成 token（含 EOS）；生成速率：Turn 0
  245 tokens / 59.74 s ≈ **4.10 tok/s**，Turn 1 618 tokens / 146.21 s ≈ **4.23 tok/s**。
  串口打印的 `tps` = (n + gen)/elapsed（4.49 / 4.39），含 prefill 与 prompt 计数，
  **未拆分 TTFT/prefill/decode**，不能直接当纯 decode 性能结论。
- 40 位 datamover 修复在生产/探针路径均生效。**40 位生产版已重建完成**
  （2026-12-15 16:48）：`EDGELLM_RESULT=OK`，xci 生成值 40/40，WNS **+0.015** /
  WHS **+0.010**，`All user specified timing constraints are met`，DRC 0 Error；
  `build/export/edgellm_300mhz.bit` 26,510,998 B MD5
  `1DCCEFA65092BE4E8746F5E0302423EE`，XSA 4,641,969 B MD5
  `4B3E2BF49B4FF7AF45ECF5AB67AECAE5`；旧 12-11 版（32 位）归档在
  `edgellm_rst_bd/archive_20261214_pre_fix/`。
- 生产 BOOT 已重打：`edgellm/zcu102_app/out/BOOT.bin` 27,002,824 B MD5
  `F370EEAC49A95C679B40F077692F96EC`（同一 app ELF `39F52C36…`，只换 bit）。
  用探针 bit 重打可精确复现 `4F825F4E…`，用生产 bit 重打精确复现
  `F370EEAC…`，说明 BOOT 组装确定性、除 bitstream 外无其他变化。
- **计时拆分版（2026-12-15 晚，app 重建，比特流仍是 `1DCCEFA6…`）**：
  `zcu102_sdk.c` 新增 `XTime tFirst` 与 `[timing]` 行：从 prompt 开始喂到
  首个生成 token 就绪为 `prefill_us`（TTFT_pl），之后到结束为 `decode_us`，
  `gen_tokens = total - prompt`、`decode_steps = gen_tokens - 1`，并打印
  `prefill_tps`（prompt tokens/time）和 `decode_tps`（decode_steps/decode_us）。
  首版 ELF 678,776 B `840E9D4B…`；BOOT `31B7E2B8…` 27,006,920 B 已写
  `LLAMA300` 卡并实测：
  - Turn 0（`你好，介绍一下你自己`，n=23）：`[timing] encode_us=363
    prefill_us=4867148 decode_us=54786275 prompt_tokens=23 gen_tokens=245
    decode_steps=244 prefill_tps=4.726 decode_tps=4.454`，`prefill+decode =
    59,653,423 µs` 与 `Elapsed PS` 一致；输出通顺英文、正常 `</s>`。
  - Turn 1（`你认为deepseek openai claude哪家公司你更喜欢`，n=31）：
    输出到约 993 token 后开始持续 `\t` 直到 1000 步结束 → 触到
    `maxToken=1024`（`EdgeLLMInst.scala:79`）上下文上限（31+993=1024 回卷）。
    后续所有实验必须满足 `prompt_tokens + gen_tokens ≤ 1024`。
  - 同日把 `MAX_PROMPT_LEN` 64→2048 字符（`rendered_prompt[4096]`、
    `prompt_tokens[4096]`）以支持 E1/E2 长 prompt，重出 ELF 678,776 B
    `CBCA4822…` 与 BOOT `302C6699…`（27,006,920 B，比特流仍 `1DCCEFA6…`）。
    2026-12-15 已写 `LLAMA300` 卡（四件 MD5 全对，`CARD_WRITE_VERIFY bad=0`）。
  - E1 首轮（17:52–18:05）暴露 RTL `tokenIndex` 64 深无背压队列：连写 >64 prefill
    token 溢出卡死（T128 n=127）；app prefill 循环加流控（每写一个 token 等
    `reg04[15:0]` tokenCnt 递增）后 ELF 678,880 B `D1B12617…` / BOOT `8A64A523…`
    已写 `LLAMA300` 卡；18:22–18:36 自动串口 bench 完成 E1 15 轮复测（T128/T256/T512
    正常，纯 decode 4.299–4.468 tok/s，prefill 5.309–105.709 s）。
  - 正式实验已设计并落盘：`docs/report/experiments/DESIGN.md`（E1–E3 流程、
    CSV schema、判据）、`prompts_e1.csv`（25–487 token 5 档）、`prompts_e2.csv`
    （20 条 15–329 token）、`E-2026-12-15-timing-split.md`（首测记录）、
    `tools/tkz_tokenize.py`（`--check` 与 4 条板级日志一致）、
    `tools/parse_timing_log.py`（`--selftest` PASSED）。注意 `[dbg logits]`
    仍在，生产网表上仍读 0。

修复前记录（历史）：

- 已实测通过（新卡 `ZCU102`，clock-test BOOT `A56390D5`）：
  - `LOAD0 fr=0 br=2109472768`、`LOAD1 fr=0 br=1915437056`，两段都读满；
  - `BANK0_SUM=e0700c3c`、`BANK1_SUM=3237cba3`，与主机端一致；
  - `BANK0_HEAD`/`BANK1_HEAD` 与 `llama0.bin`/`llama1.bin` 首 16 B 一致；
  - prompt token `1 518 25580 29962 ...` 是合法 LLaMA2 `[INST]` 编码；
  - `maxLayer=31`，32 层全部执行；`layerCnt=0` 是计数器回卷，正常。
- 修复前未解决：
  - 每个 token 的 `reg04[30:16]`（argmax）都是 0，`decodeTk=0`，输出 20 个
    `<unk>` 后软件主动中止；串口 `tps ≈ 4.2–4.7` 是坏输出下的循环速度，不作性能。
  - 降时钟试验已确认生效：`PL0_REF_CTRL before=0x01010f00`、
    `after=0x01011400`（PL ≈ 225 MHz），但 argmax 仍为 0。因此 300 MHz
    `szPacker` +0.014 ns 路径不是唯一原因。
  - 长 prompt 测试被串口回显污染（prompt 实际是 app 自己的日志）；即使
    `n=50` 仍为 0，短 prompt 的 K/V scale 窗口暂不作为主因。
  - 探针已读出：`[dbg logits 7e00 7e00 7e00 7e00 argmax=0000]`，**最终 tag-35
    logits 是 fp16 qNaN（0x7e00），不是 0**；sampler 不是根因。

**根因（2026-12-14 已定位，12-15 板级确认）**：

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
  MM2S/S2MM 都是 40；修复版 `.xci` 实测 `C_M_AXI_MM2S/S2MM_ADDR_WIDTH=40`。
- 数据/布局本身没问题：按 `GenMemCmdLenAlign` 公式复算，
  `denseLayer_len=0x6E1C000`，first half = `0x7DBC0000`、second half =
  `0x722B4000`，与 `llama0.bin`/`llama1.bin` 字节数**逐字节相等**；
  `llama1+0x6E1C0000` 是最终 norm scale（fp16≈1.0），`+0x6E1C2000` 起是
  lm_head int4 权重；pack 由 notebook 用 `num_core=1, dma_split=[4,1],
  SCALE_UP=4` 生成。

调试探针（修复版已板级验证）：

- 网表：`build/tmp/repos/llama-fpga/kv260/.../DataPath_xN_debug.v`，在
  `DataPath` 内抓前 4 个 tag-35 `node_allReduceOut` 与 `sample_argmax`，经
  AXI-Lite `0x28/0x2c/0x30/0x34/0x38` 读出。
- BD 脚本：`scripts/create_bd_edgellm_debug.tcl`；构建目录
  `build/llama2-7b/vivado/edgellm_dbg_bd`。
- **修复前**（2026-12-14 19:49）：WNS +0.020 / WHS +0.004；bit 26,510,998 B
  MD5 `7298DFCA…`；XSA 4,779,402 B MD5 `3F31171B…`；BOOT `242DD8E9…`。
  板上日志 `[dbg logits 7e00 ×4 argmax=0000]`。全部归档在
  `.../archive_20261214_pre_fix/`（含旧 BOOT/bif/console）。
- **修复后**（2026-12-14 22:49，`c_addr_width=40`）：`EDGELLM_RESULT=OK`，
  WNS **+0.013 ns**、WHS **+0.010 ns**，`All user specified timing constraints
  are met`；xci 实测 `C_M_AXI_MM2S/S2MM_ADDR_WIDTH=40`。bit 26,510,998 B，
  MD5 `5FDAEA4AEBB7A26DEA6408CECF8B2F17`；XSA 4,611,810 B，MD5
  `004F762A593EB241A7E842D98F994D92`。
- 构建插曲：首次 OOC 综合时 `fp16div12_synth_1` 进程因主机内存紧张
  静默退出（14.7 GB，仅剩 2.7 GB）；用
  `build/llama2-7b/vivado/edgellm_dbg_bd/resume_after_ooc_fail.tcl`
  从已落盘工程续跑（重跑该 OOC + `synth_1` + `impl_1`），未丢已完成的综合。
- App：`edgellm/zcu102_app/src/zcu102_sdk.c` 已加 `0x28..0x38` 读取；
  ELF `edgellm/zcu102_app/ws/zcu102_edgellm_app/build/zcu102_edgellm_app.elf`
  674,280 B，MD5 `39F52C36D49AFEF7E894D2EBB8DBE6E3`（未变）。
- 修复版探针 BOOT：`build/llama2-7b/baremetal/out_dbg/BOOT.bin` 27,002,824 B，
  MD5 `4F825F4E2E4531035315A5520EADBC5F`（旧 `242DD8E9`）。用旧 bit 重打
  BOOT 可复现 `242DD8E9`，新旧 BOOT 差异只落在 bitstream 段
  （offset 1,220,920–26,800,271，位于 payload 88,944–26,599,643 内），
  说明只换了比特流。
- 板级结果（修复前）：`[dbg logits 7e00 7e00 7e00 7e00 argmax=0000]`、
  `maxLayer=31`、`n=11/23` prompt、`tps≈4.72`；每轮 20 个 `<unk>` 后中止。
- 板级结果（修复后，2026-12-15）：见上节；`argmax=74af`、`decodeTk=29871`、
  输出通顺英文；生产版已板级验证两轮对话（粗口径约 4.10/4.23 tok/s）；随后完成 `[timing]` 分项计时与 E1 15 轮（中位 4.436 tok/s）、E2 60 轮（中位 4.458 tok/s，4.341–4.485、long_summary TTFT 中位 58.78 s）及 E3 300 MHz 稳定（四类各 15 轮 CV ≤0.60%）；290/280 MHz 与功耗待测。

### 卡与残余项

- `LLAMA300` 卡（32 GB）：2026-12-14 22:56 已写入修复版探针 BOOT
  `4F825F4E…`，四件 MD5 全部复核通过；2026-12-15 已在该卡完成修复版探针
  板级验证。该卡是可疑介质，若启动 `LOAD1` 短读/`BANK1_SUM` 不符，按上节
  说明换卡/重写卡；生产版 BOOT `F370EEAC…` 已写入该卡并完成两轮板级验证；
  2026-12-15 晚已换成计时拆分版 BOOT `31B7E2B8…`（四件 MD5 全对），后续分项测量
  优先在此卡复测。
- `ZCU102` 卡（16 GB）：此前的旧实验卡，不直接作为 LLaMA 正式卡使用；正式
  测试前需按 LLaMA 四件重新制卡（`BOOT.bin`、`llama0.bin`、`llama1.bin`、
  `tkz.bin`）并逐件复核 MD5。
- 本地 `edgellm/zcu102_app/sd/BOOT.bin` 仍是 17:14 的 225 MHz clock-test
  镜像 `A56390D5…`；18:03 ELF 已默认 300 MHz；现行 `edgellm/zcu102_app/out/BOOT.bin`
  是计时拆分版 `31B7E2B8…`（生产 bit + 新 ELF），已写 `LLAMA300` 卡。
- 本轮已清理：失败 Vitis 工作区 `edgellm/zcu102_app/ws_dbg3`、`/tmp` 下的
  临时 boot check 目录、仓库根 `xelab.pb`/`xvlog.pb`。
- 禁止/易误用：`build/export/edgellm_300mhz.bit` 现为 12-15 40 位生产版
  （`1DCCEFA6…`）；12-11 旧版（32 位 datamover，`36F244B5…`）已弃用归档；
  `LLAMA300` 卡现装 prefill 流控 BOOT `8A64A523…`（E1 15 轮复测通过）；正式版本以
  `out/BOOT.bin` 与当前 `build/export/` 为准。
- 仓库已整理并推送至 GitHub `main`（2026-12-16）；2026-12-14 的 123 项改动已包含在内；大体积
  工作区/模型包由 `.gitignore` 忽略、保留在本地，不要 `checkout/reset/clean`。

## 当前主线：EdgeLLM LLaMA2-7B AWQ @ ZCU102

| 阶段 | 状态 | 说明 |
|---|---|---|
| EdgeLLM BD 与比特流 | ✅ 生产版已重建 | 12-15 生产 300 MHz bit `1dccefa6…` 26,510,998 B、XSA `4b3e2bf4…` 4,641,969 B，WNS **+0.015** / WHS **+0.010**、`All user specified timing constraints are met`；xci 生成值 40/40；旧 12-11 版（32 位）归档在 `edgellm_rst_bd/archive_20261214_pre_fix/` |
| 平台 / BSP / FSBL / PMUFW | ✅ 已重建 | `zcu102_edgellm`；UART0 + xilffs(SD)；Vitis 应用构建已在新路径跑通 |
| 应用 ELF | ✅ 计时拆分+长 prompt+prefill 流控版 | 基线 673,168 B；clock-test 674,256 B；探针 674,280 B（`39F52C36…`）；计时拆分 678,776 B（`840E9D4B…`）；计时拆分+`MAX_PROMPT_LEN=2048` 678,776 B（`CBCA4822…`）；计时拆分+长 prompt+prefill 流控 678,880 B（`D1B12617…`，当前） |
| `BOOT.bin` | ✅ prefill 流控版已写卡并复测 | clock-test `A56390D5…`（`sd/`）；探针修复后 `4F825F4E…` 已板级验证；生产 `F370EEAC…` 已板级验证；计时拆分 `31B7E2B8…` 已写卡并首测；计时拆分+长 prompt `302C6699…` 已写 `LLAMA300` 卡；计时拆分+长 prompt+prefill 流控 `8A64A523…` 27,006,920 B 已写 `LLAMA300` 卡并校验四件 MD5（2026-12-15 18:05），E1 15 轮与 E2 60 轮复测通过 |
| SD 模型包 | ✅ 已验证 | KV260 LLaMA2-7B AWQ 包：`llama0.bin` 2,109,472,768 B、`llama1.bin` 1,915,437,056 B、`tkz.bin` 433,869 B，四件 MD5 已复核 |
| 上板启动与输出 | ✅ 探针/生产版/E1/E2/E3 验证通过 | 2026-12-15：探针 `argmax=74af`、`decodeTk=29871`、通顺英文；40 位生产版两轮对话通过（粗口径 4.10/4.23 tok/s）；`[timing]` 首轮纯 decode 4.454 tok/s；E1 15 轮 4.299–4.468 tok/s（中位 4.436）；E2 60 轮 4.341–4.485 tok/s（中位 4.458），E3 300 MHz 稳定 |

## 资产与支线

| 线 | 状态 | 结论 / 位置 |
|---|---|---|
| v5 K-quant GEMV | ✅ 保留算子 | `hls/gemv_k/`：黄金模型 + HLS + 主机对拍 + C 仿真 25/25；未接 EdgeLLM 数据流 |
| prefill tiled Q2_K GEMM | 🔶 保留原型 | v3e@200 MHz：4×128-bit 权重口、II=1、BRAM 267 / DSP 247 / LUT 103,097；csim/cosim 5/5；未接 BD |
| 论文复现 | 📄 已归档 | 原 `docs/repro/` 15 篇移至 `docs/archive/llama-backend/repro/`；代码在 `repro/` |
| llama.cpp FPGA 后端 | 🗑️ 已删除 | `chipdoctor/ggml-fpga/`、`chipdoctor/deploy/`、host/aarch64 产物、`build/sdcard/`；文档在 `docs/archive/llama-backend/` |
| M1 INT8 GEMV v4 | ✅ 历史 | 7.95 GB/s（综合口径），未上板；`hls/gemv/` |
| ReAct 端侧复现 | 🔶 主机侧 | 离线测试 105 例 0 失败；板上 100 题未跑；`react/` |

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

1. **修复已完成并板级验证**：修复版探针 bitstream（`5FDAEA4A…`，WNS +0.013 /
   WHS +0.010）与 BOOT `4F825F4E…` 已在 `LLAMA300` 卡通过验证：
   `argmax=74af`、`decodeTk=29871`、通顺英文；旧产物在
   `edgellm_dbg_bd/archive_20261214_pre_fix/`。
2. **生产版已写卡并板级验证通过**（2026-12-15 16:48 构建，16:49 写卡，随后上板）：
   `create_bd_edgellm_zcu102.tcl`（含 `c_addr_width=40` + xci 校验）构建通过，
   `EDGELLM_RESULT=OK`，WNS **+0.015** / WHS **+0.010**；
   `build/export/edgellm_300mhz.bit` MD5 `1DCCEFA65092BE4E8746F5E0302423EE`
   （26,510,998 B）、XSA `4B3E2BF49B4FF7AF45ECF5AB67AECAE5`（4,641,969 B）；
   `edgellm/zcu102_app/out/BOOT.bin` MD5
   `F370EEAC49A95C679B40F077692F96EC`（27,002,824 B，`LLAMA300` 卡四件 MD5 全对）。
   Turn 0/1 均输出通顺英文、正常 `</s>` 结束；生成速率约 4.10 / 4.23 tok/s
   （`total token` 含 prompt，串口 tps 4.49/4.39 为粗口径）。旧 12-11 产物归档在
   `.../archive_20261214_pre_fix/`。
3. **计时拆分 + 长 prompt 版**（app 重建，比特流不变 `1DCCEFA6…`）：
   - 首版 `31B7E2B8…` 已实测：Turn 0 `[timing] encode_us=363 prefill_us=4867148
     decode_us=54786275 prompt_tokens=23 gen_tokens=245 decode_steps=244
     prefill_tps=4.726 decode_tps=4.454`（n=1，纯 decode 4.454 tok/s）；
     Turn 1（n=31）在约 993 token 后触 1024 上下文上限输出 `\t`。
   - `MAX_PROMPT_LEN` 64→2048（`rendered_prompt[4096]`、`prompt_tokens[4096]`），
     当前 ELF `D1B12617…`、BOOT `8A64A523…`（27,006,920 B，prefill 流控）——已写 `LLAMA300` 卡。
4. **正式实验（E1/E2 完成，E3 300 MHz 完成；290/280 MHz 与功耗待测）**：按 `docs/report/experiments/DESIGN.md`：
   - 卡已写 `8A64A523…`（2026-12-15 18:05，四件 MD5 全对）；E1 15 轮完成（`results_e1.csv`）；
   - E1 上下文扫描：✅ 2026-12-15 18:22–18:36，15 轮 `flag=ok`，decode 4.299–4.468 tok/s，prefill 5.309–105.709 s（T128/T256/T512 通过）；
   - E2 主结果：✅ 2026-12-15 19:29–20:36，4 类各 5 条×3=15 轮/上电，共 60/60 轮 `flag=ok`/`eos=1`；decode 中位 4.458 tok/s（4.341–4.485），四类中位 short_qa 4.472 / code 4.444 / reasoning 4.465 / long_summary 4.369；long_summary TTFT 中位 58.780 s；结果 `results_e2.csv`；
   - E3：✅ 300 MHz 稳定性由 E2 四类各连续 15 轮覆盖（CV 0.18–0.60%、首末漂移 −0.63%~+0.54%、无挂死/LOAD 错误）；290/280 MHz 需重出 bit，`⬜`；
   - 功耗（无功率计）与 E4/E6 引用项保持 `⬜`；
   - 结果已回填 REPORT §10.1/§10.3/§10.4（表 28/28c/§10.5）、claim-ledger C60–C64、sources、E 记录 §7–§8 与 `results_e2.csv`。
   - B2 同板 A53 CPU 参考：用户 2025-05-29 llama.cpp `b1-f5027fb` 8 模型（Qwen2.5/Qwen3 0.5B–4B）prefill 1.1–8.5 t/s、decode 0.9–5.2 t/s，已整理 `results_cpu_qwen.csv`、原始日志 `logs/cpu-qwen-sweep-20250529-191040.log` 与 REPORT 表 22 B2/表 28e；模型/量化不同仅参考、不重跑。
5. 卡可靠性：`LLAMA300` 卡现装 `8A64A523…`（四件 MD5 全对，E1 15 轮与 E2 60 轮已复测）；若 `LOAD1` 短读/`BANK1_SUM` 不符，按上节说明换卡/重写卡。
   `ZCU102` 卡正式测试前按 LLaMA 四件重新制卡。

## 残余项 / 禁止项

- 已清理：`edgellm/zcu102_app/ws_dbg3`、`/tmp` 四个临时目录、仓库根
  `xelab.pb`/`xvlog.pb`。
- 禁止/易误用：旧 `build/export/edgellm_300mhz.bit`（12-11，32 位 datamover）
  已弃用并归档；现行 `build/export/edgellm_300mhz.bit` 是 12-15 40 位修复版
  （`1DCCEFA6…`）。`LLAMA300` 卡现装 `8A64A523…`（计时拆分+长 prompt+prefill 流控，E1 15 轮与 E2 60 轮复测通过）；
  此前 `31B7E2B8…`/`F370EEAC…` 均已完成板级验证。
- 构建目录区分：`build/llama2-7b/vivado/edgellm_rst_bd` = 40 位生产版
  （12-15 完成，`1DCCEFA6…`；旧 12-11 在 `archive_20261214_pre_fix/`）；
  `build/llama2-7b/vivado/edgellm_dbg_bd` = 调试探针（修复版 `5FDAEA4A…`）；
  `build/llama2-7b/vivado/edgellm_plclk_20261210` = 旧 12-10 构建，不要当当前产物。
- 123 项改动已于 2026-12-14 分组提交到本地 `main`；2026-12-16 连同后续报告与文档整理一并推送至 GitHub `main`（后续提交需用户明确要求）。
- 文档已同步：`README.md`、`AGENTS.md`、`docs/edgellm-zcu102.md`、
  `docs/report/REPORT.md`/`REPORT.feishu.md`、`docs/report/sources.md`、
  `docs/report/claim-ledger.csv` 已按 2026-12-15 的 LLaMA 修复版状态更新。

## 已知阻塞 / 坑

- **argmax 恒 0 已修复并板级验证（2026-12-15）**：根因是 datamover IP 默认
  32 位地址截断 40 位地址；修复版探针上板后 `[dbg logits c407 c38f 444d c107
  argmax=74af]`、`decodeTk=29871`、输出通顺英文、串口 `tps ≈ 4.64`（探针粗口径）。
  40 位生产版已重建完成（WNS +0.015 / WHS +0.010，`1DCCEFA6…`），
  `build/export/` 与生产 BOOT `F370EEAC…` 已更新，且已在 `LLAMA300` 卡上完成
  板级验证（Turn 0/1 通顺英文、`</s>` 正常结束；生成速率约 4.10 / 4.23 tok/s，
  串口 `tps` 含 prompt 计数，为粗口径）。
- **生产网表 `[dbg logits]` 读 0 是正常现象**：生产 `DataPath_xN.v` 不含
  `0x28..0x38` 探针寄存器；继续用 `reg04[30:16]` 与输出文本判断即可。只有探针
  网表（`DataPath_xN_debug.v`）才有 logits 探针。
- **300 MHz 余量薄**：修复版探针 WNS +0.013 / WHS +0.010；修复版生产版
  WNS **+0.015** / WHS **+0.010**（均满足约束）。旧 12-11 生产版（32 位
  datamover）WNS +0.014 / WHS +0.009，归档保留。
  225 MHz 降频试验未改善坏输出，但可作低风险运行点。
- **卡状态**：`LLAMA300` 卡现装 `8A64A523…`（计时拆分+长 prompt+prefill 流控，
  2026-12-15 18:05 写入、四件 MD5 全对）；E1 15 轮（18:22–18:36）与 E2 60 轮（19:29–20:36，4 次上电）已在板上完成；E3 300 MHz 稳定。
  `ZCU102` 卡是旧实验卡，正式测试前需按 LLaMA 四件重新制卡。两张卡当前物理位置以实际插卡为准；若
  `LOAD1` 短读/`BANK1_SUM` 不符，按上节说明换卡/重写卡。
- **上下文窗口 1024（实验硬约束）**：`maxToken=1024`（`EdgeLLMInst.scala:79`），
  `prompt_tokens + gen_tokens` 超过 1024 会 KV 回卷、输出退化成重复 `\t`
  （Turn 1：n=31 生成约 993 后出现）；`MAX_DECODE_LEN=1000` 未按窗口截断
  （用户决定不改），实验 prompt 必须自行满足预算。
- **E1 首轮（2026-12-15 17:52–18:05，BOOT `302C6699…`）**：T24(n=25) decode 4.474 tok/s
  (prefill 5.297 s)；T64(n=55) decode 4.470 tok/s (prefill 11.682 s)；**T128(n=127)
  卡死**：`[dbg prompt n=127]` 后串口 0 字节（不是换行/`\t` 输出）。根因：RTL
  tokenIndex 无背压 Flow + 多处 `queue(64)`（`DataPath.scala:204` 等），连写 >64
  个 prefill token 触发溢出丢令牌。app 已加流控（每写一个 token 等 `reg04[15:0]`
  tokenCnt 递增）：新 ELF `D1B12617…`、BOOT `8A64A523…`（已写 `LLAMA300` 卡并校验四件 MD5，2026-12-15 18:05），已于 18:22–18:36 完成 E1 15 轮复测。
- **E1 正式复测（2026-12-15 18:22–18:36，BOOT `8A64A523…`）**：15/15 轮 `flag=ok`、
  `eos=1`、无 `[warn] prefill token timeout`；T128/T256/T512 正常。纯 decode：
  n=25/55/127/235/487 分别 4.463/4.463/4.436/4.395/4.299 tok/s（中位 4.436）；
  prefill 5.309/11.706/27.120/50.438/105.709 s（线性 `217,401.5·n − 337,035` µs，
  R²=0.99997）；结果 `docs/report/experiments/results_e1.csv`、日志
  `logs/serial-bench-20261215-182202.log`。解析器已支持日志首段无 `Turn:` 头
  （`--selftest` 补用例）。
- **正式实验（E1/E2/E3 300 MHz 完成；290/280 MHz、功耗与 ReAct 待测）**：`docs/report/experiments/DESIGN.md`、
  `prompts_e1.csv`、`prompts_e2.csv`、`results_e1.csv`、`results_e2.csv`、`E-2026-12-15-timing-split.md`；
  工具 `tools/tkz_tokenize.py`（`--check` PASSED）、`tools/parse_timing_log.py`（`--selftest` PASSED）
  与 `tools/zcu102_bench.ps1`。
- **E2 主结果（2026-12-15 19:29–20:36，BOOT `8A64A523…`，4 次上电）**：四类各 15 轮共
  60/60 轮 `flag=ok`、`eos=1`、无 prefill timeout；decode 中位 4.458 tok/s（范围
  4.341–4.485），四类中位 short_qa 4.472 / code 4.444 / reasoning 4.465 / long_summary
  4.369；`prompt+gen` 最大 479≤1024；long_summary TTFT 中位 58.780 s（prefill 57.665 s）；
  按 `W(n)` 反推有效带宽 15.35–15.67 GB/s（中位 15.58）`[估算]`；日志
  `logs/serial-bench-20261215-{192920,194358,200454,201618}.log`，结果 `results_e2.csv`。
- **E3 300 MHz 稳定性**：E2 四类各连续 15 轮（4 次上电、共 60 轮、累计约 50 min）
  decode 变异系数 0.18–0.60%，首 3 轮→末 3 轮漂移 −0.63%~+0.54%，无挂死/LOAD 错误；
  290/280 MHz 需重出 bit，保持 `⬜`。
- **高 2 GiB DDR 依赖动态 SPD**：`llama0.bin` 1.965 GiB 必须整段落进
  `0x8_0000_0000`；FSBL 必须保留 `PSU_DYNAMIC_DDR_CONFIG_EN=1`。
- **模型是 LLaMA2-7B 硬编码**：32 层、32 头、32000 vocab、无 GQA；本轮只部署
  LLaMA2-7B，不直接换权重。
- **复位极性是隐性坑**：`proc_sys_reset` 的 `C_EXT_RESET_HIGH` 默认 1，
  `pl_resetn0`/`softReset` 低有效；BD 的 `[BD 41-737] read-only`
  CRITICAL WARNING 不是设置失败，必须查生成后的 xci 落盘值。
- **构建内存是硬约束**：主机 13.7 GB，单个 Vivado impl 峰值约 5.5 GB；
  构建期间不要并行第二个 Vivado。
- **Vitis 工作区锁**：应用构建要独占 `ws`；残留 `java` 或
  `ws\_ide\.wsdata\.lock` 会报 workspace in use；构建前可停空闲 Vitis
  java 进程。
- **板卡版本与 DDR 速率未确认**：rev1.0/rev1.1、静态 2133 vs 动态 SPD，
  见 [docs/board-reference.md](docs/board-reference.md)。
