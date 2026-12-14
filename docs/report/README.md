# FPGA 大模型推理项目文档

本目录是 ZCU102 上 EdgeLLM LLaMA2-7B AWQ 4-bit 推理系统的项目文档。它不是 README 的汇总，而是按“问题 → 约束 → 实现 → 证据 → 实验 → 限制”组织的技术报告。

## 当前状态

| 项 | 状态 |
|---|---|
| 技术实现与构建 | 已上板到 `Turn: 0`；但 argmax 恒 0 → `<unk>`；当前 BOOT（17:14）是 225 MHz clock-test 镜像，18:03 的 300 MHz ELF 尚未重出 BOOT |
| 板上性能 | **⬜ 无有效数据**：已到 `Turn: 0`，但输出无效；串口 `tps 4.2–4.7` 是坏输出循环速度，不是 decode 性能 |
| ReAct 正式实验 | **⬜ 待跑**：离线 105 例已通过，板端只有 pilot；EdgeLLM 上的多步 ReAct 未实现 |
| Qwen3-8B 双核 | **🟡 扩展**：270 MHz 比特流/卡已写；已上板到 `QWEN_RT_BOOT`，AXI-Lite 因 `softReset` 极性挂死；修复脚本已修正、待重跑（`qwen/edgellm/docs/bringup-plan.md`） |

> 文档中所有“未实现/未实测”的内容统一用 `⬜` 标记。没有证据的数字不写成实测；估算值标 `[估算]`。

## 阅读路径

- **10 分钟**：`REPORT.md` 的摘要、第 3 节平台约束、第 11 节实验设计、第 12 节当前板上状态与失败分析。
- **1 小时**：再读第 5–9 节（架构、权重、微架构、运行时、构建）。
- **完整复现**：第 10 节 bring-up、第 14 节复现指南、附录 A/C。

## 文件

| 文件 | 内容 |
|---|---|
| `REPORT.md` | 主报告：背景、架构、实现、实验设计、结果占位、ReAct、讨论、复现；附录 E 为 Qwen3-8B 双核扩展 |
| `REPORT.feishu.md` | 飞书展示稿：由 `make_feishu.py` 从 `REPORT.md` 生成；Mermaid 改为表格，7 列对比表拆成两张窄表，代码块补 `text` 语言 |
| `make_feishu.py` | 生成 `REPORT.feishu.md` 并校验表格/围栏/Mermaid/链接 |
| `sources.md` | 固定 commit、论文版本、官方文档、抓取日期 |
| `claim-ledger.csv` | 结论台账：每条技术结论的数值、来源、状态 |
| `experiments/TEMPLATE.md` | 上板/ReAct 实验记录模板，复制后填写 |

## 飞书文档

- Wiki：<https://ydv0qz5nh2.feishu.cn/wiki/AMNgwnfgDix92jk7Xabc1ut5neJ>
- 2026-12-14 已用 `REPORT.feishu.md` 整篇覆盖原文档：44 个真实表格、17 个代码块、0 个 Mermaid/flowchart；MCP 读回 `Turn: 0`、`qNaN`、`softReset` 等新事实均在。
- 更新命令（`@file` 必须是 cwd 下的相对路径）：

```powershell
lark-cli docs +update --doc <docx-token> --command overwrite `
  --doc-format markdown --content '@docs/report/REPORT.feishu.md' --as user
```

- 改动 `REPORT.md` 后先重跑 `make_feishu.py`，再执行上面的更新；覆盖前可用 `lark-cli docs +fetch --doc-format xml` 留 XML 备份。

## 证据分级

| 标记 | 含义 |
|---|---|
| `[实测]` | 本仓库本机执行并核对过命令/产物 |
| `[文档]` | 仓库文档、构建日志、厂商手册记录，未在本轮重跑 |
| `[论文]` | 论文原文的章节/表格/图，注明 arXiv 编号与版本 |
| `[估算]` | 由公式或已知数字推导，未实测；必须给算式 |
| `⬜` | 未实现、未上板、未跑完；只写需要什么证据，不写结果 |

## 更新规则

1. 先改 `claim-ledger.csv`，再改正文；正文数字必须能在台账里找到。
2. 关键数字至少两个独立来源（论文 + 代码，或实测 + 日志）。
3. 板卡结果必须带：`BOOT.bin` MD5、比特流 MD5、SW6 位置、板卡 rev、串口原始日志。
4. 旧文档（`PROGRESS.md`、`docs/edgellm-zcu102.md`、`README.md`）与本报告冲突时，以本报告的“证据与哈希”表和当前产物为准，并回写旧文档。
