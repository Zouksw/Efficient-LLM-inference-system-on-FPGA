#!/usr/bin/env bash
# qwen3_8b_bringup.sh —— Qwen3-8B 线的板上脚本包（方案 S9）
#
# 这个文件两头用：主机上是打包器，板上是入口。
#
# 主机（Git Bash，仓库根或任意目录）：
#     bash scripts/qwen3_8b_bringup.sh pack
#         把要带上板的东西收进 build/qwen3-8b/bringup/，打成 qwen3_8b_bringup.tar.gz（包里带 SHA256SUMS）：
#           qwen3_8b_bringup.sh                          本文件（放在包的根上）
#           tools/qwen3_8b_physmap.py                    虚拟地址 → 物理段表（量 QB4）
#           tools/qwen3_8b_board_facts.py                QB1–QB5 采集器
#           hls/gemv_k_abi.h、gemv_k_regs.h              核的 ABI 与工具生成的寄存器表
#           hls/gemv_k.hpp、gemv_k.cpp                   核的可移植模型（对拍的黄金结果）
#           bin/qwen3_8b_cp_probe                        控制面吞吐探针（aarch64 静态）
#           bin/qwen3_8b_single                          S15 单算子对拍（aarch64 静态）
#           slices/*.bin                                 四种权重类型的真实张量切片
#         两个可执行文件在 WSL 的 archlinux 里用 Arm GNU Toolchain 13.3.Rel1 交叉编译（与
#         tools/qwen3_8b_toolchain_check.sh 同一条工具链，位置也照它找）。
#         环境变量：SLICES_Q3K=<GGUF>（含 Q3_K 张量的模型；8B 的 L0、I2 里没有 Q3_K，不给就少这一种切片）、
#                   SLICES_ONLY=1（只切切片，不编译）、SKIP_SLICES=1（不切切片）
#         板卡 ping 不通的时候只能走到这一步：包打好了，板上那几条命令还没有在任何地方跑过。
#
# 板上（解包后，root；包解开在哪个目录都行）：
#     bash qwen3_8b_bringup.sh selftest               板上的 python3 上跑两个工具的自测
#     bash qwen3_8b_bringup.sh facts                  QB1–QB5 一次采齐 → facts-<时间>/{facts.json,facts.md}（方案 S12）
#         环境变量：BIN_DIR（llama-bench、llama-completion 所在目录，默认 /mnt/sd/qwen3-8b/bin）、
#                   MODEL（GGUF，默认 /mnt/sd/models 下第一个 8B）、THREADS（默认 4）、SKIP_RUN=1（只采 QB1，不跑模型）、
#                   DEV_BASE、DEV_BYTES（探针比特流上 PL BRAM 的地址与大小，给了才量 Device 映射吞吐）、
#                   AXI_BASE（v5 核 AXI-Lite 基址，默认 0xA0000000，给了才量寄存器往返）
#     bash qwen3_8b_bringup.sh physmap --pid N        一个进程全部映射的物理段（--gguf 只看 .gguf 映射；--start/--size 给范围）
#     bash qwen3_8b_bringup.sh probe                  只跑控制面吞吐探针（QB5），参数同上，原样打印 CP_PROBE 行
#     bash qwen3_8b_bringup.sh single [--exit A|B|C] [--repeat N]
#                                                      S15：四种类型的切片逐位对拍（默认出口 C，不用给 Linux 留内存；
#                                                      出口 A、B 要给 GGML_FPGA_RING_PHYS）
#     bash qwen3_8b_bringup.sh sha256                 核对包里文件的 sha256（拷上板之后先做这一步）
#
# 板上是 initramfs，重启后全丢：每次都重新拷包、解包、核对。传输用 tools/board_ssh.sh 的 tar-over-ssh：
#     bash tools/board_ssh.sh 'mkdir -p /root/q8b && tar -xzf - -C /root/q8b' < build/qwen3-8b/bringup/qwen3_8b_bringup.tar.gz

set -uo pipefail

tc_name=arm-gnu-toolchain-13.3.rel1-x86_64-aarch64-none-linux-gnu
note() { echo "[bringup] $*"; }
fail() { echo "FAIL: $*" >&2; exit 1; }

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cmd=${1:-}
[ $# -gt 0 ] && shift

case "$cmd" in
# ===================================================================================== 主机：打包
pack)
    if [ -f "$here/../hls/gemv_k/gemv_k_abi.h" ]; then          # 从仓库的 scripts/ 里跑
        repo=$(cd "$here/.." && pwd)
    else
        fail "pack 要从仓库的 scripts/qwen3_8b_bringup.sh 跑（现在在 $here）"
    fi
    out=$repo/build/qwen3-8b/bringup
    root=$out/root
    rm -rf "$root"
    mkdir -p "$root/tools" "$root/hls" "$root/bin" "$root/slices"
    cp "$repo/scripts/qwen3_8b_bringup.sh" "$root/qwen3_8b_bringup.sh"
    cp "$repo/tools/qwen3_8b_physmap.py" "$repo/tools/qwen3_8b_board_facts.py" "$root/tools/"
    for f in gemv_k_abi.h gemv_k_regs.h gemv_k.hpp gemv_k.cpp; do
        [ -f "$repo/hls/gemv_k/$f" ] || fail "缺少 hls/gemv_k/$f（寄存器表要跑过 run_hls.py 的综合步才有）"
        cp "$repo/hls/gemv_k/$f" "$root/hls/"
    done

    # 切片：四种类型各一个真实张量
    if [ "${SKIP_SLICES:-0}" != 1 ]; then
        uv_exe='C:/Users/86187/.local/bin/uv.exe'
        [ -x "$uv_exe" ] || fail "找不到 uv（$uv_exe）"
        q3=${SLICES_Q3K:-}
        # shellcheck disable=SC2086
        (cd "$repo" && "$uv_exe" run --frozen --no-sync --project hls4ml python -I -X utf8 tools/qwen3_8b_slices.py \
            --out "$root/slices" ${q3:+--q3k "$q3"}) || note "切片不全（见上面的 QWEN3_8B_SLICES 行）：缺的那种类型 single 会报 no_slice"
    fi
    [ "${SLICES_ONLY:-0}" = 1 ] && { note "只切切片，退出"; exit 0; }

    # 交叉编译两个 aarch64 可执行文件：在 WSL 的 archlinux 里，工具链的位置照 tools/qwen3_8b_toolchain_check.sh 找
    repo_wsl=$(MSYS_NO_PATHCONV=1 wsl.exe -d archlinux -e wslpath -a "$(cygpath -w "$repo")" 2>/dev/null | tr -d '\r' || true)
    [ -n "$repo_wsl" ] || fail "进不了 WSL 的 archlinux 发行版"
    mkdir -p "$out"
    wsl_script=$out/xbuild.sh
    cat > "$wsl_script" <<WSLEOF
#!/bin/bash
# 由 scripts/qwen3_8b_bringup.sh 生成，在 WSL archlinux 里执行
set -u
tc=
for cand in \$HOME/qwen3_8b/toolchain/$tc_name /tmp/planprobe-toolchain/$tc_name; do
    [ -x \$cand/bin/aarch64-none-linux-gnu-g++ ] && tc=\$cand && break
done
[ -n "\$tc" ] || { echo "xbuild_exit=3"; echo "WSL 里找不到 Arm GNU Toolchain（先跑一次 tools/qwen3_8b_toolchain_check.sh cross 会下载解包）"; exit 3; }
export PATH=\$tc/bin:\$PATH
r=$repo_wsl
flags="-O2 -std=c++17 -ffp-contract=off -Wall -Wextra -Wno-unused-parameter -static"
aarch64-none-linux-gnu-g++ \$flags \$r/tools/qwen3_8b_cp_probe.cpp -o \$r/build/qwen3-8b/bringup/root/bin/qwen3_8b_cp_probe || { echo "xbuild_exit=1"; exit 1; }
aarch64-none-linux-gnu-g++ \$flags -I \$r/chipdoctor/ggml-fpga -I \$r/hls/gemv_k \$r/tools/qwen3_8b_single.cpp \\
    \$r/chipdoctor/ggml-fpga/fpga_board.cpp \$r/hls/gemv_k/gemv_k.cpp -o \$r/build/qwen3-8b/bringup/root/bin/qwen3_8b_single || { echo "xbuild_exit=2"; exit 2; }
file \$r/build/qwen3-8b/bringup/root/bin/qwen3_8b_cp_probe \$r/build/qwen3-8b/bringup/root/bin/qwen3_8b_single | cut -c1-200
echo "xbuild_exit=0"
WSLEOF
    wsl_path=$(MSYS_NO_PATHCONV=1 wsl.exe -d archlinux -e wslpath -a "$(cygpath -w "$wsl_script")" 2>/dev/null | tr -d '\r' || true)
    [ -n "$wsl_path" ] || fail "进不了 WSL 的 archlinux 发行版"
    note "在 WSL archlinux 里交叉编译两个可执行文件"
    MSYS_NO_PATHCONV=1 wsl.exe -d archlinux -e bash "$wsl_path" > "$out/xbuild.out" 2>&1 || true
    grep -q '^xbuild_exit=0' "$out/xbuild.out" || { tail -n 30 "$out/xbuild.out"; fail "交叉编译失败（$out/xbuild.out）"; }
    tail -n 3 "$out/xbuild.out" | cut -c1-200
    for b in qwen3_8b_cp_probe qwen3_8b_single; do
        [ -f "$root/bin/$b" ] || fail "没有编出 $root/bin/$b"
    done

    (cd "$root" && find . -type f ! -name SHA256SUMS | sort | sed 's|^\./||' | xargs -d '\n' sha256sum > SHA256SUMS)
    rm -f "$out/qwen3_8b_bringup.tar.gz"
    (cd "$root" && tar -czf "$out/qwen3_8b_bringup.tar.gz" .)
    note "包：$out/qwen3_8b_bringup.tar.gz（$(stat -c %s "$out/qwen3_8b_bringup.tar.gz") 字节，sha256 $(sha256sum "$out/qwen3_8b_bringup.tar.gz" | cut -d' ' -f1)）"
    (cd "$root" && find . -type f | sort | sed 's|^\./||' | while read -r f; do printf '  %10s  %s\n' "$(stat -c %s "$f")" "$f"; done)
    note "QWEN3_8B_BRINGUP PACKED"
    exit 0
    ;;

# ===================================================================================== 板上：入口
selftest)
    py=${PYTHON:-python3}
    "$py" -I "$here/tools/qwen3_8b_physmap.py" --selftest || fail "physmap 自测不过"
    "$py" -I "$here/tools/qwen3_8b_board_facts.py" --selftest || fail "board_facts 自测不过"
    note "QWEN3_8B_BRINGUP SELFTEST PASSED"
    ;;

sha256)
    (cd "$here" && sha256sum -c SHA256SUMS) || fail "包里的文件与 SHA256SUMS 对不上（拷坏了，或者被改过）"
    ;;

physmap)
    exec python3 -I "$here/tools/qwen3_8b_physmap.py" "$@"
    ;;

probe)
    probe_args=()
    [ -n "${DEV_BASE:-}" ] && probe_args+=(--dev-base "$DEV_BASE")
    [ -n "${DEV_BYTES:-}" ] && probe_args+=(--dev-bytes "$DEV_BYTES")
    [ -n "${AXI_BASE:-}" ] || AXI_BASE=0xA0000000
    probe_args+=(--axilite-base "$AXI_BASE")
    exec "$here/bin/qwen3_8b_cp_probe" "${probe_args[@]}" "$@"
    ;;

single)
    [ -x "$here/bin/qwen3_8b_single" ] || fail "包里没有 bin/qwen3_8b_single（主机上 pack 没编出来）"
    exec "$here/bin/qwen3_8b_single" "$@" "$here/slices"
    ;;

facts)
    py=${PYTHON:-python3}
    bin=${BIN_DIR:-/mnt/sd/qwen3-8b/bin}
    model=${MODEL:-}
    if [ -z "$model" ]; then
        model=$(ls /mnt/sd/models/*8B*.gguf /mnt/sd/models/*8b*.gguf 2>/dev/null | head -n 1)
    fi
    [ -d "$bin" ] || fail "找不到 llama 二进制目录 $bin（用 BIN_DIR 给）"
    [ -n "$model" ] && [ -f "$model" ] || fail "找不到 8B 的 GGUF（用 MODEL 给路径）"
    out=facts-$(date +%Y%m%d_%H%M%S)
    args=(--bin "$bin" --model "$model" --out "$out" --threads "${THREADS:-4}" --cp-probe "$here/bin/qwen3_8b_cp_probe")
    [ -n "${DEV_BASE:-}" ] && args+=(--dev-base "$DEV_BASE" --dev-bytes "${DEV_BYTES:-0}")
    [ -n "${AXI_BASE:-}" ] && args+=(--axilite-base "$AXI_BASE")
    [ "${SKIP_RUN:-0}" = 1 ] && args+=(--skip-run)
    note "采 QB1–QB5 → $out/（模型 $model，二进制 $bin${SKIP_RUN:+，不跑模型}）"
    "$py" -I "$here/tools/qwen3_8b_board_facts.py" facts "${args[@]}"
    ;;

*)
    sed -n '2,60p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
    exit 2
    ;;
esac
