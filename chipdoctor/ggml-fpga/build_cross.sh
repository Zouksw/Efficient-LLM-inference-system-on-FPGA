#!/usr/bin/env bash
# build_cross.sh —— 交叉构建带 ggml-fpga 后端的 aarch64 llama.cpp（方案 S10）
#
# 用法：bash chipdoctor/ggml-fpga/build_cross.sh
# 产物覆盖 build/qwen3-8b/aarch64/bin/ 下的五件（llama-bench、llama-perplexity、llama-completion、llama-quantize、
# llama-imatrix）：带后端的二进制与 S1 的不带后端版本是同一套源码加一层运行期开关，关掉后端（GGML_FPGA=0）
# 就是 CPU 路径，所以板上只需要这一份。
#
# 做的事：
#   1. 构建用的源码拷贝 build/qwen3-8b/src/llama.cpp-fpga 上打好补丁（与 check_emulation.sh 第 1 步相同）
#   2. 调 tools/qwen3_8b_toolchain_check.sh cross，在 WSL 里用 Arm GNU Toolchain 13.3.Rel1 静态构建；
#      后端目录与 v5 核模型目录在 WSL 里要换成 /mnt/ 下的路径，所以显式传 GGML_FPGA_DIR 与 GGML_FPGA_CORE_DIR
# 构建本身与日志见 build/qwen3-8b/aarch64/xbuild.out。验收在 check_cross.sh 里。
# 环境变量：JOBS（并行度，默认 4）。

set -euo pipefail

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
cd "$repo"

commit=f5027fb
upstream=$repo/chipdoctor/deploy/src/llama.cpp
here=$repo/chipdoctor/ggml-fpga
patch=$here/0001-ggml-fpga-backend.patch
src=$repo/build/qwen3-8b/src/llama.cpp-fpga

fail() { echo "FAIL: $*" >&2; exit 1; }
note() { echo "[build_cross] $*"; }

if [ ! -d "$src" ]; then
    note "克隆干净的 $commit 源码到 ${src#$repo/}（LF 换行）"
    mkdir -p "$(dirname "$src")"
    git -c core.autocrlf=false clone --quiet --no-hardlinks "$upstream" "$src"
    git -C "$src" checkout --quiet "$commit"
fi
[ "$(git -C "$src" rev-parse --short HEAD 2>/dev/null)" = "$commit" ] || fail "$src 的 HEAD 不是 $commit"
patch_w=$(cygpath -m "$patch" 2>/dev/null || echo "$patch")
git -C "$src" apply --check --cached "$patch_w" || fail "补丁不能干净地应用到 $commit"
if git -C "$src" diff --quiet; then
    git -C "$src" apply "$patch_w"
fi

repo_wsl=$(MSYS_NO_PATHCONV=1 wsl.exe -d archlinux -e wslpath -a "$(cygpath -w "$repo")" 2>/dev/null | tr -d '\r' || true)
[ -n "$repo_wsl" ] || fail "进不了 WSL 的 archlinux 发行版"

WATCH_DIRS="$here $repo/hls/gemv_k" \
LLAMA_SRC_DIR="$src" OUT_ROOT="$repo/build/qwen3-8b" JOBS="${JOBS:-4}" SKIP_CHECK=1 \
    EXTRA_CMAKE="-DGGML_FPGA=ON -DGGML_FPGA_DIR=$repo_wsl/chipdoctor/ggml-fpga -DGGML_FPGA_CORE_DIR=$repo_wsl/hls/gemv_k" \
    bash tools/qwen3_8b_toolchain_check.sh cross

note "交叉版带后端编好：build/qwen3-8b/aarch64/bin（五件）"
