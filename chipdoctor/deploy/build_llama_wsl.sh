#!/usr/bin/env bash
# build_llama_wsl.sh —— 在 WSL(Ubuntu-22.04) 里交叉编译 aarch64 版 llama.cpp
# 产物：deploy/out/aarch64/{llama-server,llama-cli,...}
set -euo pipefail

OUT_DIR="$(cd "$(dirname "$0")" && pwd)/out/aarch64"
SRC="$(cd "$(dirname "$0")" && pwd)/out/llama.cpp"

echo "== 1/4 安装交叉工具链与依赖（需要 sudo） =="
sudo apt-get update -qq
sudo apt-get install -y -qq \
    gcc-aarch64-linux-gnu g++-aarch64-linux-gnu \
    git cmake build-essential

echo "== 2/4 克隆 llama.cpp =="
mkdir -p "$(dirname "$SRC")"
if [ ! -d "$SRC" ]; then
    git clone --depth 1 https://github.com/ggml-org/llama.cpp "$SRC"
else
    git -C "$SRC" pull --ff-only || true
fi

echo "== 3/4 交叉编译（NEON，无 native 优化） =="
cmake -S "$SRC" -B "$SRC/build-arm" \
    -DCMAKE_SYSTEM_NAME=Linux \
    -DCMAKE_SYSTEM_PROCESSOR=aarch64 \
    -DCMAKE_C_COMPILER=aarch64-linux-gnu-gcc \
    -DCMAKE_CXX_COMPILER=aarch64-linux-gnu-g++ \
    -DCMAKE_BUILD_TYPE=Release \
    -DGGML_NATIVE=OFF \
    -DLLAMA_BUILD_TESTS=OFF \
    -DLLAMA_BUILD_EXAMPLES=OFF \
    -DLLAMA_BUILD_SERVER=ON \
    -DLLAMA_CURL=OFF
cmake --build "$SRC/build-arm" -j"$(nproc)"

echo "== 4/4 收集产物 =="
mkdir -p "$OUT_DIR"
cp "$SRC/build-arm/bin/llama-server" "$OUT_DIR/"
cp "$SRC/build-arm/bin/llama-cli"    "$OUT_DIR/" 2>/dev/null || true
file "$OUT_DIR/llama-server"
echo "完成：$OUT_DIR"
