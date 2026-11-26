# ReAct@ZCU102 运行汇总 — hotpotqa

- 生成时间: 2026-10-24 23:33:22
- 数据: F:\FPGA\react\data\fixtures\hotpot_smoke.json（题目数 1，--limit=1）
- server: http://127.0.0.1:59302 | model_family: qwen3 | prompt_mode: chat | no_think: True
- 环境: cache_mode=replay proxy=None
- 协议常量（官方核对来源 hotpotqa.ipynb/FEVER.ipynb/wrappers.py）: temperature=0, max_tokens=100, 步数上限 7, stop=["\nObservation {i}:"] 主调用 / ["\n"] badcall 补调, 超限强制 finish[] 空答, EM=官方 normalize_answer

| 题号 | EM | F1 | 步数 | calls | badcalls | prompt_tok | completion_tok | 墙钟(s) | 强制结束 |
|---|---|---|---|---|---|---|---|---|---|
| 0 | 1 | 1.0000 | 2 | 2 | 0 | 203 | 29 | 0.0 | 否 |
| **汇总 N=1** | **EM=1.0000** | **F1=1.0000** | 平均 2.00 | Σ 2 | Σ 0 | Σ 203 | Σ 29 | Σ 0.0 | 强制 0 题 |

> 标注：本表数字均为本次运行实测输出（非官方论文数字）。
