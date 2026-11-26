#!/usr/bin/env bash
# run_on_board.sh -- board-side (ZCU102 PetaLinux) driver for ReAct smoke runs.
#
# Layout produced by deploy_board.md (bundle extracted at /opt/react):
#   /opt/react/zcu102/{env.py,llm.py,run_react.py,run_tests.py,prompts/,tests/}
#   /opt/react/data/{hotpotqa_dev_500.json,fever_dev_500.jsonl,fixtures/,wiki_cache/}
#   /opt/chipdoctor/bin/llama-server
#   /opt/chipdoctor/models/Qwen3-0.6B-Q4_K_M.gguf
#
# Usage (board, as root):
#   ./run_on_board.sh server     # start llama-server (background, idempotent)
#   ./run_on_board.sh health     # probe /health, print ok/fail
#   ./run_on_board.sh stop       # kill llama-server
#   ./run_on_board.sh test       # offline unittest suite (no LLM needed)
#   ./run_on_board.sh smoke      # 3-question smoke for both tasks (replay env)
#   ./run_on_board.sh run hotpotqa [N]   # N questions (default 100), replay env
#   ./run_on_board.sh all        # server + test + smoke
#
# Env overrides: REACT_HOME LLAMA_BIN MODEL_PATH PORT CTX THREADS SERVER_URL

set -euo pipefail

REACT_HOME="${REACT_HOME:-/opt/react}"
LLAMA_BIN="${LLAMA_BIN:-/opt/chipdoctor/bin/llama-server}"
MODEL_PATH="${MODEL_PATH:-/opt/chipdoctor/models/Qwen3-0.6B-Q4_K_M.gguf}"
PORT="${PORT:-9931}"
CTX="${CTX:-4096}"            # plan §3.3 Qwen3-0.6B row: KV f16, peak ≈1.4GB
THREADS="${THREADS:-3}"       # plan appendix B template (4× Cortex-A53, 1 core for server/agent)
SERVER_URL="${SERVER_URL:-http://127.0.0.1:$PORT}"
LOG_FILE="${LOG_FILE:-/tmp/llama-server.log}"

# Plan appendix B server convention: --host 0.0.0.0 (reachable from host PC for T2).
SERVER_ARGS=(-m "$MODEL_PATH" -c "$CTX" -t "$THREADS" --host 0.0.0.0 --port "$PORT")

health_ok() {
  python3 - "$SERVER_URL" <<'PYEOF' >/dev/null 2>&1
import sys, urllib.request
url = sys.argv[1].rstrip("/") + "/health"
with urllib.request.urlopen(url, timeout=5) as r:
    sys.exit(0 if r.status == 200 else 1)
PYEOF
}

cmd_server() {
  if health_ok; then
    echo "[ok] llama-server already healthy at $SERVER_URL"
    return 0
  fi
  for f in "$LLAMA_BIN" "$MODEL_PATH"; do
    [ -e "$f" ] || { echo "[error] missing $f (see deploy_board.md §2)"; exit 1; }
  done
  echo "[start] $LLAMA_BIN ${SERVER_ARGS[*]}"
  nohup "$LLAMA_BIN" "${SERVER_ARGS[@]}" >"$LOG_FILE" 2>&1 &
  echo $! > /tmp/llama-server.pid
  # 378MB Q4 model from SD: expect tens of seconds (🟡估算); allow 180s
  for i in $(seq 1 90); do
    if health_ok; then
      echo "[ok] llama-server healthy at $SERVER_URL (pid $(cat /tmp/llama-server.pid), log $LOG_FILE)"
      return 0
    fi
    sleep 2
  done
  echo "[error] server not healthy after 180s; tail of $LOG_FILE:" >&2
  tail -20 "$LOG_FILE" >&2 || true
  exit 1
}

cmd_health() {
  if health_ok; then
    echo "health: OK ($SERVER_URL/health)"
  else
    echo "health: FAIL ($SERVER_URL/health)"; exit 1
  fi
}

cmd_stop() {
  if [ -f /tmp/llama-server.pid ]; then
    kill "$(cat /tmp/llama-server.pid)" 2>/dev/null || true
    rm -f /tmp/llama-server.pid
    echo "[ok] stopped"
  else
    pkill -f llama-server 2>/dev/null || true
    echo "[ok] pkill issued (no pidfile)"
  fi
}

cmd_test() {
  cd "$REACT_HOME/zcu102"
  python3 run_tests.py
}

react_run() {  # $1=task $2=data file $3=limit $4=out tag, extra args in $5...
  # PROMPT_MODE 默认 raw：2026-11-12 上板 pilot 实测 Qwen3-0.6B chat 模式从头再生、
  # raw 模式精确续写（react/zcu102/PORT_NOTES.md §8）
  local task="$1" data="$2" limit="$3" tag="$4"; shift 4
  python3 "$REACT_HOME/zcu102/run_react.py" \
    --task "$task" --data "$data" --limit "$limit" \
    --server "$SERVER_URL" --model-family qwen3 \
    --prompt-mode "${PROMPT_MODE:-raw}" --cache-mode replay \
    --out "$REACT_HOME/runs/$tag" "$@"
}

cmd_smoke() {
  cmd_server
  echo "[smoke] hotpotqa fixtures x3 (replay env)"
  react_run hotpotqa "$REACT_HOME/data/fixtures/hotpot_smoke.json" 3 smoke-hotpot
  echo "[smoke] fever fixtures x3 (replay env)"
  react_run fever "$REACT_HOME/data/fixtures/fever_smoke.json" 3 smoke-fever
  echo "[smoke] done -- results under $REACT_HOME/runs/"
}

cmd_run() {
  local task="${1:?usage: run_on_board.sh run hotpotqa|fever [N]}"
  local n="${2:-100}"   # plan §6.1 board protocol = first 100 of the official 500
  case "$task" in
    hotpotqa) react_run hotpotqa "$REACT_HOME/data/hotpotqa_dev_500.json" "$n" "board-hotpot-n$n" --resume ;;
    fever)    react_run fever    "$REACT_HOME/data/fever_dev_500.jsonl"    "$n" "board-fever-n$n"    --resume ;;
    *) echo "unknown task: $task" >&2; exit 64 ;;
  esac
}

case "${1:-all}" in
  server) cmd_server ;;
  health) cmd_health ;;
  stop)   cmd_stop ;;
  test)   cmd_test ;;
  smoke)  cmd_smoke ;;
  run)    shift; cmd_run "$@" ;;
  all)    cmd_server; cmd_test; cmd_smoke ;;
  *) echo "usage: $0 {server|health|stop|test|smoke|run <task> [N]|all}" >&2; exit 64 ;;
esac
