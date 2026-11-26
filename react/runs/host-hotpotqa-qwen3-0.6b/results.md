# ReAct@ZCU102 运行汇总 — hotpotqa

- 生成时间: 2026-11-12 16:37:28
- 数据: react/data/hotpotqa_dev_500.json（题目数 2，--limit=100）
- server: http://192.168.137.50:9931 | model_family: qwen3 | prompt_mode: raw | no_think: True
- 环境: cache_mode=auto proxy=http://127.0.0.1:7897
- 协议常量（官方核对来源 hotpotqa.ipynb/FEVER.ipynb/wrappers.py）: temperature=0, max_tokens=100, 步数上限 7, stop=["\nObservation {i}:"] 主调用 / ["\n"] badcall 补调, 超限强制 finish[] 空答, EM=官方 normalize_answer

| 题号 | EM | F1 | 步数 | calls | badcalls | prompt_tok | completion_tok | 墙钟(s) | 强制结束 |
|---|---|---|---|---|---|---|---|---|---|
| 0 | 0 | 0.0000 | 4 | 5 | 1 | 9730 | 296 | 365.1 | 否 |
| 1 | 0 | 0.0000 | 2 | 3 | 0 | 3562 | 63 | 242.4 | 否 |
| **汇总 N=2** | **EM=0.0000** | **F1=0.0000** | 平均 3.00 | Σ 8 | Σ 1 | Σ 13292 | Σ 359 | Σ 607.5 | 强制 0 题 |

异常题目: #1(LLMError: /completion 重试 3 次后仍失败: URLError: <urlopen error [WinError 10060] 由于连接方在一段时间后没有正确答复或连接的主机没有反应，连接尝试失败。>)

> 标注：本表数字均为本次运行实测输出（非官方论文数字）。
