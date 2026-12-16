# 实验记录模板

> 复制本文件为 `E-<日期>-<代号>.md`，只填有原始证据的格子；没有数据就保留 `⬜`。
> 指标口径、prompt 集、采集流程与 CSV schema 见同目录 `DESIGN.md`；`[timing]` 行由
> `tools/parse_timing_log.py` 解析为 CSV。**硬约束**：`prompt_tokens + gen_tokens ≤ 1024`。

## 0. 元数据

| 项 | 值 |
|---|---|
| 日期/时间 | |
| 板卡 rev / SODIMM | |
| SW6[4:1] | |
| 室温 / 散热 | |
| `BOOT.bin` MD5 | |
| 比特流 MD5 | |
| ELF MD5 | |
| PL 实际频率 | 300 / 290 / 280 / 225 MHz |
| 串口端口/波特率 | J83 CP2108 port0 / 115200 8N1 |
| 测试人 | |

## 1. 启动日志

```text
（粘贴 Hello World → Turn: 0 的原始串口，保留时间戳）
```

| 检查点 | 结果 |
|---|---|
| `High DDR probe OK` | ⬜ |
| `77 / 77 / 77` | ⬜ |
| `Load Finish!` | ⬜ |
| `Turn: 0` | ⬜ |
| 从 `Hello World` 到 `Turn: 0` 的墙钟 | ⬜ |

## 2. E1/E2：单轮 decode

| 指标 | Run 1 | Run 2 | Run 3 | 中位数 |
|---|---:|---:|---:|---:|
| Prompt tokens | | | | |
| Generated tokens | | | | |
| Encode (ms) | | | | |
| Prefill (ms) | | | | |
| TTFT (ms) | | | | |
| Decode (ms) | | | | |
| Decode tok/s | | | | |
| 带宽利用率 | | | | |

固定 prompt 集的结果放 `results_e1.csv`（上下文扫描）或 `results_e2.csv`（主结果），正文只放汇总。

## 3. E3：频率/稳定性

| 频率 | 运行时长 | Decode tok/s | 是否挂死 | 备注 |
|---|---:|---:|---|---|
| 300 MHz | | | | |
| 290 MHz | | | | |
| 280 MHz | | | | |

## 4. 结论

- 本次是否达到 roofline 预期：
- 主要瓶颈：
- 是否可复现（同哈希、同命令）：
- 下一步：
