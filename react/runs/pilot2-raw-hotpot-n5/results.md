# ReAct@ZCU102 运行汇总 — hotpotqa

- 生成时间: 2026-11-12 16:26:32
- 数据: react/data/hotpotqa_dev_500.json（题目数 5，--limit=5）
- server: http://192.168.137.50:9931 | model_family: qwen3 | prompt_mode: raw | no_think: True
- 环境: cache_mode=auto proxy=http://127.0.0.1:7897
- 协议常量（官方核对来源 hotpotqa.ipynb/FEVER.ipynb/wrappers.py）: temperature=0, max_tokens=100, 步数上限 7, stop=["\nObservation {i}:"] 主调用 / ["\n"] badcall 补调, 超限强制 finish[] 空答, EM=官方 normalize_answer

| 题号 | EM | F1 | 步数 | calls | badcalls | prompt_tok | completion_tok | 墙钟(s) | 强制结束 |
|---|---|---|---|---|---|---|---|---|---|
| 0 | 0 | 0.0000 | 8 | 9 | 2 | 18282 | 434 | 555.6 | 是 |
| 1 | 0 | 0.0000 | 3 | 4 | 1 | 7653 | 168 | 247.4 | 否 |
| 2 | 0 | 0.0000 | 3 | 4 | 1 | 7816 | 272 | 323.3 | 否 |
| 3 | 0 | 0.0000 | 3 | 4 | 1 | 7266 | 237 | 255.2 | 否 |
| 4 | 0 | 0.0000 | 8 | 11 | 4 | 23642 | 668 | 770.9 | 是 |
| **汇总 N=5** | **EM=0.0000** | **F1=0.0000** | 平均 5.00 | Σ 32 | Σ 9 | Σ 64659 | Σ 1779 | Σ 2152.5 | 强制 2 题 |

> 标注：本表数字均为本次运行实测输出（非官方论文数字）。
