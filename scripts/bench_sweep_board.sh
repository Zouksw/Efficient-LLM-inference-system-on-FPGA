#!/bin/sh
# bench_sweep_board.sh —— ZCU102 板上 8 模型标准化推理 sweep（统一口径，数据回填 docs/archive/RESULTS-WP0-template.md）
# 板上用法：sh /mnt/sd/bench_sweep_board.sh（自动挂 SD、起 lo；已挂载/已起则跳过）
# 口径：中文提示词 -n 128 -c 2048 -t 4 -st --simple-io；Qwen3-4B 追加 -b 256 -ub 128（计划 §3.10.3）
# 产物：/mnt/sd/bench-sweep-v2-<时间戳>.log（tee 全量输出）+ 末尾打印 load/eval 汇总段
# 串口装配法（多行粘贴在 115200 下丢字符，禁用）：主机 gzip+base64 分块单行 echo 追加 →
#   base64 -d | gunzip 还原 → md5sum 与仓库侧核对 → 运行；块清单见交付说明
set -u

SD=/mnt/sd
if ! grep -qs " $SD " /proc/mounts; then
  mkdir -p "$SD"
  mount -t vfat /dev/mmcblk0p1 "$SD" || { echo "ERROR: 挂载 SD 失败（/dev/mmcblk0p1）"; exit 1; }
fi
ip link set lo up 2>/dev/null # llama-cli 绑 127.0.0.1，lo 必须起（幂等）
cd "$SD" || exit 1

TS=$(date +%Y%m%d-%H%M%S)
LOG="$SD/bench-sweep-v2-$TS.log"

MODELS="Qwen3-0.6B-Q4_K_M.gguf
qwen2.5-0.5b-instruct-q4_k_m.gguf
qwen2.5-1.5b-instruct-q4_k_m.gguf
Qwen3-1.7B-Q4_K_M.gguf
Qwen3-0.6B-Q5_K_M.gguf
Qwen3-0.6B-Q8_0.gguf
qwen2.5-3b-instruct-q4_k_m.gguf
Qwen3-4B-Instruct-2507-Q4_K_M.gguf"

echo "=== ZCU102 8-model sweep $TS (-n 128 -c 2048 -t 4) ===" | tee "$LOG"
for m in $MODELS; do
  EXTRA=""
  case "$m" in Qwen3-4B*) EXTRA="-b 256 -ub 128" ;; esac
  echo "--- $m $EXTRA | MemAvailable: $(grep MemAvailable /proc/meminfo | awk '{print $2}') kB" | tee -a "$LOG"
  ./llama-cli -m "$m" -p "请用一句话介绍你自己" -n 128 -c 2048 -t 4 $EXTRA -st --simple-io 2>&1 | tee -a "$LOG"
done
sync
echo ""
echo "=== 汇总（整段贴回主机）==="
grep -E "^=== |^--- |load time|eval time" "$LOG"
