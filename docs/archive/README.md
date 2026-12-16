# docs/archive —— 原始详细文档（只读归档）

这里保留整理前的全部详细文档，供查证历史与原始数字用，**不再维护**。
想知道「现在是什么状态」，请看：

- [../README.md](../README.md) —— 文档总地图（当前主线、报告、Qwen、历史与归档）
- [../../qwen/edgellm/docs/bringup-plan.md](../../qwen/edgellm/docs/bringup-plan.md) —— 当前 Qwen3-8B EdgeLLM 上板方案
- [../board-guide.md](../board-guide.md) —— 上板手册（简版）
- [../history.md](../history.md) —— 历史路线（简版）
- [../../PROGRESS.md](../../PROGRESS.md) —— 进度看板

## 目录

| 文件 / 目录 | 内容 | 日期 |
|---|---|---|
| `audits/` | 历史审计与整理记录：`cleanup-2026-11-27.md`（工作区整理）、`disk-audit.md`（F 盘空间审计）、`dir-audit-qwen.md`（qwen 目录归属审计快照） | 2026-11 ~ 12 |
| `llama-backend/` | 已停止的 llama.cpp 路线归档：README、删除清单、旧上板手册、Qwen3-8B 计划与复现材料（`repro/`） | 2026-12 |
| `README-2026-10-27.md` | 整理前的根 README 快照 | 2026-10-27 |
| `PROGRESS-2026-11-12.md` | 整理前的进度看板快照 | 2026-11-12 |
| `survey-2026.md` | 调研总纲：研究定位、roofline、路线与里程碑 | 2026-10 |
| `zcu102-edge-inference-test-plan-2026.md` | 原测试实验方案（Qwen 家族矩阵、判据、测量纪律） | 2026-10-26 |
| `zcu102-board-bringup-guide.md` | 原上板操作手册（详细版） | 2026-10-29 |
| `zcu102-os-quickstart-2026.md` | 原系统 / 启动 / 网络说明 | 2026-11-12 |
| `zcu102-board-materials-readiness-2026-10-26.md` | 上板材料就绪核验报告 | 2026-10-26 |
| `react-zcu102-reproduction-plan-2026.md` | ReAct 端侧复现方案 | 2026-10-24 |
| `hummingbird-zcu102-llm-deployment.md` | Hummingbird LLaMA3-8B 部署方案 | 2026-10-24 |
| `RESULTS-WP0-template.md` | 原 WP0 基线结果模板（空表） | 2026-10 |
| `qwen3-8b/` | 历史 8B 材料：旧 llama.cpp + GEMV 路线（唯一执行版部署方案、候选方案 A/B/C、论文笔记、勘察与探针报告）；当前 EdgeLLM fork 见 `qwen/edgellm/docs/bringup-plan.md` | 2026-11 |

## 阅读提醒

- 内容保持原样，只把指向旧位置的路径前缀改成了 `docs/archive/`；数字、行号引用、编号体系未更新。
- 部分文档引用 `build/` 下的临时产物（如 `build/qwen3-8b/plan-scratch/`），这些目录已在 2026-11-27 整理时删除，
  引用会失效——临时产物本来就可随时删，这是预期行为。整理记录见 [audits/cleanup-2026-11-27.md](audits/cleanup-2026-11-27.md)。
