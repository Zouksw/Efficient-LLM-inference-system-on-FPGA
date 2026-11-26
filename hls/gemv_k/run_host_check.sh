#!/usr/bin/env bash
# run_host_check.sh —— v5 K-quant GEMV 核可移植模型与 llama.cpp 通用内核逐位对拍（方案 S4 的第 ① 项）
#
# 用法：bash hls/gemv_k/run_host_check.sh
# 通过时最后一行是 GEMV_K_HOST_CHECK PASSED，退出码 0；任何不一致都打印明细并退出非零。
#
# 参照是 llama.cpp（commit f5027fb）的通用标量内核：ggml/src/ggml-cpu/quants.c 的四个
# ggml_vec_dot_*_K_q8_K_generic 与 ggml/src/ggml-quants.c 的 quantize_row_q8_K_ref。检查程序里照抄了它们，
# 开跑前先核对这几段源码的指纹，上游改了就报「参照漂移」。
# 环境变量：LLAMA_SRC（llama.cpp 源码树，默认 chipdoctor/deploy/src/llama.cpp）、GXX（C++ 编译器，默认 g++）、
#            EXTRA_CXXFLAGS（追加的编译旗标）。

set -euo pipefail

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
cd "$repo"

llama_src=${LLAMA_SRC:-$repo/chipdoctor/deploy/src/llama.cpp}
gxx=${GXX:-g++}
quants_c=$llama_src/ggml/src/ggml-cpu/quants.c
ggml_quants_c=$llama_src/ggml/src/ggml-quants.c
out=build/qwen3-8b/gemv_k_host
mkdir -p "$out"
exe=$out/check_gemv_k
case "$(uname -s)" in
    MINGW* | MSYS* | CYGWIN*) exe=$out/check_gemv_k.exe ;;
esac

for f in "$quants_c" "$ggml_quants_c"; do
    [ -f "$f" ] || { echo "FAIL: 找不到 $f（源码树不在？用 LLAMA_SRC 指定）" >&2; exit 2; }
done

# -ffp-contract=off：两边都不许把「乘再加」融合成 FMA，否则浮点结果本来就不同
# EXTRA_CXXFLAGS 是追加的编译旗标：ggml-fpga 的仿真后端按 llama.cpp 自己的旗标（-O3 -march=native）编这个模型，
# chipdoctor/ggml-fpga/check_emulation.sh 会用同样的旗标再跑一遍本检查，确认那组旗标下依然逐位相同。
# shellcheck disable=SC2086
"$gxx" -std=c++17 -O2 -ffp-contract=off ${EXTRA_CXXFLAGS:-} -Wall -Wextra -Wno-unused-parameter \
    -I hls/gemv_k -o "$exe" hls/gemv_k/gemv_k.cpp hls/gemv_k/host/check_gemv_k.cpp

# 指纹（FNV-1a 64）：上面几段参照源码在 f5027fb 的值
"$exe" "$quants_c" "$ggml_quants_c" \
    ed39cc0044288e3a 43f861b6bb23bffc c9f393723e15697a 27844fa9f37127ad 63c7f4b5df99db50 1b42696193dadd37
