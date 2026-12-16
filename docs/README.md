# 项目文档地图

> 更新：2026-12-16 · 本目录保留当前主线（ZCU102 EdgeLLM LLaMA2-7B）的核心文档、最终技术报告
> 与实验证据；历史侧线和归档文档可在 Git 历史提交 `c91710a` 中查阅。

## 核心文档

| 文档 | 内容 | 建议用法 |
|---|---|---|
| [README.md](../README.md) | 仓库总览、目录结构、快速开始与复现前提 | 首次进入先读 |
| [PROGRESS.md](../PROGRESS.md) | 当前状态、核心结果、产物哈希与遗留项 | 每次工作前先扫一眼 |
| [docs/edgellm-zcu102.md](edgellm-zcu102.md) | 主线速查：EdgeLLM 架构、寄存器、内存/SD 布局、构建与风险 | 改代码/重建/上板前读 |
| [docs/report/REPORT.md](report/REPORT.md) | 技术报告（v1.1，学术论文体例）：中英文摘要、引言、相关工作、系统设计与实现、实验与结果、讨论与结论、参考文献与附录 A–D | 精读技术细节；先读摘要与 §10.4 |
| [docs/board-guide.md](board-guide.md) | 上板手册：制卡、SW6、J83 串口、正常输出与排障 | 上板前必读 |
| [docs/board-reference.md](board-reference.md) | ZCU102 官方规格速查（带出处） | 查规格时用 |

## 技术报告与实验证据

| 文档/目录 | 内容 |
|---|---|
| [docs/report/README.md](report/README.md) | 报告入口：状态、阅读导航、论文结构与更新规则 |
| [docs/report/sources.md](report/sources.md) | 固定来源、版本、产物哈希与冲突记录 |
| [docs/report/claim-ledger.csv](report/claim-ledger.csv) | 结论台账：数值、证据类型、状态与来源锚点 |
| [docs/report/latex/REPORT.tex](report/latex/REPORT.tex) / [latex/README.md](report/latex/README.md) | LaTeX 排版版源码（XeLaTeX）与编译说明；`REPORT.pdf` 本地生成不入库 |
| [docs/report/REPORT.feishu.md](report/REPORT.feishu.md) / [make_feishu.py](report/make_feishu.py) | 飞书展示稿（由脚本生成）与生成/校验脚本 |
| [docs/report/experiments/DESIGN.md](report/experiments/DESIGN.md) | 正式实验设计：指标口径、E1–E3 矩阵、prompt 集、CSV schema 与判据 |
| [docs/report/experiments/E-2026-12-15-timing-split.md](report/experiments/E-2026-12-15-timing-split.md) | 分项计时首测、1024 上下文上限与 E1/E2/E3 实验记录 |
| `docs/report/experiments/prompts_e1.csv`、`prompts_e2*.csv` | 上下文扫描与主结果 prompt 集（离线 token 校准） |
| `docs/report/experiments/results_e1.csv`、`results_e2.csv`、`results_cpu_qwen.csv` | E1/E2 实验解析结果与同板 A53 CPU 历史参考数据 |
| [docs/report/experiments/TEMPLATE.md](report/experiments/TEMPLATE.md) | 板级实验记录模板 |

## 工程记录

| 文档 | 内容 |
|---|---|
| [docs/zcu104-pspl-to-zcu102.md](zcu104-pspl-to-zcu102.md) | ZCU104→ZCU102 适配、复位极性与 40 位地址排障一手记录 |
| [zcu102_app/README.md](../zcu102_app/README.md) / [zcu102_app/REPORT.md](../zcu102_app/REPORT.md) | 裸机应用构建/运行说明与 KV260→ZCU102 移植记录 |

## 按角色阅读

- **10 分钟了解现状**：`README.md` → `PROGRESS.md` → [docs/edgellm-zcu102.md](edgellm-zcu102.md)
- **技术细节优先**：`docs/report/REPORT.md` 摘要与 §1.3 贡献 → §5（权重/存储）→ §6（微架构）
  → §7（运行时/计时）→ §8.2（缺陷修复）→ §10（实测结果与带宽模型）
- **板级运行/复现**：[docs/board-guide.md](board-guide.md) → `docs/edgellm-zcu102.md`
  → `docs/report/REPORT.md` §7.4–§7.6、§8、§10 与附录 D
- **查证据/写报告**：[docs/report/README.md](report/README.md) → [sources.md](report/sources.md)
  → [claim-ledger.csv](report/claim-ledger.csv)
