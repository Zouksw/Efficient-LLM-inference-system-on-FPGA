# PORT_NOTES — ysymyth/ReAct → ZCU102 移植偏差登记

> 集成阶段汇总（2026-10-24）。四个并行构建模块（env / llm / run_react / prepare_data）
> 的偏差逐条登记：官方原文 → 移植行为 → 理由。
>
> **来源色**：🟢实测＝本仓库本机执行核验过（命令/测试见下文）；📖官方＝逐行核对
> 官方原文（`react/data/official-repo/` 六文件 + api.github.com 拉取的
> hotpotqa.ipynb / FEVER.ipynb master 原文）；🟡估算＝推测，未实测。
>
> 官方 notebook 取证：2026-10-24 经 api.github.com（`Accept: application/vnd.github.raw`
> 直连）拉取 master 两 notebook，代码 cell 存档于
> `react/zcu102/fixtures/official_notebook_code_cells.json`；集成阶段已重新独立拉取并
> 逐 cell 比对一致（🟢，见文末"集成核验记录"）。

## 0. 与共享任务简报不一致、以官方原文为准裁决的两条

共享简报（接口契约）有两处括号说明与官方仓库 master 事实不符。契约自身规定
"全部以 react_wrappers.py 与官方 notebook 原文为准逐字核对后写死"，故按官方裁决：

| # | 简报说法 | 官方事实（取证） | 移植决定 |
|---|---|---|---|
| 1 | "提示词轮换（prompt[idx % len(prompt)] 六示例轮换）" | 📖 hotpotqa.ipynb / FEVER.ipynb cell 4：`def webthink(idx=None, prompt=webthink_prompt, ...)`——**固定提示词**，全仓库 HotpotQA/FEVER 源无任何 `idx % len(prompt)`（run_react 作者核对过全部 4 个 commit；集成阶段复核 master） | **不实现轮换**：HotpotQA 恒用 `instruction + webthink_simple6`，FEVER 恒用 `webthink_simple3`（run_react.py:83-100,171-178） |
| 2 | "步数上限（HotpotQA 与 FEVER 不同）" | 📖 两个 notebook 完全相同的 `for i in range(1, 8):`——两任务**同为最多 7 步** | `MAX_STEPS = 7` 两任务统一（run_react.py:62），与计划 §7"本方案从仓库，统一 7 步"一致 |
| 3（附） | 计划附录 A 行 1"FEVER 9,999" | 📖 FEVER.ipynb 采样 cell 原文 `idxs = list(range(7405))`，数据文件实为 9,999 行（`react/data/official-repo/react_paper_dev.jsonl`，🟢 wc 核验 9999 行） | 采样池 notebook 原文 7405（prepare_data.py:63,374-386），即官方实际只覆盖数据前 7405 行；登记于 `react/data/MANIFEST.md` |

## 1. env.py（react_wikienv.py 移植 + 缓存层）

| 官方（react_wikienv.py） | 移植（env.py） | 理由 | 色 |
|---|---|---|---|
| `class WikiEnv(gym.Env)` + `textSpace(gym.spaces.Space)`（:14-20,34） | 普通类，`reset(seed=None, return_info=False, options=None)` 签名保留；seed/options 忽略（官方 `super().reset(seed=seed)` 本就被注释，:45-46） | 板卡 PetaLinux 无 gym | 📖 |
| `requests.get(search_url).text`（:102），无超时无重试 | `urllib.request`；URL 字节与 requests 的 `requote_uri` 一致（safe 集 `"!#$%&'()*+,/:;=?@[]~"`，空格→`+`、`[]` 保留原样）；新增描述性 User-Agent、30s 超时、传输错误有界重试 3 次；非 2xx 响应体照常返回（官方未 `raise_for_status`，:102） | 标准库替代 + 板上稳健性；行为在响应可达时与官方一致 | 📖🟢（URL 字节与三分支解析均有测试） |
| `BeautifulSoup(response_text, "html.parser")`（:105） | `html.parser.HTMLParser` 极小树，仅复现官方用到的三个调用：`find_all("div", {"class": "mw-search-result-heading"})`（class token 成员匹配）、`find_all("p") + find_all("ul")`（文档序）、`get_text()`。get_text 语义对齐 bs4 4.15.0（源码逐行核读 + 差分实测，见 §7 修复记录）：(a) `style/script/template/rt/rp` 子树文本不可见（bs4 string container 专类，默认排除）；(b) **纯 ASCII 空白串**（全部字符 ∈ `\x20\x0a\x09\x0c\x0d`）折叠为单个 `\n`（含换行时）或空格，`pre/textarea` 内原样；`\xa0/\u2009/\u200a/\x0b` 不折叠。混合串一律原样。无完整 HTML5 纠错（未闭合标签就近闭合、孤立结束标签忽略） | 无 bs4；两条 get_text 语义是 2026-10-24 保真度复核发现的官方分叉源，修复后经真 bs4 差分测试与 6 页 live 差分全等验证（🟢，详见 §7） | 📖🟢 |
| `self.result_titles` 首次失配搜索才赋值（:108，之前属性不存在） | 构造时初始化为 `None`（env.py:306） | 行为不变（官方从未在赋值前读取） | 📖 |
| 无任何缓存 | 新增 `cache_dir/mode/proxy`：`live`=只联网｜`replay`=只读缓存缺即 `WikiCacheMissError`｜`auto`=先缓存后联网并录制。键=搜索实体原文（含 "may refer to:" 递归产生的 `[entity]` 变体，:113）；值=解析后条目（page/similar/may_refer_to），存 `<sha256(entity)>.json` | 板卡无外网路径时的离线回放；**replay 与 live 的 obs 逐字节一致有测试锁定**（tests/test_env.py TestLiveVsReplay，🟢） | 🟢 |
| `num_searches` 每次 `search_step` 自增（:104） | 同；replay/auto 命中缓存也计数；`search_time` 只累计真实 HTTP 墙钟 | 计数语义=搜索次数而非 socket 次数；板上计时不引入伪网络耗时 | 📖（语义）🟢（实现） |
| 观测字符串全部同一表达式生成（"Could not find … Similar: …"[:5]、"(Result i / N) …"、"No more results.\n"、"Nice thought."、"Invalid action: …"、"Episode finished, reward = 0\n"） | 逐字同款（env.py:391-403,462-496） | 保真 | 📖🟢 |
| `clean_str`（:10-11） | 逐字复制（含对非 ASCII 转义序列的官方崩溃行为，测试锁定 UnicodeDecodeError/UnicodeEncodeError） | 保真优先，官方 bug 不修 | 📖🟢 |
| `construct_lookup_list`/`get_page_obs`（:59-96） | 逐字复制（`". "` 切句、句尾补 `.`——末段产生 `..`、前 5 句、关键词大小写不敏感子串过滤） | 保真 | 📖🟢 |

## 2. llm.py（openai.Completion → llama-server）

| 官方（notebook cell 1） | 移植（llm.py） | 理由 | 色 |
|---|---|---|---|
| `openai.Completion.create(model="text-davinci-002", prompt=..., temperature=0, max_tokens=100, top_p=1, frequency_penalty=0.0, presence_penalty=0.0, stop=stop)` | 板上 llama-server：默认 `prompt_mode="chat"`=POST `/v1/chat/completions`（服务器套模型 chat 模板）；`"raw"`=POST `/completion` 原文直发（最贴近官方补全）。采样参数逐项透传（raw 模式 `max_tokens`→`n_predict`，llama.cpp 字段名） | 板卡无 OpenAI API；两模式供模型矩阵选择（Qwen3 instruct 用 chat，基座补全模型用 raw） | 📖（官方参数）🟢（透传有测试） |
| `stop=["\n"]` 默认 | `complete()` 的 `stop` 形参默认 `None`→`DEFAULT_STOP=["\n"]`（契约的超集：显式传 list 行为不变） | 主循环总是显式传 stop；裸调用回官方默认 | 📖🟢 |
| `response["choices"][0]["text"]` | chat: `choices[0].message.content`；raw: `content`；均不含停止串本身 | OpenAI 兼容字段映射；语义=官方补全文本 | 📖🟢 |
| 无 | `no_think=True` 在用户消息末尾附加 `" /no_think"`（raw 模式附加在 prompt 末尾）；qwen3 家族 CLI 默认开 | Qwen3 混合思考模型软开关（计划 §3.2） | 📖（Qwen3 约定）🟢 |
| 无（官方一次失败即崩） | 网络错误/超时/5xx/429/坏 JSON 有界重试（构造时强制 `max_retries>=3`，指数退避），耗尽抛 `LLMError`；4xx 立即抛 | 板上长跑 500 题必需；契约要求至少重试 3 次 | 🟢 |
| 无 | `health()`：GET `/health`，200→True，503/网络异常→False | 上板探活 | 🟢 |
| 无 | `LLMResult`：契约五字段 `text/prompt_tokens/completion_tokens/latency_ms/finish_reason` + 附加 `first_token_ms`（timings.prompt_ms 估算）；token 数缺省回退 `timings.prompt_n+cache_n / predicted_n`、`tokens_evaluated` | 计划要求的 token/延迟统计；字段为契约超集 | 🟢 |
| 无 | raw 模式 `stop_type` 归一化：eos/word→`stop`，limit→`length`，none→None | 与 chat 模式 finish_reason 对齐 | 📖（llama.cpp server README）🟢 |

## 3. run_react.py（notebook webthink + wrappers 合并移植）

| 官方 | 移植 | 理由 | 色 |
|---|---|---|---|
| 固定提示词（见 §0-1） | `build_base_prompt`：HotpotQA=`HOTPOTQA_INSTRUCTION + webthink_simple6`（instruction 逐字节，含 "three types: " 行尾空格）；FEVER=`webthink_simple3`，**无** instruction 前缀（FEVER.ipynb cell 4 原文如此） | 保真 | 📖🟢（prompt 文件与官方存档逐字节一致，`cmp` 核验） |
| `for i in range(1, 8)` | `MAX_STEPS=7` 两任务（见 §0-2） | 保真 | 📖 |
| 主调用 `llm(prompt + f"Thought {i}:", stop=[f"\nObservation {i}:"])`；解析失败→`llm(prompt + f"Thought {i}: {thought}\nAction {i}:", stop=[f"\n"]).strip()` | 逐字同款（run_react.py:291-307），`n_calls/n_badcalls` 计数同官方 | 保真 | 📖🟢 |
| `action[0].lower() + action[1:]` 后进 env | 同（run_react.py:310） | 保真 | 📖 |
| `obs = obs.replace('\\n', '')`（字面反斜杠+n 两字符） | 同（run_react.py:318） | 保真（官方清洗 clean_str 产物中的字面 `\n`） | 📖🟢 |
| 超步数上限未 finish → `step(env, "finish[]")` 空答案照常计分 | 同（run_react.py:354-363，`forced_finish` 标记） | 保真 | 📖 |
| `step()` 仅重试 `requests.exceptions.Timeout`（<10 次） | 重试 `OSError` 子类（urllib 超时/连接错误皆为其子类）<10 次；确定性错误（如 replay 缓存缺失）立即上抛由题级兜底捕获 | 标准库异常树等价物 | 📖🟢 |
| 空 action 时 `action[0]` IndexError → **整个 notebook 循环崩溃** | 题级 try/except：记 `error`、计 0 分、批次继续（run_react.py:364-367） | 官方是缺陷行为；长跑不能一题毁全部。**这是唯一一处有意的行为偏离**（仅影响退化输出场景） | 📖（官方会崩）🟢（偏离有测试） |
| wrappers.py `normalize_answer`/`f1_score`（:42-78） | 逐字复制（run_react.py:107-144）；HotpotQA EM/F1 同 `get_metrics`；FEVER `em=f1=reward` 官方怪癖保留（FeverWrapper :193） | 保真 | 📖🟢 |
| `HotPotQAWrapper.reset`：reset → `step('')` → reset，obs 前缀 `Question: `；FEVER `Claim: `（wrappers.py :89-99,158-168） | 同款三段式 + 前缀（run_react.py:261-274） | 保真 | 📖 |
| `LoggingWrapper` 写 `trajs/<np.random>.json`（含 observations/actions 列表） | 每步一行 `trajectories.jsonl`（完整 prompt、原始返回、截断 action、obs、token/延迟）+ `episodes.jsonl` + `results.md` 汇总 + `--resume` 断点续跑 | 计划要求的轨迹/统计产物；比官方更全（新增观测，不改变 agent 行为） | 🟢 |
| 题序：notebook 显式传洗牌后 idx（`np.random.randint` 仅在 idx=None 时用，notebook 从不触发） | 按 prepare_data 产出的官方洗牌运行序 enumerate；`--limit` 取前 N | 与官方 500 题运行序一致 | 📖🟢 |
| 数据装载（官方 notebook/wrappers 直接读文件，无独立装载层） | `load_data`：`.jsonl/.ndjson` 行解析；`.json` 先 `json.loads`，失败回退行式 jsonl（契约把 FEVER 冒烟夹具定为 `fever_smoke.json` 文件名、内容为官方 jsonl 行——纯按后缀分发曾使板上 FEVER 冒烟命令启动即崩，见 §7-2）；格式损坏仍抛原 JSON 错误 | 契约夹具名与 jsonl 内容双满足；🟢 回归测试锁定 | 🟢 |
| 无 /no_think | `--model-family qwen3` 默认 `--no-think`（`--think` 可关） | Qwen3 思考开关（计划 §3.2） | 📖（计划）🟢 |

## 4. prepare_data.py（数据准备，主机侧）

| 官方 | 移植 | 理由 | 色 |
|---|---|---|---|
| notebook 无下载代码，读仓库 `data/hotpot_dev_v1_simplified.json` | 同一文件为首选源（api.github.com 直连；梯子：pinned blob → raw(代理) → curtis.ml.cmu.edu 官方服务器；hf-mirror 仅 parquet 需 pyarrow，未实现=TODO）；全败→只出手写冒烟夹具并在 MANIFEST 标注 HAND-WRITTEN，退出码 2 | 与官方数据同一来源；失败路径如实可见 | 🟢（本机已从 github-api 直连下载成功，sha256 与首次一致） |
| `idxs=list(range(7405)); random.Random(233).shuffle(idxs)` 取前 500 | 逐字同款（prepare_data.py:151-162）；黄金值 [3687, 6238, 5388, …] 测试锁定 | 保真 | 📖🟢 |
| FEVER notebook 同一 cell（池 7405，数据 9999 行） | notebook 原文池 7405（见 §0-3）；采样行字节原样复制不重序列化 | 保真 | 📖🟢 |
| — | 冒烟夹具=官方采样前 3 条原样（`react/data/fixtures/{hotpot,fever}_smoke.json`） | 契约要求 | 🟢 |

## 5. 保真度复核修复记录（2026-10-24 复核，本节全部 🟢/📖 可溯）

复核发现 2 条高危偏差，逐条修复；修复验证过程中又发现并修复同一代码路径的第 3 条。
**修复以官方为准**：bs4 行为以真实 BeautifulSoup 4.15.0（html.parser 后端，同官方
`features="html.parser"`）差分实测 + 源码逐行核读为准。

1. **[高危] `<style>/<script>` 内容混入页面文本**（env.py `_get_text`）
   - 现象：差分微测 `<p>before<style>...</style>after words here</p>` 官方
     `get_text()='beforeafter words here'`，移植版含 CSS 文本；live 实测
     Édith Cresson 页首观测即分叉（Wikipedia IPA 模板把 `<style>` 内联在首段 `<p>` 内）。
   - 官方语义（📖 源码 bs4/builder/__init__.py `DEFAULT_STRING_CONTAINERS`、
     bs4/element.py `MAIN_CONTENT_STRING_TYPES = {NavigableString, CData}`）：
     `rt/rp/style/script/template` 五类子树的字符串是专类，默认 `get_text()` 排除。
   - 修复：`_get_text` 跳过 `_TEXT_EXCLUDED_TAGS = {style, script, template, rt, rp}` 子树。
2. **[高危] FEVER 冒烟夹具无法装载**（run_react.py `load_data` + prepare_data 产物）
   - 现象：`fever_smoke.json` 内容为 3 行官方 jsonl（契约规定该文件名），`.json`
     走 `json.load` → `JSONDecodeError('Extra data: line 2 column 1')`；
     `deploy/run_on_board.sh:106`、`deploy_board.md:99` 的板上 FEVER 冒烟命令启动即崩。
   - 修复：`.json` 先按单 JSON 文档解析，解码失败回退行式 jsonl（契约夹具名与官方
     jsonl 行 schema 双满足）；pretty-printed JSON 数组不受影响；真损坏内容仍抛原错误。
3. **[复核中发现，一并修复] bs4 纯空白串折叠规则**（env.py `_TreeBuilder`）
   - 现象：修完 1 后 live 差分仍显示全页文本分叉——侧栏 `<ul>` 的 `\n\t\t\t` 缩进串：
     官方输出无 tab，移植版原样保留。
   - 官方语义（📖 源码 bs4/__init__.py `endData` + `ASCII_SPACES="\x20\x0a\x09\x0c\x0d"`，
     4.15.0 逐行核读）：一个数据串（两标签事件之间）**全部字符** ∈ ASCII_SPACES 才折叠为
     单个 `\n`（含换行时；注意 `\r` 不算）或空格；`pre/textarea` 内不折叠；
     `\xa0`（nbsp）、`\u2009/\u200a`、`\x0b` 不折叠原样保留；混合串一律原样。
   - 修复：`_flush_data` 按上述规则实现（先逐字符成员判定，不用 `str.strip()`——后者会
     错误折叠 nbsp/hair space，修复过程中曾引入又经差分发现纠正）。
   - 验证：6 个 live 实体（Édith Cresson、Colorado orogeny、Paramore、Atlantic Records
     band、Zhou Enlai、未命中词）全页文本/相似标题/kind 与真 bs4 **逐字节全等**。
   - 连带处理：`react/zcu102/fixtures/wiki_cache_smoke/`（Colorado orogeny 条目）为旧解析器
     录制产物，删除后用修复版 auto 模式重录（5164→5151 字符）；`fixtures/wiki/cache/` 三条
     为手写 HTML 录制，经差分测试确认与官方语义一致无需重录。

回归锁定（tests/）：`test_style_script_template_invisible`、`test_whitespace_run_normalization`
（期望值逐条经真 bs4 执行校准）、`TestBs4Differential`（有 bs4 时对夹具页+构造边界用例做
逐字节差分；板卡无 bs4 时带原因跳过）、`test_load_data_jsonl_content_under_dot_json_name`、
`test_load_data_shipped_fever_smoke_fixture`。修复后全量测试（见 §6 更新）全绿。

## 6. 集成核验记录（🟢，2026-10-24 本机；复核修复后更新）

- 官方 notebook 独立取证：`curl -H "Accept: application/vnd.github.raw" https://api.github.com/repos/ysymyth/ReAct/contents/hotpotqa.ipynb?ref=master`（及 FEVER.ipynb）；提取 code cell 与 `react/zcu102/fixtures/official_notebook_code_cells.json` 逐 cell 比对**完全一致**（4/4 cell × 2 notebook）。
- 提示词副本：`cmp react/data/official-repo/react_prompts_naive.json react/zcu102/prompts/prompts_naive.json` 与 fever.json 同——**逐字节一致**。
- 全量离线测试（复核修复后最终状态）：`C:/Users/86187/.local/bin/uv.exe run --project hls4ml python react/zcu102/run_tests.py` → **ran=105 failures=0 errors=0 skipped=2，退出码 0**（跳过＝bs4 差分类无 bs4 时带原因跳过）；加差分 `--with beautifulsoup4` → **ran=105 failures=0 errors=0 skipped=0，退出码 0**；CPython 3.9.25（板卡目标版本）同命令 → **ran=105 failures=0 errors=0 skipped=2，退出码 0**。（首轮联调时为 99/99；新增 6 个回归测试后为 105。）
- CLI 冒烟（桩 llama-server，复用 tests/test_e2e_offline.py 的 StubLlamaServer；真实 env.py replay 缓存 + 真实 llm.py + 真实 CLI）：`run_react.py --task hotpotqa --data react/data/fixtures/hotpot_smoke.json --limit 1` → 退出码 0，EM=1/1，桩服务器收到 2 次 POST，stop/temperature/max_tokens/no_think 后缀逐项正确；`react/runs/smoke-integration-hotpot/` 的 trajectories.jsonl/episodes.jsonl/results.md 内容核对合理。
- CLI 冒烟·FEVER（复核修复后新增，正是原崩溃路径 = run_on_board.sh:106 的命令形态）：`run_react.py --task fever --data react/data/fixtures/fever_smoke.json --limit 1 --cache-mode replay`（Paramore 缓存已录 react/data/wiki_cache/）→ 退出码 0，EM=1/1，`Claim: ` 前缀与 webthink_simple3 提示词头正确，finish[REFUTES] 与金标签比对成功；`react/runs/smoke-integration-fever/` 产物核对合理。
- live 差分（复核修复后）：6 个 live 实体的 parse_search_response 与真实 bs4（4.15.0，html.parser）复刻官方 wikienv 解析逐字节全等（§5-3）。
- 数据产物：hotpotqa_dev_500.json=500 条、fever_dev_500.jsonl=500 行、两冒烟夹具各 3 条且=样本前 3 条（脚本核验）。

## 7. 遗留（非阻塞，上板阶段处理）

- `react/data/wiki_cache/` 录制刚起步（现 1 条：Paramore，2026-10-24 修复复核期间以修复版解析器录制；夹具级 `react/zcu102/fixtures/wiki_cache_smoke/` 另有 Colorado orogeny，已重录）。板上 T1 `--cache-mode replay` 正式跑前，须按 deploy_board.md §2.2 在主机以 `--cache-mode auto --proxy http://127.0.0.1:7897` 预录全部涉查页面（缓存缺条目时该题记 error 计 0 分，批次不中断——run_react.py:364-367）。**注意：凡在 2026-10-24 修复（§5）之前录制的 wiki_cache 条目均为旧解析器产物，须删除重录。**
- 主机无 x86 llama-server，真机联调（chat 模板效果、真 token 数、板上吞吐）留给上板（deploy_board.md §4-§6）；离线层已由桩服务器全覆盖。

## 8. 真机首跑修复：Qwen3 思考关闭改模板级（🟢2026-11-12 板上实测）

- **症状**：上板 pilot（HotpotQA 5 题，板上 llama.cpp `f5027fb` + Qwen3-0.6B-Q4_K_M）第 1 题 8 步全链路：第 1 步正常 `Search[Irene Jacob]`（真 Wikipedia 命中），第 2 步起主调 `finish_reason=length`（100 token 烧尽未见 Action），badcall 补调返回字面 `'<think>'`（2 token 即被 `stop=["\n"]` 截断）→ action=`<think>` 判 invalid，6/8 步非法、强制 finish 空答案。产物留档 `react/runs/pilot1-nothink-text-broken-n5/`。
- **根因**：原实现 `_apply_no_think` 往 prompt 末尾拼 `" /no_think"`（软开关本意），但 ReAct 协议的续写点恰在 prompt 尾（`...Thought 2:`），拼接后变成 `Thought 2: /no_think`——污染官方协议 prompt，且对 0.6B 实测抑制思考不可靠（同一 prompt 裸发/拼接均出现 `<think>` 前缀或全 token 思考烧尽、content 为空）。
- **修复**（llm.py，2026-11-12，两刀）：① chat 模式改在请求体加 `chat_template_kwargs: {"enable_thinking": false}`（Qwen3 官方 chat 模板变量：False 时给 assistant 前缀预置空 `<think></think>`，思考关闭且 **prompt 逐字节保持官方口径**）；② **字面 `" /no_think"` 拼接全面移除（含 raw 模式）**——kwarg 修完后 chat 模式仍从头再生 transcript（官方语义下照样 badcall），而同一 prompt 改 raw `/completion` 裸补全后模型精确在续写点续出 `Thought 2: …\nAction 2: Search[Stuart Bird]`（63 tok 干净命中 stop）；且裸 raw 补全实测不触发思考前缀，注入纯害无益。板上 A/B/C 实测：裸 chat prompt→思考烧尽；chat+kwarg→无思考但再生；raw→格式全对。
- **对官方协议的偏差声明**：零（prompt 内容不变；官方 text-davinci-002 本就是裸补全，raw 模式反而是最贴官方的口径——chat 模式留作模型行为对照轴）。测试同步：`test_llm.py` 三条用例改为锁定「chat 消息零污染＋kwarg 在位 / 关闭时不带 kwarg / raw 不动 prompt」；全量离线回归 ran=105 failures=0 errors=0 skipped=2（与 §6 基线一致）。
