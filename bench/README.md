# bench —— 测量结果

- 新结果统一命名 `RESULTS-<代号>.md`（例如 `RESULTS-EDGELLM-ZCU102.md`），
  一条记录写清：比特流/`BOOT.bin` MD5、SW6 位置、板卡 rev、模型包哈希、
  实测 tok/s 与测法。
- 旧 llama.cpp 路线唯一的板端试跑已随该线归档：
  `docs/archive/llama-backend/bench/board/bench-sweep-2026-10-27.txt`
  （旧小模型调试数据，非正式基线）。
- 旧的 WP0 基线表是空模板，已归档到 `docs/archive/RESULTS-WP0-template.md`。
- 当前主线 EdgeLLM 已于 2026-12-15 完成板级验证与正式实验：E1 15 轮（decode 4.299–4.468 tok/s，中位 4.436）、E2 60 轮（decode 中位 4.458 tok/s，4.341–4.485）、E3 300 MHz 四类各连续 15 轮稳定（CV ≤0.60%）；详见 `docs/report/REPORT.md` §10.4 与 `docs/report/experiments/`。探针串口 `tps` 等粗口径不作为正式结果；290/280 MHz 与功耗仍为 `⬜`。
- 测量纪律与启动流程见 `docs/board-guide.md`。
