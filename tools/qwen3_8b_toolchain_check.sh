#!/usr/bin/env bash
# qwen3_8b_toolchain_check.sh —— 编出 Qwen3-8B 线要用的 llama.cpp 二进制，并验收（方案 S1）
#
# 【历史工具】llama.cpp 线已归档；build/qwen3-8b/{host,aarch64} 已删除，脚本不能直接重跑。
# 见 docs/archive/llama-backend/README.md。
#
# 用法：
#   bash tools/qwen3_8b_toolchain_check.sh            主机版 + aarch64 交叉版都编，并做验收
#   bash tools/qwen3_8b_toolchain_check.sh host       只编主机版
#   bash tools/qwen3_8b_toolchain_check.sh cross      只编 aarch64 交叉版
#   bash tools/qwen3_8b_toolchain_check.sh check      只做验收
#
# 验收（全部成立才退出码 0）：
#   主机版   build/qwen3-8b/host/bin/llama-bench.exe --version      打印 commit f5027fb
#   交叉版   build/qwen3-8b/aarch64/bin/ 下五件，file 显示 ARM aarch64、statically linked
# 五件是 llama-quantize、llama-perplexity、llama-imatrix、llama-bench、llama-completion。
#
# 做法：
#   源码从 chipdoctor/deploy/src/llama.cpp（commit f5027fb）克隆一份干净的到 build/third_party/llama.cpp/，
#   不在原目录里构建。主机版是 Windows 原生构建（Vivado 自带的 cmake、ninja 与 MSYS gcc）；
#   交叉版在 WSL 的 archlinux 里用 Arm GNU Toolchain 13.3.Rel1 静态构建（旗标照
#   chipdoctor/deploy/out/aarch64-master/BUILD-INFO.md 再加 -static），在 WSL 自己的文件系统里编好再拷回来。
#
# 可重复执行：源码没变就跳过构建，只做验收。可被别的脚本复用（给 ggml-fpga 后端用）：
#   LLAMA_SRC_DIR   要构建的源码目录（默认是上面那份干净拷贝）
#   OUT_ROOT        产物根目录（默认 build/qwen3-8b；主机版进 $OUT_ROOT/host/bin，交叉版进 $OUT_ROOT/aarch64/bin）
#   EXTRA_CMAKE     追加的 cmake 参数
#   EXPECT_VERSION  llama-bench --version 必须包含的字符串（默认 f5027fb；留空则不查）
#   SKIP_CHECK=1    编完不做验收（给复用方自己验收用）
#   WATCH_DIRS      源码树之外还要盯的目录（空格分隔）：里面有文件比产物新就重编。给带树外后端的构建用
# 其它环境变量：JOBS（并行度，默认 4）、FORCE=1（源码没变也重编）。

set -euo pipefail

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$repo"

commit=f5027fb
upstream=$repo/chipdoctor/deploy/src/llama.cpp
src_dir=${LLAMA_SRC_DIR:-$repo/build/third_party/llama.cpp}
out_root=${OUT_ROOT:-$repo/build/qwen3-8b}
extra_cmake=${EXTRA_CMAKE:-}
expect_version=${EXPECT_VERSION-f5027fb}
jobs=${JOBS:-4}
target_toolchain_tarball_sha256=322f0b4482fc0d9fa0bb468134841f08d8c554c54ff5aa29a13a7a24bf7e1eb5
toolchain_name=arm-gnu-toolchain-13.3.rel1-x86_64-aarch64-none-linux-gnu
toolchain_url=https://armkeil.blob.core.windows.net/developer/Files/downloads/gnu/13.3.rel1/binrel/$toolchain_name.tar.xz

cmake_exe='E:/Vivado/2026.1/tps/win64/cmake-4.0.1/bin/cmake.exe'
ninja_exe='E:/Vivado/2026.1/Vivado/bin/ninja.exe'
cc_exe='C:/msys64/ucrt64/bin/gcc.exe'
cxx_exe='C:/msys64/ucrt64/bin/g++.exe'

host_dir=$out_root/host
arm_dir=$out_root/aarch64
targets="llama-quantize llama-perplexity llama-imatrix llama-bench llama-completion llama-cli llama-server"
host_bin=""
for t in $targets; do host_bin="$host_bin $host_dir/bin/$t.exe"; done

note() { echo "[toolchain] $*"; }
fail() { echo "FAIL: $*" >&2; exit 1; }

mode=${1:-all}
case "$mode" in
    all | host | cross | check) ;;
    *) echo "用法：bash tools/qwen3_8b_toolchain_check.sh [all|host|cross|check]" >&2; exit 2 ;;
esac

# 产物比源码旧就重编：$1 是标记文件；源码树（以及 WATCH_DIRS 里的目录）有文件比它新、或它不存在，返回 1
stamp_fresh() {
    local stamp=$1 d
    [ -f "$stamp" ] || return 1
    [ -z "$(find "$src_dir/ggml" "$src_dir/common" "$src_dir/src" "$src_dir/tools" "$src_dir/include" "$src_dir/CMakeLists.txt" "$src_dir/cmakes" -type f -newer "$stamp" 2>/dev/null | head -n 1)" ] || return 1
    # WATCH_DIRS：源码树之外还要盯的目录（ggml-fpga 后端经补丁引到树外，改动不会体现在源码树的时间戳上）
    for d in ${WATCH_DIRS:-}; do
        [ -z "$(find "$d" -type f -newer "$stamp" -not -path '*/reports/*' 2>/dev/null | head -n 1)" ] || return 1
    done
    return 0
}

stamp_tag=$(printf '%s' "$extra_cmake" | sha256sum | cut -c1-12)

#-------------------- 源码拷贝 --------------------
if [ ! -d "$src_dir" ]; then
    if [ "$src_dir" = "$repo/build/third_party/llama.cpp" ]; then
        [ -f "$upstream/ggml/src/ggml.c" ] || fail "找不到 llama.cpp 源码树 $upstream"
        note "克隆干净源码到 ${src_dir#$repo/}"
        mkdir -p "$(dirname "$src_dir")"
        git clone --quiet --no-hardlinks "$upstream" "$src_dir"
        git -C "$src_dir" checkout --quiet "$commit"
    else
        fail "LLAMA_SRC_DIR=$src_dir 不存在"
    fi
fi
[ "$(git -C "$src_dir" rev-parse --short HEAD 2>/dev/null)" = "$commit" ] \
    || fail "$src_dir 的 HEAD 不是 $commit（$(git -C "$src_dir" rev-parse --short HEAD 2>/dev/null)）"

#-------------------- 主机版（Windows 原生） --------------------
if [ "$mode" = all ] || [ "$mode" = host ]; then
    stamp=$host_dir/.built-$commit-$stamp_tag
    if [ "${FORCE:-0}" != 1 ] && stamp_fresh "$stamp" && [ -f "$host_dir/bin/llama-bench.exe" ]; then
        note "主机版已是最新（$host_dir/bin）"
    else
        for t in "$cmake_exe" "$ninja_exe" "$cc_exe" "$cxx_exe"; do [ -x "$t" ] || fail "缺少 $t"; done
        mkdir -p "$host_dir"
        # shellcheck disable=SC2086
        "$cmake_exe" -S "$src_dir" -B "$host_dir" -G Ninja \
            -DCMAKE_MAKE_PROGRAM="$ninja_exe" -DCMAKE_C_COMPILER="$cc_exe" -DCMAKE_CXX_COMPILER="$cxx_exe" \
            -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF -DGGML_CCACHE=OFF \
            -DLLAMA_CURL=OFF -DLLAMA_BUILD_SERVER=ON -DLLAMA_BUILD_UI=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=ON \
            $extra_cmake > "$host_dir/configure.log" 2>&1 || { tail -n 30 "$host_dir/configure.log"; fail "主机版 cmake 配置失败（$host_dir/configure.log）"; }
        # shellcheck disable=SC2086
        "$cmake_exe" --build "$host_dir" --target $targets -j "$jobs" > "$host_dir/build.log" 2>&1 \
            || { grep -n -E 'error|Error' "$host_dir/build.log" | tail -n 30; fail "主机版构建失败（$host_dir/build.log）"; }
        date '+%Y-%m-%d %H:%M:%S' > "$stamp"
        note "主机版编好（$host_dir/bin）"
    fi
fi

#-------------------- aarch64 交叉版（WSL archlinux） --------------------
if [ "$mode" = all ] || [ "$mode" = cross ]; then
    stamp=$arm_dir/.built-$commit-$stamp_tag
    if [ "${FORCE:-0}" != 1 ] && stamp_fresh "$stamp"; then
        note "交叉版已是最新（$arm_dir/bin）"
    else
        # 工具链压缩包：先用 build/qwen3-8b/toolchain/ 里的，没有就从 plan-scratch 挪过来，再没有就经代理下载并核对 sha256
        tarball=$out_root/toolchain/$toolchain_name.tar.xz
        if [ ! -f "$tarball" ]; then
            mkdir -p "$(dirname "$tarball")"
            for cand in "$repo/build/qwen3-8b/plan-scratch/toolchain/$toolchain_name.tar.xz"; do
                if [ -f "$cand" ]; then cp "$cand" "$tarball"; break; fi
            done
        fi
        if [ ! -f "$tarball" ]; then
            note "下载 Arm GNU Toolchain 13.3.Rel1（经代理）"
            curl -sS -L -x http://127.0.0.1:7897 -o "$tarball.part" "$toolchain_url" || fail "工具链下载失败，Clash 在运行吗？"
            mv "$tarball.part" "$tarball"
        fi
        echo "$target_toolchain_tarball_sha256  $tarball" | sha256sum -c - > /dev/null || fail "工具链压缩包的 sha256 不对：$tarball"

        mkdir -p "$arm_dir" "$out_root/toolchain"
        repo_wsl=$(MSYS_NO_PATHCONV=1 wsl.exe -d archlinux -e wslpath -a "$(cygpath -w "$repo")" 2>/dev/null | tr -d '\r' || true)
        [ -n "$repo_wsl" ] || fail "进不了 WSL 的 archlinux 发行版"
        # 脚本里只放仓库在 WSL 里的路径（由调用方换算），避免盘符写死
        out_root_rel_toolchain=${tarball#$repo/}
        arm_dir_rel=${arm_dir#$repo/}
        # 在 WSL 里跑的构建脚本：工具链解包到家目录下的固定位置（WSL 重启不丢；/tmp 里那份还在就先用它），
        # 在 WSL 自己的文件系统里构建。WSL 里若装着 x86_64 的 OpenSSL，find_package 会把它捞进 aarch64 的链接，
        # 所以交叉版关掉 HTTPS 支持（LLAMA_OPENSSL=OFF）。
        wsl_script=$out_root/toolchain/xbuild.sh
        cat > "$wsl_script" <<WSLEOF
#!/bin/bash
# 由 tools/qwen3_8b_toolchain_check.sh 生成，在 WSL archlinux 里执行
set -u
name=$repo_wsl
tc_name=$toolchain_name
tc_dir=
for cand in \$HOME/qwen3_8b/toolchain/\$tc_name /tmp/planprobe-toolchain/\$tc_name; do
    [ -x \$cand/bin/aarch64-none-linux-gnu-g++ ] && tc_dir=\$cand && break
done
src=\$(wslpath -a '$(cygpath -w "$src_dir")')
work=\$HOME/qwen3_8b/build-$commit-$stamp_tag
if [ -z "\$tc_dir" ]; then
    mkdir -p \$HOME/qwen3_8b/toolchain
    tar -xJf \$name/$out_root_rel_toolchain -C \$HOME/qwen3_8b/toolchain || { echo "configure_exit=tar"; exit 1; }
    tc_dir=\$HOME/qwen3_8b/toolchain/\$tc_name
fi
rm -rf \$work && mkdir -p \$work/src
tar --exclude=.git -C \$src -cf - . | tar -C \$work/src -xf -
export PATH=\$tc_dir/bin:\$PATH
cmake -S \$work/src -B \$work/build -G Ninja -DCMAKE_BUILD_TYPE=Release \\
    -DCMAKE_SYSTEM_NAME=Linux -DCMAKE_SYSTEM_PROCESSOR=aarch64 \\
    -DCMAKE_C_COMPILER=aarch64-none-linux-gnu-gcc -DCMAKE_CXX_COMPILER=aarch64-none-linux-gnu-g++ \\
    -DGGML_NATIVE=OFF -DGGML_CPU_ARM_ARCH=armv8-a -DBUILD_SHARED_LIBS=OFF -DGGML_OPENMP=OFF \\
    -DLLAMA_OPENSSL=OFF \\
    -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=ON -DLLAMA_BUILD_SERVER=ON -DLLAMA_BUILD_UI=OFF \\
    -DCMAKE_EXE_LINKER_FLAGS=-static $extra_cmake > \$work/configure.log 2>&1
rc=\$?
echo "configure_exit=\$rc"
grep -n -i 'error' \$work/configure.log | tail -n 20
if [ "\$rc" = 0 ] && [ -f \$work/build/build.ninja ]; then
    cmake --build \$work/build --target $targets -j $jobs > \$work/build.log 2>&1
    rc=\$?
    echo "build_exit=\$rc"
    grep -n -E 'error|Error' \$work/build.log | tail -n 20
    if [ "\$rc" = 0 ]; then
        mkdir -p \$name/$arm_dir_rel/bin
        for t in $targets; do cp \$work/build/bin/\$t \$name/$arm_dir_rel/bin/; done
        ls -la \$name/$arm_dir_rel/bin/
    fi
else
    tail -n 30 \$work/configure.log
fi
WSLEOF
        grep -q "$arm_dir_rel" "$wsl_script" || fail "WSL 脚本生成有误"
        wsl_path=$(MSYS_NO_PATHCONV=1 wsl.exe -d archlinux -e wslpath -a "$(cygpath -w "$wsl_script")" 2>/dev/null | tr -d '\r' || true)
        [ -n "$wsl_path" ] || fail "进不了 WSL 的 archlinux 发行版"
        note "在 WSL archlinux 里交叉构建（日志 $arm_dir/xbuild.out）"
        mkdir -p "$arm_dir"
        MSYS_NO_PATHCONV=1 wsl.exe -d archlinux -e bash "$wsl_path" > "$arm_dir/xbuild.out" 2>&1 || true
        grep -q '^configure_exit=0' "$arm_dir/xbuild.out" || { tail -n 30 "$arm_dir/xbuild.out"; fail "交叉版 cmake 配置失败"; }
        grep -q '^build_exit=0' "$arm_dir/xbuild.out" || { tail -n 30 "$arm_dir/xbuild.out"; fail "交叉版构建失败"; }
        date '+%Y-%m-%d %H:%M:%S' > "$stamp"
        note "交叉版编好（$arm_dir/bin）"
    fi
fi

[ "${SKIP_CHECK:-0}" = 1 ] && exit 0

#-------------------- 验收 --------------------
fail=0
want_host=0
want_arm=0
case "$mode" in
    all | check) want_host=1; want_arm=1 ;;
    host)        want_host=1 ;;
    cross)       want_arm=1 ;;
esac
if [ "$want_host" = 1 ]; then
    for t in $host_bin; do [ -f "$t" ] || { echo "FAIL: 缺 $t"; fail=1; }; done
    if [ -f "$host_dir/bin/llama-bench.exe" ] && [ -n "$expect_version" ]; then
        ver=$("$host_dir/bin/llama-bench.exe" --version 2>&1 | tr -d '\r')
        case "$ver" in
            *"$expect_version"*) note "主机版 llama-bench：$(echo "$ver" | head -n 1)" ;;
            *) echo "FAIL: 主机版 llama-bench --version 没有 $expect_version：$ver"; fail=1 ;;
        esac
    fi
fi
if [ "$want_arm" = 1 ]; then
    for t in $targets; do
        [ -f "$arm_dir/bin/$t" ] || { echo "FAIL: 缺 $arm_dir/bin/$t"; fail=1; }
    done
    if [ $fail -eq 0 ]; then
        # 交叉版在 WSL 里用 file 确认
        arm_wsl=$(MSYS_NO_PATHCONV=1 wsl.exe -d archlinux -e wslpath -a "$(cygpath -w "$arm_dir/bin")" 2>/dev/null | tr -d '\r' || true)
        file_out=$(MSYS_NO_PATHCONV=1 wsl.exe -d archlinux -e bash -c "cd '$arm_wsl' && file $targets" | tr -d '\r' || true)
        echo "$file_out" | cut -c1-160
        n=$(echo "$file_out" | grep -c -E 'ELF 64-bit LSB executable, ARM aarch64.*statically linked')
        [ "$n" -eq 7 ] || { echo "FAIL: 交叉版七件里只有 $n 件是 ARM aarch64 静态链接"; fail=1; }
    fi
fi
[ $fail -eq 0 ] || exit 1
note "TOOLCHAIN_CHECK PASSED：主机版七件在 $host_dir/bin，交叉版七件静态 aarch64 在 $arm_dir/bin（本次验收：主机版=$want_host 交叉版=$want_arm）"
exit 0
