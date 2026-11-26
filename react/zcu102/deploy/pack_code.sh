#!/usr/bin/env bash
# pack_code.sh —— ReAct 实现代码纯代码包（分享/归档用，不含模型与实验产物）。
#
# 与 pack_board.sh 的分工：
#   pack_board.sh  → 板上部署包（/opt/react 布局，可选 --with-model 出 395MB 模型包）
#   pack_code.sh   → 代码交付包：实现 + 测试 + 夹具 + 部署/录制脚本 + 题集与已录缓存，
#                    解包即得完整 react/ 子树（结构与仓库一致），离线可跑全部单测。
#
# 内容（相对 <repo>/react/，包内保留 react/ 这层——env.py 的默认缓存目录等
#       路径契约以 react/data/wiki_cache 结尾，丢层会让离线单测失败）：
#   PACKAGE.md                 本包清单（生成时写入）
#   react/zcu102/{env,llm,run_react,run_tests,prepare_data}.py
#   react/zcu102/prompts/      官方提示库（hotpotqa/fever 少样本）
#   react/zcu102/tests/        105 项离线单测（协议保真/环境/客户端/端到端）
#   react/zcu102/fixtures/     官方 notebook 代码单元格 + wiki HTML/缓存夹具
#   react/zcu102/deploy/       pack_board.sh record_and_repack.sh run_on_board.sh deploy_board.md
#   react/zcu102/{README,PORT_NOTES}.md
#   react/data/{hotpotqa_dev_500.json,fever_dev_500.jsonl,fixtures/,wiki_cache/,MANIFEST.md}
#
# 明确不含：zcu102/deploy/out/（历次打包产物，~790MB）、runs/（实验轨迹）、
#           data/{downloads,official-repo}/（溯源原件，来源见 data/MANIFEST.md）、
#           __pycache__ / *.pyc
#
# 用法：bash react/zcu102/deploy/pack_code.sh
# 输出：react/zcu102/deploy/out/react-zcu102-code-<ts>.tar.gz + 同名 .zip（各附 sha256）

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REACT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"          # <repo>/react
OUT_DIR="$SCRIPT_DIR/out"
TS="$(date +%Y%m%d-%H%M%S)"
PKG_ROOT="react-zcu102-code-$TS"
TARBALL="$OUT_DIR/$PKG_ROOT.tar.gz"
ZIPFILE="$OUT_DIR/$PKG_ROOT.zip"
STAGE="$OUT_DIR/stage-code-$TS"

# ---- 成员口径（与实现现状对账；缺必需项直接失败） --------------------------
REQUIRED=(
  zcu102/env.py
  zcu102/llm.py
  zcu102/run_react.py
  zcu102/run_tests.py
  zcu102/prompts
  zcu102/tests
  zcu102/fixtures
  data/fixtures
)
OPTIONAL=(
  zcu102/prepare_data.py
  zcu102/deploy/pack_board.sh
  zcu102/deploy/record_and_repack.sh
  zcu102/deploy/run_on_board.sh
  zcu102/deploy/deploy_board.md
  zcu102/README.md
  zcu102/PORT_NOTES.md
  data/hotpotqa_dev_500.json
  data/fever_dev_500.jsonl
  data/wiki_cache
  data/MANIFEST.md
)

MEMBERS=()
MISSING=()
add_if_exists() {  # $1=react/ 相对路径, $2=required(1)/optional(0)
  if [ -e "$REACT_DIR/$1" ]; then
    MEMBERS+=("$1")
  elif [ "$2" = "1" ]; then
    MISSING+=("$1")
  else
    echo "[warn] optional member missing, skipped: $1" >&2
  fi
}
for f in "${REQUIRED[@]}"; do add_if_exists "$f" 1; done
for f in "${OPTIONAL[@]}";  do add_if_exists "$f" 0; done

if [ "${#MISSING[@]}" -gt 0 ]; then
  echo "[error] required members missing:" >&2
  printf '        %s\n' "${MISSING[@]}" >&2
  exit 1
fi

# ---- 暂存树（tar/zip 同源，保证两格式内容一致） ----------------------------
mkdir -p "$OUT_DIR" "$STAGE/$PKG_ROOT/react"
for m in "${MEMBERS[@]}"; do
  mkdir -p "$STAGE/$PKG_ROOT/react/$(dirname "$m")"
  cp -r "$REACT_DIR/$m" "$STAGE/$PKG_ROOT/react/$m"
done
find "$STAGE" -name '__pycache__' -type d -prune -exec rm -rf {} + 2>/dev/null || true
find "$STAGE" -name '*.pyc' -delete 2>/dev/null || true

# ---- PACKAGE.md：包内自说明清单 --------------------------------------------
{
  echo "# ReAct on ZCU102 代码包（$PKG_ROOT）"
  echo
  echo "- 生成：\`bash react/zcu102/deploy/pack_code.sh\`（源树 <repo>/react，$(date +%F)）"
  echo "- 定位：Yao et al. ICLR 2023 ReAct（HotpotQA/Fever）在 ZCU102 + Qwen3-0.6B 上的"
  echo "  忠实复现实现；协议口径与逐条对账见 \`react/zcu102/PORT_NOTES.md\`，使用总览见 \`react/zcu102/README.md\`。"
  echo "- 布局：包内保留 react/ 这层，与仓库逐位置一致（可直接并回仓库或对照修改）。"
  echo
  echo "## 内容"
  echo
  echo "| 路径 | 说明 |"
  echo "| --- | --- |"
  echo "| \`react/zcu102/env.py\` | Wikipedia 环境（search/lookup/finish）＋wiki_cache 录制/回放 |"
  echo "| \`react/zcu102/llm.py\` | llama-server 客户端：raw(/completion) 与 chat(/v1/chat/completions) 双模式 |"
  echo "| \`react/zcu102/run_react.py\` | ReAct 主循环（官方提示/stop/解析/badcall 重提示词） |"
  echo "| \`react/zcu102/run_tests.py\` \`react/zcu102/tests/\` | 离线单测入口与 105 项用例（仅标准库） |"
  echo "| \`react/zcu102/prompts/\` | 官方少样本提示库（6-hot hotpotqa / 4-shot fever） |"
  echo "| \`react/zcu102/fixtures/\` | 官方 notebook 代码单元格（移植对账基准）＋wiki HTML/缓存夹具 |"
  echo "| \`react/zcu102/deploy/\` | 上板/录制脚本与手册（pack_board / record_and_repack / run_on_board） |"
  echo "| \`react/data/\` | 题集（hotpot/fever dev500）、冒烟集、已录 wiki_cache、数据溯源 MANIFEST |"
  echo
  echo "## 快速自检（无需板/网络/模型）"
  echo
  echo '    cd react/zcu102 && python run_tests.py    # 期望 105 通过 / 2 skip（skip 项需 beautifulsoup4）'
  echo
  echo "## 跑实验（需另行准备 llama-server + Qwen3-0.6B gguf）"
  echo
  echo "- T2 录制（板上推理＋主机 Wikipedia）：\`bash react/zcu102/deploy/record_and_repack.sh --server http://<板IP>:9931\`"
  echo "- T1 回放（全上板）：板上 \`react/zcu102/deploy/run_on_board.sh all\`（细节见 deploy_board.md）"
  echo "- 模型/二进制不在本包内：\`bash react/zcu102/deploy/pack_board.sh --with-model\` 另出部署包"
  echo
  echo "## 不含（按需从仓库另取）"
  echo
  echo "- \`react/runs/\` 实验轨迹与结果；\`react/data/{downloads,official-repo}\` 溯源原件；\`react/zcu102/deploy/out/\` 历次打包产物"
} > "$STAGE/$PKG_ROOT/PACKAGE.md"

# ---- tar.gz ----------------------------------------------------------------
tar -czf "$TARBALL" -C "$STAGE" "$PKG_ROOT"
echo "[ok] tar.gz: $TARBALL ($(wc -c < "$TARBALL") bytes)"
echo "      sha256: $(sha256sum "$TARBALL" | cut -d' ' -f1)"

# ---- zip（优先 zip，退化 PowerShell Compress-Archive） ---------------------
if command -v zip >/dev/null 2>&1; then
  (cd "$STAGE" && zip -qr "$ZIPFILE" "$PKG_ROOT")
elif command -v powershell.exe >/dev/null 2>&1; then
  powershell.exe -NoProfile -Command \
    "Compress-Archive -Path (Join-Path '$(cygpath -w "$STAGE")' '$PKG_ROOT') -DestinationPath '$(cygpath -w "$ZIPFILE")' -Force"
else
  echo "[warn] 无 zip / powershell 可用，跳过 .zip（tar.gz 已生成）" >&2
fi
if [ -e "$ZIPFILE" ]; then
  echo "[ok] zip:    $ZIPFILE ($(wc -c < "$ZIPFILE") bytes)"
  echo "      sha256: $(sha256sum "$ZIPFILE" | cut -d' ' -f1)"
fi

rm -rf "$STAGE"
echo "[done] 解包验证：tar -xzf $PKG_ROOT.tar.gz && cd $PKG_ROOT/react/zcu102 && python run_tests.py"
