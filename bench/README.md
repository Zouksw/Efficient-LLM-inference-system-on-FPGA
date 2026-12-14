# bench —— 测量结果

- 新结果统一命名 `RESULTS-<代号>.md`（例如 `RESULTS-EDGELLM-ZCU102.md`），
  一条记录写清：比特流/`BOOT.bin` MD5、SW6 位置、板卡 rev、模型包哈希、
  实测 tok/s 与测法。
- 旧 llama.cpp 路线唯一的板端试跑已随该线归档：
  `docs/archive/llama-backend/bench/board/bench-sweep-2026-10-27.txt`
  （Qwen3-0.6B-Q4_K_M 8.5/4.8 t/s；Qwen3-4B 1.1/0.9 t/s；调试路径，非正式基线）。
- 旧的 WP0 基线表是空模板，已归档到 `docs/archive/RESULTS-WP0-template.md`。
- 当前主线 EdgeLLM **板上数据为零**；串口没到 `Turn: 0` 之前不要把任何数字写成实测。
- 测量纪律与启动流程见 `docs/board-guide.md`。
