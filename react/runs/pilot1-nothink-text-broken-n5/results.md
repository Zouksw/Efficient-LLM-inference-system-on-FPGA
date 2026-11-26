# ReAct@ZCU102 运行汇总 — hotpotqa

- 生成时间: 2026-11-12 15:24:19
- 数据: react/data/hotpotqa_dev_500.json（题目数 2，--limit=5）
- server: http://192.168.137.50:9931 | model_family: qwen3 | prompt_mode: chat | no_think: True
- 环境: cache_mode=auto proxy=http://127.0.0.1:7897
- 协议常量（官方核对来源 hotpotqa.ipynb/FEVER.ipynb/wrappers.py）: temperature=0, max_tokens=100, 步数上限 7, stop=["\nObservation {i}:"] 主调用 / ["\n"] badcall 补调, 超限强制 finish[] 空答, EM=官方 normalize_answer

| 题号 | EM | F1 | 步数 | calls | badcalls | prompt_tok | completion_tok | 墙钟(s) | 强制结束 |
|---|---|---|---|---|---|---|---|---|---|
| 0 | 0 | 0.0000 | 8 | 13 | 6 | 25468 | 657 | 1103.6 | 是 |
| 1 | 0 | 0.0000 | 0 | 1 | 0 | 0 | 0 | 68.7 | 否 |
| **汇总 N=2** | **EM=0.0000** | **F1=0.0000** | 平均 4.00 | Σ 14 | Σ 6 | Σ 25468 | Σ 657 | Σ 1172.2 | 强制 1 题 |

异常题目: #1(WikiNetworkError: Wikipedia search failed after 3 attempts: https://en.wikipedia.org/w/index.php?search=Wendy+Schaal)

> 标注：本表数字均为本次运行实测输出（非官方论文数字）。
