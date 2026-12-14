#!/usr/bin/env bash
# run_gemm_tiled_check.sh — P2 Q2_K tiled GEMM host golden check.
#
# Usage: bash hls/gemv_k/run_gemm_tiled_check.sh
# The test prints GEMM_TILED_Q2K PASSED on success and exits non-zero on failure.
# GXX overrides the C++ compiler (run_checks.sh passes its own gxx).

set -euo pipefail

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
cd "$repo"

gxx=${GXX:-g++}
out=build/qwen3-8b/gemv_k_tiled
mkdir -p "$out"
exe=$out/check_gemm_tiled_q2k
case "$(uname -s)" in
    MINGW* | MSYS* | CYGWIN*) exe=$exe.exe ;;
esac

# Keep the reference and the candidate on the same non-FMA path.
# shellcheck disable=SC2086
"$gxx" -std=c++17 -O2 -ffp-contract=off ${EXTRA_CXXFLAGS:-} -Wall -Wextra \
    -I hls/gemv_k -o "$exe" \
    hls/gemv_k/gemm_tiled_q2k_tb.cpp \
    hls/gemv_k/gemm_tiled_q2k.cpp \
    hls/gemv_k/gemv_k.cpp

"$exe"
