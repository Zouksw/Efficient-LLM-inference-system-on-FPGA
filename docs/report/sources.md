# 固定来源与版本

> 目的：避免“论文/仓库已经更新，文档还在引用旧结论”。所有引用都带固定版本；正文用 `file:line`、`repo@commit/path:line`、`arXiv:ID §/Table/Fig` 的粒度。

## 1. 代码与 RTL

| 来源 | 固定版本 | 用途 |
|---|---|---|
| `llama-fpga` 上游 | `https://github.com/adamgallas/llama-fpga`，commit `bdd9020`（2026-07-30） | `DataPath_xN.v`、Scala RTL、`kv260_sdk.c`、`model2bin.py` |
| 本仓库 | 工作区 `F:\FPGA`，2026-12-14 | BD 脚本、ZCU102 SDK、构建产物 |
| 本地 clone | `build/tmp/repos/llama-fpga` | 与上游同 commit；不引用生成 Verilog 的注释作为唯一证据 |
| Qwen 分支 | `qwen/edgellm/scala`、`qwen/baremetal` | 双核拆分、AllReduce、DDR map、18-bit argmax |

**注意**：上游 `EdgeLLMInst.scala` 当前活动配置是 `numOfCore=2`、`DMA_SPLIT=[1,1]` 的另一变体；本仓库 ZCU102 构建用的是 **kv260 生成的 `DataPath_xN.v`**（单核、4×128-bit HP）。不要把 Scala 顶层参数直接当成 ZCU102 构建配置。

## 2. 论文

| 论文 | 固定版本 | 用途 |
|---|---|---|
| DATE'25，Pushing up to the Limit… | arXiv:2502.10659v1 | EdgeLLM 架构、4.9 tok/s、84.5% 带宽、6.57 W 估算、1024 ctx、单轮 |
| Hummingbird | arXiv:2507.03308v2 | 8B/GQA、KV260/ZCU104/U250 带宽-吞吐关系 |
| LlamaF | arXiv:2409.11424v1 | ZCU102 上 TinyLlama-1.1B W8、1.5 tok/s、单 HP 口教训 |
| AWQ | arXiv:2306.00978 | W4A16、g128、scale/zero |
| LLaMA 2 | arXiv:2307.09288 | 模型维度、RoPE、RMSNorm、SwiGLU |
| ReAct | arXiv:2210.03629 | HotpotQA/FEVER 协议 |
| HotpotQA | arXiv:1809.09600 | 数据集、EM/F1 |
| FEVER | arXiv:1803.05355 | 数据集、标签 |

## 3. 官方文档

| 文档 | 版本/日期 | 用途 |
|---|---|---|
| UG1182 ZCU102 Evaluation Board User Guide | v1.6（2019-06-12），本地 `docs/ug1182-zcu102-eval-bd.pdf` | 板卡、SD、SW6、J83、电源 |
| UG1085 Zynq UltraScale+ MPSoC TRM | v2.2（2020-12-04） | PS-PL 端口、启动、时钟 |
| DS891 | v1.9（2021-05-26） | 器件资源、URAM=0 |
| DS925 | v1.20（2022-01-06） | PS DDR4/AXI 速率上限 |
| PG150 | — | PL DDR4 MIG（本设计未用） |

## 4. 本仓库文档（作为证据，不作为最终权威）

| 文档 | 用途 | 注意 |
|---|---|---|
| `PROGRESS.md` | 当前进度、产物、阻塞 | 2026-12-14 上板状态；`Turn: 0`、argmax 0、探针/ Qwen 状态 |
| `docs/edgellm-zcu102.md` | 架构、寄存器、内存、构建 | 2026-12-14 已同步当前哈希与上板状态 |
| `docs/zcu104-pspl-to-zcu102.md` | ZCU104→ZCU102 适配、复位 bug | §8.1 是 bring-up 的一手记录 |
| `docs/board-guide.md` | 制卡、启动、串口、排障 | 上板操作以此为准 |
| `docs/board-reference.md` | 官方规格速查 | 带宽/器件数字以此为准 |
| `edgellm/zcu102_app/REPORT.md` | 移植工作报告 | 路径是旧工作区；证据仍可参考 |
| `react/zcu102/README.md` | ReAct 移植与板端流程 | 旧 PetaLinux/llama.cpp 线 |
| `react/zcu102/PORT_NOTES.md` | 移植偏差、pilot 修复 | 105 例离线测试、Qwen3 thinking 问题 |
| `docs/llama2-7b/papers/supp-date25-llama2-7b-kv260.md` | DATE'25 精读笔记 | 开头自标“尚未经独立核对”；只能当索引 |

## 5. 当前产物哈希（2026-12-14）

| 文件 | 字节 | MD5 | SHA256 |
|---|---:|---|---|
| `build/export/edgellm_300mhz.bit` | 26,510,998 | `36F244B5E6D07EE92FD407B133AC5473` | `835D4809462288BEE7E0C340CEB038CFC977FA5EF222AFF75BF56532C381000B` |
| `build/export/edgellm_300mhz.xsa` | 4,625,037 | `6E5A1B23CFC9DA5157F5B634FE24A97B` | `52C6B7B911B8F9B3E094077243842B18BDC14346ED24BD7E312E7B963DE1B945` |
| `build/export/edgellm_bd.xsa` | 1,081,664 | `9E4963B1CB2E4EE350D3F08559969402` | — |
| `edgellm/zcu102_app/sd/BOOT.bin` | 27,002,824 | `A56390D57282B342F07AF7D6F7B4A8A7` | `D5C9E5FA4387C3F663AB7AC6797497AF551F9ACE0E724AC41C61D9F2DCF47B4B` |
| `.../build/zcu102_edgellm_app.elf` | 674,280 | `39F52C36D49AFEF7E894D2EBB8DBE6E3` | `787F27943139D3BD21B5A9201B213D601279CC83524FC0B112ED6AEA43863E4E` |
| `.../sw/boot/fsbl.elf` | 673,544 | — | — |
| `.../sw/boot/pmufw.elf` | 903,344 | — | — |

> 构建时间线：16:51 的源码降频块无条件执行；17:14 生成 ELF + `BOOT.bin`，是 **225 MHz 调试镜像**（`edgellm/zcu102_app/out/make_boot_clk225.log`）。18:02 源码加入 `ENABLE_PL_CLK_TEST=0`，18:03 重编 ELF 为 300 MHz 默认；**`BOOT.bin` 尚未重出**，所以当前卡仍是 225 MHz。用 18:03 ELF 重出 BOOT 后，MD5 会变。

模型包：

| 文件 | 字节 | MD5 | SHA256 |
|---|---:|---|---|
| `llama0.bin` | 2,109,472,768 | `D79DA1E385CD161EBE546D4C2483175A` | `45BB125D50787BADCC6DF85FD99CE499EA3A43E160DCEE4D736F6FA1B5C2C093` |
| `llama1.bin` | 1,915,437,056 | `7FC8F0AC489B80B131268889A531D677` | `7E947C152EF71DE1128248C25A5BDA18C652E9356A3ED00C0953EA17AD294AFE` |
| `tkz.bin` | 433,869 | `C5A4F2F24B728689A3C4F9E4F79D5112` | `50A52EF822EE9E83DE5CE9D0BE0A025A773D019437F58B5FF9DCAFB063ECE361` |

> 新卡 `I:`（卷标 `ZCU102`，15,913,189,376 B，FAT32 单分区）根目录四件与源文件 MD5 一致；旧 `LLAMA300` 卡因 `llama1.bin` 目录项损坏弃用。

## 5.1 板上实测状态（2026-12-14）

| 项 | 结果 | 证据 |
|---|---|---|
| 到 `Turn: 0` | ✅ | `PROGRESS.md:10-24`；串口 |
| `LOAD0/1` | ✅ 2,109,472,768 / 1,915,437,056 B | `fr=0`、`br` 等于文件大小 |
| `BANK0/1_SUM` | ✅ `e0700c3c` / `3237cba3` | 与主机端一致 |
| `maxLayer` | ✅ 31 | 32 层全部执行；`layerCnt=0` 回卷 |
| argmax | ❌ 恒 0 | `reg04[30:16]=0`，`decodeTk=0` |
| token | ❌ `<unk>` | 连续 20 个后软件中止 |
| 225 MHz 试验 | ❌ 仍为 0 | `PL0_REF_CTRL before=0x01010f00` / `after=0x01011400` |
| 有效 tok/s | ⬜ | 串口 `tps 4.2–4.7` 是坏输出循环速度 |

## 5.2 Qwen3-8B 270 MHz（已上板到 `QWEN_RT_BOOT`）

| 项 | 值 |
|---|---|
| `qwen/edgellm/scala/DataPath_xN.v` | 4,253,230 B，SHA256 `698D5BA41841CF5015066D2BDCCD226B99111026B9916F986514A4AC2B1B90A7` |
| 270 MHz 比特流 | 26,510,995 B，MD5 `A9EB73BFE50FC57292B625ED1DDAE2E9` |
| WNS / WHS | +0.186 / +0.010 |
| 270 MHz XSA | 7,468,798 B，MD5 `E83C4A662D16CB6BE4E58ACCC3EC4D58` |
| PL 地址图 | 40 位恒等映射：M00→`HP0_DDR_LOW` `0x0..0x7FFF_FFFF`，M01→`HP2_DDR_HIGH` `0x8_0000_0000..0x8_7FFF_FFFF`；无 32 位窗口/桥接（XSA hwh `MEMRANGE`） |
| 300 MHz 版 | WNS −0.167，**禁止使用** |
| 卡暂存/写卡 | `build/sd_candidate/qwen_dp` 5 件、5,341,074,841 B；2026-12-14 20:1x 已写入 `ZCU102` 16 GB 卡，卡上 5 个 MD5 与 `bootgen -read` 分区复核通过；已上板到 `QWEN_RT_BOOT`，AXI-Lite 因 `softReset` 复位极性挂死 |
| 主机侧 | `QWEN_PACK_NUMERIC_OK`；单层 RTL smoke（phases 6/13，KV 写回 32/32 stray=0） |
| 36 层端到端 / 板上 | ⬜ 未跑 / 已上板到 `QWEN_RT_BOOT`，AXI-Lite 挂死 |
| 复位修复 | 🔧 BD 已加 NOT+AND；`rebuild_reset_fix_qwen.tcl` 已修正，待重跑；`qwen_270mhz_resetfix.bit` 未产出 |

## 6. 版本冲突清单（已同步/历史）

| # | 冲突 | 处理 |
|---|---|---|
| 1 | `PROGRESS.md` 旧 BOOT MD5 `1c201a06…` vs 当前 `A56390D5…` | 已同步：当前 BOOT 是 17:14 的 225 MHz clock-test 镜像 |
| 2 | `docs/edgellm-zcu102.md` 旧比特流 MD5 `b7b05da7…` vs 当前 `36f244b5…` | 已同步：2026-12-14 文档已更新 |
| 3 | WNS +0.053 vs +0.014 | 已同步：修正版 +0.014 |
| 4 | ELF 673,672/674,152/674,256 vs 当前 674,280 | 已同步：18:03 重编的 674,280 |
| 5 | 当前 BOOT 17:14 含 225 MHz ELF vs 18:03 ELF 默认 300 MHz | 当前卡仍按 225 MHz 记录；用 18:03 ELF 重出 BOOT 后再更新 |
| 6 | `docs/edgellm-zcu102.md` 旧版说 PL 时钟来自 Si570，新版 `:20`/`:159-160` 与 TCL 说 PS `pl_clk0` | 已同步：PS `pl_clk0` → `clk_wiz_0` |
| 7 | 17.06 vs 19.2 GB/s | 两个口径并列：2133 MT/s 与 2400 MT/s；实测有效带宽为准 |
| 8 | 论文 4.9 tok/s vs README `~5` | 引用论文写 4.9；引用 README 写 ~5 |
