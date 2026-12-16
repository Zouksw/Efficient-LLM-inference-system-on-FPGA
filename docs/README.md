# 项目文档地图

> 更新：2026-12-15 · 本文件是 `docs/` 的总入口；根 [README.md](../README.md) 只保留精简导航。文档按 **★★★ 核心 / ★★ 支撑 / ★ 背景参考** 分级，优先读核心与直接支撑材料。

## 先读

| 重要度 | 目的 | 文档 |
|---|---|---|
| ★★★ | 当前进展、下一步、阻塞 | [PROGRESS.md](../PROGRESS.md) |
| ★★★ | 技术报告篇目与阅读导航 | [docs/report/README.md](report/README.md) |
| ★★ | 仓库总览与快速开始 | [README.md](../README.md) |
| ★★ | 写作、证据与同步约定 | [AGENTS.md](../AGENTS.md) 与 [docs/report/README.md](report/README.md) |

## 文档重要度分级

| 级别 | 文档 | 定位 | 建议用法 |
|---|---|---|---|
| ★★★ 核心 | [docs/report/REPORT.md](report/REPORT.md) | 技术论文主稿（v1.1，学术论文体例）：中英文摘要、引言、相关工作、系统设计与实现、实验与结果、讨论与结论、参考文献与附录 A–D | 精读技术细节；先读摘要与 §10.4 |
| ★★★ 核心 | [docs/edgellm-zcu102.md](edgellm-zcu102.md) | 主线速查：架构、寄存器、内存/SD 布局、构建、风险 | 配合报告 §4–§8 查阅 |
| ★★★ 核心 | [PROGRESS.md](../PROGRESS.md) | 当前状态、产物、卡、下一步 | 每次工作前先扫一眼 |
| ★★ 支撑 | [docs/report/README.md](report/README.md) / [sources.md](report/sources.md) / [claim-ledger.csv](report/claim-ledger.csv) | 报告导航、固定来源/哈希、结论台账 | 写报告/审稿/复现时查 |
| ★★ 支撑 | [docs/report/experiments/DESIGN.md](report/experiments/DESIGN.md) 与实验记录/工具 | E1–E3 设计/结果、prompt 集、CSV、解析脚本 | 跑实验/填结果时查 |
| ★★ 支撑 | [docs/board-guide.md](board-guide.md) | 制卡、SW6、J83 串口、正常输出、排障 | 上板前必读 |
| ★★ 支撑 | [docs/board-reference.md](board-reference.md) | ZCU102 官方规格速查（带出处） | 查规格时用 |
| ★★ 支撑 | [docs/zcu104-pspl-to-zcu102.md](zcu104-pspl-to-zcu102.md) | ZCU104→ZCU102 适配、复位极性与 40 位地址排障一手记录 | 复现缺陷排查时读 |
| ★ 背景 | [docs/history.md](history.md) | 历史路线简版：M0/M1、llama.cpp、ReAct、Hummingbird、hls4ml、DPU | 按需 |
| ★ 归档 | [docs/archive/README.md](archive/README.md) | 只读归档：旧详细文档、llama-backend 与历史审计 | 仅作历史，不当当前事实 |

## 按角色阅读

- **10 分钟了解现状**：`README.md` → `PROGRESS.md` → [docs/edgellm-zcu102.md](edgellm-zcu102.md)
- **技术细节优先**：`docs/report/REPORT.md` 摘要与 §1.3 贡献 → §5（权重/存储）→ §6（微架构）→ §7（运行时/计时）→ §8.2（缺陷修复）→ §10.1/§10.4（实测与带宽核算）
- **板级运行 / 复现**：[docs/board-guide.md](board-guide.md) → `docs/edgellm-zcu102.md` → [docs/report/REPORT.md](report/REPORT.md) §7.4–§7.6、§8、§10、附录 D → [docs/board-reference.md](board-reference.md)
- **查证据 / 写报告**：[docs/report/README.md](report/README.md) → [sources.md](report/sources.md) → [claim-ledger.csv](report/claim-ledger.csv)

## 当前主线与硬件

| 文档 | 内容 |
|---|---|
| [docs/edgellm-zcu102.md](edgellm-zcu102.md) | 当前主线：EdgeLLM 架构、寄存器、内存/SD 布局、构建、风险 |
| [docs/board-guide.md](board-guide.md) | 上板手册：制卡、SW6、J83 串口、正常输出、排障 |
| [docs/board-reference.md](board-reference.md) | ZCU102 官方规格速查（带出处） |
| [docs/zcu104-pspl-to-zcu102.md](zcu104-pspl-to-zcu102.md) | ZCU104→ZCU102 适配、40 位地址与复位极性排障记录 |
| [docs/history.md](history.md) | 历史路线简版：M0/M1、llama.cpp、ReAct、Hummingbird、hls4ml、DPU |

## 技术报告

| 文档 | 内容 |
|---|---|
| [docs/report/README.md](report/README.md) | 报告入口：状态、阅读导航、论文结构、更新规则、飞书文档 |
| [docs/report/REPORT.md](report/REPORT.md) | 主报告（学术论文体例，v1.1）：中英文摘要、Abstract、引言、相关工作、建模、架构、权重、微架构、运行时、构建、评测、结果、讨论、结论、附录 A–D |
| [docs/report/REPORT.feishu.md](report/REPORT.feishu.md) | 飞书展示稿（由 `make_feishu.py` 生成，不手改） |
| [docs/report/sources.md](report/sources.md) | 固定来源、版本、产物哈希、冲突记录（含 KV8 除数 `/255` 纠正） |
| [docs/report/claim-ledger.csv](report/claim-ledger.csv) | 结论台账：数值、证据类型、状态、来源锚点（含 E1 带宽核算 C59、E2/E3 C60–C64、B2 C65） |
| [docs/report/experiments/TEMPLATE.md](report/experiments/TEMPLATE.md) | 上板实验记录模板 |
| [docs/report/experiments/DESIGN.md](report/experiments/DESIGN.md) | 正式实验设计：指标、约束、prompt 集、E1–E3 流程、CSV schema、判据 |
| [docs/report/experiments/E-2026-12-15-timing-split.md](report/experiments/E-2026-12-15-timing-split.md) | 计时拆分首测：Turn 0 分项 + 1024 上下文上限 + E1/E2 结果与 E3 稳定性（§6–§8） |
| [docs/report/experiments/prompts_e1.csv](report/experiments/prompts_e1.csv) / [prompts_e2.csv](report/experiments/prompts_e2.csv) | 上下文扫描 5 档 / 主结果 20 条 prompt（离线 token 校准）；结果 `results_e1.csv` / `results_e2.csv` |
| [docs/report/experiments/results_cpu_qwen.csv](report/experiments/results_cpu_qwen.csv) | 同板 A53 CPU 的 Qwen2.5/Qwen3 0.5B–4B llama.cpp 参考（2025-05-29 用户历史日志整理，B2；模型/量化不同仅参考） |

## 历史与归档（只读）

| 文档 | 内容 |
|---|---|
| [docs/archive/README.md](archive/README.md) | 归档总目录与阅读提醒 |
| [docs/archive/llama-backend/README.md](archive/llama-backend/README.md) | 已停止的 llama.cpp 路线：删除清单、旧上板手册、复现材料 |
| [docs/archive/audits/cleanup-2026-11-27.md](archive/audits/cleanup-2026-11-27.md) | 2026-11-27 工作区整理记录 |
| [docs/archive/audits/disk-audit.md](archive/audits/disk-audit.md) | 2026-12-11 F 盘空间审计与可删除项评估 |

## 文档约定

- 当前事实以 [PROGRESS.md](../PROGRESS.md) 与当前产物/日志为准；冲突处理见 [docs/report/README.md](report/README.md) 的“更新规则”。
- 未实现/未实测用 `⬜`，证据标记为 `[实测]` / `[文档]` / `[论文]` / `[估算]`；无有效输出时不要把串口 `tps` 写成性能。
- 修改 `docs/report/REPORT.md` 后运行 `uv run --no-project python docs/report/make_feishu.py` 重新生成飞书稿；不要手改 `REPORT.feishu.md`。
- 修改章节时同步维护章节与表/图编号及交叉引用；论文正文保持学术论文体例，不加入阅读导航或重要度标记，背景/参考章节保持精简，技术细节优先放在核心章节。
- `docs/archive/` 只读保存历史，不作为当前事实；新增或移动文档时同步更新本文件、根 `README.md` 与相关目录索引。
