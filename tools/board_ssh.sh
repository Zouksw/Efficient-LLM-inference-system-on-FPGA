#!/usr/bin/env bash
# board_ssh.sh —— 空密码板卡 ssh/scp 免交互封装（root@192.168.137.50，ZCU102 网络版镜像）
#
# 【历史工具】只适用于已归档的 llama.cpp/PetaLinux 卡；当前 EdgeLLM 裸机主线没有
# Linux/网络，控制台是 J83 串口。见 docs/archive/llama-backend/README.md。
#
# 板卡 sshd 为 PermitEmptyPasswords yes（debug-tweaks），但 ssh 客户端默认仍会交互式
# 提示密码。OpenSSH ≥8.4 的 SSH_ASKPASS_REQUIRE=force 可以强制走 askpass 程序取密码，
# 用一个只会输出空行的脚本当 askpass，即可在无 TTY 的脚本/CI 里直接 ssh/scp。
#
# 用法（Git Bash，仓库根或任意目录）：
#   bash tools/board_ssh.sh 'uname -a'                  # 等价 ssh root@192.168.137.50
#   bash tools/board_ssh.sh -- ip addr show end0        # 首个 -- 之后原样传给 ssh
#   BOARD=192.168.137.50 bash tools/board_ssh.sh '...'  # 换 IP 时用环境变量覆盖
#
# 传文件：bash tools/board_ssh.sh 'cat > /tmp/x.tar.gz' < x.tar.gz   （tar-over-ssh，
#         不依赖板上 sftp 子系统；scp 需先手测一次确认协议可用）
# 注意：板卡是 initramfs，重启后 /root/.ssh、/opt 等全丢，本封装每次直连不依赖板上状态。
set -euo pipefail

BOARD="${BOARD:-root@192.168.137.50}"
ASKPASS="${TMPDIR:-/tmp}/board_askpass.sh"
printf '#!/bin/sh\necho ""\n' > "$ASKPASS"
chmod +x "$ASKPASS"

# 首参为命令字符串则直接执行；以 - 开头则原样透传给 ssh（scp 亦可用）
if [ $# -gt 0 ] && [ "$1" != "--" ]; then
  set -- "$BOARD" "$@"
elif [ "${1:-}" = "--" ]; then
  shift
  set -- "$BOARD" "$@"
else
  set -- "$BOARD"
fi

SSH_ASKPASS="$ASKPASS" SSH_ASKPASS_REQUIRE=force DISPLAY=none \
  ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
      -o ConnectTimeout=8 "$@"
