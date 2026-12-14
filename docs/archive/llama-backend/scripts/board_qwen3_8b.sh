#!/bin/sh
# board_qwen3_8b.sh —— ZCU102 PL-only Qwen3 上板脚本
#
# 前提：新 BOOT.BIN（v5 GEMV 比特流，FSBL 已开 HP 口）；卡上
# /bin-fpga/llama-cli 是 GGML_FPGA=ON 的 aarch64 静态件；模型在卡根目录。
#
# 用法（板上 root）：
#   sh /mnt/sd/board_qwen3_8b.sh quick
#   sh /mnt/sd/board_qwen3_8b.sh sweep
#   sh /mnt/sd/board_qwen3_8b.sh smoke
#
# 环境变量：
#   MODEL=... CLI=... THREADS=4 EXPECTED_SIZE=...
#   4B 更高精度：MODEL=/mnt/sd/Qwen3-4B-Instruct-2507-Q4_K_M.gguf EXPECTED_SIZE=2497281120
#   GGML_FPGA_EXIT=C          # C=首次 bring-up（不需要预留 DDR 环）；A/B 要 RING_PHYS
#   GGML_FPGA_RING_PHYS=0x... # A/B 时必填，phy map 给出的 DDR 环基址
#   GGML_FPGA_STRICT=1        # 默认 1：PL 不可用就退出，绝不落回 CPU
#   MIN_AVAIL_KB=300000
set -u

SD=${SD:-/mnt/sd}
MODE=${1:-quick}
CLI=${CLI:-$SD/bin-fpga/llama-cli}
MIN_AVAIL_KB=${MIN_AVAIL_KB:-300000}
THREADS=${THREADS:-4}
PROMPT=${PROMPT:-"用一句话介绍你自己。"}

GGML_FPGA=${GGML_FPGA:-1}
GGML_FPGA_STRICT=${GGML_FPGA_STRICT:-1}
GGML_FPGA_EXIT=${GGML_FPGA_EXIT:-C}
GGML_FPGA_RING_PHYS=${GGML_FPGA_RING_PHYS:-}
export GGML_FPGA GGML_FPGA_STRICT GGML_FPGA_EXIT
[ -n "$GGML_FPGA_RING_PHYS" ] && export GGML_FPGA_RING_PHYS

case "$MODE" in
    smoke)
        MODEL=${MODEL:-$SD/Qwen3-0.6B-Q4_K_M.gguf}
        EXPECTED_SIZE=${EXPECTED_SIZE:-396705472}
        ;;
    quick|sweep)
        MODEL=${MODEL:-$SD/Qwen3-8B-Q2_K.gguf}
        EXPECTED_SIZE=${EXPECTED_SIZE:-3281733440}
        ;;
    *)
        echo "未知模式：$MODE（quick|sweep|smoke）"
        exit 2
        ;;
esac

if ! grep -qs " $SD " /proc/mounts; then
    mkdir -p "$SD"
    mount -t vfat /dev/mmcblk0p1 "$SD"
fi
ip link set lo up 2>/dev/null || true
cd "$SD" || exit 1

[ -x "$CLI" ] || { echo "找不到 $CLI（需要 GGML_FPGA=ON 的 llama-cli）"; exit 1; }
[ -f "$MODEL" ] || { echo "找不到模型 $MODEL"; exit 1; }
size=$(stat -c %s "$MODEL")
[ "$size" = "$EXPECTED_SIZE" ] || { echo "模型大小 $size ≠ $EXPECTED_SIZE"; exit 1; }

TS=$(date +%Y%m%d-%H%M%S)
LOG=${LOG:-$SD/qwen3-8b-$TS.log}
mem_avail() { awk '/MemAvailable/ {print $2}' /proc/meminfo; }

run_one() {
    ctx=$1; th=$2; n=$3; tag=$4
    avail=$(mem_avail)
    if [ "$avail" -lt "$MIN_AVAIL_KB" ]; then
        echo "SKIP $tag ctx=$ctx t=$th avail=${avail}kB < ${MIN_AVAIL_KB}kB" | tee -a "$LOG"
        return 0
    fi
    echo "--- $tag ctx=$ctx t=$th n=$n avail=${avail}kB exit=$GGML_FPGA_EXIT" | tee -a "$LOG"
    "$CLI" -m "$MODEL" -p "$PROMPT" -n "$n" -c "$ctx" -t "$th" \
        -b 128 -ub 128 -ctk q8_0 -ctv q8_0 -st --simple-io 2>&1 | tee -a "$LOG"
    sync
}

{
    echo "=== ZCU102 PL-only $TS mode=$MODE model=$MODEL"
    echo "=== CLI=$CLI GGML_FPGA=$GGML_FPGA STRICT=$GGML_FPGA_STRICT EXIT=$GGML_FPGA_EXIT"
    grep -E 'MemTotal|MemAvailable' /proc/meminfo
} | tee -a "$LOG"

case "$MODE" in
    smoke)
        run_one 2048 "$THREADS" 32 0.6b-c2048
        ;;
    quick)
        run_one 2048 "$THREADS" 32 q2k-c2048
        run_one 4096 "$THREADS" 16 q2k-c4096
        ;;
    sweep)
        for ctx in 1024 2048 3072 4096; do
            for th in 2 3 4; do
                run_one "$ctx" "$th" 16 "q2k-c${ctx}-t${th}"
            done
        done
        ;;
esac

sync
echo "log: $LOG"
grep -E '^=== |^--- |^SKIP |load time|prompt eval time|eval time|total time' "$LOG" | tail -n 40
