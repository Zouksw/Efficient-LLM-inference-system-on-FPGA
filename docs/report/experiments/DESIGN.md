# 正式实验设计：ZCU102 EdgeLLM LLaMA2-7B（计时拆分版，2026-12-15）

> 本文件是执行手册与回填依据：定义指标口径、prompt 集、采集流程、CSV schema 和结果回填位置。
> 实验记录复制 `TEMPLATE.md` 或直接在本目录新建 `E-<日期>-<代号>.md`；原始串口日志放 `raw/`（不入库）。

## 0. 被测对象与前置条件

| 项 | 值 |
|---|---|
| 板卡 | ZCU102 rev以实板为准，SW6[4:1]=`1110`，卡在 J100，串口 J83 CP2108 port0 115200 8N1 |
| 比特流（生产 40 位） | `build/export/edgellm_300mhz.bit` 26,510,998 B，MD5 `1DCCEFA65092BE4E8746F5E0302423EE`（WNS +0.015 / WHS +0.010） |
| 应用 ELF（计时拆分 + 长 prompt + prefill 流控） | `zcu102_edgellm_app.elf` 678,880 B，MD5 `D1B126177FC6ADB8A5FF78FF370BD7F4`（`[timing]` + `MAX_PROMPT_LEN=2048` + prefill 流控） |
| BOOT | `edgellm/zcu102_app/out/BOOT.bin` 27,006,920 B，MD5 `8A64A523B75E9BDC0F209BCE2DCF95AD`（写卡后校验） |
| 卡上模型 | `llama0.bin` `D79DA1E3…`、`llama1.bin` `7FC8F0AC…`、`tkz.bin` `C5A4F2F2…` |
| 改变量 | 仅 app（`[timing]` + prompt 缓冲），比特流与模型不变 |

> **旧 BOOT `302C6699…` 的已知问题（2026-12-15 18:00 实测）**：RTL 的 tokenIndex 队列只有 64 深且无背压，连写 127 个 prefill token 会把 PL 卡死；`302C6699…` 必须换成带 prefill 流控的 `8A64A523…`。

## 1. 应用约束（实验设计必须满足）

| 约束 | 值 | 对实验的含义 |
|---|---|---|
| 上下文窗口 `maxToken` | **1024 token**（`EdgeLLMInst.scala:79`） | `prompt_tokens + gen_tokens ≤ 1024`；超过后 KV 回卷、输出退化成重复字节（见记录 `E-2026-12-15-timing-split.md`） |
| RTL prefill 令牌队列 | `tokenIndex` 为无背压 Flow，`StateGen/GenCfg/KvScaleZeroPacker/VecOutBuf` 队列深度 **64** | 连写 >64 个 prefill token 会静默丢令牌并卡死 PL（2026-12-15 T128 n=127 实测）。app 已加流控：每写一个 token 等 `reg04[15:0]` tokenCnt 递增再写下一个（BOOT `8A64A523…`）；每 token pass ~212 ms，prefill 总时长不变 |
| 单轮 prompt 上限 | `MAX_PROMPT_LEN=2048` 字符；`[dbg prompt n=]` 给实际 token 数 | 允许到 ~512 token 的英文 prompt；实际 n 以板上打印为准 |
| 生成停止 | EOS(`</s>`, id=2)、连续 20 个 `<unk>`、`MAX_DECODE_LEN=1000` | 输出长度由模型自然决定；报告用实际 `gen_tokens`；**不强制固定 128 token**（除非改 app，本轮不做） |
| 每轮上限 | `NUM_TURN=16` 轮/上电 | E2 每类 5 条 × 3 次 = 15 轮，正好一次上电跑一类 |
| 端口 | PuTTY/任何串口工具独占 COM9 | 采集前关闭 PuTTY；`tools/serial_capture.ps1` 或 PuTTY logging 二选一 |
| UART 打印 | `safe_printf` 在 decode 循环内 | 115200 8N1 ≈ 11.5 KB/s，每 token 数十字节 ≈ 1–3 ms，相对 ~224 ms/token 可忽略但计入 `decode_us`，在报告中注明 |

## 2. 指标定义（从 `[timing]` 行计算）

板上每轮打印：

```text
[timing] encode_us=E prefill_us=P decode_us=D prompt_tokens=N gen_tokens=G decode_steps=S prefill_tps=PT decode_tps=DT
```

| 指标 | 公式/来源 | 说明 |
|---|---|---|
| `encode` | `encode_us` | tokenizer（`encode()`）耗时 |
| `TTFT_pl` | `prefill_us` | 从开始写 prompt token 到首个生成 token 就绪；AXI-Lite 写 prompt 仅 µs 级，≈ 报告 §9.3 的 TTFT |
| `TTFT_e2e` | `encode_us + prefill_us` | 用户可见首 token 延迟（不含串口输入） |
| `decode tok/s` | `decode_tps` = `decode_steps × 10^6 / decode_us` | 纯 decode；`decode_steps = gen_tokens − 1`（首 token 由 prefill 产出，末步产出 EOS） |
| `prefill tok/s` | `prefill_tps` = `prompt_tokens × 10^6 / prefill_us` | prompt 吞吐 |
| 端到端 tok/s | `gen_tokens × 10^6 / total_us` | `total_us` = `Elapsed PS`（= prefill+decode）；另加 `encode_us` 得全程 |
| 带宽利用率 | `bytes_per_token × decode_tps / BW` | `bytes_per_token`：本地 packed 3.49 GB（+KV，见 REPORT §5.5；最坏 1024 ctx 约 3.76 GB）或论文 3.31 GB；`BW`：17.06 GB/s（2133）或 19.2 GB/s（2400）。**标 `[估算]`**，需注明取哪套字节账 |
| 功耗 | 无板载功率计 | `⬜`，只记录是否可测；不写实测数字 |

## 3. Prompt 集

- `prompts_e1.csv`：上下文扫描 5 档（`tools/tkz_tokenize.py` 预标 `prompt_tokens`）：
  `T24`=25、`T64`=55、`T128`=127、`T256`=235、`T512`=487 tokens。
  每档要求 `1024 − n ≥ 200`（留给生成），最大档 487 仍留 537。
- `prompts_e2.csv`：主结果 20 条，4 类 × 5：`short_qa`（15–29）、`long_summary`（218–329）、
  `code`（19–31）、`reasoning`（27–57）tokens，均已离线校准（`tkz_tokenize.py` 与板上 `n` 应一致）。
- 说明：prompt 会被 app 包成 `[INST] <prompt> [/INST]` 并以 BOS 开头（`encode(..., bos=1, eos=0)`），
  `tools/tkz_tokenize.py --render` 正是复现该过程，`--check` 已与 4 条板级日志完全一致。

## 4. 实验矩阵（本轮执行范围）

| 组 | 变量 | 负载 | 次数 | 采集 | 回填位置 |
|---|---|---|---|---|---|
| E1 上下文扫描 | prompt 25/55/127/235/487 tokens | `prompts_e1.csv`，每档自然 EOS | 每档 3 次（15 轮/上电） | `[timing]`：prefill_us、decode_tps | REPORT §10.4 表 28a/28b、claim C21/C22 |
| E2 主结果 | 20 条固定 prompt | `prompts_e2.csv`，4 类各 5 条 | 每条 3 次（每类 15 轮/上电；4 次上电） | 全字段 → `results_e2.csv` | REPORT §10.1/10.4 表 28、附录 C |
| E3 稳定性 | 300 MHz 连续 15 轮 | E2 任一类重复 | 1 次长时间运行 | 观察 decode_tps 漂移/是否挂死/`LOAD` 是否仍正常 | REPORT §10.4 表 28d/§11.2；290/280 MHz 需重出 bit，标 `⬜` |

> 进度（2026-12-15 20:36）：**E1 已完成**（15 行，`results_e1.csv`）；**E2 完成**（60 行，`results_e2.csv`，4 类日志 `logs/serial-bench-20261215-{192920,194358,200454,201618}.log`）；**E3 300 MHz 稳定**（E2 四类各连续 15 轮，CV 0.18–0.60%，无挂死；290/280 MHz `⬜`）；功耗 `⬜`。

## 5. 执行流程（逐步）

1. 写卡：把 `edgellm/zcu102_app/out/BOOT.bin`（`8A64A523…`，含 prefill 流控）写到 `LLAMA300` 卡根目录 `BOOT.bin`，
   校验四件 MD5（`llama0` `D79DA1E3…`、`llama1` `7FC8F0AC…`、`tkz` `C5A4F2F2…`）。
2. 插卡、SW6=`1110`、接 J83 port0、12 V 上电；等待 `Hello World` / `Turn: 0`（FSBL 清 `.bss` 约数十秒）。
3. **自动串口 bench（推荐）**：`pwsh -File tools\zcu102_bench.ps1 -Port COM9 -PromptCsv F:\FPGA\docs\report\experiments\prompts_e1.csv -Repeats 3 -LogDir F:\FPGA\logs`（自动检测 AT_PROMPT/BOOTING/SILENT、回显校验、逐条发送并落盘 `logs/serial-bench-*.log`；需先关 PuTTY）。也可用带日志的串口终端手动交互输入（采集脚本只读、不能输入，别独占端口）：
   - 推荐：PuTTY 打开 COM9（115200-8-N-1），Session → Logging → All session output →
     日志文件选 `F:\FPGA\docs\report\experiments\raw\serial-<日期>.log`（`raw/` 不入库，只留本地）；
   - 只抓启动日志（不输入 prompt）时可用 `pwsh -File F:\FPGA\tools\serial_capture.ps1 -Port COM9 -Seconds 1800`（存 `F:\FPGA\logs\serial-*.log`），但之后要测试需关掉它再开 PuTTY。
4. 在串口终端输入 prompt 一行并回车（板端会回显 `Turn: n, User Prompt:`）；等待 `Finish Decoding!`
   与 `[timing]` 行出现后再发下一条。每条间隔建议 ≥1 s（app 结尾 `sleep(1)`）。
   每类 E2 5 条 × 3 次 = 15 轮正好一次上电（`NUM_TURN=16`），第 4 次重复可放在下轮或忽略。
5. 记录元数据（见 `TEMPLATE.md` §0）：BOOT/bit/ELF MD5、SW6、板卡 rev、室温、PL 实际频率 300 MHz。
6. 解析日志为 CSV：
   ```powershell
   uv run --no-project python F:\FPGA\tools\parse_timing_log.py `
       F:\FPGA\logs\serial-YYYYMMDD-HHMMSS.log `
       --out F:\FPGA\docs\report\experiments\results_e2.csv
   ```
   自检：`uv run --no-project python tools\parse_timing_log.py --selftest`（期望 `PARSE_TIMING_LOG_SELFTEST PASSED`）。
7. 检查 CSV：`flag` 列应为 `ok`；`gen_tokens=1000` 会标 `hit_max_decode`（触到 1000 上限，非有效停止）；
   若出现 `prompt_tokens + gen_tokens > 1024`，该轮输出作废（KV 回卷）。
8. 汇总：按实验组计算中位数/最小/最大；将 `results_e2.csv` 纳入仓库（含 60 行），原始串口日志放 `raw/`。

## 6. `results_e2.csv` schema

`turn,prompt,prompt_tokens,gen_tokens,decode_steps,encode_us,prefill_us,decode_us,prefill_tps,decode_tps,total_us,coarse_tps,eos,flag`
（`parse_timing_log.py` 输出列固定为此顺序；另在汇总表里加 `exp`/`prompt_id`/`date`/`boot_md5` 人工补齐或用单独索引表。）

## 7. 验收与判据

- **有效性**：`prompt_tokens + gen_tokens ≤ 1024`；`eos=1`；`flag=ok`；`decode_tps > 0`；
  `prefill_us` 与 `decode_us` 之和等于 `Elapsed PS`（±1 个 `encode_us` 的取整误差）。
- **RQ1 目标**：预计 decode 4–5 tok/s（`[估算]`，REPORT §3.1）。若中位数 < 4.0 tok/s，
  先查：是否跑在生产 300 MHz BOOT；DDR 频率 2133/2400；是否 4 HP 全开；decode 是否被 UART 拖慢；
  是否热降频/时序抖动。
- **RQ2**：`带宽利用率 = bytes_per_token × decode_tps / BW`；目标 ≥80%（取本地 3.49 GB 口径时须注明）。
- **E1 预期**：`prefill_us` 随 n 近似线性（或略超线性）；`decode_tps` 随上下文增长略降（KV 读取随 n 增长）。
- **E3**：15 轮内 `decode_tps` 波动 < 5%，无挂死、无 `LOAD` 错（若挂死/漂移记录在案，先降频重建 290/280 版本）。

## 8. 风险与注意事项

1. **1024 上下文上限**：prompt + 生成必须 ≤1024；本轮不改 app 的 1000 步上限（用户 2026-12-15 决定），
   因此务必选短输出 prompt（E2 均为短答/短代码/单步推理）。
2. **UART 独占**：采集前关 PuTTY；`serial_capture.ps1` 运行中不能再另开端口。
3. **可疑介质**：`LLAMA300` 卡此前出现过 `llama1.bin` 目录项损坏；开跑前核对四件 MD5，
   若 `LOAD1` 短读或 `BANK1_SUM != 3237cba3`，换卡/重写后重来。
4. **长 prompt tokenizer 耗时**：`encode()` 为 O(n²) 合并；512-token 英文 prompt 的 `encode_us`
   可能到数百 ms–秒级，属预期，记录到 `encode_us` 不混入 `prefill_us`。
5. **证据纪律**：板上结果标注 `[实测]` 并附 BOOT MD5/日志；估算带宽标注 `[估算]` 与公式；无功耗计不写功耗数字。
