#!/usr/bin/env python3
"""Generate the Feishu-friendly copy of REPORT.md.

Feishu docx does not render Mermaid, so the two diagram blocks (system
architecture, DataPath dataflow) are rewritten as tables.  Bare
code fences get an explicit `text` language so Feishu creates a code block
instead of a quote.  Everything else is copied verbatim from the paper-style
source.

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
    # 图 1：总体架构
    """| 路径 | 组件 | 说明 |
|---|---|---|
| SD 卡 J100 → PS | `BOOT.bin`、`llama0/1.bin`、`tkz.bin` | FAT32 单分区；PS 用 FATFS 读入 |
| PS 内部 | `zcu102_sdk.c`：FATFS / tokenizer / 控制循环 | 4×A53 裸机，无 Linux |
| PS ↔ PL | `M_AXI_HPM0_FPD` → `smartconnect_ctrl` → `DataPath_xN/S00_AXIL` | AXI-Lite，基址 `0x100_0000_0000` |
| PL ↔ PS DDR | `DataPath_xN` 4×128-bit HP → `smartconnect_hp0..3` | 权重 / KV / 激活走 HP0..3 |
| PS ↔ 主机 | J83 UART0，115200 8N1 | 打印 token / 状态 |
| PS DDR4 | 4 GiB：低 2 GiB + 高 2 GiB | 模型 / KV / 激活 |""",
    # 图 2：DataPath 数据流
    """| 阶段 | 模块 | 作用 |
|---|---|---|
| 命令 | `GenMemCmdLenAlign` | 生成层 / 权重 / KV 的读命令 |
| 搬运 | `SplitAxiDatamover`（4×`AxiDatamover128b40`） | 从 4×HP 读权重 / 激活 |
| 分发/解包 | `AxiBusDistributor` + `BusInSubModNew` | tag 分发 / 解包 / 反量化 |
| 矩阵乘 | `MulAddSGNew` + `Fp32AccEngine` | 128-lane FP16 DOT/AXPY + FP32 累加 |
| 注意力 | `AttnSubMod` | RoPE / QK / Softmax / KV8 |
| 归一化/MLP | `NormSubModNew`（`RMSNormFp32`）/ MLP / 残差 | 层内后处理 |
| 采样 | `LmHead` + `GreedySampler` | argmax → token → AXI-Lite → PS |""",
]


def replace_mermaid(lines: list[str]) -> list[str]:
    out: list[str] = []
    i = 0
    block = 0
    while i < len(lines):
        if lines[i].strip().startswith("```mermaid"):
            while i < len(lines) and lines[i].strip() != "```":
                i += 1
            i += 1  # closing fence
            if block >= len(MERMAID_TABLES):
                raise SystemExit(f"unexpected extra mermaid block #{block + 1}")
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
    lines = language_tags(lines)

    # Note right after the version blockquote (the last leading '>' line).
    insert_at = 0
    for idx, line in enumerate(lines[:25]):
        if line.startswith(">"):
            insert_at = idx + 1
    note = (
        "> 飞书展示稿：由 `docs/report/REPORT.md` 生成；飞书不渲染 Mermaid，"
        "原 2 张图（系统架构、DataPath 数据流）已改写为对应表格。"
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

    table_bad = 0
    block: list[str] = []
    start = 0
    for i, line in enumerate(text.splitlines(), 1):
        if line.strip().startswith("|"):
            if not block:
                start = i
            block.append(line)
        else:
            if len(block) >= 2:
                norm = [b.replace("\\|", "") for b in block]
                if len({b.count("|") for b in norm}) > 1:
                    table_bad += 1
                    problems.append(f"table at {start} has mixed pipe counts")
            block = []
    if block and len(block) >= 2:
        norm = [b.replace("\\|", "") for b in block]
        if len({b.count("|") for b in norm}) > 1:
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
