# Lembda：CPU/FPGA 协同推理（仅摘要，阻塞）

- 论文：“Lembda: Optimizing LLM Inference on Embedded Platforms via CPU/FPGA
  Co-processing”，APPT 2025 poster track，Springer LNCS vol. 16062, pp. 426–431。
- DOI：10.1007/978-981-95-1021-4_35；6 页；无 arXiv、无代码、无全文。
- 作者：Jinwei Zhou, Chenhao Xue, Xiping Dong, Yi Ren, Jiaxing Zhang, Guangyu Sun,
  Xinnan Lin（安徽工程大学 / 北京大学）。
- 笔记：`docs/archive/qwen3-8b/papers/embda.md`（只有摘要）。

## 已知（摘要口径）

- 平台：AMD Kria KV260。
- 模型：Qwen2.5-0.5B-Instruct。
- PL：W4A8 的 GEMM/GEMV。
- PS：利用 attention 层的模型稀疏性、轻量多项式拟合非线性函数、PL/PS 操作级并行。
- 摘要数字：prefill 187.9195 tok/s，decode 9.7857 tok/s；相对某个“baseline method”
  为 65.9×/3.8×；“negligible accuracy loss”，但没有给指标。
- 关键词：hybrid acceleration、W4A8、post-training quantization、low-power。

## 为什么阻塞

Springer 正文、PDF 直链、预览页、arXiv、Semantic Scholar、OpenAlex、ACM、dblp、
JATS、Unpaywall、作者主页、Google Scholar、GitHub 均未取得全文；OpenAlex 和
Semantic Scholar 标记为 closed access。没有正文就无法核对：

- W4A8 的 group size、scale/zero 格式、校准方法；
- “attention-layer model sparsity”具体指什么稀疏性、比例多少；
- 多项式拟合的目标函数、阶数、误差界；
- PL 的 PE/AXI/缓冲架构、资源、功耗；
- baseline 是什么，65.9×/3.8× 的分母；
- 精度评测集和“negligible”的数值。

## 结论

**不做论文级复现声明。** 只有在拿到全文后才能开始；即使拿到，按摘要描述也至少
是“W4A8 GEMV + PS 稀疏 attention + 多项式近似”的多组件工程。当前只保留这份
阻塞记录，避免后续会话把摘要数字当成已验证结果。
