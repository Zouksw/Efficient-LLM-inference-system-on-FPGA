# Lembda 精读笔记（仅摘要级）

> ⚠️ **全文付费墙（Springer LNCS vol 16062, pp. 426–431），本笔记只基于出版社摘要页、公开的论文集卷首与公开元数据，未经全文核对。**
> 标「Abstract」的是出版社页面上摘要的原话；标「卷首」的是论文集 Front Matter（Preface / Contents）里的原话；🟡 开头的是本笔记的换算或推断，附算式。写「全文未能读到」的项，是因为拿不到全文，**不等于论文没写**。有机构订阅后请按第 8 节的清单补读。本文件没有把其他论文的技术内容写进来，只有两处带出处标注的交叉引用：第 6 节带宽假设里的 KV260 带宽，以及第 8 节对补充笔记的指向。

## 1 书目信息

| 项 | 内容 |
|---|---|
| 题目 | Lembda: Optimizing LLM Inference on Embedded Platforms via CPU/FPGA Co-processing。出版社页面的正式拼写是 **Lembda**，斜杠写作 CPU/FPGA；任务下发的「embda … CPU-FPGA」是同一篇 |
| 作者 | Jinwei Zhou、Chenhao Xue、Xiping Dong、Yi Ren、Jiaxing Zhang、Guangyu Sun（通讯）、Xinnan Lin（通讯） |
| 单位 | 安徽工程大学（Anhui Polytechnic University）：School of Integrated Circuits，The Anhui Engineering Research Center of Vehicle Display Integrated Systems，Joint Discipline Key Laboratory of Touch Display Materials and Devices；北京大学 School of Integrated Circuits；北京大学 School of Software and Microelectronics |
| 出处 | APPT 2025（16th International Symposium on Advanced Parallel Processing Technologies，Athens, Greece，July 13–16, 2025）。Proceedings 载 Lecture Notes in Computer Science vol 16062，Springer Singapore；2025-11-04 上线，版权行标 © 2026。DOI 10.1007/978-981-95-1021-4_35 |
| 论文类型 | **poster 轨**。本篇排在论文集的「APPT Posters」分节（该分节共 9 篇，pp. 379–437），pp. 426–431 共 6 页，参考文献 12 条；不是 regular paper，也不是 short paper（卷首 Contents p. xvi–xvii；dblp 目录 APPT 2025 的「APPT Posters」分节） |
| 评审背景 | 会议共收到 74 篇投稿；双盲评审，每篇至少 3 位 PC 成员在 HotCRP 上评审；最终录用 17 篇 regular paper（原文括注 23% acceptance rate）、10 篇 short paper、9 篇 poster；poster 在主会前的 poster session 展出；所有录用稿都要求按评审意见提交修订版（卷首 Preface p. v）。这是全会统计，不是本篇的评审记录 |
| 链接 | 章节页 https://link.springer.com/chapter/10.1007/978-981-95-1021-4_35 ；公开卷首 PDF https://link.springer.com/content/pdf/bfm%3A978-981-95-1021-4%2F1.pdf ；dblp 目录 https://dblp.org/db/conf/appt/appt2025.html 。没有 arXiv 版（arXiv API `ti:Lembda` 检索 0 条） |
| 代码 | 未见开源。摘要页与公开元数据都没有仓库链接；正文里有没有给出，全文未能读到 |
| 资助 | Key Laboratory Founding of Anhui Province (No. 202205p12030001)；Start-Up Funding of Anhui Polytechnic University (Grant No. 2023YQQ003)（出版社页 Acknowledgements） |

## 2 目标平台与资源

| 项 | 内容 | 出处 |
|---|---|---|
| 板卡 | AMD Kria KV260 | Abstract |
| 芯片型号 | 全文未能读到 | — |
| DDR 容量与带宽 | 全文未能读到 | — |
| PL 时钟频率 | 全文未能读到 | — |
| LUT / FF / BRAM / URAM / DSP 用量 | 全文未能读到 | — |
| 功耗 | 全文未能读到 | — |

出版社页公开的参考文献里，[5] 是 Kria KV260 Vision AI Starter Kit 数据手册 DS986，说明硬件规格应写在正文；正文全文未能读到。

## 3 模型与压缩

| 项 | 内容 | 出处 |
|---|---|---|
| 模型 | Qwen2.5-0.5B-Instruct。精确参数量全文未能读到（只有型号名里的 0.5B） | Abstract |
| 权重位宽 | W4A8，用于 PL 侧。摘要原话只有「we employ W4A8 quantization」，没有展开；🟡「权重 4-bit、激活 8-bit」是通行释义，不是摘要原话 | Abstract |
| 分组大小、对称 / 非对称、零点、校准集 | 全文未能读到 | — |
| 剪枝 / 低秩 | 摘要提到 PS 侧「exploiting model sparsity in attention layers」；指的是什么稀疏、是否涉及权重剪枝或低秩分解，全文未能读到 | Abstract |
| 压缩后权重总字节 | 全文未能读到 | — |

- 公开参考文献里有量化方法综述 [7]、AWQ [8] 和 LLMC [9]。🟡 正文可能用了其中一种量化工具，但这只是从参考文献猜的，不能当结论。
- 🟡 公开参考文献里还有 FlashAttention [10]、StreamingLLM（attention sinks）[11] 和 Schraudolph 1999 的指数函数快速近似 [12]，正好对应摘要里 PS 侧的两项技术：「approximate nonlinear functions via lightweight polynomial fitting」很可能是 exp 一类函数的多项式近似；「model sparsity in attention layers」更可能是注意力 / KV 侧的稀疏，而不是权重剪枝或低秩分解。这是从参考文献推断的，不是原文结论。
- 12 条参考文献里没有任何 FPGA LLM 加速器前作，也没有 Vitis / Vitis AI / Vivado / HLS 工具链条目，硬件相关只有 [5] KV260 数据手册。所以「the baseline method」是什么，从公开信息仍无法判断。

## 4 内存层级与卸载

摘要没有给出任何内存布局信息。权重、嵌入表、lm_head、KV cache、激活、缓冲各放在片上 / PS DDR / PL DDR / Flash 的哪里、各占多少字节、每生成一个 token 搬多少字节：全部全文未能读到。

## 5 数据通路与 PS/PL 分工

| 项 | 摘要支持的说法 | 出处 |
|---|---|---|
| 为什么要协同 | 并非所有算子都能卸载到 PL，剩下的必须在 PS 上执行，可能形成性能瓶颈并降低推理效率（原文是 potential performance bottlenecks） | Abstract |
| PL 侧做什么 | W4A8 量化；实现 high-throughput GEMM/GEMV kernels | Abstract |
| PS 侧做什么 | 优化 high-precision operations：利用注意力层的模型稀疏；用 lightweight polynomial fitting 近似非线性函数 | Abstract |
| 两者怎么配合 | 精心编排 PL/PS 操作，利用 operation-level parallelism | Abstract |
| 注意力、softmax、RoPE、LayerNorm、采样各由谁做 | 全文未能读到 | — |
| 权重怎么打包、怎么流入；DSP 链或 PE 阵列结构；AXI 端口数与位宽 | 全文未能读到 | — |

🟡 按摘要的措辞推断：GEMM/GEMV 在 PL，注意力层的（部分）高精度运算和非线性函数在 PS。依据是摘要把「exploiting model sparsity in attention layers」和「approximate nonlinear functions」都归在「On the PS side」之下；具体到算子级别，全文未能读到。

## 6 性能实测

| 指标 | 数值 | 测试条件 | 出处 |
|---|---|---|---|
| prefill 吞吐 | 187.9195 tok/s | Qwen2.5-0.5B-Instruct，AMD Kria KV260；序列长度、batch 等全文未能读到 | Abstract |
| decode 吞吐 | 9.7857 tok/s | 同上 | Abstract |
| 相对基线加速 | 65.9× / 3.8× | 对比对象摘要只写「the baseline method」，是什么全文未能读到；🟡 两个倍数按语序对应 prefill / decode | Abstract |
| 精度 | 「negligible accuracy loss」，没有数值 | 评测集与指标全文未能读到 | Abstract |
| 实测带宽、带宽利用率 | 全文未能读到 | — | — |
| 功耗、能效 | 全文未能读到 | — | — |

- 🟡 187.9195 ÷ 9.7857 ≈ 19.2：prefill 吞吐约为 decode 的 19 倍。
- 🟡 反推基线吞吐（依赖上面「65.9× 对应 prefill、3.8× 对应 decode」的语序假设）：187.9195 ÷ 65.9 ≈ 2.85 tok/s，9.7857 ÷ 3.8 ≈ 2.58 tok/s。基线的 prefill 与 decode 几乎一样慢；65.9× 是相对这样一个基线得到的，不是相对已有的 FPGA 加速器。
- 🟡 带宽视角的工作假设（依赖「每 token 把全部权重读一遍」）：W4 下权重约 0.25 GB，decode 9.7857 tok/s 相当于权重流量 0.25 × 9.7857 ≈ 2.45 GB/s，每 token 约 1000 ÷ 9.7857 ≈ 102 ms。KV260 的 DDR 峰值带宽不是本篇给出的数字，这里取 19.2 GB/s（出处见同目录 `supp-date25-llama2-7b-kv260.md` 第 2 节）；若按它折算，只用到 2.45 ÷ 19.2 ≈ 13%。若该假设成立，Lembda 的 decode 离权重带宽上限很远，限制因素更可能在带宽之外（PS 侧算子、PL/PS 编排或 GEMV 核自身的带宽）。摘要没有说明瓶颈在哪，这一点待全文验证。
- 证据权重：以上数字出自一篇 6 页的 poster 轨论文（见第 1 节），引用时应按这一证据权重对待。

## 7 可迁移技术清单

这五条的做法都只有摘要里的一句话；摘要只给整体数字，分项数字全文未能读到。「可行性与前提」一列是本笔记的判断，不是论文内容。

| # | 做法 | 论文里的收益 | 出处 | 搬到 ZCU102 + Qwen3-8B 的可行性与前提 |
|---|---|---|---|---|
| 1 | PL 做算子卸载，放不下的算子留给 PS，两者并行 | 整体 65.9× / 3.8×（相对的基线量级见第 6 节）；分项数字全文未能读到 | Abstract | 分工框架可借鉴。🟡 Qwen3-8B 按 W4 算每 token 要读约 8B × 0.5 B ≈ 4 GB 权重，瓶颈在 DDR 带宽；PS 分担算子只有在能与 PL 读权重重叠时才有收益，若串行插在关键路径上反而变慢。论文是否重叠、重叠多少，全文未能读到 |
| 2 | PL 侧 W4A8 + high-throughput GEMM/GEMV | 分项数字全文未能读到 | Abstract | 可考虑。分组、校准、GEMM/GEMV 的并行度全文未能读到，无法照搬 |
| 3 | PS 侧利用注意力层的模型稀疏 | 分项数字全文未能读到 | Abstract | 需先弄清是哪种稀疏（全文未能读到；公开参考文献的线索见第 3 节）。🟡 注意力计算量随上下文增长，短上下文下 decode 的瓶颈是权重读取，这一招对 decode 吞吐帮助有限 |
| 4 | PS 侧非线性函数用轻量多项式拟合近似 | 分项数字全文未能读到；整体「negligible accuracy loss」 | Abstract | 可作为 ZCU102 上 CPU 侧算子的加速手段。前提是拟合哪些函数、误差多大，全文未能读到（公开参考文献的线索见第 3 节） |
| 5 | 编排 PL/PS 操作，利用 operation-level parallelism | 分项数字全文未能读到 | Abstract | 需要双缓冲或流水调度，让 PS 的算子与 PL 的 GEMM 重叠；机制全文未能读到 |

适用范围的提醒：🟡 本论文的模型是 0.5B 级（W4A8 下权重量级 0.5B × 0.5 B ≈ 0.25 GB），不是「8B 模型塞满 4GB DDR」这类问题；对 Qwen3-8B 的内存账没有可以直接用的数据。另外，本篇是 6 页的 poster 轨论文（见第 1 节），上表的收益数字应按这一证据权重对待；🟡 6 页的篇幅也意味着第 2、4、5、6 节所期待的内存布局、AXI 口、资源、功耗细节很可能本来就少，这是按篇幅的推断，需全文确认。

## 8 存疑与未说明

**拿全文试过的途径（初稿 2026-11-24；标「复测」的是独立核对之后我同日重跑的结果）：**

1. Springer 章节页：只开放摘要、12 条参考文献、作者单位、致谢；正文与 PDF 需订阅（页面显示「Buy Chapter」「Log in via an institution」；页面元数据里 `"access":"No"`、`"Has Preview":"N"`）。
2. 章节 PDF 直链 `https://link.springer.com/content/pdf/10.1007/978-981-95-1021-4_35.pdf`：经代理用 curl 下载（复测时带了 cookie），HTTP 200，但返回的是章节落地页的 HTML，不是 PDF。
3. 预览端点（复测）：同一 PDF 地址加 `?pdf=chapter%20toc` 仍返回落地页 HTML；`https://link.springer.com/content/pdf/10.1007/978-981-95-1021-4_35.pdf/preview.pdf` 返回 HTTP 404。
4. arXiv API（`https://export.arxiv.org/api/query`）：`ti:Lembda`、题目短语、「embda AND language model」、「CPU/FPGA Co-processing」查询结果都是 0 条，没有预印本（`ti:Lembda` 复测仍为 0）。按作者名（Lin Xinnan、Zhou Jinwei、Xue Chenhao）的查询在复测时先遇到 TLS 握手失败、再遇到 HTTP 429，没有拿到结果。（第一次用 http:// 发请求只得到 301，改用 https:// 才有效。）
5. 论文集卷首 PDF：**公开可下载**（复测）。`https://link.springer.com/content/pdf/bfm%3A978-981-95-1021-4%2F1.pdf` 经代理 curl 得到 HTTP 200、application/pdf、241,946 字节、16 页，含标题页、Preface（p. v–vi）、Contents（p. xvi–xvii）；第 1 节的论文类型与评审背景就出自这里。冒号写法 `https://link.springer.com/content/pdf/bfm:978-981-95-1021-4:1.pdf` 返回 HTTP 404。初稿时我试的是整本书的 PDF 直链 `https://link.springer.com/content/pdf/10.1007/978-981-95-1021-4.pdf`，它返回丛书面 HTML，当时误记成「卷首 PDF 不可得」。
6. Springer 丛书面：可读，用于核对会议名称、地点和日期。
7. Semantic Scholar API：`openAccessPdf.status` 为 `CLOSED`（复测一致）。
8. OpenAlex API：`oa_status` 为 `closed`，`any_repository_has_fulltext` 为 `false`（复测一致）。
9. ACM Digital Library 镜像：HTTP 403（Cloudflare 挑战页），没有尝试绕过（复测一致）。
10. dblp：用 curl 取单条记录的 XML（`https://dblp.org/rec/conf/appt/ZhouXDRZSL25.xml`）得到反爬挑战页（复测 HTTP 202）；改用 webReader 读目录页 `https://dblp.org/db/conf/appt/appt2025.html` 可以读通，并确认本篇在「APPT Posters」分节。dblp 只有题录。
11. Springer JATS API（`api.springer.com/xmldata/jats`）：章节页给出的 http:// 地址经代理返回 HTTP 502（代理侧报错，size=0）；改用 https:// 则 TLS 握手失败。没有拿到内容。
12. Unpaywall：要求用真实邮箱，没有继续。
13. 内置联网搜索（初稿）：只命中 Springer 与 ACM 的摘要级页面；当时针对作者自存版本的那次搜索没有被执行，复测改用第 15 条的直接核查。
14. 本地 MCP 搜索（zhipu-search，复测）：返回「web-search-pro API 429，code 1113 余额不足或无可用资源包」，错误文本没有给重置时间，充值前不可用。初稿时该工具处于断连状态。
15. 作者自存版本（复测）：通讯作者主页 `https://gsunpku.github.io/` 可读，Publications 栏只给出「Full List @ Google Scholar」的链接，站内没有论文列表，News 栏也没有提到本篇；它指向的 Google Scholar 主页与 Scholar 检索一样返回 HTTP 403，没法核对；GitHub 仓库名搜索「Lembda」共 24 条，全部是 AWS Lambda、lambda 表达式之类的无关仓库。已查、未发现，但只限这些渠道。
16. 其他没走通的（复测）：Google Scholar 返回 HTTP 403（automated queries）；Google Books API 返回 HTTP 429（当日配额用尽）；Semantic Scholar 论文网页返回 HTTP 202 空页。
17. 全程没有使用盗版镜像。

**补读时要重点看的：** 全部表格与图；量化用的是 AWQ 还是 LLMC，分组与校准细节；「模型稀疏」的具体含义，以及是否就是 FlashAttention / StreamingLLM 一类做法；多项式拟合的对象；资源用量与功耗；基线 method 是什么；内存布局与 AXI 口配置。

**与仓库线索的关系：** `docs/hummingbird-zcu102-llm-deployment.md:12` 说的「前作 DATE'25 LLaMA2-7B」不是本篇，而是 Li et al., DATE 2025（arXiv:2502.10659）；那一篇已另写精读笔记 `supp-date25-llama2-7b-kv260.md`，7B 模型塞进 4GB DDR 的内存账看那一份。
