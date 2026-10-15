#!/usr/bin/env bash
# install.sh —— 板上一键安装推理环境（PetaLinux / 任意 aarch64 Linux）
# 内容：llama.cpp 可执行文件 + GGUF 模型（WP0 基线 / M4 演示层共用）
# 用法：在板上执行 bash install.sh
set -euo pipefail

ARCH="$(uname -m)"
INSTALL_DIR=/opt/chipdoctor
HERE="$(cd "$(dirname "$0")" && pwd)"

[ "$ARCH" = "aarch64" ] || { echo "本脚本面向 aarch64 板卡，当前: $ARCH"; exit 1; }

echo "== 创建 $INSTALL_DIR =="
mkdir -p "$INSTALL_DIR"/{bin,models}

echo "== 1/3 安装 llama.cpp（若 deploy/out/aarch64 随包存在则拷贝） =="
if [ -x "$HERE/out/aarch64/llama-server" ]; then
    cp "$HERE/out/aarch64/llama-server" "$INSTALL_DIR/bin/"
    cp "$HERE/out/aarch64/llama-cli"    "$INSTALL_DIR/bin/" 2>/dev/null || true
else
    echo "未找到交叉编译产物，将尝试板上源码编译（较慢）..."
    command -v cmake >/dev/null || { echo "缺少 cmake，请先: pip3 install cmake"; exit 1; }
    git clone --depth 1 https://github.com/ggml-org/llama.cpp /tmp/llama.cpp
    cmake -S /tmp/llama.cpp -B /tmp/llama.cpp/build \
        -DCMAKE_BUILD_TYPE=Release -DLLAMA_CURL=OFF
    cmake --build /tmp/llama.cpp/build -j4
    cp /tmp/llama.cpp/build/bin/llama-server "$INSTALL_DIR/bin/"
fi

echo "== 2/3 模型 =="
MODEL_SRC="${CHIPDOCTOR_MODEL:-$HERE/../models/Qwen3-0.6B-Q4_K_M.gguf}"
if [ -f "$MODEL_SRC" ]; then
    cp "$MODEL_SRC" "$INSTALL_DIR/models/"
else
    echo "未找到模型 $MODEL_SRC（可用环境变量 CHIPDOCTOR_MODEL 指定）"
fi

echo "== 3/3 完成。手动启动示例： =="
cat <<'EOF'
  # 起 llama-server（HTTP 服务，供基线测量与后续演示层对接）
  /opt/chipdoctor/bin/llama-server \
      -m /opt/chipdoctor/models/Qwen3-0.6B-Q4_K_M.gguf \
      --host 0.0.0.0 --port 8080 -c 2048
  # 或直接命令行问答（WP0 基线测量用）
  /opt/chipdoctor/bin/llama-cli \
      -m /opt/chipdoctor/models/Qwen3-0.6B-Q4_K_M.gguf -p "你好" -n 128
EOF
