#!/usr/bin/env bash
# check_cross.sh —— 带后端的 aarch64 二进制的验收与登记（方案 S10）
#
# 用法：bash chipdoctor/ggml-fpga/check_cross.sh
# 做的事与判据（全部成立才退出码 0）：
#   1. 调 build_cross.sh 交叉构建
#   2. build/qwen3-8b/aarch64/bin/ 下五件齐全，file 显示 ARM aarch64、statically linked
#      （方案点名 llama-bench、llama-perplexity、llama-completion 三件；另两件同一构建，一并查）
#   3. 五件里都编进了 ggml-fpga 后端（二进制里有后端的设备描述串 "K-quant GEMV in the PL"）
#   4. 字节数、md5、BuildID 追加登记进 chipdoctor/models/MANIFEST.md（只追加；同一组 md5 已登记过就不再重复写）
# 本机是 x86，这些二进制在主机上跑不了：运行期行为没有验证过，板上第一次用之前先看 README 的「未验证」一节。

set -euo pipefail

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
cd "$repo"

here=$repo/chipdoctor/ggml-fpga
bin=$repo/build/qwen3-8b/aarch64/bin
manifest=$repo/chipdoctor/models/MANIFEST.md
commit=f5027fb
targets="llama-bench llama-perplexity llama-completion llama-quantize llama-imatrix"

fail() { echo "FAIL: $*" >&2; exit 1; }
note() { echo "[check_cross.sh] $*"; }

bash "$here/build_cross.sh"

fail_n=0
for t in $targets; do
    [ -f "$bin/$t" ] || { echo "FAIL: 缺 $bin/$t"; fail_n=$((fail_n + 1)); }
done
[ $fail_n -eq 0 ] || exit 1

bin_wsl=$(MSYS_NO_PATHCONV=1 wsl.exe -d archlinux -e wslpath -a "$(cygpath -w "$bin")" 2>/dev/null | tr -d '\r' || true)
[ -n "$bin_wsl" ] || fail "进不了 WSL 的 archlinux 发行版"
file_out=$(MSYS_NO_PATHCONV=1 wsl.exe -d archlinux -e bash -c "cd '$bin_wsl' && file $targets" 2>/dev/null | tr -d '\r' || true)
echo "$file_out" | cut -c1-170
n_static=$(echo "$file_out" | grep -c -E '^llama-[a-z]+:\s+ELF 64-bit LSB executable, ARM aarch64.*statically linked' || true)
[ "$n_static" -eq 5 ] || { echo "FAIL: 五件里只有 $n_static 件是 ARM aarch64 静态链接"; fail_n=$((fail_n + 1)); }

for t in $targets; do
    # 二进制里要有后端：设备描述串只在 ggml-fpga.cpp 里出现
    if ! grep -a -q 'K-quant GEMV in the PL' "$bin/$t"; then
        echo "FAIL: $t 里没有 ggml-fpga 后端（找不到设备描述串）"
        fail_n=$((fail_n + 1))
    fi
done
[ $fail_n -eq 0 ] || exit 1
note "五件均为 ARM aarch64 静态链接，且都编进了 ggml-fpga 后端"

# ---- 登记（只追加）----
rows=""
first_md5=""
for t in $targets; do
    bytes=$(stat -c %s "$bin/$t")
    md5=$(md5sum "$bin/$t" | cut -d' ' -f1)
    build_id=$(echo "$file_out" | grep -a "^$t:" | grep -o 'BuildID\[sha1\]=[0-9a-f]*' | cut -d= -f2)
    rows="$rows| $t | $bytes | $md5 | $build_id |"$'\n'
    [ -n "$first_md5" ] || first_md5=$md5
done

if grep -q "$first_md5" "$manifest"; then
    note "MANIFEST.md 里已有这组 md5，不重复登记"
else
    today=$(date +%Y-%m-%d)
    {
        printf '\n'
        printf '## 五、Qwen3-8B 线的板上二进制（build/qwen3-8b/aarch64/bin/，5 件；%s 追加）\n\n' "$today"
        printf '带 ggml-fpga 后端的 llama.cpp（master `%s` + `chipdoctor/ggml-fpga/0001-ggml-fpga-backend.patch`），Arm GNU Toolchain 13.3.Rel1 交叉，`-static`，`armv8-a`（适配 ZCU102 Cortex-A53），由 `chipdoctor/ggml-fpga/check_cross.sh` 登记。同一个二进制用环境变量切路：`GGML_FPGA=0` 走纯 CPU（S13 的基线），`GGML_FPGA=1`（板上默认）走 PL 的 v5 核。`file` 五件均为 `ELF 64-bit LSB executable, ARM aarch64, version 1 (GNU/Linux), statically linked`。**只在主机上交叉编译与核对过文件，没有在板上运行过**（板卡 ping 不通，方案 S12–S18 未跑）；后端的板上路径 `fpga_board.cpp` 同样未经真板验证。\n\n' "$commit"
        printf '| 文件 | 字节数 | md5 | BuildID[sha1] |\n|---|---|---|---|\n'
        printf '%s' "$rows"
    } >> "$manifest"
    note "已登记进 chipdoctor/models/MANIFEST.md（第五节）"
fi

note "GGML_FPGA_CROSS PASSED"
exit 0
