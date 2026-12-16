# LaTeX 排版版（REPORT.tex / REPORT.pdf）

本目录是 `docs/report/REPORT.md`（v1.1，学术论文体例）的 XeLaTeX 排版版本。

## 文件

| 文件 | 说明 |
|---|---|
| `REPORT.tex` | LaTeX 源码（`ctexart`，A4，11pt；中文字体 Fandol，西文 TeX Gyre Termes，代码 Latin Modern Mono） |
| `README.md` | 本说明 |
| `build/` | 本地编译中间产物（`.gitignore` 已忽略） |
| `REPORT.pdf` | 编译得到的 PDF（55 页，本地生成；仓库 `.gitignore` 忽略 `*.pdf`） |

## 编译

环境：TeX Live 2026（需 `xelatex`、`latexmk` 及 `ctex`、`xeCJK`、`fontspec`、`unicode-math`、`tikz`、`tabularray`、`fvextra`、`tcolorbox`、`pdflscape`、`hyperref` 等宏包）。

在 `F:\FPGA` 下执行：

```powershell
Set-Location docs\report\latex
latexmk -xelatex -interaction=nonstopmode -halt-on-error -outdir=build REPORT.tex
```

生成 `docs/report/latex/build/REPORT.pdf`；可复制为 `docs/report/latex/REPORT.pdf` 供直接阅读。

## 排版说明

- 结构与 `REPORT.md` 一致：中英文摘要、12 节正文、参考文献、附录 A–D；共 40 张表、2 幅图、12 个编号公式。
- 原 Markdown 的 2 张 Mermaid 图改写为 TikZ 图：图 1（ZCU102 EdgeLLM 系统总体架构）与图 2（`DataPath_xN` 单核数据流）。
- 40 张表使用 `tabularray` 的 `longtblr` 全框线表格：外框与表头分隔线为深蓝粗线、内部横竖网格线为浅灰细线，表头浅蓝底纹加粗；文本列左对齐，数值/测量列居中且表头与内容同列对齐；表题居中置于表格上方，跨页自动重复表头（不再生成英文 Continued 标题）。表 28a、表 28c 为横向页（`pdflscape`，手工页眉页脚方向正常），其余为纵向页。
- 表格内数字与单位（如 `B`、`MHz`、`ms/token`）、中文量词与英文单位、证据标记（`[实测]` 等）使用不可断行连接；32 位 MD5 按列宽保持完整单行或在列宽不足时按等长块断行，避免哈希被 10 字符硬切。
- 原方程代码块（式 (1)–(12)）改为 LaTeX 数学公式并用 `\tag{}` 保留编号；日志/代码块用 `fvextra` 等宽排版并自动折行。
- 证据标记 `⬜` 在 PDF 中显示为方框 `□`；`[实测]`、`[文档]`、`[论文]`、`[估算]` 原样保留（共 16 处 `□`）。
- 编译日志无 Overfull hbox、无 Missing character、无 LaTeX Font Warning（仅有 xeCJK 对显式重设 Fandol 字族的提示性 Warning）；PDF 文本包含全部 81 个标题、40 个表题、2 个图题、12 个公式编号与 7 条参考文献。
