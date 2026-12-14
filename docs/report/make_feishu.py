#!/usr/bin/env python3
"""Generate the Feishu-friendly copy of REPORT.md.

Feishu docx does not render Mermaid, so the three `flowchart` blocks are
rewritten as tables.  The seven-column comparison table is split into two
narrower tables so it stays readable on a phone.  Bare code fences get an
explicit `text` language so Feishu creates a code block instead of a quote.

The canonical source stays docs/report/REPORT.md; edit that file, then rerun:

    uv run --no-project python docs/report/make_feishu.py
"""

from __future__ import annotations

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / "docs" / "report" / "REPORT.md"
DST = ROOT / "docs" / "report" / "REPORT.feishu.md"

MERMAID_TABLES = [
    # 5.1 总体框图
    """| 路径 | 组件 | 说明 |
|---|---|---|
| SD 卡 J100 → PS | `BOOT.bin`、`llama0/1.bin`、`tkz.bin` | FAT32 单分区；PS 用 FATFS 读入 |
| PS 内部 | `zcu102_sdk.c`：FATFS / tokenizer / 控制循环 | 4×A53 裸机，无 Linux |
| PS ↔ PL | `M_AXI_HPM0_FPD` → `smartconnect_ctrl` → `DataPath_xN/S00_AXIL` | AXI-Lite，基址 `0x100_0000_0000` |
| PL ↔ PS DDR | `DataPath_xN` 4×128-bit HP → `smartconnect_hp0..3` | 权重 / KV / 激活走 HP0..3 |
| PS ↔ 主机 | J83 UART0，115200 8N1 | 打印 token / 状态 |
| PS DDR4 | 4 GiB：低 2 GiB + 高 2 GiB | 模型 / KV / 激活 |""",
    # 6.x DataPath 流水
    """| 阶段 | 模块 | 作用 |
|---|---|---|
| 命令 | `GenMemCmd` | 生成层 / 权重 / KV 的读命令 |
| 搬运 | AXI DataMover | 从 4×HP 读权重 / 激活 |
| 解包 | `BusIn` | 4-bit 解包 + scale/zero 反量化 |
| 矩阵乘 | DOT 引擎 | 128-lane FP16 点积 |
| 注意力 | Attention | RoPE / QK / Softmax / KV8 |
| 归一化 | RMSNorm / MLP / 残差 | 层内后处理 |
| 输出 | LM Head + GreedySampler | argmax → token 回 PS |""",
    # 13.1 ReAct 循环
    """| 步骤 | 角色 | 动作 |
|---|---|---|
| 1 | 问题 Q | 输入问题 / 任务 |
| 2 | Prompt | 拼上历史轨迹 |
| 3 | LLM | 生成 `Thought` / `Action` |
| 4 | 环境 | 执行 `Action`（Wikipedia replay 或 live），返回 `Observation` |
| 5 | 循环 | 把 `Observation` 追加到 Prompt，回到第 3 步 |
| 6 | 结束 | 输出 `Finish`，计算 Answer / EM·F1 |""",
]

COMPARE_HEADER = "| 平台 | 模型/量化 | Decode tok/s | 带宽 | 利用率 | 功耗 | 来源 |"
COMPARE_TABLE = """| 平台 | 模型/量化 | Decode tok/s | 来源 |
|---|---|---:|---|
| ZCU102 EdgeLLM | LLaMA2-7B W4/KV8 | 输出无效，无有效 tok/s | 本文 `[实测]` |
| KV260（DATE'25） | LLaMA2-7B W4/KV8 | 4.9 | `[论文]` |
| ZCU104 PL | LLaMA2-7B W4 | ~4 | 上游 README `[文档]` |
| ZCU104 PS+PL | LLaMA2-7B W4 | 8–9 | 上游 README `[文档]` |
| Alveo U250 | LLaMA2-7B W4 | 18–19 | 上游 README `[文档]` |
| 主机 CPU i9-13900HX | LLaMA2-7B Q4_K_M | ⬜ | 待测 |
| 主机 GPU RTX 4060 | LLaMA2-7B Q4_K_M | ⬜ | 待测 |
| ZCU102 A53 CPU | Qwen3-0.6B Q4 | 4.8 | 旧线调试 `[文档]` |

带宽 / 利用率 / 功耗单列：

| 平台 | 带宽 | 利用率 | 功耗 |
|---|---|---|---|
| ZCU102 EdgeLLM | 17.06–19.2 GB/s | — | — |
| KV260（DATE'25） | 19.2 GB/s | 84.5% | 6.57 W 估算 |
| ZCU104 PL | 4 GB DDR4 | — | — |
| ZCU104 PS+PL | 双通道 | — | — |
| Alveo U250 | 4 通道 | — | — |
| 主机 CPU i9-13900HX | — | — | — |
| 主机 GPU RTX 4060 | — | — | — |
| ZCU102 A53 CPU | — | — | — |"""


def replace_mermaid(lines: list[str]) -> list[str]:
    out: list[str] = []
    i = 0
    block = 0
    while i < len(lines):
        if lines[i].strip().startswith("```mermaid"):
            while i < len(lines) and lines[i].strip() != "```":
                i += 1
            i += 1  # closing fence
            out.append(MERMAID_TABLES[block])
            block += 1
            continue
        out.append(lines[i])
        i += 1
    if block != len(MERMAID_TABLES):
        raise SystemExit(
            f"expected {len(MERMAID_TABLES)} mermaid blocks, found {block}"
        )
    return out


def split_compare_table(lines: list[str]) -> list[str]:
    out: list[str] = []
    i = 0
    replaced = 0
    while i < len(lines):
        if lines[i].strip() == COMPARE_HEADER:
            while i < len(lines) and lines[i].strip().startswith("|"):
                i += 1
            out.append(COMPARE_TABLE)
            replaced += 1
            continue
        out.append(lines[i])
        i += 1
    if replaced != 1:
        raise SystemExit(f"expected one comparison table, replaced {replaced}")
    return out


def language_tags(lines: list[str]) -> list[str]:
    out: list[str] = []
    in_fence = False
    for line in lines:
        stripped = line.strip()
        if stripped.startswith("```"):
            if not in_fence:
                in_fence = True
                if stripped == "```":
                    out.append("```text")
                    continue
            else:
                in_fence = False
        out.append(line)
    if in_fence:
        raise SystemExit("unbalanced code fence")
    return out


def main() -> None:
    lines = SRC.read_text(encoding="utf-8").splitlines()

    # Drop the H1: Feishu uses file_name as the document title.
    if lines and lines[0].startswith("# "):
        lines = lines[1:]
        if lines and lines[0].strip() == "":
            lines = lines[1:]

    lines = replace_mermaid(lines)
    lines = split_compare_table(lines)
    lines = language_tags(lines)

    # Note right after the version blockquote (the last leading '>' line).
    insert_at = 0
    for idx, line in enumerate(lines[:20]):
        if line.startswith(">"):
            insert_at = idx + 1
    note = (
        "> 飞书展示稿：由 `docs/report/REPORT.md` 生成；飞书不渲染 Mermaid，"
        "原 3 张流程图已改为表格，7 列对比表已拆成两张窄表。"
    )
    lines.insert(insert_at, note)

    text = "\n".join(lines).rstrip() + "\n"
    DST.write_text(text, encoding="utf-8")

    # ---- validation -----------------------------------------------------
    problems: list[str] = []
    if "```mermaid" in text:
        problems.append("mermaid left")
    if re.search(r"<br\s*/?>", text, re.I):
        problems.append("html br left")
    if re.search(r"\]\([^)]+\)", text):
        problems.append("markdown link left")
    if text.count("```") % 2:
        problems.append("odd fence count")
    in_fence = False
    bare_open = 0
    for line in text.splitlines():
        s = line.strip()
        if s.startswith("```"):
            if not in_fence:
                in_fence = True
                if s == "```":
                    bare_open += 1
            else:
                in_fence = False
    if bare_open:
        problems.append(f"bare opening fences={bare_open}")
    if "| 平台 | 模型/量化 | Decode tok/s | 带宽 | 利用率 | 功耗 | 来源 |" in text:
        problems.append("wide comparison table left")

    table_bad = 0
    block: list[str] = []
    start = 0
    for i, line in enumerate(text.splitlines(), 1):
        if line.strip().startswith("|"):
            if not block:
                start = i
            block.append(line)
        else:
            if len(block) >= 2 and len({b.count("|") for b in block}) > 1:
                table_bad += 1
                problems.append(f"table at {start} has mixed pipe counts")
            block = []
    if block and len(block) >= 2 and len({b.count("|") for b in block}) > 1:
        table_bad += 1
        problems.append(f"table at {start} has mixed pipe counts")

    print(f"FEISHU_SRC {SRC} lines={len(SRC.read_text(encoding='utf-8').splitlines())}")
    print(f"FEISHU_OUT {DST} lines={len(text.splitlines())} chars={len(text)}")
    print(f"FEISHU_TABLES bad={table_bad}")
    print(f"FEISHU_PROBLEMS {problems if problems else 'none'}")
    if problems:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
