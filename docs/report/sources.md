# 固定来源与版本

> 目的：避免“论文/仓库已经更新，文档还在引用旧结论”。所有引用都带固定版本；正文用 `file:line`、`repo@commit/path:line`、`arXiv:ID §/Table/Fig` 的粒度。

## 1. 代码与 RTL

| 来源 | 固定版本 | 用途 |
|---|---|---|
| `llama-fpga` 上游 | `https://github.com/adamgallas/llama-fpga`，commit `bdd9020`（2026-07-30） | `DataPath_xN.v`、Scala RTL、`kv260_sdk.c`、`model2bin.py` |
| 本仓库 | 工作区 `F:\FPGA`，2026-12-15 | BD 脚本、ZCU102 SDK、构建产物、板级日志 |
| 本地 clone | `build/tmp/repos/llama-fpga` | 与上游同 commit；不引用生成 Verilog 的注释作为唯一证据 |

**注意**：上游 `EdgeLLMInst.scala` 当前活动配置是 `numOfCore=2`、`DMA_SPLIT=[1,1]` 的另一变体；本仓库 ZCU102 构建用的是 **kv260 生成的 `DataPath_xN.v`**（单核、4×128-bit HP）。不要把 Scala 顶层参数直接当成 ZCU102 构建配置。

## 2. 论文

| 论文 | 固定版本 | 用途 |
|---|---|---|
| DATE'25，Pushing up to the Limit… | arXiv:2502.10659v1 | EdgeLLM 架构、4.9 tok/s、84.5% 带宽、6.57 W 估算、1024 ctx、单轮 |
| Hummingbird | arXiv:2507.03308v2 | LLaMA3-8B GPTQ W4/KV8、embedding 卸载/4K ctx；KV260 4.8、ZCU104 8.6、U250 19.4 tok/s（Table V） |
| LlamaF | arXiv:2409.11424v1 | ZCU102 上 TinyLlama-1.1B W8、205 MHz 1.5 tok/s、7.7% 带宽利用率 |
| AWQ | arXiv:2306.00978 | W4A16、g128、scale/zero |
| LLaMA 2 | arXiv:2307.09288 | 模型维度、RoPE、RMSNorm、SwiGLU |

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
| `PROGRESS.md` | 当前进度、产物、阻塞 | 2026-12-15 修复版探针与 40 位生产版均板级验证通过；E1 15 轮、E2 60 轮与 E3 300 MHz 稳定均完成（BOOT `8A64A523…`，E2 中位 4.458 tok/s）；290/280 MHz、功耗待测 |
| `docs/edgellm-zcu102.md` | 架构、寄存器、内存、构建 | 2026-12-15 已同步修复版验证状态与卡状态 |
| `docs/zcu104-pspl-to-zcu102.md` | ZCU104→ZCU102 适配、复位 bug | §8.1 是 bring-up 的一手记录 |
| `docs/board-guide.md` | 制卡、启动、串口、排障 | 上板操作以此为准 |
| `docs/board-reference.md` | 官方规格速查 | 带宽/器件数字以此为准 |
| `edgellm/zcu102_app/REPORT.md` | 移植工作报告 | 路径是旧工作区；证据仍可参考 |
| `docs/llama2-7b/papers/supp-date25-llama2-7b-kv260.md` | DATE'25 精读笔记 | 开头自标“尚未经独立核对”；只能当索引 |

## 5. 当前产物哈希（2026-12-15）

| 文件 | 字节 | MD5 | SHA256 |
|---|---:|---|---|
| `build/export/edgellm_300mhz.bit`（12-15 40 位生产版） | 26,510,998 | `1DCCEFA65092BE4E8746F5E0302423EE` | `A73FE53A09832D749B09834224A1BB68B085B7D7F7F1872668EE221F919C90E0` |
| `build/export/edgellm_300mhz.xsa`（12-15 40 位生产版） | 4,641,969 | `4B3E2BF49B4FF7AF45ECF5AB67AECAE5` | `962B32B0B1B9F13C3DFFDBA1174D423E29A010BBE5E41D5370D1178D31C1053F` |
| `build/export/edgellm_300mhz.bit`（12-11 旧生产版，归档） | 26,510,998 | `36F244B5E6D07EE92FD407B133AC5473` | `835D4809462288BEE7E0C340CEB038CFC977FA5EF222AFF75BF56532C381000B` |
| `build/export/edgellm_300mhz.xsa`（12-11 旧生产版，归档） | 4,625,037 | `6E5A1B23CFC9DA5157F5B634FE24A97B` | `52C6B7B911B8F9B3E094077243842B18BDC14346ED24BD7E312E7B963DE1B945` |
| `build/export/edgellm_bd.xsa` | 1,081,664 | `9E4963B1CB2E4EE350D3F08559969402` | — |
| `edgellm/zcu102_app/sd/BOOT.bin`（本地 clock-test） | 27,002,824 | `A56390D57282B342F07AF7D6F7B4A8A7` | `D5C9E5FA4387C3F663AB7AC6797497AF551F9ACE0E724AC41C61D9F2DCF47B4B` |
| `edgellm/zcu102_app/out/BOOT.bin`（计时拆分+长 prompt+prefill 流控，当前） | 27,006,920 | `8A64A523B75E9BDC0F209BCE2DCF95AD` | `DA0DA55DEB487FC89C649BBE0A0CA539FCF3290C666A875AC99CE3B9C071DE1D` |
| `out/BOOT.bin` 历史版（计时拆分+长 prompt） | 27,006,920 | `302C66993FC972FEBB70EE9196C20585` | `A39996D6A8CBD0EA331F10259FCED98F90DEAE1130810E71D2D71AF671FD5CF6` |
| `edgellm/zcu102_app/out/BOOT.bin` 历史版 | 27,002,824 / 27,006,920 | `F370EEAC49A95C679B40F077692F96EC`（生产版）/ `31B7E2B8BCF301B24E15517DD3472674`（计时拆分首版） | `5D565DE0…`（生产版）；首版 SHA256 未留存 |
| 修复版探针 bit（`build/llama2-7b/vivado/edgellm_dbg_bd/edgellm_dbg_300mhz.bit`） | 26,510,998 | `5FDAEA4AEBB7A26DEA6408CECF8B2F17` | — |
| 修复版探针 XSA | 4,611,810 | `004F762A593EB241A7E842D98F994D92` | — |
| 修复版探针 BOOT（`build/llama2-7b/baremetal/out_dbg/BOOT.bin`） | 27,002,824 | `4F825F4E2E4531035315A5520EADBC5F` | — |
| `.../build/zcu102_edgellm_app.elf`（计时拆分+长 prompt+prefill 流控，当前） | 678,880 | `D1B126177FC6ADB8A5FF78FF370BD7F4` | — |
| `.../build/zcu102_edgellm_app.elf` 历史版 | 674,280 / 678,776 | `39F52C36D49AFEF7E894D2EBB8DBE6E3`（探针读取版）/ `840E9D4B4D997D33C28C369DDC883010`（`[timing]` 首版） | `787F2794…`（探针版）；首版 SHA256 未留存 |
| `.../sw/boot/fsbl.elf` | 673,544 | — | — |
| `.../sw/boot/pmufw.elf` | 903,344 | — | — |

> 构建时间线：16:51 的源码降频块无条件执行；17:14 生成 ELF + `BOOT.bin`，是 **225 MHz clock-test 镜像**（`edgellm/zcu102_app/out/make_boot_clk225.log`）。18:02 源码加入 `ENABLE_PL_CLK_TEST=0`，18:03 重编 ELF 为 300 MHz 默认；**本地 `sd/BOOT.bin` 尚未替换**，仍是 225 MHz 镜像。19:49 修复前探针 bit/BOOT（`7298DFCA…`/`242DD8E9…`）；22:49 修复版探针（`c_addr_width=40`）bit/XSA/BOOT（`5FDAEA4A…`/`004F762A…`/`4F825F4E…`），BOOT 已写 `LLAMA300` 卡，并于 2026-12-15 板级验证通过。12-11 生产版比特流是 32 位 datamover，已弃用；12-15 16:48 40 位生产版重建完成（bit `1DCCEFA6…`、XSA `4B3E2BF4…`、WNS +0.015 / WHS +0.010、DRC 0 Error），16:49 生产 BOOT `F370EEAC…` 写入 `LLAMA300` 卡并随后完成两轮板级对话验证（通顺英文、正常 `</s>`；粗口径生成约 4.10 / 4.23 tok/s）。12-15 晚 `zcu102_sdk.c` 加 `[timing]` 分项计时（ELF `840E9D4B…`、BOOT `31B7E2B8…`），在 `LLAMA300` 卡取得首轮分项实测（decode 4.454 tok/s）；随后 `MAX_PROMPT_LEN` 提到 2048 字符重编（ELF `CBCA4822…`、BOOT `302C6699…`，比特流仍 `1DCCEFA6…`），供 E1/E2 长 prompt 使用。E1 首轮在 `302C6699…` 上暴露 >64 prefill token 队列溢出卡死（T128），app 加流控后生成 ELF `D1B12617…` / BOOT `8A64A523…`（18:05 写 `LLAMA300` 卡，四件 MD5 复核 `VERIFY bad=0`）；18:22–18:36 自动串口 bench 完成 E1 15 轮复测（decode 4.299–4.468 tok/s、prefill 5.309–105.709 s、15/15 `flag=ok`/`eos=1`）。

模型包：

| 文件 | 字节 | MD5 | SHA256 |
|---|---:|---|---|
| `llama0.bin` | 2,109,472,768 | `D79DA1E385CD161EBE546D4C2483175A` | `45BB125D50787BADCC6DF85FD99CE499EA3A43E160DCEE4D736F6FA1B5C2C093` |
| `llama1.bin` | 1,915,437,056 | `7FC8F0AC489B80B131268889A531D677` | `7E947C152EF71DE1128248C25A5BDA18C652E9356A3ED00C0953EA17AD294AFE` |
| `tkz.bin` | 433,869 | `C5A4F2F24B728689A3C4F9E4F79D5112` | `50A52EF822EE9E83DE5CE9D0BE0A025A773D019437F58B5FF9DCAFB063ECE361` |

> `LLAMA300` 卡（32 GB）当前写入计时拆分+长 prompt+prefill 流控 BOOT `8A64A523…` 与 LLaMA 三件模型（四件 MD5 复核通过，可疑介质；18:22–18:36 完成 E1 15 轮）；此前 `4F825F4E…`（探针）、`F370EEAC…`（生产）、`31B7E2B8…`（计时拆分首版）、`302C6699…`（长 prompt 首版）均在该卡完成板级验证。`ZCU102` 卡（卷标 `ZCU102`，15,913,189,376 B，FAT32 单分区）是旧实验卡，正式 40 位生产测试前需按 LLaMA 四件重新制卡并复核 MD5。

## 5.1 板上实测状态（2026-12-15）

| 项 | 结果 | 证据 |
|---|---|---|
| 到 `Turn: 0` | ✅ | `PROGRESS.md` 2026-12-14/15；串口 |
| `LOAD0/1` | ✅ 2,109,472,768 / 1,915,437,056 B | `fr=0`、`br` 等于文件大小 |
| `BANK0/1_SUM` | ✅ `e0700c3c` / `3237cba3` | 与主机端一致 |
| `maxLayer` | ✅ 31 | 32 层全部执行；`layerCnt=0` 回卷 |
| logits / argmax（修复版探针） | ✅ 有限 fp16；`argmax=74af` | `[dbg logits c407 c38f 444d c107 argmax=74af]`；29871=`▁Hello` |
| token 输出（修复版探针） | ✅ 通顺英文 | `decodeTk=29871`，`Hello! *smiling* ...`；不再全 `<unk>` |
| 修复版探针板级 | ✅ | `LLAMA300` 卡，BOOT `4F825F4E…`，2026-12-15 |
| 修复前记录（历史） | ❌ | argmax 恒 0 / `<unk>`；探针 logits `7e00`（fp16 qNaN）；根因 datamover 32 位地址 |
| 225 MHz 试验（历史） | ❌ 仍为 0 | `PL0_REF_CTRL before=0x01010f00` / `after=0x01011400` |
| 生产版板级验证（2026-12-15） | ✅ | `LLAMA300` 卡，BOOT `F370EEAC…`；Turn 0/1 通顺英文、正常 `</s>`；粗口径生成约 4.10 / 4.23 tok/s（`total token` 含 prompt，串口 `tps` 4.49/4.39 含 prefill） |
| 分项计时（2026-12-15 晚） | ✅ 单轮 n=1：decode **4.454 tok/s**，prefill 4.867 s，encode 0.363 ms | `LLAMA300` 卡，BOOT `31B7E2B8…`；`[timing] encode_us=363 prefill_us=4867148 decode_us=54786275 prompt_tokens=23 gen_tokens=245 decode_steps=244 prefill_tps=4.726 decode_tps=4.454`；见 `experiments/E-2026-12-15-timing-split.md` |
| 上下文上限（2026-12-15 晚） | 复现：n=31 生成 ~993 token 后持续 `\t` | `maxToken=1024`（`EdgeLLMInst.scala:79`）；prompt+gen 必须 ≤1024 |
| E1 上下文扫描（15 轮） | ✅ decode 4.299–4.468 tok/s（中位 4.436）；prefill 5.309–105.709 s；T128/T256/T512 通过 | BOOT `8A64A523…`；`experiments/results_e1.csv`、`logs/serial-bench-20261215-182202.log`、`experiments/E-2026-12-15-timing-split.md` §6 |
| E2 主结果（60 轮） | ✅ decode 中位 4.458 tok/s（4.341–4.485）；四类中位 4.369–4.472；long_summary TTFT 中位 58.780 s | BOOT `8A64A523…`；`experiments/results_e2.csv`、`logs/serial-bench-20261215-{192920,194358,200454,201618}.log`、`experiments/E-2026-12-15-timing-split.md` §7 |
| E3 300 MHz 稳定性 | ✅ E2 四类各连续 15 轮 CV 0.18–0.60%、无挂死/LOAD 错误；290/280 MHz `⬜` | 同上 §8；`results_e2.csv` |
| 同板 A53 CPU 小模型参考（B2，2025-05-29 用户历史日志） | prefill 1.1–8.5 t/s、decode 0.9–5.2 t/s（Qwen2.5/Qwen3 0.5B–4B，llama.cpp `b1-f5027fb`）；仅参考 | `logs/cpu-qwen-sweep-20250529-191040.log`、`experiments/results_cpu_qwen.csv`、REPORT §10.4 表 28e |

## 6. 版本冲突清单（已同步/历史）

| # | 冲突 | 处理 |
|---|---|---|
| 1 | `PROGRESS.md` 旧 BOOT MD5 `1c201a06…` vs `A56390D5…` | 已同步：本地 `sd/BOOT.bin` 是 17:14 的 225 MHz clock-test 镜像；`LLAMA300` 卡已换修复版探针 BOOT `4F825F4E…` |
| 2 | `docs/edgellm-zcu102.md` 旧比特流 MD5 `b7b05da7…` vs 当前 `36f244b5…` | 已同步：2026-12-14 文档已更新 |
| 3 | WNS +0.053 vs +0.014 | 已同步：修正版 +0.014 |
| 4 | ELF 673,672/674,152/674,256 vs 当前 678,880 | 已同步：探针版 674,280；计时拆分/长 prompt 678,776（`840E9D4B…` → `CBCA4822…`）；prefill 流控版 678,880（`D1B12617…`，当前） |
| 5 | 本地 BOOT 17:14 含 225 MHz ELF vs 18:03 ELF 默认 300 MHz | 本地 `sd/BOOT.bin` 仍按 225 MHz 记录；生产 40 位 BOOT `F370EEAC…`、计时拆分 BOOT `31B7E2B8…`、长 prompt BOOT `302C6699…`、prefill 流控 BOOT `8A64A523…` 均基于 300 MHz 默认 ELF 重出 |
| 6 | `docs/edgellm-zcu102.md` 旧版说 PL 时钟来自 Si570，新版 `:20`/`:159-160` 与 TCL 说 PS `pl_clk0` | 已同步：PS `pl_clk0` → `clk_wiz_0` |
| 7 | 17.06 vs 19.2 GB/s | 两个口径并列：2133 MT/s 与 2400 MT/s；实测有效带宽为准 |
| 8 | 论文 4.9 tok/s vs README `~5` | 引用论文写 4.9；引用 README 写 ~5 |
| 9 | 12-11 生产版 bitstream 32 位 datamover vs 修复脚本 40 位 | 12-11 生产版标记已弃用；修复版探针与 40 位生产版 bit/XSA/BOOT 均已完成并经 `LLAMA300` 验证；生产版粗口径约 4.10/4.23 tok/s；E1 15 轮纯 decode 4.299–4.468 tok/s（中位 4.436）；E1 带宽核算 `W(n)=3,485,949,952+n×270,336 B` 反推 15.55–15.62 GB/s（`[估算]`）；E2 60 轮 4.341–4.485 tok/s（中位 4.458）、E3 300 MHz 稳定；290/280 MHz/功耗待测 |
| 10 | KV8 量化除数旧稿写 `/128`（误把 `maxIntFP16Init=0x5bf8` 当 128.0）vs RTL `GetScaleZero.scala:75` 的 FP16 255.0 | 已纠正：`GetScaleZero.scala` 中 `0x5bf8=1.9921875×2^7=255.0`，`scale=(max−min)/255`，`zero=round(−min/scale)`，`q=clamp(round(x/scale)+zero,0,255)`；`LinearQuant.scala:30-49` 做 round+zero+clamp；报告 §5.4/表 11/§12 与 claim-ledger C42 已同步 |
