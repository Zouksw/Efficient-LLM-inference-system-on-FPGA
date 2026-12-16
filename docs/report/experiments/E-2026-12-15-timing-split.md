# E-2026-12-15-timing-split：计时拆分版首测与上下文上限确认

## 0. 元数据

| 项 | 值 |
|---|---|
| 日期/时间 | 2026-12-15 晚 |
| 板卡 rev / SODIMM | 未记录（沿用此前 `LLAMA300` 卡测试） |
| SW6[4:1] | `1110`（沿用上板配置，未改动） |
| 室温 / 散热 | 未记录（被动散热） |
| `BOOT.bin` MD5 | `31B7E2B8BCF301B24E15517DD3472674`（27,006,920 B，计时拆分首版；后续 `302C6699…` 仅把 `MAX_PROMPT_LEN` 提到 2048） |
| 比特流 MD5 | `1DCCEFA65092BE4E8746F5E0302423EE`（26,510,998 B，40 位生产版） |
| ELF MD5 | `840E9D4B4D997D33C28C369DDC883010`（678,776 B；同一构建树，`CBCA4822…` 版仅加大 prompt 缓冲） |
| PL 实际频率 | 300 MHz（`ENABLE_PL_CLK_TEST=0`） |
| 串口端口/波特率 | J83 CP2108 port0 / 115200 8N1（用户粘贴的串口日志） |
| 测试人 | 用户（串口操作），助手整理 |

## 1. 启动检查

启动段（用户粘贴从 `LOAD0` 起）与前次一致：`LOAD0 fr=0 br=2109472768`、`LOAD1 fr=0 br=1915437056`、
`BANK*_HEAD`/`BANK*_SUM` 未变；`Turn: 0` 到达。`PL0_REF_CTRL` 行未包含在粘贴片段中，按生产 BOOT 记 300 MHz。

| 检查点 | 结果 |
|---|---|
| `77 / 77 / 77` | ✅（修复版与生产版同 BOOT 流程，此前日志已见） |
| `Load Finish!` / `Turn: 0` | ✅ |
| 从 `Hello World` 到 `Turn: 0` 的墙钟 | ⬜（本次未计时） |

## 2. E1/E2 单轮记录

### Turn 0（`你好，介绍一下你自己`，n=23）

```text
Encoding Process Elapsed 363 us
[dbg first reg04=0xf4af0017 layerCnt=0 maxLayer=31 prefill=0 decodeTk=29871]
[dbg logits 0000 0000 0000 0000 argmax=0000]
  Hello! I'm LLaMA, an AI assistant developed by Meta AI that can understand and respond to human input ...
</s>
Elapsed PS 59653423 us, tps 4.492617, total token: 268
[timing] encode_us=363 prefill_us=4867148 decode_us=54786275 prompt_tokens=23 gen_tokens=245 decode_steps=244 prefill_tps=4.726 decode_tps=4.454
```

| 指标 | 值 | 备注 |
|---|---:|---|
| Prompt tokens | 23 | `[dbg prompt n=23]` |
| Generated tokens | 245 | 含 EOS（`</s>`） |
| Encode | 0.363 ms | `encode_us` |
| Prefill（≈TTFT_pl） | 4,867.148 ms | `prefill_us`，从开始写 prompt 到首 token 就绪 |
| TTFT（encode+prefill） | 4,867.511 ms | 估算的首 token 端到端延迟 |
| Decode | 54,786.275 ms | `decode_us`，245 个输出 token 的 244 个 decode 步 |
| Decode tok/s | **4.454** | `decode_tps`，纯 decode（含 EOS 步） |
| Prefill tok/s | 4.726 | `prefill_tps` |
| 端到端 tok/s | 4.108 | 245 / 59.654 s（含 prompt/prefill） |
| 口径自检 | `prefill_us + decode_us = 59,653,423` | 与 `Elapsed PS` 完全一致；`+ encode_us` = 59,653,786 µs |
| 带宽利用率（估算） | 3.31 GB/tok → 14.74 GB/s（86.4% @17.06 / 76.8% @19.2）；3.49 GB/tok → 15.54 GB/s（91.1% / 80.9%）；3.76 GB/tok（1024 ctx 上界）→ 16.75 GB/s（98.2% / 87.2%） | `[估算]`，按 decode_tps=4.454 × 各字节账 ÷ 17.06 或 19.2 GB/s；KV 随上下文变化，正式实验统一取 3.49+KV 实测口径 |

### Turn 1（`你认为deepseek openai claude哪家公司你更喜欢`，n=31）——触到 1024 上下文上限

```text
Encoding Process Elapsed 1515 us
[dbg prompt n=31] 1 518 25580 29962 29871 30919 31439 30573 24535 344 1416 1722 1794 3711 1151 232
[dbg first reg04=0xf4af001f layerCnt=0 maxLayer=31 prefill=0 decodeTk=29871]
LLM Response:
  I'm just an AI, I don't have personal preferences or biases ...
  ... It'
```

- 输出到 `It'` 后开始持续输出 `\t`（重复字节 token），直到 `MAX_DECODE_LEN=1000` 步循环结束（用户截断未贴出 `[timing]` 行）。
- 数值依据：`EdgeLLMInst.scala:79` `maxToken = 1024`（KV cache/位置计数器 10 位）；n=31 时最大有效生成数为
  `1024 − 31 = 993`；app 循环上界 1000 > 993，第 994 个生成 token 的位置计回卷到 0，K/V 覆盖开头，注意力读到错位缓存 → 退化为重复字节 token（`<0x09>` = tab，`isspace` 被 `safe_printf` 打出）。
- 结论：**Turn 2 的持续 `\t` 是 KV/上下文窗口 1024 上限，不是比特流或数据通路故障**；后续实验所有 prompt 必须满足 `prompt_tokens + gen_tokens ≤ 1024`（本轮按用户决定不改 app 的 1000 步上限）。

## 3. 结论

- `[timing]` 分项计时工作正常，字段与 `Elapsed PS` 自洽（差值恰为 `encode_us`）。
- 单轮实测纯 decode **4.454 tok/s**，prefill 4.867 s（23-token prompt）；RQ1 预期 4–5 tok/s 区间内。
- 发现并记录 1024 上下文上限（Turn 1）；后续按 `DESIGN.md` 执行 E1/E2/E3。
- 是否可复现：同一 BOOT/bit/ext 哈希下可复现；`DESIGN.md` 要求的 20 条固定 prompt × 3 次尚未跑。

## 4. 下一步

1. 把 `302C66993FC972FEBB70EE9196C20585`（`[timing]` + `MAX_PROMPT_LEN=2048`）写入 `LLAMA300` 卡；
2. 按 `DESIGN.md` 跑 E1（5 档上下文 ×3）与 E2（20 条 ×3，按类分 4 次上电）；
3. 汇总表回填 REPORT §10.4 / claim-ledger。


## 5. E1 首轮（自动串口 bench，BOOT `302C6699…`，2026-12-15 17:52–18:05）

`tools/zcu102_bench.ps1` 自动检测 COM9（SILENT→发首条 prompt 校验回显→ALIVE）并按 `prompts_e1.csv` 发送（3 次重复计划，共 15 轮）。

| 档位 | prompt_tokens | encode_us | prefill_us | decode_us | gen_tokens | decode_steps | prefill_tps | decode_tps | EOS | 备注 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---|---|
| T24 | 25 | 3,609 | 5,296,686 | 27,489,113 | 124 | 123 | 4.720 | **4.474** | 是 | `reg04=0xf4af0019` |
| T64 | 55 | 29,810 | 11,682,335 | 12,976,503 | 59 | 58 | 4.708 | **4.470** | 是 | `reg04=0xf4af0037` |
| T128 | 127 | 167,819 | — | — | — | — | — | — | — | **卡死**：`[dbg prompt n=127]` 后串口 0 字节（>8 min），无连续换行/`\t` 输出 |

**T128 卡死根因**：`AxiLiteCtrl.scala` 每次写 0x00 发 1 拍无背压 `tokenIndex` Flow；`DataPath.scala:204` `tokenIndexFifo` 深 **64**，`StateGen.scala:60/122`、`GenCfg.scala:198`、`KvScaleZeroPacker.scala:76/171`、`VecOutBuf.scala:113/264`、`VecOutSubMod.scala:64` 均为 `queue(64)`，每次完整 token pass（~212 ms）才 pop 一个。PS 在 µs 内连写 127 个 prefill token → 队列溢出静默丢令牌 → PL 等不到 prefill 完成。25/55（≤64）正常、127（>64）卡死与之吻合。

**修复（app-only，比特流不变 `1DCCEFA6…`）**：`zcu102_sdk.c` 的 prefill 循环加流控——每写一个 token 后轮询 `reg04[15:0]` tokenCnt 递增再写下一个（`reg04[15:0]` 实测等于已处理 token 数：25/55 对应 0x19/0x37；`StateGen.scala:171` 每 token pass +1），并带 2e8 次自旋超时打印 `[warn] prefill token i timeout`。新 ELF 678,880 B `D1B12617…`、BOOT `8A64A523…`。2026-12-15 18:05 已写入 `LLAMA300` 卡（`I:`）并复核四件 MD5：BOOT `8A64A523…`、llama0 `D79DA1E3…`、llama1 `7FC8F0AC…`、tkz `C5A4F2F2…`，`VERIFY bad=0`；板子断电重启后复测。


## 6. E1 正式复测（prefill 流控版，BOOT `8A64A523…`，2026-12-15 18:22–18:36）

- 板级启动：`LLAMA300` 卡（四件 MD5 复核 `VERIFY bad=0`），断电重启后 `LOAD1 fr=0 br=1915437056`、`BANK1_SUM 3237cba3`、`Sort Finish!`、`Turn: 0` 正常。
- 采集：`tools/zcu102_bench.ps1 -Port COM9 -PromptCsv prompts_e1.csv -Repeats 3 -WaitFinishSec 900`，原始日志 `logs/serial-bench-20261215-182202.log`（21,819 B），解析结果 `results_e1.csv`（15 行，列见 `DESIGN.md` §6）。
- Turn 编号说明：18:18 第一次 bench 在板子启动前误发的 T24 被 PS UART RX FIFO 保留，板子在 Turn 0 自动读走该 prompt；该轮无完整日志，不纳入统计。本次 bench 从 Turn 1 接到板端（日志从回显 prompt 开始、无 `Turn: 1` 头），已让 `tools/parse_timing_log.py` 支持“首段无 Turn 头”的块（`--selftest` 补该用例）；Turn 1–15 共 15 轮全部完成。
- 检查：`[warn] prefill token ... timeout` 0 次；15/15 轮 `Finish Decoding!`、`</s>`（`eos=1`）、`flag=ok`；`prompt+gen` 最大 526（n=487 + gen 39）≤ 1024；**T128（n=127）、T256（n=235）、T512（n=487）均正常完成**，64 深队列卡死已由流控修复消除。

| 档位 | prompt_tokens | 3 次 gen / decode_steps | encode_us（均值±sd） | prefill_us（均值±sd） | prefill_us/ token | prefill_tps（均值±sd） | decode_us（均值±sd） | decode_tps（均值±sd） | 端到端 total（均值） | coarse_tps（均值） |
|---|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|
| T24 | 25 | 124 / 123 | 3,588.7 ± 1.2 | 5,308,595 ± 6,851 | 212,344 | 4.7093 ± 0.0061 | 27,562,939 ± 27,856 | **4.4627 ± 0.0047** | 32.87 s | 4.5328 |
| T64 | 55 | 59 / 58 | 29,711.7 ± 7.2 | 11,705,729 ± 9,447 | 212,831 | 4.6987 ± 0.0035 | 12,996,692 ± 10,675 | **4.4627 ± 0.0035** | 24.70 s | 4.6149 |
| T128 | 127 | 37 / 36 | 167,289.7 ± 3.2 | 27,120,008 ± 17,499 | 213,543 | 4.6830 ± 0.0030 | 8,115,710 ± 4,081 | **4.4357 ± 0.0025** | 35.24 s | 4.6544 |
| T256 | 235 | 38 / 37 | 583,307.7 ± 12.6 | 50,437,872 ± 27,655 | 214,629 | 4.6593 ± 0.0025 | 8,419,209 ± 3,143 | **4.3947 ± 0.0015** | 58.86 s | 4.6384 |
| T512 | 487 | 39 / 38 | 2,532,359 ± 85.4 | 105,708,658 ± 27,098 | 217,061 | 4.6067 ± 0.0012 | 8,840,139 ± 1,799 | **4.2987 ± 0.0006** | 114.55 s | 4.5919 |

（`total_us` 即 `Elapsed PS` = `prefill_us + decode_us`（±1 µs）；`coarse_tps` = `gen_tokens / total_us`；每档 n=3。）

**分析 `[实测]`：**

- **prefill 近似线性**：对 5 档均值做最小二乘得 `prefill_us ≈ 217,401.5 × n − 337,035`（R² = 0.99997）；每 token 212.3–217.1 ms，随上下文略增（+2.2% 从 n=25 到 487），prefill_tps 4.709→4.607；
- **decode 随上下文缓降**：4.4627（25/55）→ 4.4357（127）→ 4.3947（235）→ 4.2987（487）tok/s，n=487 相对 n=25 下降 3.67%（KV 读取随上下文增大）；
- **encode 随 n 超线性**（O(n²) 合并）：25→3.6 ms、55→29.7 ms、127→167.3 ms、235→583.3 ms、487→2,532.4 ms；相对 prefill/decode 可忽略（n=487 时 2.53 s 占端到端 2.2%）；
- **带宽利用率 `[估算]`**（按 E1 的 decode_tps 4.298–4.468）：3.31 GB/tok 口径 14.23–14.79 GB/s → 83.4–86.7% @17.06 GB/s、74.1–77.0% @19.2 GB/s；3.49 GB/tok 口径 15.00–15.59 GB/s → 87.9–91.4% @17.06、78.1–81.2% @19.2；
- 15 轮整体中位 `decode_tps` = 4.436 tok/s；有效样本 15/15。


## 7. E2 主结果（BOOT `8A64A523…`，2026-12-15 19:29–20:36，4 次上电）

- 平台：`LLAMA300` 卡，BOOT `8A64A523…`（ELF `D1B12617…`，bit `1DCCEFA6…`，300 MHz；每次上电串口均见 `PL0_REF_CTRL=0x01010f00`、`LOAD0 fr=0 br=2109472768` / `LOAD1 fr=0 br=1915437056`、`BANK0_SUM e0700c3c` / `BANK1_SUM 3237cba3`、`Turn: 0`）。
- 采集：`tools/zcu102_bench.ps1` 按 4 类各 15 轮（5 条 ×3 次；每类正好一次上电）自动发送；日志 `logs/serial-bench-20261215-192920.log`（short_qa）、`-194358.log`（code）、`-200454.log`（reasoning）、`-201618.log`（long_summary）；解析为 `results_e2.csv`（60 行）。60/60 轮 `flag=ok`、`eos=1`、无 `[warn] prefill token timeout`；`prompt+gen` 最大 479（C2：n=24 + gen 455）≤ 1024。
- 说明：每类日志开始时板子已停在 `Turn: 0` 等待，首轮无 `Turn:` 头（解析器按首段无头块处理，`turn` 列为空；该类其它 14 行为 Turn 1–14）。

| 类别 | 有效轮次 | decode_tps 中位 | decode_tps 范围 | prefill 中位 (范围) s | TTFT 中位 s | gen 范围（中位） | total P50 / P95 s | 反推带宽 GB/s |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| short_qa | 15/15 | 4.4720 | 4.4210–4.4850 | 3.609 (3.171–6.167) | 3.611 | 9–327（57） | 16.13 / 78.62 | 15.44–15.67 |
| code | 15/15 | 4.4440 | 4.3960–4.4700 | 4.246 (4.029–6.596) | 4.250 | 107–455（238） | 57.57 / 108.32 | 15.35–15.61 |
| reasoning | 15/15 | 4.4650 | 4.4530–4.4750 | 7.232 (5.736–12.141) | 7.235 | 30–123（57） | 24.69 / 36.97 | 15.58–15.64 |
| long_summary | 15/15 | 4.3690 | 4.3410–4.3940 | 57.665 (46.793–70.974) | 58.780 | 57–118（90） | 79.86 / 97.92 | 15.52–15.58 |

（TTFT = encode_us + prefill_us；反推带宽 `W(n)·decode_tps`，`W(n)=3,485,949,952+n×270,336 B`，n 取 prompt_tokens，`[估算]`。）

**逐 prompt 汇总（每行 3 次重复；encode/prefill/TTFT/total 为均值，decode_tps 为中位与范围）：**

| id | 类别 | prompt_tokens | gen_tokens | encode_ms | prefill_s | TTFT_s | decode_tps 中位 | decode_tps 范围 | total 中位 s |
|---|---|---|---:|---:|---:|---:|---:|---:|---:|
| S1 | short_qa | 15 | 9 | 1.5 | 3.178 | 3.179 | 4.4710 | 4.4680–4.4840 | 4.97 |
| S2 | short_qa | 29 | 38 | 0.4 | 6.159 | 6.159 | 4.4760 | 4.4720–4.4850 | 14.43 |
| S3 | short_qa | 16 | 108 | 1.3 | 3.391 | 3.392 | 4.4680 | 4.4660–4.4750 | 27.34 |
| S4 | short_qa | 23 | 327 | 0.4 | 4.884 | 4.884 | 4.4220 | 4.4210–4.4250 | 78.62 |
| S5 | short_qa | 17 | 57 | 2.6 | 3.608 | 3.611 | 4.4720 | 4.4720–4.4740 | 16.13 |
| C1 | code | 20 | 238 | 3.7 | 4.240 | 4.244 | 4.4440 | 4.4390–4.4480 | 57.57 |
| C2 | code | 24 | 455 | 0.7 | 5.095 | 5.096 | 4.3990 | 4.3960–4.4010 | 108.30 |
| C3 | code | 19 | 107 | 3.5 | 4.032 | 4.036 | 4.4670 | 4.4640–4.4700 | 27.76 |
| C4 | code | 20 | 349 | 3.2 | 4.246 | 4.249 | 4.4200 | 4.4180–4.4220 | 82.97 |
| C5 | code | 31 | 120 | 3.1 | 6.591 | 6.594 | 4.4610 | 4.4580–4.4630 | 33.26 |
| R1 | reasoning | 32 | 101 | 4.4 | 6.795 | 6.799 | 4.4650 | 4.4630–4.4750 | 29.20 |
| R2 | reasoning | 45 | 123 | 12.4 | 9.571 | 9.583 | 4.4540 | 4.4530–4.4580 | 36.97 |
| R3 | reasoning | 57 | 57 | 0.8 | 12.136 | 12.137 | 4.4600 | 4.4600–4.4630 | 24.69 |
| R4 | reasoning | 34 | 30 | 3.2 | 7.232 | 7.235 | 4.4730 | 4.4710–4.4740 | 13.72 |
| R5 | reasoning | 27 | 38 | 5.4 | 5.738 | 5.744 | 4.4750 | 4.4730–4.4750 | 14.01 |
| L1 | long_summary | 329 | 118 | 1632.2 | 70.947 | 72.579 | 4.3410 | 4.3410–4.3420 | 97.92 |
| L2 | long_summary | 268 | 98 | 1115.7 | 57.664 | 58.779 | 4.3690 | 4.3690–4.3700 | 79.86 |
| L3 | long_summary | 279 | 90 | 1087.3 | 60.064 | 61.152 | 4.3670 | 4.3660–4.3680 | 80.45 |
| L4 | long_summary | 223 | 61 | 941.7 | 47.883 | 48.825 | 4.3920 | 4.3910–4.3930 | 61.55 |
| L5 | long_summary | 218 | 57 | 769.9 | 46.798 | 47.568 | 4.3930 | 4.3930–4.3940 | 59.55 |

**分析 `[实测]`：**

- **总体**：20 条 ×3 次 = 60/60 有效；总体中位 `decode_tps` **4.458 tok/s**（范围 4.341–4.485）；四类中位 4.472（short_qa）/ 4.444（code）/ 4.465（reasoning）/ 4.369（long_summary）；同一 prompt 三次重复极差 ≤0.016 tok/s。
- **上下文效应**：long_summary（n=218–329）比 short_qa（n=15–29）decode 中位低 2.30%，与 E1 的 KV 流量增长趋势一致；按 `W(n)` 反推有效带宽 15.35–15.67 GB/s（中位 15.58），四类基本恒定，与 E1 的 15.55–15.62 GB/s 一致。
- **prefill/TTFT**：prefill 每 token 约 211–216 ms（短 prompt ≈212 ms；L1 70.947 s / 329 = 215.6 ms），与 E1 拟合 `217,401.5·n − 337,035 µs` 一致；long_summary TTFT 中位 58.780 s（范围 47.568–72.579 s），其中 encode 0.77–1.63 s（O(n²) 字符合并），其余类 TTFT 中位 3.611 / 4.250 / 7.235 s。
- **输出长度**：gen 9–455 token，全部自然 EOS；最长 C2 455 token（108.30 s）与 S4 327 token（78.62 s）仍满足 `prompt+gen ≤ 479 ≤ 1024`，无 1000 步截断。

## 8. E3 稳定性（300 MHz；2026-12-15 19:29–20:36，4 次上电 ×15 轮）

- 负载即 E2 四类各连续 15 轮（每类 1 次上电；含 code 类 ~16 min、long_summary 类 ~20 min 的长时间运行；四类累计约 50 min、60 轮）。全部轮次 `flag=ok`、`eos=1`，无挂死；4 次上电均核对 `LOAD0/1` 读满与 `BANK0/1_SUM`（`e0700c3c` / `3237cba3`）一致。

| 类别 | 连续轮次 | decode_tps 最小 | decode_tps 最大 | 变异系数 CV | 前 3 轮均值 → 末 3 轮均值（漂移） |
|---|---:|---:|---:|---:|---|
| short_qa | 15 | 4.4210 | 4.4850 | 0.49% | 4.4813 → 4.4530（−0.63%） |
| code | 15 | 4.3960 | 4.4700 | 0.60% | 4.4397 → 4.4467（+0.16%） |
| reasoning | 15 | 4.4530 | 4.4750 | 0.18% | 4.4653 → 4.4680（+0.06%） |
| long_summary | 15 | 4.3410 | 4.3940 | 0.45% | 4.3600 → 4.3837（+0.54%） |

- 判据（`DESIGN.md` §7）：15 轮内 `decode_tps` 波动 <5%、无挂死、无 `LOAD` 错 → 四类首轮→末轮漂移 −0.63%~+0.54%、组内极差/均值最大 1.67%（code 类），**满足**；`[实测]`。
- 300 MHz 连续稳定性通过；290/280 MHz 降频版本需重建 bit/BOOT，本轮未做，保持 `⬜`。
