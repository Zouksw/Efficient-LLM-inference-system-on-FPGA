#!/usr/bin/env bash
# pack_board.sh -- host-side packaging of the ReAct-on-ZCU102 bundle.
#
# Packs (relative to <repo>/react/, so the tar extracts into a single
# /opt/react/{zcu102,data} tree on the board):
#   zcu102/env.py llm.py run_react.py run_tests.py prepare_data.py
#   zcu102/prompts/ zcu102/tests/ deploy/run_on_board.sh
#   data/hotpotqa_dev_500.json data/fever_dev_500.jsonl data/fixtures/
#   data/wiki_cache/            (optional: E0 recording, needed for replay)
#
# With --with-model it also packs a second tar (board layout /opt/chipdoctor):
#   bin/llama-server            (chipdoctor/deploy/out/aarch64-master, static aarch64)
#   models/Qwen3-0.6B-Q4_K_M.gguf
#
# Usage:  bash react/zcu102/deploy/pack_board.sh [--with-model] [--allow-missing]
#   --allow-missing  downgrade missing required files to warnings (dry-run
#                    while sibling modules are still being written)
#
# Output: react/zcu102/deploy/out/react-zcu102-<ts>.tar.gz (+ sha256)

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REACT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"          # <repo>/react
REPO_ROOT="$(cd "$REACT_DIR/.." && pwd)"
OUT_DIR="$SCRIPT_DIR/out"
TS="$(date +%Y%m%d-%H%M%S)"
BUNDLE="$OUT_DIR/react-zcu102-$TS.tar.gz"
MODEL_TAR="$OUT_DIR/react-zcu102-model-$TS.tar.gz"

WITH_MODEL=0
ALLOW_MISSING=0
for arg in "$@"; do
  case "$arg" in
    --with-model)   WITH_MODEL=1 ;;
    --allow-missing) ALLOW_MISSING=1 ;;
    *) echo "unknown flag: $arg" >&2; exit 64 ;;
  esac
done

mkdir -p "$OUT_DIR"

# ---- code + prompts (REQUIRED; owned by sibling modules) -------------------
REQUIRED_FILES=(
  zcu102/env.py
  zcu102/llm.py
  zcu102/run_react.py
  zcu102/run_tests.py
  zcu102/prompts
  zcu102/fixtures          # offline test fixtures (wiki HTML samples, recorded cache)
)
OPTIONAL_FILES=(
  zcu102/prepare_data.py
  zcu102/tests
  zcu102/deploy/run_on_board.sh
  zcu102/deploy/deploy_board.md
  zcu102/PORT_NOTES.md
)

# ---- data (REQUIRED; produced by prepare_data.py on this host) -------------
REQUIRED_DATA=(
  data/hotpotqa_dev_500.json
  data/fever_dev_500.jsonl
  data/fixtures
)
OPTIONAL_DATA=(
  data/wiki_cache          # E0 recording; needed for --cache-mode replay
  data/MANIFEST.md
)

MEMBERS=()
MISSING=()

add_if_exists() {  # $1=repo-relative path, $2=required(1)/optional(0)
  if [ -e "$REACT_DIR/$1" ]; then
    MEMBERS+=("$1")
  else
    if [ "$2" = "1" ]; then
      MISSING+=("$1")
    else
      echo "[warn] optional member missing, skipped: $1" >&2
    fi
  fi
}

for f in "${REQUIRED_FILES[@]}" "${REQUIRED_DATA[@]}"; do add_if_exists "$f" 1; done
for f in "${OPTIONAL_FILES[@]}" "${OPTIONAL_DATA[@]}"; do add_if_exists "$f" 0; done

if [ "${#MISSING[@]}" -gt 0 ]; then
  echo "[error] required members missing:" >&2
  printf '        %s\n' "${MISSING[@]}" >&2
  if [ "$ALLOW_MISSING" = "1" ]; then
    echo "[warn] --allow-missing: packing anyway (bundle is NOT complete)" >&2
  else
    exit 1
  fi
fi

if [ "${#MEMBERS[@]}" -eq 0 ]; then
  echo "[error] nothing to pack" >&2
  exit 1
fi

echo "[pack] members:"
printf '        %s\n' "${MEMBERS[@]}"

tar -czf "$BUNDLE" -C "$REACT_DIR" "${MEMBERS[@]}"
echo "[ok] bundle: $BUNDLE ($(wc -c < "$BUNDLE") bytes)"
if command -v sha256sum >/dev/null 2>&1; then
  echo "      sha256: $(sha256sum "$BUNDLE" | cut -d' ' -f1)"
fi

if [ ! -e "$REACT_DIR/data/wiki_cache" ]; then
  echo "[note] data/wiki_cache absent: board --cache-mode replay will only find"
  echo "       fixture-level cache entries; record cache first (host run with"
  echo "       --cache-mode auto) or run the board in live/auto mode."
fi

# ---- optional artifacts tar (llama-server + smoke model) --------------------
if [ "$WITH_MODEL" = "1" ]; then
  LLAMA_BIN="$REPO_ROOT/chipdoctor/deploy/out/aarch64-master/llama-server"
  MODEL="$REPO_ROOT/chipdoctor/models/Qwen3-0.6B-Q4_K_M.gguf"
  STAGE="$OUT_DIR/stage-$TS"
  mkdir -p "$STAGE/bin" "$STAGE/models"
  for f in "$LLAMA_BIN" "$MODEL"; do
    [ -e "$f" ] || { echo "[error] --with-model: missing $f" >&2; exit 1; }
  done
  cp "$LLAMA_BIN" "$STAGE/bin/llama-server"
  cp "$MODEL"    "$STAGE/models/$(basename "$MODEL")"
  echo "[md5] $(md5sum "$LLAMA_BIN" | cut -d' ' -f1)  llama-server (BUILD-INFO: eae9302aa5755ebba384ed1971a783ba)"
  echo "[md5] $(md5sum "$MODEL" | cut -d' ' -f1)  $(basename "$MODEL") (MANIFEST: 45349ac9dec6a388775cbd720be5f8df)"
  tar -czf "$MODEL_TAR" -C "$STAGE" bin models
  echo "[ok] model tar: $MODEL_TAR ($(wc -c < "$MODEL_TAR") bytes) -- extract at /opt/chipdoctor"
  rm -rf "$STAGE"
fi

echo "[done] next: see deploy_board.md section 3 (scp + board steps)"
