#!/usr/bin/env bash
# record_and_repack.sh —— D-day 主机侧一键桥（react/zcu102/deploy/deploy_board.md §2.2(b) → §2.3 → §3.2）
#
# 把 wiki_cache 录制＋重打包＋上板传输三段手工流程压成一条命令：
#   1) T2 首跑：板上 llama-server 推理，主机 agent 循环以 --cache-mode auto 跑同题单，
#      env 模块顺带把真实动作序列涉及的 Wikipedia 响应录进 react/data/wiki_cache/；
#   2) bash react/zcu102/deploy/pack_board.sh --with-model 重打包（收进 wiki_cache 与最新代码）；
#   3) 打印可直接粘贴的 scp / 板上解压 / md5 对照命令（deploy_board.md §3）。
#
# 前提：板已启动，llama-server 已按 deploy_board.md §4 起好（--host 0.0.0.0 --port 9931），
#       主机能访问 en.wikipedia.org（经 --proxy，默认 http://127.0.0.1:7897）。
#
# 用法（Git Bash，仓库根或任意目录均可）：
#   bash react/zcu102/deploy/record_and_repack.sh --server http://<板IP>:9931 [选项]
# 选项：
#   --board root@<板IP>   scp 目标（缺省从 --server 推导 root@<host>）
#   --limit 100           每任务题数（正式级=100，冒烟可给 3）
#   --tasks hotpotqa,fever 要录制/跑的任务子集
#   --skip-run            跳过录制只重打包（如补录个别实体后只差打包）
#   --check               只做预检（不录制不打包），可不给 --server
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
cd "$REPO_ROOT"

SERVER=""; BOARD=""; LIMIT=100; TASKS="hotpotqa,fever"; SKIP_RUN=0; CHECK=0
while [ $# -gt 0 ]; do
  case "$1" in
    --server)   SERVER="$2"; shift 2 ;;
    --board)    BOARD="$2"; shift 2 ;;
    --limit)    LIMIT="$2"; shift 2 ;;
    --tasks)    TASKS="$2"; shift 2 ;;
    --skip-run) SKIP_RUN=1; shift ;;
    --check)    CHECK=1; shift ;;
    *) echo "未知参数：$1（见脚本头注释）"; exit 1 ;;
  esac
done

PROXY="${PROXY:-http://127.0.0.1:7897}"
# 2026-11-12 上板 pilot 裁决：Qwen3-0.6B 在 chat 模式从头再生 transcript（badcall 翻倍），
# raw 模式精确续写（0 invalid，PORT_NOTES §8）——默认改 raw，对照实验可用 PROMPT_MODE=chat 覆盖
PROMPT_MODE="${PROMPT_MODE:-raw}"
UV_BIN="${UV_BIN:-}"
if [ -z "$UV_BIN" ]; then
  if command -v uv >/dev/null 2>&1; then UV_BIN="uv"
  elif [ -x "C:/Users/86187/.local/bin/uv.exe" ]; then UV_BIN="C:/Users/86187/.local/bin/uv.exe"
  else echo "✗ 未找到 uv（可 export UV_BIN= 指定路径）"; exit 1; fi
fi

data_of() { case "$1" in hotpotqa) echo "react/data/hotpotqa_dev_500.json" ;; fever) echo "react/data/fever_dev_500.jsonl" ;; esac; }

# ---- 预检（--check 或正常运行前都执行） ----
echo "== 预检 =="
echo "  uv：$("$UV_BIN" --version)"
FAIL=0
[ -f react/zcu102/run_react.py ]        || { echo "✗ 缺 react/zcu102/run_react.py"; FAIL=1; }
[ -f react/zcu102/deploy/pack_board.sh ] || { echo "✗ 缺 pack_board.sh"; FAIL=1; }
[ -d react/data/wiki_cache ]            || { echo "✗ 缺 react/data/wiki_cache/"; FAIL=1; }
for t in ${TASKS//,/ }; do
  d=$(data_of "$t")
  if [ -n "$d" ] && [ -f "$d" ]; then echo "  ✓ 数据 $d"; else echo "✗ 缺 $d（任务 $t）"; FAIL=1; fi
done
[ $FAIL -eq 0 ] || exit 1
CACHE_BEFORE=$(ls react/data/wiki_cache | wc -l)
echo "  ✓ wiki_cache 现有 ${CACHE_BEFORE} 条"

if [ $CHECK -eq 1 ]; then
  if [ -n "$SERVER" ]; then
    "$UV_BIN" run --project hls4ml python -c "import urllib.request;print('  ✓ 服务健康 /health →', urllib.request.urlopen('$SERVER/health', timeout=5).status)"
  else
    echo "  （未给 --server，跳过服务健康检查）"
  fi
  echo "预检通过，未执行录制/打包。"
  exit 0
fi

if [ $SKIP_RUN -eq 0 ] && [ -z "$SERVER" ]; then
  echo "✗ 录制需要 --server http://<板IP>:9931（只重打包用 --skip-run；只预检用 --check）"
  exit 1
fi
if [ -n "$SERVER" ]; then
  "$UV_BIN" run --project hls4ml python -c "import urllib.request;print('  ✓ 服务健康 /health →', urllib.request.urlopen('$SERVER/health', timeout=5).status)"
fi
[ -n "$BOARD" ] || BOARD="root@${SERVER#http://}"; BOARD="${BOARD%:*}"

# ---- ① T2 首跑录制 ----
if [ $SKIP_RUN -eq 1 ]; then
  echo "== 跳过录制（--skip-run），直接重打包 =="
else
  for t in ${TASKS//,/ }; do
    d=$(data_of "$t")
    echo "== T2 录制：task=$t limit=$LIMIT server=$SERVER mode=$PROMPT_MODE（auto＋proxy，--resume 可续） =="
    "$UV_BIN" run --project hls4ml python react/zcu102/run_react.py \
      --task "$t" --data "$d" --limit "$LIMIT" \
      --server "$SERVER" --model-family qwen3 --prompt-mode "$PROMPT_MODE" \
      --cache-mode auto --proxy "$PROXY" \
      --out "react/runs/host-${t}-qwen3-0.6b" --resume
  done
  CACHE_AFTER=$(ls react/data/wiki_cache | wc -l)
  echo "wiki_cache：${CACHE_BEFORE} → ${CACHE_AFTER} 条（+$((CACHE_AFTER - CACHE_BEFORE))）"
  if [ "$CACHE_AFTER" -le "$CACHE_BEFORE" ]; then
    echo "⚠️ 录制后缓存条数未增加——检查上方运行输出（代理是否可达？板上是否 400？）后重试。"
    exit 1
  fi
fi

# ---- ② 重打包 ----
echo "== 重打包 pack_board.sh --with-model =="
bash react/zcu102/deploy/pack_board.sh --with-model

CODE_TAR=$(ls -t react/zcu102/deploy/out/react-zcu102-2*.tar.gz | grep -v model | head -1)
MODEL_TAR=$(ls -t react/zcu102/deploy/out/react-zcu102-model-2*.tar.gz | head -1)
echo
echo "== ③ 上板传输（可直接粘贴；BOARD=$BOARD） =="
cat <<EOF
  scp "$MODEL_TAR" "$BOARD":/tmp/
  ssh "$BOARD" 'mkdir -p /opt/chipdoctor && tar -xzf /tmp/$(basename "$MODEL_TAR") -C /opt/chipdoctor \\
      && chmod +x /opt/chipdoctor/bin/llama-server \\
      && md5sum /opt/chipdoctor/bin/llama-server /opt/chipdoctor/models/Qwen3-0.6B-Q4_K_M.gguf'
  scp "$CODE_TAR" "$BOARD":/tmp/
  ssh "$BOARD" 'mkdir -p /opt/react && tar -xzf /tmp/$(basename "$CODE_TAR") -C /opt/react'
  # 板上 md5 对照期望：llama-server eae9302aa5755ebba384ed1971a783ba / Qwen3-0.6B 45349ac9dec6a388775cbd720be5f8df
EOF
echo
echo "两 tar 校验值（存档对照用）："
md5sum "$CODE_TAR" "$MODEL_TAR"
echo
echo "完成后板上即可跑 T1 replay：/opt/react/zcu102/deploy/run_on_board.sh all（deploy_board.md §5）。"
