# ReAct-on-ZCU102 板卡部署手册

> 标注：🟢实测（本仓库本机核验过）｜📖官方（上游文档/计划/存档原文）｜🟡估算（计划表的预估，未上板实测）
> 本手册命令在 Git Bash（主机）与 PetaLinux bash（板卡）下可用；板卡侧仅需 python3（≥3.9）标准库。

## 0. 两种运行拓扑

| 拓扑 | LLM 推理 | agent 循环 + Wikipedia 环境 | 用途 |
|---|---|---|---|
| **T1 全栈板上** | 板上 llama-server | 板上 python3（`--cache-mode replay`，离线回放缓存） | 不接主机也能跑的最小闭环 |
| **T2 主力** | 板上 llama-server（`--host 0.0.0.0`） | 主机 python3（`--server http://<板IP>:9931`，环境可 live/auto） | 全部主实验（react 方案 §3.1） |

## 1. 前提条件

- 板卡：ZCU102，PetaLinux 镜像已启动，root 登录；以太网或 UART 可达；IP 获取见
  `docs/archive/zcu102-board-bringup-guide.md` T6（`udhcpc` / `ip addr`）。📖官方
- 板上 python3 ≥ 3.9 核验：`python3 -c "import sys; print(sys.version)"`。📖react 方案 §3.1（T1 降级条款：无 python3 则 T1 不可用）
  - 🟢镜像侧已核验（2026-10-26）：image.ub 重出加入 python3 3.12.12（RR6 补齐，见 bringup-guide §1.1），`tools/verify_fit_python3.py` PASS；板上实测命令照本条执行
- 主机：Git Bash（bash/tar/scp/sha256sum/md5sum），能构建 `uv run --project hls4ml python`（或任何 python≥3.9）。
- 不需要板上有 curl：探活用 python3 one-liner（见 §6）。

## 2. 主机侧准备（数据与打包）

```bash
cd /f/FPGA   # 仓库根

# 2.1 数据准备（官方采样协议；🟢2026-10-24 已在本机跑通，产物已入库 react/data/）
C:/Users/86187/.local/bin/uv.exe run --project hls4ml python react/zcu102/prepare_data.py --task hotpotqa
C:/Users/86187/.local/bin/uv.exe run --project hls4ml python react/zcu102/prepare_data.py --task fever
#   产物：react/data/hotpotqa_dev_500.json、fever_dev_500.jsonl、fixtures/{hotpot,fever}_smoke.json
#   采样协议：notebook 原文 idxs=list(range(7405)); random.Random(233).shuffle → 前 500（🟢已核对
#   hotpotqa.ipynb 与 FEVER.ipynb 原文；注意 FEVER notebook 原文也是 range(7405)，与 react 方案附录A
#   『FEVER 9,999』表述不一致，以 notebook 为准，详见 react/data/MANIFEST.md）

# 2.2 （T1 必需）wiki_cache 录制：在主机先用 --cache-mode auto 跑出真实动作序列，
#     env 模块会把 Wikipedia 响应录进 react/data/wiki_cache/（en.wikipedia.org 需代理：
#     --proxy http://127.0.0.1:7897）。无缓存时板上 replay 只能命中夹具级条目。
#     ⚠️ 2026-10-24 保真度修复（PORT_NOTES §5）之前录制的条目为旧解析器产物，须删除重录。
#
#     (a) 指定实体直录（无需板卡/LLM；夹具即此法录制，🟢2026-10-25 实测可用）：
C:/Users/86187/.local/bin/uv.exe run --project hls4ml python - <<'EOF'
import sys; sys.path.insert(0, "react/zcu102")
import env
w = env.WikiEnv(cache_dir="react/data/wiki_cache", mode="auto", proxy="http://127.0.0.1:7897")
w.reset(); w.step("search[Édith Cresson]")   # 换成要录的实体；逐条执行
EOF
#     (b) 正式级（覆盖模型真实搜索的全部实体）：等板卡可达后，按 §6 的 T2 主机命令
#     以 --cache-mode auto 跑一遍同题单（LLM=板上 llama-server，环境走真 Wikipedia 并录制），
#     缓存自动累积进 react/data/wiki_cache/，随后重打包 §2.3 再上板 replay。
#     ★ (b)+§2.3+§3 一键代劳（2026-10-27 新增，预检/打包路径已实测）：
#     bash react/zcu102/deploy/record_and_repack.sh --server http://<板IP>:9931
#     （--check 只预检；--skip-run 只重打包；完成后打印可直接粘贴的 scp/板上命令）

# 2.3 打包（代码+prompts+数据+wiki_cache → 一个 tar；--with-model 附带二进制+模型 tar）
bash react/zcu102/deploy/pack_board.sh --with-model
#   产物：react/zcu102/deploy/out/react-zcu102-<ts>.tar.gz（+ react-zcu102-model-<ts>.tar.gz）
#   脚本会打印 sha256 与 md5（对照下表）
```

| 件 | 校验值 | 来源 |
|---|---|---|
| llama-server（aarch64 静态） | md5 `eae9302aa5755ebba384ed1971a783ba`，19,762,576 B | 🟢 `chipdoctor/deploy/out/aarch64-master/BUILD-INFO.md`（llama.cpp `f5027fb`，2026-10-23 交叉构建，全静态） |
| Qwen3-0.6B-Q4_K_M.gguf | md5 `45349ac9dec6a388775cbd720be5f8df`，396,705,472 B | 🟢 `chipdoctor/models/MANIFEST.md` |
| hotpotqa_dev_500.json / fever_dev_500.jsonl | 见 `react/data/MANIFEST.md` sha256 | 🟢 本机生成 |

## 3. 传输与解压

```bash
# 主机 → 板卡（BOARD_IP 按实际填；示例用户 root）
BOARD=root@192.168.1.10

# 3.1 静态件与模型（一次性）
scp react/zcu102/deploy/out/react-zcu102-model-<ts>.tar.gz $BOARD:/tmp/
ssh $BOARD 'mkdir -p /opt/chipdoctor && tar -xzf /tmp/react-zcu102-model-<ts>.tar.gz -C /opt/chipdoctor \
            && chmod +x /opt/chipdoctor/bin/llama-server \
            && md5sum /opt/chipdoctor/bin/llama-server /opt/chipdoctor/models/Qwen3-0.6B-Q4_K_M.gguf'

# 3.2 ReAct 代码+数据包
scp react/zcu102/deploy/out/react-zcu102-<ts>.tar.gz $BOARD:/tmp/
ssh $BOARD 'mkdir -p /opt/react && tar -xzf /tmp/react-zcu102-<ts>.tar.gz -C /opt/react'
# 解包后布局：/opt/react/zcu102/{env.py,llm.py,run_react.py,run_tests.py,prompts/,tests/}
#             /opt/react/data/{hotpotqa_dev_500.json,fever_dev_500.jsonl,fixtures/,wiki_cache/}
```

md5 输出与 §2 表一致方可继续。

## 4. 板上启动 llama-server（react 方案附录 B 口径）

```bash
# 板卡（root）。Qwen3-0.6B 行参数：-c 4096（KV f16，ReAct 峰值 ≈1.4GB 🟡估算），-t 3（4×A53 留 1 核给 agent），
# --host 0.0.0.0 --port 9931（📖react 方案附录B/§3.1：T2 需从主机可达）
/opt/chipdoctor/bin/llama-server \
  -m /opt/chipdoctor/models/Qwen3-0.6B-Q4_K_M.gguf \
  -c 4096 -t 3 --host 0.0.0.0 --port 9931 &
# 或直接用驱动脚本（含探活等待/日志）：/opt/react/zcu102/deploy/run_on_board.sh server
```

> Qwen3-0.6B 是混合思考模型：`run_react.py` 对 `--model-family qwen3` 默认 `--no_think`
> （用户消息尾附加 ` /no_think`，📖react 方案 §3.2），无需手动处理。
> 内存监控：`grep VmHWM /proc/$(pgrep llama-server)/status`（对照 §3.3 预算表）。

## 5. T1：全栈板上（离线回放）

```bash
# 板卡（root），一键：起服务 → 离线单测 → 双任务 3 题冒烟
/opt/react/zcu102/deploy/run_on_board.sh all

# 等价的显式命令序列：
cd /opt/react/zcu102 && python3 run_tests.py                       # 离线单测，退出码即结果
python3 /opt/react/zcu102/run_react.py \
  --task hotpotqa --data /opt/react/data/fixtures/hotpot_smoke.json --limit 3 \
  --server http://127.0.0.1:9931 --model-family qwen3 --prompt-mode chat \
  --cache-mode replay --out /opt/react/runs/smoke-hotpot
python3 /opt/react/zcu102/run_react.py \
  --task fever --data /opt/react/data/fixtures/fever_smoke.json --limit 3 \
  --server http://127.0.0.1:9931 --model-family qwen3 --prompt-mode chat \
  --cache-mode replay --out /opt/react/runs/smoke-fever

# 正式跑（react 方案 §6.1 板上题单＝官方 500 的前 100）：
/opt/react/zcu102/deploy/run_on_board.sh run hotpotqa 100    # = --limit 100 --cache-mode replay --resume
/opt/react/zcu102/deploy/run_on_board.sh run fever 100
```

说明：板上环境只能 `--cache-mode replay`（PetaLinux 无外网路径时缓存缺条目会报错，
这是设计行为——先用主机 auto 模式把 100 题涉及页面录全再上板）。冒烟题只有 3 条，
`fixtures/` + `wiki_cache/` 夹具录制齐后即可离线闭环。

## 6. T2：板卡 llama-server + 主机 agent 循环（主力形态）

```bash
# 板卡：同 §4 启动（--host 0.0.0.0 已保证主机可达）；确认健康：
python3 -c "import urllib.request;print(urllib.request.urlopen('http://127.0.0.1:9931/health',timeout=5).status)"

# 主机（Git Bash）：--server 指向板卡 IP，环境可用 live/auto（en.wikipedia.org 需代理则加 --proxy）
C:/Users/86187/.local/bin/uv.exe run --project hls4ml python react/zcu102/run_react.py \
  --task hotpotqa --data react/data/hotpotqa_dev_500.json --limit 100 \
  --server http://<板IP>:9931 --model-family qwen3 --prompt-mode chat \
  --cache-mode auto --proxy http://127.0.0.1:7897 \
  --out react/runs/host-hotpot-qwen3-0.6b --resume
```

冒烟请求（验证 chat 通道，任一侧执行）：

```bash
python3 - <<'EOF'
import json, urllib.request
req = urllib.request.Request(
    "http://127.0.0.1:9931/v1/chat/completions",
    data=json.dumps({"messages":[{"role":"user","content":"1+1=?"}],
                     "max_tokens":8, "temperature":0}).encode(),
    headers={"Content-Type": "application/json"})
print(json.load(urllib.request.urlopen(req, timeout=30))["choices"][0]["message"]["content"])
EOF
```

## 7. 排障

| 症状 | 处置 |
|---|---|
| `run_on_board.sh server` 180s 未就绪 | `tail -20 /tmp/llama-server.log`；模型 378MB 从 SD 加载需几十秒（🟡估算），失败多为模型路径/SD 读错 |
| 端口被占 | `ss -ltnp \| grep 9931`（或改 `PORT=9932 ./run_on_board.sh ...`，`SERVER_URL` 同步覆盖） |
| 内存吃紧 | 换更小 ctx：`CTX=2048 ./run_on_board.sh server`；⚠️ ctx 2048 档才需截 prompt（📖react 方案 §3.3） |
| replay 报缓存缺失 | 缺哪条录哪条：主机 auto 模式重跑该题（缓存键＝搜索实体），再重新打包 §2.3 |
| decode 过慢 | 预期 5–10 tok/s（🟡react 方案 §3.3，未上板实测）；先看 `--threads` 是否 3、`VmHWM` 是否贴近 4GB |
| 主机连不上板（T2） | 板侧 `--host 0.0.0.0` 未加？主机 ping 通但 9931 拒绝 → 防火墙/服务未起 |

## 8. 产物回收

```bash
scp -r root@<板IP>:/opt/react/runs/* react/runs/board/   # 轨迹 JSONL + results.md 回主机归档
```
