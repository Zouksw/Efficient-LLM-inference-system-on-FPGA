# ReAct 端侧复现与拓展实验方案（ZCU102，2026）

> 日期：2026-10-24（v1.0）。论文：Yao et al., *ReAct: Synergizing Reasoning and Acting in Language Models*, ICLR 2023（arXiv:2210.03629v3）。撰写依据：论文 HTML 全文（WebFetch 实读）＋官方仓库 `ysymyth/ReAct`（master 实拉：hotpotqa.ipynb / FEVER.ipynb / wikienv.py / wrappers.py / prompts/*.json / data/paper_dev.jsonl，2026-10-24 经 api.github.com 逐文件核实）＋本仓库现行文档（`docs/archive/zcu102-edge-inference-test-plan-2026.md` 下称「基线方案」；`chipdoctor/models/MANIFEST.md`；`docs/archive/zcu102-board-bringup-guide.md` 下称「bringup 手册」）。
> **与既有实验的关系**：本方案是基线方案（WP0「能不能推理」）之上的**新工作流**——在板上跑 **agent 型 LLM 工作负载**（ReAct：多轮 Thought/Action/Observation 循环），回答三个新问题：① ≤4B 端侧模型能否执行 ReAct 协议（格式遵循/检索决策）；② ReAct 相对 Standard/CoT 的效应方向在小模型上是否复现；③ agent 工作负载对端侧系统（prefill/KV/时延）意味着什么。硬件、镜像、模型、llama.cpp 静态四件、G1–G4 判据体系与计时纪律（基线方案 §4.2）全部复用，本文不重复定义，只引用。

---

## 0. 一页摘要

| 项 | 结论 |
|---|---|
| 复现什么 | HotpotQA 与 FEVER 两个知识密集任务的 ReAct prompting 实验（论文四任务中唯一可在板上环境复现的两个；ALFWorld/WebShop 排除，理由见 §6.4） |
| 复现到什么程度 | 三层：L0 协议复现（prompt/解码/步数/评测逐条对齐官方仓库）→ L1 环境复现（官方在线 Wikipedia 环境＋录制回放）→ L2 结论复现（ReAct vs CoT 的相对效应）。**不做**与 PaLM-540B 绝对分数对齐（骨干换成 ≤4B 量化模型，绝对分必然大幅下降，这是研究变量而非复现失败） |
| 拓展模型 | 已入库 8 个 Qwen 家族 GGUF 全部纳入矩阵：规模阶梯 0.5→4B 共 6 档（0.5 与 0.6、1.5 与 1.7 为不同代际的近邻规模）、Qwen2.5↔Qwen3 家族/代际轴、Q4_K_M↔Q8_0 量化轴（§5） |
| 拓展数据集 | A 复现层 HotpotQA/FEVER（官方 seed233×500，板上取前 100）→ B 英文扩展 2WikiMultihopQA、MuSiQue-Ans、Bamboogle → C 中文扩展 CMRC 2018（可选 DuReader-yesno）（§6） |
| 执行形态 | T2 主力＝板上 llama-server（LLM 在板）＋主机 agent 循环与检索环境；T1 验证＝全栈板上（离线 distractor 池环境）；T3 对照＝主机 llama.cpp 全量 500 题（§3） |
| 板上预算 | 先跑 5 题 pilot 实测外推再冻结规模；预算表（§9）按 0.6B≈6h/100题、1.7B≈11h、4B≈20h（ReAct×HotpotQA，全为估算，pilot 校准） |
| 判定门 | RG1 协议对齐（逐条核对表）／RG2 端侧可执行（格式合法率门槛）／RG3 结论方向（配对 McNemar）／RG4 系统表征（token 账＋时延分解）（§2.2） |
| 代码落点 | 新建 `react/` 目录（env/agent/eval/data/results 分层），结果回填 `bench/RESULTS-REACT.md`（§12） |

---

## 1. 论文与官方实现的复现锚点（事实清单，全部一手核实）

> 本章是全文的「事实地基」：后面每一处协议设计都回指到这里的具体条目。标注：〔论文〕= arXiv HTML v3 实读；〔仓库〕= GitHub master 实拉文件；两处口径冲突时以仓库代码为准并在 §1.3 列出。

### 1.1 论文口径（〔论文〕Table 1，PaLM-540B，HotpotQA EM / FEVER acc）

| 方法 | HotpotQA EM | FEVER acc |
|---|---|---|
| Standard | 28.7 | 57.1 |
| CoT | 29.4 | 56.3 |
| CoT-SC（k=21，T=0.7） | 33.4 | 60.4 |
| Act | 25.7 | 58.9 |
| ReAct | 27.4 | 60.9 |
| ReAct→CoT-SC | **35.1** | 62.0 |
| CoT-SC→ReAct | 34.2 | **64.6** |
| 监督 SoTA（对照锚） | 67.5 | 89.5 |

其余论文锚点：ALFWorld 134 个 unseen 游戏，ReAct 71% / Act 45% / BUTLER 37% / ReAct-IM 53%；WebShop 500 条测试指令，ReAct 66.6 分 / 40.0% SR vs 人类 82.1/59.6；GPT-3（text-davinci-002，附录 A.1）HotpotQA 30.8 EM、ALFWorld 78.4；微调实验（ReAct-IM）用 PaLM-8B/62B＋3,000 条自举轨迹；HotpotQA 超 7 步回退 CoT-SC（>7 步才答对的轨迹仅 0.84%）；few-shot 数：HotpotQA 6、FEVER 3、ALFWorld 2、WebShop 1；主结果贪心解码，CoT-SC 采样 21 条 T=0.7；混合法只需 3–5 条采样。仓库 README 另报其自跑数：PaLM HotpotQA 29.4 / FEVER 62.2；GPT-3 HotpotQA 30.4 / FEVER 54 / ALFWorld 78.4 / WebShop 35.8——引用时注明「README 自跑」与「论文表」两个口径。

### 1.2 官方仓库协议（〔仓库〕，这是本方案的协议基准）

**评测集（精确可复现）**：
- HotpotQA：`hotpot_dev_v1_simplified.json` 共 **7,405** 题（notebook `idxs = list(range(7405))`）；`random.Random(233).shuffle(idxs)` 取**前 500**。
- FEVER：`data/paper_dev.jsonl` 共 **9,999** 条（wc -l 实测；FEVER 对称 dev）；同样 seed **233** 洗牌取前 500。
- → 我们的子集定义：**官方 500 的前 100**（同 seed 重放即得，保证任何人都可复现同一份题单）。

**LLM 调用（hotpotqa.ipynb / FEVER.ipynb 完全一致）**：`temperature=0, max_tokens=100, top_p=1`；主调用 `stop=["\nObservation {i}:"]`（生成 Thought i: … Action i: …），解析失败时补一次调用 `stop=["\n"]` 只生成动作（计 badcall）。

**Agent 循环**（两任务同构，〔仓库〕均为 `for i in range(1, 8)`＝最多 **7 步**）：
1. prompt = 指令 + few-shot 示例 + `Question/Claim: …` + `\n`；
2. 每步生成 `Thought {i}:` 前缀引导，`split(f"\nAction {i}: ")` 切出思考与动作；
3. 动作首字母小写化后交环境；观察中 `\n` 剥除后拼回 prompt（`Observation {i}: …`）；
4. 7 步未 finish → 强制 `finish[]`（空答案，记 0 分）。

**指令原文**（hotpotqa.ipynb 逐字）：`Solve a question answering task with interleaving Thought, Action, Observation steps. … (1) Search[entity] … (2) Lookup[keyword] … (3) Finish[answer] … Here are some examples.`；FEVER 版语义相同（判定 SUPPORTS/REFUTES/NOT ENOUGH INFO）。

**环境（wikienv.py，关键事实）**：官方实现是**实时请求 en.wikipedia.org**（requests＋BeautifulSoup）：`search[entity]` 命中词条→返回**该页前 5 句**；未命中→返回 top-5 相似词条列表；命中消歧义页（"may refer to:"）→自动以 `[entity]` 加括号重搜；`lookup[keyword]`＝当前页内**下一句**含关键词的句子（`(Result k / n)` 前缀，取尽则 `No more results.`）；`think[...]`→`Nice thought.`；非法动作→`Invalid action: …`。〔论文〕仅称 "a simple Wikipedia API"，未给 dump 版本——**复现环境必须显式声明自己的口径与偏差**（§4）。

**评测实现（wrappers.py）**：EM 用 HotpotQA 官方 `normalize_answer`（小写/去冠词/去标点/空白归一）后全等；F1 同时计算但论文主表报 EM；FEVER 为标签归一后全等（即 acc）。

**官方 prompt 长度（json 实测字符数，token 按 ≈4 字符粗估）**：
| 任务 | Standard | CoT | Act | ReAct |
|---|---|---|---|---|
| HotpotQA（6-shot） | webqa_simple6 738 字符 ≈185 tok | cotqa_simple6 1,945 ≈490 | webact_simple6 3,435 ≈860 | webthink_simple6 5,893 ≈**1,470** |
| FEVER（3-shot） | webqa_simple3 363 ≈90 | cotqa_simple3 725 ≈180 | webact_simple3 2,317 ≈580 | webthink_simple3 3,277 ≈**820** |

四个基线方法的官方 prompt **两任务全齐**（prompts_naive.json 实含 8 键、fever.json 4 键）——协议可 100% 原样复用，无需自撰 prompt。

### 1.3 论文↔仓库出入备忘（引用时防止混口径）

1. 步数上限：论文叙述 FEVER 用 5 步回退；仓库 FEVER.ipynb 代码同为 `range(1,8)`＝7 步。**本方案从仓库，统一 7 步**，论文叙述作为脚注。
2. HotpotQA EM：论文 ReAct 27.4 vs README「PaLM (paper)」29.4——README 为仓库作者自跑复测，两数并列引用、注明出处。
3. 论文 Table 1 评测题数未直书；「500 随机」出自仓库 README＋notebook 代码（seed 233）。
4. 官方 notebook 的 LLM 是 text-davinci-002（GPT-3 附录口径），PaLM 结果来自作者内部设置不可得——**我们能复现的「官方协议」以 notebook 代码为准**，数字对照用论文表。

---

## 2. 复现层级定义与判定标准

### 2.1 三层复现（明确「复现成功」的含义）

| 层级 | 内容 | 可达成性 |
|---|---|---|
| **L0 协议复现** | prompt/解码参数/步数/解析容错/评测函数/题单与官方仓库逐条一致（附录 A 核对表） | ✅ 硬性要求，代码 review＋逐条勾选关闭 |
| **L1 环境复现** | 检索环境与官方同构（E0 在线模式＝官方 wikienv.py 原样＋响应录制） | ✅ 主力（联网窗口内跑通即达标；漂移用录制回放控制） |
| **L2 结论复现** | 论文两条核心相对结论在 ≤4B 端侧模型上是否成立：① FEVER 类任务 ReAct ≥ CoT（幻觉抑制）；② HotpotQA 类任务 ReAct 单独不敌 CoT-SC、混合更强 | 🔶 开放问题——**成立与否都是有效实验产出**（论文骨干为 540B，效应在小模型上可能消失或反转，这正是本实验的研究价值） |

**显式排除**：与 PaLM-540B 绝对 EM/acc 对齐不在目标内（骨干差 2 个数量级＋量化）。绝对分只与自己的 Standard/CoT 基线比、与论文只比**效应方向**。

### 2.2 判定门 RG1–RG4（对齐基线方案 G1–G4 风格）

- **RG1 协议对齐**：附录 A 逐条核对表全绿（含 4 方法×2 任务的 prompt 哈希与官方一致）。
- **RG2 端侧可执行**：主模型（Qwen3-4B-2507 与 0.6B 两端）在板上完成 ≥100 题完整 episode，无 OOM/崩溃（内存门沿用 G1：加载后 MemAvailable ≥512MB）；格式合法率（每步输出可解析出合法动作的比例）≥80% 判通过、50–79% 有条件通过（须归因）、<50% 不通过（小模型不会 ReAct 本身就是重要负结果，照实记录）。
- **RG3 结论方向**：同题配对（同一 100 题单内）比较 ReAct vs CoT / vs Act，报告差值＋95% Wilson CI＋McNemar 精确检验 p 值；方向与论文一致且 p<0.1 记「复现」，方向相反记「反转」（同样有价值），无显著差异记「未复现」。
- **RG4 系统表征**：每配置产出 token 账（prompt/gen/缓存命中）、E2E 时延分解（LLM 时间 vs 环境时间）、decode/prefill tok/s、VmHWM——这是 M2/M3 加速器立项的 agent 负载数据（ReAct 每题 token 量 ≈ 单轮生成的 20–60×，prefill 占比与 KV 复用是端侧加速的关键新变量）。

---

## 3. 系统架构与部署形态

### 3.1 三种形态（一套代码，端点可配）

| 形态 | LLM | agent 循环＋环境 | 用途 |
|---|---|---|---|
| **T2 主力** | 板上 llama-server（静态件，`--host 0.0.0.0`，端口默认 9931，master f5027fb 口径） | 主机（WSL Python） | 全部主实验：环境保真（E0/E1）＋板上推理；每次调用经以太网，单题 8–16 次调用，网络开销（~ms 级）相对 decode（~10²s 级）可忽略，但须记录 |
| **T1 端侧验证** | 板上 llama-server | 板上（PetaLinux python3；离线 E2 环境，零第三方依赖） | 证明「不接主机也能跑」的最小闭环：主模型×HotpotQA×2 方法×20 题；板上若无 python3 则该形态降级（RR6） |
| **T3 主机对照** | 主机 llama.cpp（源码已在 `chipdoctor/deploy/src/llama.cpp`，x86 原生编译） | 主机 | 全量 500 题×全模型×4 方法（功能性对照与规模阶梯）；板/主机同代码同模型，差异仅执行位置 |

### 3.2 llama-server 调用口径（对齐官方 llm() 语义）

- 端点 `/v1/chat/completions`（我们的 GGUF 全是 instruct 版，必须走 chat 模板；官方 davinci-002 为补全模式——模板差异属骨干差异，RG1 核对表中记录为「已知偏差」）。
- 参数逐条映射官方：`temperature=0`（贪心）、`max_tokens=100`、`stop=["\nObservation {i}:"]`（主调用）/`["\n"]`（badcall 补调）；`seed` 固定（贪心下仍显式固定，防版本行为差异）。
- **Qwen3 混合思考模型处理**：0.6B/1.7B 必须在用户消息尾部追加 `/no_think`（基线方案 §3.2 已验证口径），否则 `<think>` 输出会打碎 stop 序列解析；Qwen3-4B-**Instruct-2507** 为非思考版本，免处理（P2 上界探针选它的又一理由）。
- **前缀缓存是系统侧关键**：ReAct 每步调用共享长前缀（few-shot＋历史），llama-server 槽位 KV 缓存使增量 prefill ≈ 仅新增 token。token 记账用 server 返回的 `timings` 字段（prompt_n / predicted_n）实测，不用估算（§8.3）。

### 3.3 上下文预算表（GGUF 实际尺寸引自 MANIFEST；tok/s 引基线方案 §3.10 预期区间，全为估算、D1 校准）

| 模型（Q4_K_M） | 权重 | KV f16/tok | ReAct 峰值 ctx 需求* | ctx 配置 | ctx 预算 | 预期 decode |
|---|---|---|---|---|---|---|
| Qwen3-0.6B | 378MB | 112KiB | HotpotQA ≈2.7–3.4k tok | `-c 4096` | KV 448MB，峰值 ≈1.4GB ✅ | 5–10 tok/s |
| Qwen2.5-0.5B | 469MB | **12KiB** | 同上 | `-c 4096` | KV 仅 48MB ✅ | 4–9 |
| Qwen2.5-1.5B | 1,065MB | 28KiB | 同上 | `-c 4096` | ≈1.9GB ✅ | 2–4 |
| Qwen3-1.7B | 1,056MB | 112KiB | 同上 | `-c 4096` | ≈2.1GB ✅ | 2–4 |
| Qwen2.5-3B | 2,008MB | 36KiB | 同上 | `-c 4096` | ≈2.8GB ✅ | 1–2 |
| Qwen3-4B-2507 | 2,382MB | 144KiB | 同上 | `-c 3072`＋`-ctk q8_0`（备选 `-c 2048`） | ≈3.1–3.3GB 🔶 临界（沿用基线方案 R20 内存门） | 0.8–1.7 |

\* 需求推导：HotpotQA ReAct 前缀 1,470 tok＋指令 ~120＋问题 ~30＋每步（Thought+Action ~40＋Observation 30–300）×≤7 ≈ 2.7k 常态 / 3.4k 最坏。FEVER 前缀 820 tok，整体低 ~40%。Qwen3-4B-2507 主配 `-c 3072` 低于最坏 3.4k，最坏情形截断风险与处置见 RR3，截断率记入 RG1 偏差表。

---

## 4. 检索环境设计（三种模式，显式声明偏差）

| 模式 | 实现 | 与官方的关系 | 用途 |
|---|---|---|---|
| **E0 在线＋录制** | wikienv.py **原样**（requests→en.wikipedia.org），外加响应缓存层：`search`/`lookup` 结果按 `(动作串)` 落盘 JSON；首次跑实时抓取，之后命中缓存 | 与官方唯一差异＝加缓存（不改任何返回内容） | T2 主力首跑＝最大保真；同窗口内跑完同批题单控制漂移 |
| **E1 回放（冻结）** | 只读 E0 缓存；未命中条目按官方「未命中」语义回放相似列表 | 冻结快照＝确定性重放 | 消融/重跑/跨模型严格同环境对比（模型动作不同→缓存未命中时回退 E0 补抓并记录） |
| **E2 离线 distractor 池** | 每题语料池＝数据集自带段落（HotpotQA/2Wiki 10 段、MuSiQue 20 段、CMRC 若干段）；`search`＝池内标题精确匹配→前 5 句，未命中→池内 BM25（纯 Python 实现）top-5 相似标题；`lookup` 语义同官方 | **有偏差**：检索空间从全 wiki 缩到每题 ≤20 段——gold 必在池内，检索难度低于官方；绝对分会偏高，但四方法同池对比仍内部有效 | T1 全栈板上（零网络零依赖）；无网环境/复跑 |

**偏差登记表**（写结果时强制随附）：E2 检索更容易（gold 命中率↑）→ EM 上限↑；E0/E1 受 Wikipedia 内容漂移影响（与 2022 年论文时点已不同）→ 与论文绝对分不可直接对表；live 请求须限速（≤1 req/s，500 题×~7 次检索≈3,500 请求，礼貌抓取＋UA 标识）。

---

## 5. 模型拓展矩阵（8 个已入库 Qwen 家族 GGUF 全规划，零新增下载）

### 5.1 主干三人组（板上主实验，T2 形态，HotpotQA-100＋FEVER-100 × {Standard, CoT, ReAct}）

| 角色 | 模型 | 理由 |
|---|---|---|
| 能力上限 | Qwen3-4B-Instruct-2507 Q4_K_M | 4GB 预算内最强、非思考版免 /no_think、中文强（C 层需要）；内存临界本身是端侧研究点 |
| 中坚 | Qwen3-1.7B Q4_K_M（对照件 Qwen2.5-1.5B） | 推测解码教科书规模、速度/能力平衡点；与 1.5B 构成代际对 |
| 下限 | Qwen3-0.6B Q4_K_M | WP0 主模型、最快（pilot 校准件）；「小到什么程度 ReAct 协议失效」的边界探针 |

### 5.2 三条拓展轴（T3 主机全量 500 题跑，板上只抽关键点复核）

| 轴 | 配置 | 回答的问题 |
|---|---|---|
| **规模阶梯** | 0.5(Qwen2.5)→0.6(Qwen3)→1.5(Qwen2.5)→1.7(Qwen3)→3(Qwen2.5)→4B(Qwen3-2507) 共 6 档；0.5 与 0.6、1.5 与 1.7 为不同代际的近邻规模 | ReAct 格式遵循率与任务分的**规模涌现点**（预期：≤1B 协议执行崩坏、≥1.5B 部分可用——待验证） |
| **家族/代际** | 家族轴收敛为 Qwen 家族内代际对比：Qwen2.5 vs Qwen3，近邻规模配对 0.5↔0.6、1.5↔1.7；3B 档仅 Qwen2.5、4B 档仅 Qwen3-2507（无同档配对，仅作代际趋势参考） | 训练代际（推理增强数据）对 ReAct 的增益 |
| **量化** | Qwen3-0.6B Q4_K_M vs Q8_0（已入库；Q5_K_M 中间档可加，为库内唯一多档量化模型） | INT4 量化对**格式遵循/多步决策**的损伤是否超过对单轮 QA 的损伤（假设：更严重，因长程一致性更敏感） |

可选加档（P3，不占主线，仅 Qwen 家族）：Qwen3-0.6B-**Base**（需新下载，base vs instruct 的协议遵循差）。

---

## 6. 数据集拓展矩阵

### 6.1 A 层·复现（论文两任务，题单精确锁定）

| 数据集 | 官方题单 | 板上题单 | 指标 | 环境 |
|---|---|---|---|---|
| HotpotQA dev（distractor 段落随数据集提供） | 7,405 题 seed233 洗牌前 500 | **前 100**（官方 500 前缀） | EM（主，官方 normalize）/F1（记录） | E0/E1；T1 用 E2 |
| FEVER（paper_dev.jsonl＝仓库自带 9,999 条） | seed233 前 500 | **前 100** | acc（SUPPORTS/REFUTES/NOT ENOUGH INFO 归一全等） | 同上 |

### 6.2 B 层·英文扩展（多跳 QA 难度谱系，同 ReAct 协议平移）

| 数据集 | 规模（官方口径） | dev 取样 | 适配 | 指标 |
|---|---|---|---|---|
| 2WikiMultihopQA | train 167,454 / dev **12,576** / test 12,576（官方仓库与 Metatext 口径一致） | seed233×100 | distractor 10 段格式与 HotpotQA 同构，E2 环境直接复用；E0/E1 在线模式同协议 | EM/F1 |
| MuSiQue-Ans | train 19,938 / dev **2,417** / test 2,417（以官方 download_data.sh 实拉数为准，待核对） | seed233×100 | distractor 20 段；最难（2–4 跳），预期小模型接近 0 分——**难度上界探针**，重点看行为指标而非分数 | EM/F1 |
| Bamboogle | **125 题**（eval-only，quiz 题来源） | 全量 125 | 无自带语料→只跑 E0 在线模式（题目本为搜索引擎设计）；T3 主机跑 | EM |

### 6.3 C 层·中文扩展（Qwen 主场，端侧中文 demo 数据基础）

| 数据集 | 规模 | 取样 | 适配 | 指标 |
|---|---|---|---|---|
| CMRC 2018（维基百科抽取式阅读理解，SQuAD 式） | train ≈10,142 / dev ≈3,052 / test 隐藏（官方 GitHub 为准，待核对） | dev seed233×100 | 段落池→E2 中文 search/lookup（BM25 中文按字 bigram 索引）；指令与示例按官方结构**中译重制 2–3 个示例**（记为已知偏差，示例文件随库） | EM/F1（官方 cmrc2018 评测脚本口径） |
| DuReader-yesno（可选） | 百度搜索真实问答 yes/no 子集 | seed233×100 | FEVER 的中文类比（三分类→二分类）；仅当 C 层余量足 | acc |

### 6.4 D 层·显式排除（写明理由，防「为什么不做」追问）

- **ALFWorld / WebShop**（论文另两任务）：① 需交互式模拟器（TextWorld/WebShop 浏览器环境）与长程指令跟随，论文自身 PaLM-62B 微调才 53%/ReAct-IM；≤4B 量化模型预期成功率≈0，无统计信号；② 板上环境依赖重（ALFWorld pip 链、WebShop 全站镜像数百 GB）；③ 与「检索型知识任务」的端侧加速主线（M2 prefill/KV 优化）无关。**列为 M2 后展望，不在本窗口。**
- **CoT-SC（k=21）全量复现**：板上成本 ×21 不可行；降级为可选小规模（k=5，T=0.7，仅 0.5B/0.6B 或 T3 主机），用于验证混合法（ReAct→CoT-SC）方向性。

---

## 7. 方法与协议（四方法全用官方 prompt）

| 方法 | HotpotQA prompt（6-shot） | FEVER prompt（3-shot） | 循环 |
|---|---|---|---|
| Standard | webqa_simple6（738 字符） | webqa_simple3 | 单次调用直接出答案 |
| CoT | cotqa_simple6 | cotqa_simple3 | 单次调用（思维链） |
| Act | webact_simple6 | webact_simple3 | 同 ReAct 循环但无 Thought（动作直接生成） |
| ReAct | webthink_simple6 | webthink_simple3 | §1.2 完整循环 |

协议硬约束（全部来自 §1.2，RG1 逐条核对）：贪心解码；max_tokens=100；双 stop 序列；`Thought {i}:` 前缀引导；解析失败补调＋badcall 计数；动作首字母小写化；7 步上限；超限 `finish[]` 空答计 0；EM/acc 官方 normalize 函数逐字复刻（wrappers.py 抄录，非重写）。

**可选消融（P3，不挤占主线）**：① GBNF 语法约束（llama.cpp 原生 grammar 强制 `Thought/Action` 格式）——测「格式合法率救回 vs 语义损伤」；② CoT-SC k=5；③ ReAct→CoT-SC 混合（超 7 步回退，论文机制）；④ few-shot 数 3↔6（小模型短前缀是否更优）。

---

## 8. 指标与统计

### 8.1 任务指标（三层记录）

EM/F1/acc 原始值 ＋ **95% Wilson CI**（100 题、p≈0.3 时半宽 ≈±9pp——解读纪律：差异 <15pp 不下强弱结论，只报方向）＋ 配对比较用 **McNemar 精确检验**（同题单内 ReAct vs CoT/Act）。

### 8.2 行为指标（agent 能力表征，小模型研究的核心产出）

每题 episode 记录（JSONL 轨迹库）：格式合法率（可解析动作步/总步）、finish 率（vs 超步强制结束）、平均步数、badcall 数、非法动作数、每题 LLM 调用数、检索动作分布（search/lookup/finish 频次）。

### 8.3 系统指标（端侧加速立项数据，对齐基线方案 §4.2 计时纪律）

- **token 账（实测非估算）**：每次调用的 prompt_n/predicted_n 取自 llama-server `timings` 字段；每题汇总：总 prefill tok / 总 decode tok / 前缀缓存节省率（实际 prefill ÷ 无缓存应 prefill）。
- **时延分解**：每题 wall-clock ＝ Σ(LLM 调用时延) ＋ Σ(环境时延) ＋ 传输开销；LLM 侧再分 prefill/decode。
- **吞吐与内存**：decode/prefill tok/s（与 WP0 单轮基线对照，量化 agent 负载的 tok/s 衰减）、VmHWM 峰值。
- **agent 开销系数**（论文没有、端侧才重要的新指标）：每题总 token ÷ 等效单轮生成 token，按模型×任务列表。

### 8.4 确定性与可复现性

贪心解码＋E1 冻结环境＋固定 seed → 单次运行即确定（无采样方差；方差仅来自题抽样——CI 已覆盖）；E0 首跑后所有对比切 E1。轨迹库全量保存（官方 LoggingWrapper 格式扩展），任何数字可回溯到 episode。

---

## 9. 可行性测算与子集规模决策（先校准再冻结）

### 9.1 Pilot 外推流程（RA1 第一件事）

主模型各取 **5 题**跑 ReAct×HotpotQA：实测每题 wall-clock、prompt_n、predicted_n → 线性外推 100 题时长 → 若单配置 >12h 则降题数（100→50→25）或砍方法（先保 ReAct vs CoT）→ **冻结规模后不再改**（中途改规模=重跑全部已跑配置）。外推公式与实测表回填 §12 结果文件头部。

### 9.2 预算表（估算，pilot 校准前仅作排期参考）

按 §3.3 tok/s 预期中值、每题 ReAct ≈ prefill 2.6k tok（含缓存）＋decode 400 tok、FEVER ×0.6：

| 模型 | ReAct×HotpotQA 100 题 | 四方法×两任务 100 题 | 夜跑可行性（10h/夜） |
|---|---|---|---|
| Qwen3-0.6B | ≈6h | ≈15h | 2 夜 |
| Qwen3-1.7B / Qwen2.5-1.5B | ≈11h | ≈26h | 3 夜 |
| Qwen3-4B-2507 | ≈20h | ≈46h 🔶 | 砍 FEVER 或降 50 题 → 2–3 夜 |

板上总预算（主干三人组×四方法×两任务）≈ 8–10 夜；T3 主机全量（500 题×8 模型×4 方法，x86 CPU 预期 10–30 tok/s）≈ 3–5 天连续机时，穿插跑。Standard/CoT 单次调用，成本 ≈ ReAct 的 1/20，不构成瓶颈。

### 9.3 断点续跑

episode 级 JSONL 落盘＋启动时跳过已完成题号——夜跑中断不报废（板上断电/OOM 风险高，此为硬要求）。

---

## 10. 日程

### 10.1 等板期（RE，可立即开工，零板卡依赖）

| # | 任务 | 产出 |
|---|---|---|
| RE1 | `react/` 代码骨架：官方 notebook 循环工程化（三形态同代码）＋wrappers.py 评测函数逐字复刻＋E2 环境＋断点续跑 | 主机单测过（Mock LLM 走官方轨迹样例回放，EM 计算与官方手算一致） |
| RE2 | 数据集落盘：仓库自带 FEVER/prompt 文件＋HotpotQA dev 下载（走 §2.5 代理口径）＋2Wiki/MuSiQue/CMRC 下载与题单生成（seed233） | `react/data/`＋每数据集规模实数回填 §6（关闭「待核对」） |
| RE3 | E0 缓存预热：T3 主机＋Qwen3-0.6B 先跑 HotpotQA/FEVER 各 100 题，缓存 Wikipedia 响应 | E1 冻结库＋首批主机侧数据（小模型预期很差——正好先修协议 bug） |
| RE4 | T3 主机全量第一轮：8 模型×4 方法×HotpotQA/FEVER 500 题 | 功能性对照表 v1；规模阶梯首曲线 |
| RE5 | 板上脚本与 llama-server 配置模板（bringup 手册 §6 口径延伸） | RA0 当天即可开跑 |

### 10.2 板上（RA，锚定 WP0 完成＝基线方案日程 D5 之后，与家族矩阵夜跑错峰共用 SD 卡）

| 日 | 内容 → 产出 |
|---|---|
| RA0 | llama-server 上板＋5 题 pilot（0.6B＋4B 两档）→ §9.1 冻结规模 → RG2 内存/稳定首查 |
| RA1–RA2 | 主干三人组 HotpotQA-100（夜跑）：0.6B→1.7B→4B × ReAct/CoT/Act/Standard |
| RA3–RA4 | FEVER-100 同矩阵；E0 在线首跑＋E1 冻结库固化 |
| RA5 | T1 全栈板上验证（4B×E2×20 题，离线自含）；B 层（2Wiki/MuSiQue/Bamboogle）主机全量开跑 |
| RA6–RA7 | 规模阶梯/家族代际/量化三轴板上关键点复核（每轴 2–3 个代表点×50 题）；C 层 CMRC（0.6B＋4B×100 题） |
| RA8 | 统计汇总（Wilson/McNemar）、token 账与 agent 开销系数成表、RG1–RG4 逐门判定 |
| RA9–RA10 | 结果回填定稿＋报告章节（复现结论＋端侧 agent 负载表征）；异常复测与收档 |

---

## 11. 风险表（RR；沿用基线方案编号体系另起 RR 前缀）

| # | 风险 | 处置 |
|---|---|---|
| RR1 | 小模型格式遵循崩坏（Thought/Action 解析失败率高） | 这是有价值的负结果照实记录；行为指标单独成表；P3 GBNF 约束消融验证可救回性；badcall 补调机制（官方自带）已兜一层 |
| RR2 | Wikipedia 限流/封禁（500 题×~7 请求） | ≤1 req/s＋UA 标识＋E0→E1 缓存优先；全被限则整体切 E2（偏差声明） |
| RR3 | 4B ctx 临界 OOM | 已预案：`-c 3072`＋`-ctk q8_0`；再不行降 `-c 2048`（HotpotQA 最坏 3.4k tok 会截断——截断率如实记录进 RG1 偏差表） |
| RR4 | live wiki 漂移致跨窗口不可比 | 同批题单同窗口跑完；对比实验一律 E1 回放；引用绝对分必标「快照日期」 |
| RR5 | chat 模板与官方补全模式的口径差 | RG1 已知偏差登记；P3 可加一组 base 模型（需下载）对照 |
| RR6 | 板上无 python3 / T1 不可行 | PetaLinux 工程自控可加包重出镜像（R4 修复阶梯同思路）；或 T1 降级为「主机 loop＋板上 LLM＋板上 E2 数据文件」折中口径 |
| RR7 | MuSiQue 难度对小模型过高（全 0 分无信号） | 预期内：只要求行为指标有效，分数记 0 照实报；必要时上 4B 主模型单点 |
| RR8 | 时间超支 | §9.1 冻结机制＋方法裁剪序（先 ReAct/CoT，后 Act/Standard——后两者便宜实际先跑完）；夜跑串行排队 |
| RR9 | 统计功效不足（100 题十几个 pp 的差才显著） | 报告纪律 §8.1；T3 主机 500 题作主检验，板上 100 题作端侧验证（两层结论分开写） |
| RR10 | 量化损伤放大（Q4 agent 行为异常） | 正是量化轴的研究假设；Q8_0 对照组已备 |
| RR11 | llama-server 缓存行为随版本变化 | 版本锁定 master f5027fb（静态四件）；`--version` 随数据记录；缓存命中率本身作为指标监控 |
| RR12 | CMRC 中译示例引入主观性 | 示例文件随库存档＋双人校对；只影响 C 层，不影响 A/B 层复现性 |
| RR13 | 主机 x86 llama.cpp 与板上结果系统性不一致 | 这本身是「端侧折损」数据点：同模型同代码两形态对跑，差异进 RG4 表而非当作噪声 |
| RR14 | HotpotQA/2Wiki 段落级 E2 检索过于容易 → 分数虚高 | 偏差表声明；绝对结论只从 E0/E1 出；E2 仅用于 T1 自含验证与方法内对比 |

---

## 12. 交付物与落点

```
react/
├── env/          # wikienv_official.py(官方改缓存) / env_replay.py / env_distractor.py(含中文BM25)
├── agent/        # loop.py(官方循环工程化) / llm_client.py(llama-server + 主机llama.cpp 双后端)
├── eval/         # metrics.py(wrappers.py 逐字复刻) / stats.py(Wilson+McNemar)
├── data/         # 各数据集+题单生成脚本(seed233) / wiki_cache/(E1冻结库)
├── results/      # trajs/*.jsonl(轨迹库) / 各配置 JSON 汇总
└── README.md     # 运行手册
bench/RESULTS-REACT.md   # 主结果文件(结构对齐 RESULTS-WP0：环境元组+分表+判定行)
```

结果文件分表（每 模型×任务×环境模式 一张）：EM/acc＋CI｜格式合法率｜平均步数｜每题 token 账｜E2E 时延分解｜VmHWM｜判定行（RG1–RG4）＋一句归因。窗口收口标准：主干三人组 A 层全矩阵出判定；三轴至少规模轴出曲线；B/C 层至少各一个数据集出数；所有未执行项标「未执行＋原因」不留空。

---

## 附录 A：RG1 协议对齐核对表（执行时逐条勾选）

| # | 官方锚点 | 来源 | 我方实现 |
|---|---|---|---|
| 1 | 题单＝seed233 洗牌前 500（HotpotQA 7,405 / FEVER 9,999） | 两 notebook | □ |
| 2 | prompt 文件哈希与 prompts_naive.json / fever.json 一致 | 仓库 | □ |
| 3 | 指令文本逐字（notebook instruction 字符串） | hotpotqa.ipynb | □ |
| 4 | temperature=0 / max_tokens=100 / top_p=1 | llm() | □ |
| 5 | stop＝["\nObservation {i}:"]（主）与 ["\n"]（补调） | llm() | □ |
| 6 | `Thought {i}:` 前缀引导＋`split("\nAction {i}: ")` 解析 | webthink() | □ |
| 7 | badcall 补调一次＋计数 | webthink() | □ |
| 8 | 动作首字母小写化 `action[0].lower()+action[1:]` | webthink() | □ |
| 9 | 7 步上限（range(1,8)）＋超限 finish[] 空答 | webthink() | □ |
| 10 | 观察剥 `\n` 后拼回 | webthink() | □ |
| 11 | search=前 5 句/top-5 相似；lookup=下一句含关键词/No more results；think→Nice thought.；非法→Invalid action | wikienv.py | □ |
| 12 | EM/acc 用官方 normalize_answer（逐字复刻，含 yes/no 特判的 F1） | wrappers.py | □ |
| 13 | 已知偏差登记：chat 模板 vs 补全／4B ctx 截断／E2 池化检索 | 本方案 | □ |

## 附录 B：命令模板（板上，沿用 bringup 手册口径）

```bash
# llama-server（板上，后台）——ctx/KV 按模型按 §3.3 表
/opt/chipdoctor/bin/llama-server -m /opt/chipdoctor/models/Qwen3-4B-Instruct-2507-Q4_K_M.gguf \
  -c 3072 -ctk q8_0 -t 3 --host 0.0.0.0 --port 9931

# 主机侧（WSL）驱动 100 题（T2 形态）
python react/agent/run.py --task hotpotqa --split dev100 \
  --endpoint http://<板IP>:9931 --model Qwen3-4B-2507 --methods react,cot,act,standard \
  --env replay --resume   # 轨迹与汇总落 react/results/
```

## 附录 C：数据获取清单（全部走 §2.5 网络口径：代理或 hf-mirror）

| 数据 | 来源 | 备注 |
|---|---|---|
| FEVER dev＋官方 prompts＋wikienv/wrappers | `ysymyth/ReAct`（api.github.com 直连可用，已验证） | 已实拉入库本仓 tmp 归档，RE2 移入 `react/data/` |
| HotpotQA dev（simplified） | 同仓库 data/（大文件）或 HF | 7,405 题含 distractor 段落（E2 用） |
| 2WikiMultihopQA | 官方仓库 Alab-NII/2wikimultihop（dropbox/gdrive 链接） | dev 12,576 |
| MuSiQue | 官方 download_data.sh | dev 实数回填 §6.2 |
| Bamboogle | self-ask 仓库 / FlashRAG | 125 题 |
| CMRC 2018 | github.com/ymcui/cmrc2018 | dev ≈3,052 待核对；官方评测脚本一并取 |

---

*本方案为执行文档：结果一律回填 `bench/RESULTS-REACT.md` 与轨迹库；引用论文/仓库数字时沿用基线方案 §4.2 第 6 条三色标注（实测/官方/估算）。*
