#!/usr/bin/env bash
# make_sd.sh —— ZCU102 LLM 主线 SD 卡制作自动化（上板手册 docs/archive/zcu102-board-bringup-guide.md §2.2）
#
# 做三件事（格式化仍按手册 §2.2 步骤 1 手动完成 FAT32 单分区，本脚本只拷卡）：
#   1) 拷前对源文件逐件 md5 复核（拦截源损坏 / 拿错目录——期望值内嵌，出处见文末）；
#   2) 按档位从仓库规范目录拷到 SD 卡（杜绝「拷成旧 out/aarch64 动态版」类差错，手册 §1.2 警告）；
#   3) 拷后对卡上文件逐件复算 md5 核对（防拷贝损坏），并打印手册 §5③ 板上对照命令。
#
# 用法（Git Bash，仓库根或任意目录均可）：
#   bash scripts/make_sd.sh <SD卡路径> <档位>
#   例：bash scripts/make_sd.sh /e p1p2          # /e = E: 盘
#   档位：冒烟|smoke｜p1｜p1p2｜全量|all          # 对应手册 §2.1 容量账四档
#   演练：bash scripts/make_sd.sh tmp/sdcard-test 冒烟   # 任意可写目录（先建好）
#
# 期望 md5 出处（2026-10-27 口径）：
#   BOOT.BIN / image.ub —— 手册 §1.1（image.ub 沿革：2026-10-26 补 python3 → 2026-10-27
#                            debug-tweaks 版（root 空密码）→ 2026-11-12 网络版（DT 固定 MAC +
#                            DP83867 PHY 节点 + systemd-networkd 持久 IP 192.168.137.50，即现行件；
#                            2026-11-27 整理时已删除旧镜像的 .bak 备份，只留现役 image.ub））
#   extlinux/extlinux.conf —— 本仓库 build/sdcard/extlinux/extlinux.conf（2026-10-27 新增，实测）
#   llama 四件 —— 手册 §1.2 ／ chipdoctor/deploy/out/aarch64-master/BUILD-INFO.md（f5027fb 静态）
#   Qwen 8 件 —— chipdoctor/models/MANIFEST.md §一（2026-10-23 终检）
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BOOT_DIR="$REPO_ROOT/build/sdcard"
BIN_DIR="$REPO_ROOT/chipdoctor/deploy/out/aarch64-master"
MODEL_DIR="$REPO_ROOT/chipdoctor/models"

# 文件名 → 期望 md5（与上述文档逐字一致；改动任一源文件后须同步本表与文档）
declare -A MD5=(
  [BOOT.BIN]=99e90c7773c363f725619c88a2bd9d69
  [image.ub]=feed0633fdf58f6db5f7efd5e414c27c
  [extlinux/extlinux.conf]=a99b84e2910b5f0d0c70647c495ad802
  [llama-cli]=abdd9bb1d41e32b4b80a61fc8b24eb86
  [llama-server]=eae9302aa5755ebba384ed1971a783ba
  [llama-bench]=e6c9663a3b74187e28b356f7d5bdcd69
  [llama-quantize]=cbf4459fb1e39fb8b5540266a9f1eaaa
  [Qwen3-0.6B-Q4_K_M.gguf]=45349ac9dec6a388775cbd720be5f8df
  [Qwen3-0.6B-Q5_K_M.gguf]=4d5e032254295a0c307e4f213725fe09
  [Qwen3-0.6B-Q8_0.gguf]=fcd6e70c809c010b283b3f6b4ecc91fe
  [Qwen3-1.7B-Q4_K_M.gguf]=dc4836c71a28a136d2a5b782b8465b6f
  [Qwen3-4B-Instruct-2507-Q4_K_M.gguf]=b0fb32ddfc96646b1f30a39349895a36
  [qwen2.5-0.5b-instruct-q4_k_m.gguf]=a24e22d4ea0d9a6b3efd57936ecb127b
  [qwen2.5-1.5b-instruct-q4_k_m.gguf]=8e5111fdbc5c150920d368ff802c4b5a
  [qwen2.5-3b-instruct-q4_k_m.gguf]=45fc4fbbb4e49a4da2d68fd372d1e6b5
)

src_of() { # 文件名 → 源路径（启动件/二进制/模型三分区；可带子目录，如 extlinux/extlinux.conf）
  case "$1" in
    BOOT.BIN|image.ub|extlinux/*) echo "$BOOT_DIR/$1" ;;
    llama-*)            echo "$BIN_DIR/$1" ;;
    *.gguf)             echo "$MODEL_DIR/$1" ;;
    *)                  return 1 ;;
  esac
}

usage() {
  echo "用法：bash scripts/make_sd.sh <SD卡路径> <档位>"
  echo "  例：bash scripts/make_sd.sh /e p1p2        # /e = E: 盘"
  echo "  档位：冒烟|smoke / p1 / p1p2 / 全量|all    # 手册 §2.1 四档"
  echo "  演练：bash scripts/make_sd.sh tmp/sdcard-test 冒烟（任意可写目录）"
  exit 1
}
[ $# -eq 2 ] || usage
TARGET="$1"; TIER="$2"

# 档位 → 文件清单（手册 §2.1/§2.2：冒烟=启动件+cli/server+0.6B；p1 起为静态四件）
COMMON="BOOT.BIN image.ub extlinux/extlinux.conf llama-cli llama-server" # extlinux.conf 各档必备（保证可启动）
case "$TIER" in
  冒烟|smoke) FILES="$COMMON Qwen3-0.6B-Q4_K_M.gguf" ;;
  p1)         FILES="$COMMON llama-bench llama-quantize Qwen3-0.6B-Q4_K_M.gguf qwen2.5-0.5b-instruct-q4_k_m.gguf qwen2.5-1.5b-instruct-q4_k_m.gguf Qwen3-1.7B-Q4_K_M.gguf" ;;
  p1p2)       FILES="$COMMON llama-bench llama-quantize Qwen3-0.6B-Q4_K_M.gguf qwen2.5-0.5b-instruct-q4_k_m.gguf qwen2.5-1.5b-instruct-q4_k_m.gguf Qwen3-1.7B-Q4_K_M.gguf Qwen3-4B-Instruct-2507-Q4_K_M.gguf qwen2.5-3b-instruct-q4_k_m.gguf" ;;
  全量|all)   FILES="$COMMON llama-bench llama-quantize Qwen3-0.6B-Q4_K_M.gguf Qwen3-0.6B-Q5_K_M.gguf Qwen3-0.6B-Q8_0.gguf Qwen3-1.7B-Q4_K_M.gguf Qwen3-4B-Instruct-2507-Q4_K_M.gguf qwen2.5-0.5b-instruct-q4_k_m.gguf qwen2.5-1.5b-instruct-q4_k_m.gguf qwen2.5-3b-instruct-q4_k_m.gguf" ;;
  *) echo "未知档位：$TIER（可选：冒烟|smoke / p1 / p1p2 / 全量|all）"; exit 1 ;;
esac

# 目标可写性 + 剩余空间
[ -d "$TARGET" ] || { echo "目标目录不存在：$TARGET（SD 卡须先挂载并格成 FAT32，见手册 §2.2 步骤 1）"; exit 1; }
PROBE="$TARGET/.make_sd_probe"
: > "$PROBE" && rm -f "$PROBE" || { echo "目标不可写：$TARGET"; exit 1; }
# 空间账只算「卡上还没有」的件：同名既有件是截断重写，不占额外空间（2026-10-29
# 刷新既有卡时误判不足的实测勘误）
NEED=0
for f in $FILES; do
  [ -f "$TARGET/$f" ] && continue
  s=$(stat -c %s "$(src_of "$f")"); NEED=$((NEED + s))
done
AVAIL_KB=$(df -Pk "$TARGET" | awk 'NR==2 {print $4}')
if [ "$AVAIL_KB" -lt $((NEED / 1024 + 65536)) ]; then
  echo "空间不足：需 ≈$((NEED / 1024 / 1024))MB＋64MB 余量，目标仅剩 $((AVAIL_KB / 1024 / 1024))MB（换更大卡或降档位）"
  exit 1
fi

# ① 拷前源校验
echo "== [1/3] 源文件 md5 复核（$BIN_DIR 与 $MODEL_DIR，档位 $TIER）=="
FAIL=0
for f in $FILES; do
  src=$(src_of "$f")
  if [ ! -f "$src" ]; then echo "  ✗ $f：源缺失 $src"; FAIL=1; continue; fi
  got=$(md5sum "$src" | awk '{print $1}')
  if [ "$got" = "${MD5[$f]}" ]; then echo "  ✓ $f"; else echo "  ✗ $f：md5 $got ≠ 期望 ${MD5[$f]}（源被改过？对齐手册 §1.1/§1.2/MANIFEST 后再拷）"; FAIL=1; fi
done
[ $FAIL -eq 0 ] || exit 1

# ② 拷卡
TOTAL=0; for f in $FILES; do s=$(stat -c %s "$(src_of "$f")"); TOTAL=$((TOTAL + s)); done
echo "== [2/3] 拷入 $TARGET（共 $((TOTAL / 1024 / 1024))MB，大文件请耐心）=="
COPIED=0
for f in $FILES; do
  src=$(src_of "$f")
  echo "  → $f ($(stat -c %s "$src") B)"
  mkdir -p "$(dirname "$TARGET/$f")" # 支持带子目录的相对路径（extlinux/extlinux.conf → 卡上 extlinux/）
  cp "$src" "$TARGET/$f"
  COPIED=$((COPIED + $(stat -c %s "$TARGET/$f")))
done

# ③ 拷后复核
echo "== [3/3] 卡上文件 md5 复核 =="
FAIL=0
for f in $FILES; do
  got=$(md5sum "$TARGET/$f" | awk '{print $1}')
  if [ "$got" = "${MD5[$f]}" ]; then echo "  ✓ $f"; else echo "  ✗ $f：卡上 $got ≠ 期望 ${MD5[$f]}（拷贝损坏，请重拷该件）"; FAIL=1; fi
done
[ $FAIL -eq 0 ] || exit 1

echo
set -- $FILES
echo "全部通过：$TARGET 共 $COPIED B（$TIER 档，$# 件）。"
echo "板上对照命令（手册 §5③，卡挂 /mnt/sd 时）："
printf '  md5sum'; for f in $FILES; do printf ' /mnt/sd/%s' "$f"; done; echo
echo
echo "对照期望值："
for f in $FILES; do echo "  ${MD5[$f]}  $f"; done
echo "下一步：安全弹出 → 手册 §3 拨 SW6（仅 1 号 ON）→ §4 连线上电。"
