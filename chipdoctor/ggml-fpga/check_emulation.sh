#!/usr/bin/env bash
# check_emulation.sh —— ggml-fpga 后端的仿真模式验收（方案 S5）
#
# 用法：
#   bash chipdoctor/ggml-fpga/check_emulation.sh              Qwen3-0.6B-Q4_K_M 上跑 Q-G3
#   bash chipdoctor/ggml-fpga/check_emulation.sh --with-8b    再在 Qwen3-8B-Q2_K 上跑一遍（128 个 decode token 与 10 条 prompt）
#   bash chipdoctor/ggml-fpga/check_emulation.sh --build-only 只做第 1、2 步
#
# 做的事与判据（全部成立才退出码 0）：
#   1. 构建胶水补丁 0001-ggml-fpga-backend.patch 对 llama.cpp f5027fb 干净应用
#      （打在构建用的源码拷贝 build/qwen3-8b/src/llama.cpp-fpga 上；仓库里的源码树不动）
#   2. GGML_FPGA=ON 的主机构建通过两份（tools/qwen3_8b_toolchain_check.sh）：
#        native ：主机的 AVX2 内核（build/qwen3-8b/fpga/host/bin）
#        generic：关掉所有 x86 SIMD，CPU 走通用标量内核（build/qwen3-8b/fpga-generic/host/bin）
#      v5 核的可移植 C 模型照的是「通用内核」，所以等价性的严格对照是 generic 这一份；
#      native 那一份的对比如实记录（整数部分和相同，浮点结合顺序不同，见 README）。
#      可移植模型按 llama.cpp 自己的旗标（-O3 -march=native）再对拍一遍：GEMV_K_HOST_CHECK PASSED
#   3. Q-G3（方案 §4.3），仿真模式 GGML_FPGA=1 GGML_FPGA_EMULATE=1，关后端是同一个二进制设 GGML_FPGA=0。
#      所有命令带 --no-repack（AVX2 主机默认把 Q4_K 权重放进 CPU_REPACK 缓冲，那种缓冲本后端接不到）：
#      ① 执行计数：GGML_FPGA_STATS=1 下，supports_op 上静态候选被拒 0 次、落回 0 次；要 logits 的 decode 步
#         每步执行 197 个 MUL_MAT（8B 为 253）；每步执行数与同步点的直方图原样打印。
#         注：方案写的同步点 113/145 是按「每层 4 个 split」估的；这个 llama.cpp 版本的实际 split 数以直方图为准。
#      ② decode 模式困惑度：llama-perplexity -c 128 -b 128 -ub 1 --chunks 1（128 个 decode token）；
#         generic 那一份要求开与关逐位相同（相对差 0），native 的相对差如实记录。
#      ③ 逐 token 一致：10 条 prompt（prompts.txt，出自 test-plan:349-351），llama-completion -n 32 --temp 0 -no-cnv；
#         generic 那一份要求开与关的贪心输出逐 token 相同（第一次分叉的位置由 qg3_eval.py 报出来），native 的只记录一致条数。
#      判定与结果 JSON 都由 chipdoctor/ggml-fpga/qg3_eval.py 出，日志在 build/qwen3-8b/fpga/emulation/。
# 环境变量：JOBS（构建并行度，默认 4）、THREADS（推理线程，默认 4）、MODEL_06B、MODEL_8B、CORPUS。

set -euo pipefail

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
cd "$repo"

commit=f5027fb
upstream=$repo/chipdoctor/deploy/src/llama.cpp
here=$repo/chipdoctor/ggml-fpga
patch=$here/0001-ggml-fpga-backend.patch
src=$repo/build/qwen3-8b/src/llama.cpp-fpga
out_native=$repo/build/qwen3-8b/fpga
out_generic=$repo/build/qwen3-8b/fpga-generic
run=$out_native/emulation
model_06b=${MODEL_06B:-$repo/chipdoctor/models/Qwen3-0.6B-Q4_K_M.gguf}
model_8b=${MODEL_8B:-$repo/build/qwen3-8b/plan-scratch/dl/q2_k/Qwen3-8B-Q2_K.gguf}
corpus=${CORPUS:-$repo/build/qwen3-8b/plan-scratch/dl/corpus/wikitext-2-raw-test.raw}
threads=${THREADS:-4}
jobs=${JOBS:-4}
with_8b=0
build_only=0
for a in "$@"; do
    case "$a" in
        --with-8b)    with_8b=1 ;;
        --build-only) build_only=1 ;;
        *) echo "用法：bash chipdoctor/ggml-fpga/check_emulation.sh [--with-8b] [--build-only]" >&2; exit 2 ;;
    esac
done

# 通用内核那一版关掉的 x86 指令集（ggml/src/CMakeLists.txt 里 ggml-cpu 的开关）
no_simd="-DGGML_NATIVE=OFF -DGGML_SSE42=OFF -DGGML_AVX=OFF -DGGML_AVX_VNNI=OFF -DGGML_AVX2=OFF -DGGML_FMA=OFF -DGGML_F16C=OFF -DGGML_BMI2=OFF -DGGML_AVX512=OFF"

uv_exe='C:/Users/86187/.local/bin/uv.exe'
py() { "$uv_exe" run --frozen --no-sync --project hls4ml python -I -X utf8 "$@"; }

exe=
case "$(uname -s)" in
    MINGW* | MSYS* | CYGWIN*) exe=.exe ;;
esac

fail() { echo "FAIL: $*" >&2; exit 1; }
note() { echo "[check_emulation] $*"; }

#-------------------- 1. 源码拷贝与补丁 --------------------
if [ ! -d "$src" ]; then
    note "克隆干净的 $commit 源码到 ${src#$repo/}（LF 换行）"
    mkdir -p "$(dirname "$src")"
    git -c core.autocrlf=false clone --quiet --no-hardlinks "$upstream" "$src"
    git -C "$src" checkout --quiet "$commit"
fi
[ "$(git -C "$src" rev-parse --short HEAD 2>/dev/null)" = "$commit" ] \
    || fail "$src 的 HEAD 不是 $commit"
patch_w=$(cygpath -m "$patch" 2>/dev/null || echo "$patch")
# 「干净应用」拿索引里的干净树来试（--cached 不动工作区）
git -C "$src" apply --check --cached "$patch_w" || fail "补丁不能干净地应用到 $commit"
note "补丁对 $commit 干净应用（git apply --check --cached）"
if git -C "$src" diff --quiet; then
    git -C "$src" apply "$patch_w"
    note "补丁已打在 ${src#$repo/} 上"
fi

#-------------------- 2. 构建 --------------------
build_host() {   # $1 产物根目录  $2 其余 cmake 参数
    WATCH_DIRS="$here $repo/hls/gemv_k" \
    LLAMA_SRC_DIR="$src" OUT_ROOT="$1" EXTRA_CMAKE="-DGGML_FPGA=ON $2" EXPECT_VERSION="$commit" JOBS="$jobs" \
        bash tools/qwen3_8b_toolchain_check.sh host
}
note "构建带后端的主机版（native：AVX2 内核）"
build_host "$out_native" ""
note "构建带后端的主机版（generic：通用标量内核）"
build_host "$out_generic" "$no_simd"
bin_native=$out_native/host/bin
bin_generic=$out_generic/host/bin
for b in "$bin_native" "$bin_generic"; do
    [ -f "$b/llama-perplexity$exe" ] && [ -f "$b/llama-completion$exe" ] || fail "带后端的二进制不全：$b"
done

# 可移植模型在 llama.cpp 的旗标（-O3 -march=native）下仍与通用内核逐位相同
GXX='C:/msys64/ucrt64/bin/g++.exe' EXTRA_CXXFLAGS='-O3 -march=native' bash hls/gemv_k/run_host_check.sh | tail -n 1
note "GGML_FPGA=ON 主机构建通过：$bin_native 与 $bin_generic"

[ "$build_only" = 1 ] && { note "只做构建，退出"; exit 0; }

#-------------------- 3. Q-G3 --------------------
on=(GGML_FPGA=1 GGML_FPGA_EMULATE=1 GGML_FPGA_STATS=1)
off=(GGML_FPGA=0)
common=(-t "$threads" --no-repack)

# run_flavor <子目录> <bin 目录> <模型路径> <期望执行数> <是否跑 10 条 prompt> <是否严格判定>
run_flavor() {
    local sub=$1 bin=$2 model=$3 exec=$4 prompts=$5 strict=$6
    mkdir -p "$sub"
    [ -f "$model" ] || fail "找不到模型 $model"

    env "${on[@]}"  "$bin/llama-perplexity$exe" -m "$model" -f "$corpus" -c 128 -b 128 -ub 1 --chunks 1 "${common[@]}" \
        < /dev/null > "$sub/ppl_on.out" 2> "$sub/ppl_on.err"
    env "${off[@]}" "$bin/llama-perplexity$exe" -m "$model" -f "$corpus" -c 128 -b 128 -ub 1 --chunks 1 "${common[@]}" \
        < /dev/null > "$sub/ppl_off.out" 2> "$sub/ppl_off.err"

    local n=0
    if [ "$prompts" = 1 ]; then
        while IFS= read -r line; do
            n=$((n + 1))
            printf '%s' "$line" > "$sub/prompt_$n.txt"
            for mode in on off; do
                local cache=$sub/cache_${mode}_$n.bin
                rm -f "$cache"
                local envs=("${off[@]}")
                if [ "$mode" = on ]; then
                    envs=("${on[@]}")
                fi
                env "${envs[@]}" "$bin/llama-completion$exe" -m "$model" -f "$sub/prompt_$n.txt" -n 32 --temp 0 -no-cnv \
                    --no-display-prompt --no-warmup -c 512 "${common[@]}" \
                    --prompt-cache-all --prompt-cache "$(cygpath -m "$cache")" \
                    < /dev/null > "$sub/prompt_${mode}_$n.out" 2> "$sub/prompt_${mode}_$n.err"
            done
        done < "$here/prompts.txt"
    fi

    local strict_arg=()
    if [ "$strict" = 1 ]; then
        strict_arg=(--strict)
    fi
    py "$here/qg3_eval.py" --run-dir "$sub" --name "$name_" --expect-exec "$exec" --prompts "$n" "${strict_arg[@]}" \
        --json "$sub/qg3.json"
}

# run_qg3 <模型名> <模型路径> <每 token 期望执行数>
run_qg3() {
    name_=$1
    local model=$2 exec=$3
    rm -rf "$run/$name_"
    note "[$name_] native（AVX2 内核）：困惑度 + 10 条 prompt，开与关各一遍"
    run_flavor "$run/$name_/native" "$bin_native" "$model" "$exec" 1 0
    note "[$name_] generic（通用内核）：同上，严格判定"
    run_flavor "$run/$name_/generic" "$bin_generic" "$model" "$exec" 1 1
}

run_qg3 0.6B "$model_06b" 197
if [ "$with_8b" = 1 ]; then
    run_qg3 8B "$model_8b" 253
fi

note "GGML_FPGA_EMULATION PASSED"
exit 0
