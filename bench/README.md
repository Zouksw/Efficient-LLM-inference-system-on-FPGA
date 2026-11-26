# bench —— 测量结果

- `board/bench-sweep-2026-10-27.txt`：唯一一次板端模型试跑（llama.cpp，两个模型）。
  Qwen3-0.6B-Q4_K_M：prompt 8.5 t/s、generation 4.8 t/s；Qwen3-4B-Instruct-2507：1.1 / 0.9 t/s。
  这次跑在「打断 U-Boot 进裸 shell」的调试路径上，ctx 与线程数没记录，只能当量级参考，不是正式基线。
- 旧的 WP0 基线表是空模板，已归档到 `docs/archive/RESULTS-WP0-template.md`。
- 新结果统一命名 `RESULTS-<代号>.md`（例如 `RESULTS-QWEN3-8B.md`），测量纪律与命令见 `docs/board-guide.md` 第五节。
