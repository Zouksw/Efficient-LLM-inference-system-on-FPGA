"""生成 ggml-fpga 的构建胶水补丁（0001-ggml-fpga-backend.patch）。

把三处改动打在一份干净的 llama.cpp 源码拷贝（commit f5027fb）上，再用 git diff 导出补丁。
改动只有三处（方案 §3.3：ggml/CMakeLists.txt 加开关、ggml/src/ggml-backend-reg.cpp 同处加注册）：
  1. ggml/CMakeLists.txt               加 GGML_FPGA 开关与 GGML_FPGA_DIR（后端源码目录）
  2. ggml/src/CMakeLists.txt           开关打开时 add_subdirectory 后端目录、给 ggml 定义 GGML_USE_FPGA
  3. ggml/src/ggml-backend-reg.cpp     include ggml-fpga.h，在 BLAS 之后、CPU 之前注册
ggml-cpu、调度器、图构建零改动。

用法：
    python -I make_glue_patch.py <llama.cpp 源码拷贝目录> [<补丁输出路径>]
源码拷贝必须是 f5027fb 的干净检出（本脚本会原地打上改动）。补丁输出路径省略时打印到标准输出。
设计出处：docs/archive/qwen3-8b/deployment-plan.md §3.3、§6.1 的 S5 行。
"""
import io
import os
import subprocess
import sys

COMMIT = "f5027fb"

# (相对路径, 锚点原文, 紧跟在锚点之后插入的文字)；锚点在文件里必须恰好出现一次
EDITS = [
    (
        "ggml/CMakeLists.txt",
        'set(GGML_BLAS_VENDOR ${GGML_BLAS_VENDOR_DEFAULT} CACHE STRING\n'
        '                                            "ggml: BLAS library vendor")\n',
        'option(GGML_FPGA                              "ggml: use FPGA backend (K-quant GEMV in the PL)" OFF)\n'
        '# the backend sources live in the FPGA project (chipdoctor/ggml-fpga); the default points back to it\n'
        '# from the usual location of the build source copy (build/qwen3-8b/src/<name>) - override with -DGGML_FPGA_DIR=\n'
        'set(GGML_FPGA_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../../../../../chipdoctor/ggml-fpga" CACHE PATH\n'
        '                                            "ggml: source directory of the ggml-fpga backend")\n',
    ),
    (
        "ggml/src/CMakeLists.txt",
        "ggml_add_backend(OPENVINO)\n",
        '\n'
        'if (GGML_FPGA)\n'
        '    message(STATUS "Including FPGA backend")\n'
        '    add_subdirectory(${GGML_FPGA_DIR} ggml-fpga)\n'
        '    if (NOT GGML_BACKEND_DL)\n'
        '        target_compile_definitions(ggml PUBLIC GGML_USE_FPGA)\n'
        '    endif()\n'
        'endif()\n',
    ),
    (
        "ggml/src/ggml-backend-reg.cpp",
        "#ifdef GGML_USE_BLAS\n"
        '#include "ggml-blas.h"\n'
        "#endif\n",
        "#ifdef GGML_USE_FPGA\n"
        '#include "ggml-fpga.h"\n'
        "#endif\n",
    ),
    (
        "ggml/src/ggml-backend-reg.cpp",
        "#ifdef GGML_USE_BLAS\n"
        "        register_backend(ggml_backend_blas_reg());\n"
        "#endif\n",
        "#ifdef GGML_USE_FPGA\n"
        "        register_backend(ggml_backend_fpga_reg());\n"
        "#endif\n",
    ),
]


def main():
    if len(sys.argv) < 2:
        sys.stderr.write(__doc__)
        return 2
    src = os.path.abspath(sys.argv[1])
    out = sys.argv[2] if len(sys.argv) > 2 else "-"

    head = subprocess.run(["git", "-C", src, "rev-parse", "--short", "HEAD"], capture_output=True, text=True).stdout.strip()
    if not head.startswith(COMMIT):
        sys.stderr.write(f"FAIL: {src} 的 HEAD 是 {head}，不是 {COMMIT}\n")
        return 1

    done = {rel: 0 for rel, _, _ in EDITS}
    for rel, anchor, insert in EDITS:
        path = os.path.join(src, rel)
        with io.open(path, "rb") as fh:
            data = fh.read()
        if b"\r\n" in data:
            # Windows 上 core.autocrlf=true 会把检出变成 CRLF；统一成 LF 再改，补丁里不带换行符噪音
            # （git 提交与 diff 时本来也会把 CRLF 归一成 LF）
            data = data.replace(b"\r\n", b"\n")
        if insert.encode() in data:
            done[rel] += 1   # 已经打过了
            continue
        n = data.count(anchor.encode())
        if n != 1:
            sys.stderr.write(f"FAIL: {rel} 里锚点出现 {n} 次（应为 1 次），上游源码与 {COMMIT} 不符？\n")
            return 1
        with io.open(path, "wb") as fh:
            fh.write(data.replace(anchor.encode(), (anchor + insert).encode()))
        done[rel] += 1
    print("已打上改动：" + "，".join(f"{k} ×{v}" for k, v in done.items()), file=sys.stderr)

    diff = subprocess.run(["git", "-C", src, "diff", "--no-color", "--no-ext-diff"], capture_output=True).stdout
    if not diff:
        sys.stderr.write("FAIL: git diff 是空的\n")
        return 1
    header = (
        "0001-ggml-fpga-backend.patch —— 把 ggml-fpga 后端挂进 llama.cpp（commit f5027fb）的构建胶水\n"
        "\n"
        "用法（打在构建用的源码拷贝上，不动仓库里的 chipdoctor/deploy/src/llama.cpp）：\n"
        "    git -C <源码拷贝> apply --check <本文件>\n"
        "    git -C <源码拷贝> apply <本文件>\n"
        "    cmake ... -DGGML_FPGA=ON [-DGGML_FPGA_DIR=<chipdoctor/ggml-fpga 的路径>]\n"
        "\n"
        "本文件由 chipdoctor/ggml-fpga/make_glue_patch.py 生成，不要手改。\n"
    )
    text = header + diff.decode("utf-8")
    if out == "-":
        sys.stdout.write(text)
    else:
        with io.open(out, "w", encoding="utf-8", newline="\n") as fh:
            fh.write(text)
        print(f"补丁写在 {out}（{len(text.splitlines())} 行）", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
