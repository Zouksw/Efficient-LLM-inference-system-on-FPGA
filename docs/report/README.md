# FPGA 大模型推理项目文档

本目录是 ZCU102 上 EdgeLLM LLaMA2-7B AWQ 4-bit 推理系统的学术论文体例技术报告（v1.1）：包含中英文摘要、引言、相关工作、问题建模与设计约束、系统架构、权重与存储布局、`DataPath_xN` 微架构、PS 裸机运行时、系统实现与构建、实验方法与评测设计、实验结果与分析、讨论、结论、参考文献与附录 A–D。论文正文不再包含阅读导航与重要度标记；以下阅读路径仅为本目录的使用说明。文档总地图见 [docs/README.md](../README.md)。

## 当前状态

| 项 | 状态 |
|---|---|
| 技术实现与构建 | 已板级验证：修复版探针（bit `5FDAEA4A…`；BOOT `4F825F4E…`）与 40 位生产版（bit `1DCCEFA6…`，WNS +0.015 / WHS +0.010；BOOT `F370EEAC…`）均在 `LLAMA300` 开发板通过；生产版两轮输出通顺英文并正常以 `</s>` 结束，整轮粗粒度生成速率约 4.10 / 4.23 tok/s |
| 板级性能 | **E1/E2/E3（300 MHz）已完成**：BOOT `8A64A523…` E1 15/15 轮有效（decode 4.299–4.468 tok/s，中位 4.436）；E2 60/60 轮有效（decode 中位 4.458 tok/s，范围 4.341–4.485，四类中位 4.369–4.472；long_summary TTFT 中位 58.78 s）；E3 四类各连续 15 轮 CV ≤0.60%、无挂起；首轮分项 `decode_tps=4.454`；按权重+KV 流量口径反推有效带宽约 15.6 GB/s（`[估算]`）；290/280 MHz 与功耗 `⬜` |
| 实验就绪 | 实验设计 `experiments/DESIGN.md`；prompt 集 `prompts_e1.csv`（25–487 token）、`prompts_e2.csv`（20 条，15–329 token）；工具 `tools/tkz_tokenize.py`（`--check` 通过）、`tools/parse_timing_log.py`（`--selftest` 通过）、`tools/zcu102_bench.ps1`；结果 `results_e1.csv`、`results_e2.csv`；当前实验 BOOT `8A64A523…`（+prefill 流控） |

> 论文中所有“未实现/未实测”的内容统一用 `⬜` 标记；定量结论标注 `[实测]`、`[文档]`、`[论文]` 或 `[估算]`。

## 阅读导航与重要度（仅文档使用）

> 以下分级用于阅读本目录材料，不写入 `REPORT.md` 正文；论文已按学术论文体例组织。

| 重要度 | 章节 | 内容 |
|---|---|---|
| ★★★ 核心 | 摘要/Abstract、§1.3、§5–§8、§10 | 结论与贡献、权重与存储布局、`DataPath_xN` 微架构、PS 运行时与构建、实验结果与性能分析 |
| ★★ 支撑 | §3、§4、§9、§11 | 问题建模与设计约束、系统架构、实验方法与评测设计、讨论与局限 |
| ★ 背景/参考 | §1.1–§1.2、§2、参考文献、附录 A–D | 研究背景、相关工作、tag/术语、复现证据与平台检查 |

**阅读路径**：

- **15 分钟看重点**：摘要/Abstract → §1.3 主要贡献 → §5.2–§5.5 核心机制 → §6.3–§6.4 精度分层 → §8.2 两个缺陷 → §10.1/§10.4 实测与带宽核算；
- **完整技术阅读**：§5–§8（权重/微架构/运行时/实现）→ §10（实验结果与分析）；支撑章节 §3/§4/§9/§11 按需；
- **完整复现**：§8 构建与 `BOOT.bin`、§7.4–§7.6 寄存器与计时、附录 C（实验产物与复现证据）、附录 D（实验平台部署与运行检查）；
- **背景参考**：§1/§2、参考文献与附录 A/B。

## 论文结构

| 部分 | 章节 | 内容 |
|---|---|---|
| 摘要与问题 | 摘要、Abstract、第 1–3 节 | 中英文摘要与关键词、贡献、相关工作、decode Roofline 模型、ZCU102 平台约束 |
| 技术核心 | 第 4–8 节 | 系统架构、AWQ/KV8 权重与字节核算、`DataPath_xN` 微架构与关键机制核对、PS 运行时/寄存器/流控/计时、实现与关键缺陷修复 |
| 评测与结果 | 第 9–10 节 | 研究问题、分析参照、指标定义、实验设计、测量流程、板级正确性验证、分项计时、E1/E2/E3 实测与带宽模型、结果有效性 |
| 讨论与总结 | 第 11–12 节、参考文献、附录 A–D | 设计权衡与局限性、后续工作、结论、tag/术语、复现证据、平台部署与运行检查 |

## 文件

| 文件 | 内容 |
|---|---|
| `REPORT.md` | 主报告（学术论文体例，v1.1，1,270 行）：40 张表、2 张 Mermaid 图；含中英文摘要、规范化章节与表/图题注；聚焦 LLaMA2-7B 模型部署自身实现与实测 |
| `REPORT.feishu.md` | 飞书展示稿：由 `make_feishu.py` 从 `REPORT.md` 生成；飞书不渲染 Mermaid，2 张图（系统架构、DataPath 数据流）改为表格 |
| `latex/REPORT.tex` | LaTeX 排版版源码（XeLaTeX + ctexart；55 页；40 张全框线表格、2 幅 TikZ 图、式 (1)–(12)）；编译说明见 `latex/README.md` |
| `latex/REPORT.pdf` | LaTeX 编译产物（本地生成，55 页；被 `.gitignore` 的 `*.pdf` 忽略） |
| `make_feishu.py` | 生成 `REPORT.feishu.md` 并校验表格/围栏/Mermaid/链接 |
| `sources.md` | 固定 commit、论文版本、官方文档、产物哈希、版本冲突清单（含 KV8 除数 `/255` 纠正记录） |
| `claim-ledger.csv` | 结论台账（60 条）：每条技术结论的数值、来源、状态（含 E1 带宽核算 C59、E2/E3 C60–C64、B2 C65） |
| `experiments/TEMPLATE.md` | 板级实验记录模板，复制后填写 |
| `experiments/DESIGN.md` | 正式实验设计（2026-12-15）：指标口径、约束、prompt 集、E1–E3 流程、CSV schema、判据 |
| `experiments/E-2026-12-15-timing-split.md` | 分项计时首测 + Turn 1 上下文上限 + E1/E2 结果与 E3 稳定性（§6–§8） |
| `experiments/prompts_e1.csv` / `prompts_e2.csv` / `results_e1.csv` / `results_e2.csv` | 上下文扫描 5 档 / 主结果 20 条 prompt（离线 token 校准）与对应结果 CSV |
| `experiments/results_cpu_qwen.csv` | 同板 A53 CPU 的 Qwen2.5/Qwen3 0.5B–4B llama.cpp 参考（2025-05-29 用户历史日志整理，B2；模型/量化不同仅参考，§10.4 表 28e） |
| `tools/tkz_tokenize.py` | 主机侧 tokenizer（复现 `encode()`），`--check` 对照板级日志 |
| `tools/parse_timing_log.py` | 串口日志 → per-turn CSV（`--selftest` 自检） |

## 相关文档

- 文档总地图：[docs/README.md](../README.md)
- 主线架构与构建：[docs/edgellm-zcu102.md](../edgellm-zcu102.md)
- 板级运行手册：[docs/board-guide.md](../board-guide.md)
- 硬件规格：[docs/board-reference.md](../board-reference.md)
- 来源与版本：[sources.md](sources.md)

## 飞书文档

- Wiki：<https://ydv0qz5nh2.feishu.cn/wiki/AMNgwnfgDix92jk7Xabc1ut5neJ>
- 2026-12-15 已用 v1.1（学术论文体例）`REPORT.feishu.md` 整篇覆盖原文档，回读 **`revision_id=249`**（含中英文摘要、Abstract、规范化章节与表/图题注、证据标记与 `⬜`；阅读导航/重要度标记已从论文正文移除）。本地再次更新后，需按下面命令重新覆盖，线上文档才会同步。
- 更新命令（`@file` 必须是 cwd 下的相对路径）：

```powershell
lark-cli docs +update --doc <docx-token> --command overwrite `
  --doc-format markdown --content '@docs/report/REPORT.feishu.md' --as user
```

- 改动 `REPORT.md` 后先重跑 `make_feishu.py`，再执行上面的更新；覆盖前可用 `lark-cli docs +fetch --doc-format xml` 留 XML 备份。

## 证据分级

| 标记 | 含义 |
|---|---|
| `[实测]` | 本工作实验或产物核验 |
| `[文档]` | 代码、厂商文档或运行日志记录 |
| `[论文]` | 论文原文的章节/表格/图，注明 arXiv 编号与版本 |
| `[估算]` | 由公式或已知数字推导，未实测；必须给算式 |
| `⬜` | 未实现、未板级验证或未完成；只写需要什么证据，不写结果 |

## 更新规则

1. 先改 `claim-ledger.csv`，再改正文；正文数字必须能在台账里找到。
2. 关键数字至少两个独立来源（论文 + 代码，或实测 + 日志）。
3. 板级结果必须带：`BOOT.bin` MD5、比特流 MD5、SW6 位置、开发板版本、串口原始日志。
4. 旧文档（`PROGRESS.md`、`docs/edgellm-zcu102.md`、`README.md`）与本报告冲突时，以本报告的“实验产物与复现证据”表和当前产物为准，并回写旧文档。
5. 修改报告后检查：章节与表/图编号及交叉引用、证据标记、`make_feishu.py` 校验（表格/围栏/Mermaid/链接）均无问题；阅读导航与重要度仅保留在本 README，不写入论文正文。
