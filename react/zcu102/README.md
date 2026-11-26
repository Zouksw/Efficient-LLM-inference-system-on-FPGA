# ReAct on ZCU102 — 使用文档（HotpotQA / FEVER）

> [ysymyth/ReAct](https://github.com/ysymyth/ReAct)（Yao et al., ICLR 2023）HotpotQA/FEVER 协议在
> ZCU102（PetaLinux + llama-server）上的移植。agent 主循环与 Wikipedia 环境只用 Python 标准库
> （3.9+，板上无 gym/requests/bs4），LLM 推理走板上 llama-server 的 OpenAI 兼容接口。
>
> **来源色**：🟢实测＝本仓库本机执行核验过｜📖官方＝逐行核对官方原文（`react/data/official-repo/`
> 六文件 + api.github.com 拉取存档的 hotpotqa.ipynb / FEVER.ipynb）｜🟡估算＝计划表预估，未上板实测。
> 移植偏差逐条登记见 [PORT_NOTES.md](PORT_NOTES.md)（集成阶段汇总）；板卡操作细节见
> [deploy/deploy_board.md](deploy/deploy_board.md)；实验总设计见
> [docs/archive/react-zcu102-reproduction-plan-2026.md](../../docs/archive/react-zcu102-reproduction-plan-2026.md)（下称「计划」）。

## 1. 目录结构

```
react/
├── zcu102/                      # 全部代码（标准库 only，3.9+）
│   ├── env.py                   # Wikipedia 环境（react_wikienv.py 逐行移植 + 缓存层 live/replay/auto）
│   ├── llm.py                   # llama-server 客户端（chat=/v1/chat/completions，raw=/completion）
│   ├── run_react.py             # 主循环 + 评测 + CLI（notebook webthink + wrappers 合并移植）
│   ├── prepare_data.py          # 主机侧数据准备（官方 seed233 采样）
│   ├── run_tests.py             # 离线测试入口（unittest discover，退出码即结果）
│   ├── prompts/                 # prompts_naive.json / fever.json（官方文件逐字节副本，🟢cmp 核验）
│   ├── tests/                   # 5 个 unittest 文件（test_e2e_offline.py 内含桩 llama-server）
│   ├── fixtures/                # wiki 页面 HTML 样本、预录制缓存、官方 notebook 代码 cell 存档
│   ├── deploy/                  # pack_board.sh / run_on_board.sh / deploy_board.md / out/*.tar.gz
│   └── PORT_NOTES.md            # 移植偏差登记（集成阶段汇总）
├── data/
│   ├── official-repo/           # 官方存档 6 文件（只读，唯一保真事实来源）
│   ├── downloads/               # hotpot_dev_v1_simplified.json 原始 dev 缓存
│   ├── hotpotqa_dev_500.json    # 官方采样 500 题（文件顺序＝官方洗牌运行序）
│   ├── fever_dev_500.jsonl      # 官方采样 500 行（字节原样复制）
│   ├── fixtures/                # hotpot_smoke.json / fever_smoke.json（各 3 条，采样前 3）
│   ├── wiki_cache/              # E0 录制库（replay 模式的数据源；🟢现 1 条，上板前须录全，见 §4.1）
│   └── MANIFEST.md              # 数据来源与校验和
└── runs/                        # 运行产物（trajectories.jsonl / episodes.jsonl / results.md）
```

主机 Python 命令统一用 `C:/Users/86187/.local/bin/uv.exe run --project hls4ml python`（3.12；
Git Bash 下 `cd /f/FPGA` 后执行）。主机是 Windows、无 x86 llama-server，因此端到端验证用
`tests/test_e2e_offline.py` 里的 **StubLlamaServer**（stdlib http.server 模拟 llama-server 的
`/v1/chat/completions` 与 `/completion` 响应格式）。

## 2. 主机侧三步（无需板卡）

### 2.1 数据准备（prepare_data.py）

```bash
cd /f/FPGA
C:/Users/86187/.local/bin/uv.exe run --project hls4ml python react/zcu102/prepare_data.py --task hotpotqa
C:/Users/86187/.local/bin/uv.exe run --project hls4ml python react/zcu102/prepare_data.py --task fever
```

- 采样协议与官方 notebook 逐字一致：`idxs = list(range(7405)); random.Random(233).shuffle(idxs)`
  取前 500（📖两 notebook 采样 cell 原文，存档于 `fixtures/official_notebook_code_cells.json`；
  FEVER notebook 池也是 7405——数据文件实有 9,999 行，此怪癖登记于 `react/data/MANIFEST.md`）。
- HotpotQA dev 首选源＝官方仓库同文件（api.github.com 直连），失败依次镜像，全败只出手写冒烟夹具
  并在 MANIFEST 标注（退出码 2）；FEVER 直接用 `react/data/official-repo/react_paper_dev.jsonl`。
- 🟢2026-10-24 已在本机跑通，产物已入库：`hotpotqa_dev_500.json`（500 条）、`fever_dev_500.jsonl`
  （500 行，🟢wc 核验）、两冒烟夹具各 3 条＝采样前 3（`react/data/MANIFEST.md`）。

### 2.2 离线测试（run_tests.py）

```bash
C:/Users/86187/.local/bin/uv.exe run --project hls4ml python react/zcu102/run_tests.py
```

集成阶段实测（📖→🟢 PORT_NOTES §6，2026-10-24 复核修复后）：**ran=105 failures=0 errors=0
skipped=2，退出码 0**（skip＝bs4 差分类在无 bs4 环境带原因跳过；`--with beautifulsoup4` 加差分后
skipped=0；CPython 3.9.25 板卡目标版本同命令同样全绿）。测试覆盖：协议常量、官方 obs 语义逐字对齐、
replay 与 live 逐字节一致、llm 客户端重试/解析、CLI 端到端（桩服务器）。

### 2.3 桩服务器冒烟（真实 CLI + 真实 env/llm，仅 LLM 是桩）

run_tests 已含桩服务器端到端（`tests/test_e2e_offline.py`）；下述命令单独驱动一次真实 CLI 冒烟，
产物落在临时目录（不污染 `react/runs/`）：

```bash
cd /f/FPGA && REACT_WIKI_CACHE="$(pwd)/react/zcu102/fixtures/wiki_cache_smoke" \
C:/Users/86187/.local/bin/uv.exe run --project hls4ml python - <<'EOF'
import json, os, sys, tempfile
sys.path.insert(0, os.path.join("react", "zcu102"))
sys.path.insert(0, os.path.join("react", "zcu102", "tests"))
from test_e2e_offline import StubLlamaServer, _StubHandler, SCRIPT_STEP1, SCRIPT_STEP2, SEARCH_ENTITY
import run_react

q0 = json.load(open(os.path.join("react", "data", "fixtures", "hotpot_smoke.json"), encoding="utf-8"))[0]
_StubHandler.script = [SCRIPT_STEP1.format(entity=SEARCH_ENTITY),      # 第 1 步 Search[...]
                       SCRIPT_STEP2.format(answer=q0["answer"])]       # 第 2 步 Finish[金答案]
_StubHandler.requests = []
srv = StubLlamaServer()
out = tempfile.mkdtemp(prefix="react_smoke_")
rc = run_react.main(["--task", "hotpotqa",
                     "--data", "react/data/fixtures/hotpot_smoke.json", "--limit", "1",
                     "--server", srv.url, "--model-family", "qwen3",
                     "--prompt-mode", "chat", "--cache-mode", "replay", "--out", out])
srv.close(); sys.exit(rc)
EOF
echo "exit=$?"   # 期望 exit=0，输出 EM=1/1
```

🟢本文档撰写时（2026-10-25）按上述命令实跑一次：退出码 0，`EM=1/1`。集成阶段的正式冒烟产物
（双任务、含 FEVER replay）存于 `react/runs/smoke-integration-{hotpot,fever}/`（🟢PORT_NOTES §6：
两任务均退出码 0、EM=1/1）。

## 3. 板卡侧完整流程（T1：全栈板上，`--cache-mode replay`）

浓缩版；命令细节与排障见 [deploy/deploy_board.md](deploy/deploy_board.md)（§2–§8）。

1. **预录 wiki_cache（主机，T1 的前置）**：板上无外网，replay 模式只读缓存、缺即报错（设计行为）。
   缓存键＝搜索实体，须在主机用 `--cache-mode auto --proxy http://127.0.0.1:7897` 跑出真实动作序列
   才能录全（T2 首跑 §4 的 auto 模式会顺带录制）。冒烟级已有夹具（`fixtures/wiki_cache_smoke/` +
   `react/data/wiki_cache/` 各 1 条，🟢）。⚠️2026-10-24 保真度修复（PORT_NOTES §5）之前录制的
   缓存条目是旧解析器产物，必须删除重录。
2. **打包（主机）**：`bash react/zcu102/deploy/pack_board.sh --with-model`
   → `deploy/out/react-zcu102-<ts>.tar.gz`（代码+prompts+tests+数据+wiki_cache）与
   `react-zcu102-model-<ts>.tar.gz`（llama-server aarch64 静态 + Qwen3-0.6B-Q4_K_M.gguf）。
   🟢现有产物 `react-zcu102-20261024-232444` 两件（正式上板前建议用最新缓存重打包；
   D-day 录制+重打包+传输命令可一键：`bash react/zcu102/deploy/record_and_repack.sh --server http://<板IP>:9931`）。
   校验值：llama-server md5 `eae9302aa5755ebba384ed1971a783ba`（📖chipdoctor/deploy/out/aarch64-master/BUILD-INFO.md）、
   模型 md5 `45349ac9dec6a388775cbd720be5f8df`（📖chipdoctor/models/MANIFEST.md）。
3. **scp + 解压**：模型包解到 `/opt/chipdoctor`（`bin/llama-server`、`models/`），代码包解到
   `/opt/react`（`zcu102/`、`data/`）；板上 `md5sum` 对照后再继续（deploy_board.md §3）。
4. **板上起 llama-server**：
   ```bash
   /opt/react/zcu102/deploy/run_on_board.sh server
   # 等价：/opt/chipdoctor/bin/llama-server -m /opt/chipdoctor/models/Qwen3-0.6B-Q4_K_M.gguf \
   #        -c 4096 -t 3 --host 0.0.0.0 --port 9931 &
   ```
   `-c 4096`：Qwen3-0.6B KV f16 下 ReAct 峰值 ≈1.4GB（🟡react 方案 §3.3）；`-t 3`：4×A53 留 1 核给 agent；
   `--host 0.0.0.0`：T2 需主机可达（📖react 方案附录 B）。脚本含探活等待（180s）与日志（`/tmp/llama-server.log`）。
5. **板上自检 + 冒烟 + 正式跑**：
   ```bash
   /opt/react/zcu102/deploy/run_on_board.sh all          # 起 server → run_tests.py → 双任务 3 题冒烟（replay）
   /opt/react/zcu102/deploy/run_on_board.sh run hotpotqa 100   # = --limit 100 --cache-mode replay --resume
   /opt/react/zcu102/deploy/run_on_board.sh run fever 100
   ```
   板上题单＝官方 500 的前 100（📖react 方案 §6.1）。
6. **取回结果**：`scp -r root@<板IP>:/opt/react/runs/* react/runs/board/`
   ——每题产物：`trajectories.jsonl`（每步完整 prompt、原始返回、截断 action、obs、token/延迟）、
   `episodes.jsonl`（题级记录）、`results.md`（题号、EM、F1、步数、token 数、墙钟汇总）。

## 4. T2 拓扑（主力形态）：板卡 llama-server + 主机循环

LLM 在板上，agent 循环与 Wikipedia 环境在主机（可 live/auto，保真最高）。只需把 `--server`
指向板卡 IP：

```bash
# 板卡：同 §3-4 启动（--host 0.0.0.0 已保证可达），探活：
python3 -c "import urllib.request;print(urllib.request.urlopen('http://127.0.0.1:9931/health',timeout=5).status)"

# 主机（Git Bash）：
C:/Users/86187/.local/bin/uv.exe run --project hls4ml python react/zcu102/run_react.py \
  --task hotpotqa --data react/data/hotpotqa_dev_500.json --limit 100 \
  --server http://<板IP>:9931 --model-family qwen3 --prompt-mode chat \
  --cache-mode auto --proxy http://127.0.0.1:7897 \
  --out react/runs/host-hotpot-qwen3-0.6b --resume
```

- T2 首跑用 `--cache-mode auto`：环境走真 Wikipedia（经代理）并把每条响应录进
  `react/data/wiki_cache/`——这正是 §3-1 T1 replay 所需缓存的录制途径。
- `--resume` 题级断点续跑（读 `episodes.jsonl` 跳过已完成题，并清理崩溃残留的孤儿步记录）。
- 每题 8–16 次 LLM 调用经以太网，网络开销 ~ms 级相对 decode ~10²s 级可忽略但会被记录（📖react 方案 §3.1）。

## 5. CLI 与模块接口速查

```
run_react.py --task hotpotqa|fever --data <json路径> [--limit N] [--server URL]
  [--model-family qwen3|qwen2.5] [--prompt-mode chat|raw] [--no-think|--think]
  [--cache-mode live|replay|auto] [--proxy URL] [--out DIR] [--resume]
prepare_data.py --task hotpotqa|fever [--sample 500] [--download-dir react/data] [--proxy URL] [--smoke-only]
```

（`--model-family` 示例只列本计划测试对象 Qwen 家族，其余家族选项见 `--help`。）

- `env.WikiEnv(cache_dir=None, mode="auto", proxy=None)`：`live` 只联网｜`replay` 只读缓存缺即
  `WikiCacheMissError`｜`auto` 先缓存后联网并录制；`step(action)` 返回 `(obs, reward, done, info)`，
  obs 语义与官方 `react_wikienv.py` 逐条对齐（🟢有测试锁定，PORT_NOTES §1）。
- `llm.LlamaClient(base_url, timeout_s=600.0, no_think=False, prompt_mode="chat")`：
  `complete(prompt, *, stop, max_tokens=100, temperature=0.0, seed=None)` 返回 `LLMResult`
  （text/prompt_tokens/completion_tokens/latency_ms/finish_reason + first_token_ms）；
  网络错误/5xx/超时有界重试 ≥3 次后抛 `LLMError`；`health()` 探活 GET `/health`。
- 缓存目录可用环境变量 `REACT_WIKI_CACHE` 覆盖（默认 `react/data/wiki_cache/`）。

## 6. 协议常量表（全部逐字核对官方原文后写死）

官方 notebook 代码 cell 2026-10-24 经 api.github.com 直连拉取 master 存档于
`fixtures/official_notebook_code_cells.json`（键 `hotpotqa`/`fever`，`source` 为逐行源码），
集成阶段独立重拉逐 cell 比对一致（🟢PORT_NOTES §6）。下表「存档行」＝该 JSON 中对应任务
`source` 的行号（两 notebook 协议完全同构，仅行号偏移）。

| 常量/行为 | 值 | 官方来源 | 移植落点 |
|---|---|---|---|
| temperature | `0`（贪心） | 存档 hotpot L9 / fever L9（`llm()`） | run_react.py:64 |
| max_tokens | `100` | 存档 hotpot L10 / fever L10 | run_react.py:63 |
| 主调用 stop | `["\nObservation {i}:"]` | 存档 hotpot L52 / fever L45 | run_react.py:310-311 |
| badcall 补调 stop | `["\n"]` | 存档 hotpot L57-60 / fever L50-53 | run_react.py:317-324 |
| 步数上限 | **7**（`for i in range(1, 8)`，两任务相同） | 存档 hotpot L50 / fever L43 | run_react.py:62 |
| 解析失败兜底 | 补调一次只生成动作（`Thought {i}: {thought}\nAction {i}:`），计 `n_badcalls` | 存档 hotpot L57-60 | run_react.py:316-324 |
| 超步兜底 | `step(env, "finish[]")` 空答案照常计分（0 分） | 存档 hotpot L70 / fever L63 | run_react.py:371-379 |
| 动作规范化 | `action[0].lower() + action[1:]` | 存档 hotpot L61 / fever L54 | run_react.py:327 |
| obs 清洗 | `obs.replace('\n', '')`（**字面反斜杠+n 两字符**） | 存档 hotpot L62 / fever L55 | run_react.py:335 |
| env.step 重试 | 仅 Timeout 类错误重试 <10 次 | 存档 hotpot L21-（`def step`） | run_react.py:65,232-249 |
| 提示词 | **固定，无轮换**：HotpotQA＝instruction+`webthink_simple6`；FEVER＝`webthink_simple3`（无 instruction 前缀） | 存档 cell 4 `webthink(idx=None, prompt=webthink_prompt, ...)`；简报所述 `prompt[idx % len(prompt)]` 轮换在官方全部 commit 中不存在（PORT_NOTES §0-1） | run_react.py:70-100,171-178 |
| EM/F1 | `normalize_answer`/`f1_score` 逐字复制（含 yes/no 特判） | react_wrappers.py:42-78 | run_react.py:107-144 |
| FEVER 计分 | 标签归一全等，`em=f1=reward` | react_wrappers.py:178-193 | run_react.py:159-163 |
| search 命中 | 页面前 5 句 | react_wikienv.py:87 | env.py（PORT_NOTES §1） |
| search 未命中 | top-5 相似标题 `Could not find … Similar: …` | react_wikienv.py:109 | env.py |
| 消歧义页 | "may refer to:" → `[entity]` 加括号重搜（递归一次） | react_wikienv.py:112-113 | env.py |
| lookup 取尽 | `No more results.\n` | react_wikienv.py:144 | env.py |
| think[] | `Nice thought.` | react_wikienv.py:154 | env.py |
| 非法动作 | `Invalid action: {action}` | react_wikienv.py:156 | env.py |

## 7. 常见问题

**Q1：Qwen3 模型的 `/no_think` 要手动加吗？**
不用。`--model-family qwen3`（默认）自动在用户消息末尾附加 `" /no_think"`（run_react.py:594-597；
llm.py 注入；📖Qwen3 混合思考软开关，react 方案 §3.2），否则 `<think>` 输出会打碎 stop 序列解析。
`--think` 可显式关闭。Qwen3-4B-Instruct-**2507** 是非思考版，无需处理（react 方案 §3.2）。

**Q2：上下文该给多大？会不会爆内存？**
按react 方案 §3.3 预算表（🟡全为估算，上板 pilot 校准）：

| 模型（Q4_K_M） | ReAct 峰值 ctx 需求 | 建议配置 | 峰值内存 |
|---|---|---|---|
| Qwen3-0.6B | HotpotQA ≈2.7–3.4k tok | `-c 4096` | ≈1.4GB ✅ |
| Qwen2.5-1.5B / Qwen3-1.7B | 同上 | `-c 4096` | ≈1.9–2.1GB ✅ |
| Qwen3-4B-2507 | 同上 | `-c 3072 -ctk q8_0` | ≈3.1–3.3GB 🔶 临界 |

内存监控：`grep VmHWM /proc/$(pgrep llama-server)/status`。

**Q3：板上 replay 报缓存缺失（WikiCacheMissError）？**
设计行为。缺哪条在主机 auto 模式重跑该题补录（缓存键＝搜索实体原文），重打包再上板；
缺条目时该题记 error 计 0 分、批次不中断（run_react.py:381-384 的题级兜底）。

**Q4：`fever_smoke.json` 为什么 `json.load` 不了？**
它按契约命名是 `.json`、内容是 3 行官方 jsonl。`run_react.py` 的 `load_data` 已做回退
（先按单 JSON 文档解析，失败回退行式 jsonl，run_react.py:204-216）——直接把该文件传给
`--data` 即可（🟢回归测试锁定，PORT_NOTES §5-2）。

**Q5：Windows 控制台中文/Unicode 报错？**
run_react 启动时已把 stdout/stderr 重配为 UTF-8（run_react.py:580-585）；仍异常时 Git Bash 里
`export PYTHONIOENCODING=utf-8`。

**Q6：板上没有 curl 怎么探活？**
`python3 -c "import urllib.request;print(urllib.request.urlopen('http://127.0.0.1:9931/health',timeout=5).status"`
（deploy_board.md §6）；或 `run_on_board.sh health`。

**Q7：decode 多慢算正常？**
预期 5–10 tok/s（🟡react 方案 §3.3 Qwen3-0.6B 行，未上板实测）。先查 `-t` 是否 3、`VmHWM` 是否贴近 4GB；
更多排障见 deploy_board.md §7。

## 8. 已验证与未验证边界（如实声明）

- 🟢 已验证（本机，2026-10-24/25）：协议常量与官方原文逐条核对（两轮独立取证）、全量离线测试
  105 用例全绿（3.12/3.9 双口径）、桩服务器 CLI 冒烟双任务 EM=1/1、真 bs4 差分逐字节全等、
  replay 与 live obs 逐字节一致、提示词副本逐字节一致。
- 🟡 未验证（留给上板，PORT_NOTES §7）：真 llama-server 的 chat 模板效果、真实 token 计数、
  板上吞吐与内存、wiki_cache 全量录制（现仅 2 条：Paramore + Colorado orogeny）。
- 板上正式跑前的唯一硬前置＝§3-1 缓存预录；其余按 deploy_board.md §4–§6 顺序执行即可。
