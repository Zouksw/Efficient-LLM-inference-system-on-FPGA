# chipdoctor/ggml-fpga/CMakeLists.txt —— ggml-fpga 后端的构建定义
#
# 本文件不单独配置：补丁 0001-ggml-fpga-backend.patch 在 llama.cpp 的 ggml/src/CMakeLists.txt 末尾加了
#   if (GGML_FPGA) add_subdirectory(${GGML_FPGA_DIR} ggml-fpga) ...
# 进到这里时 ggml_add_backend_library() 与目标 ggml-base、ggml 都已定义。
#
# 缓存变量：
#   GGML_FPGA_DIR       本目录（补丁里的默认值是从源码拷贝的位置回推到仓库的 chipdoctor/ggml-fpga）
#   GGML_FPGA_CORE_DIR  v5 核可移植 C 模型所在目录（默认仓库里的 hls/gemv_k）

set(GGML_FPGA_CORE_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../../hls/gemv_k" CACHE PATH
    "ggml-fpga: directory of the v5 core portable model (hls/gemv_k)")

ggml_add_backend_library(ggml-fpga
                         ggml-fpga.cpp
                         fpga_emulate.cpp
                         fpga_board.cpp
                         ${GGML_FPGA_CORE_DIR}/gemv_k.cpp)

# ggml/src 要显式加：ggml_add_backend_library() 加的「..」是相对本目录的，而 ggml-impl.h、ggml-backend-impl.h、
# ggml-common.h 都在 llama.cpp 的 ggml/src 里（BLAS 那种树内后端靠目录层级自然看得到，本目录在树外）
target_include_directories(ggml-fpga PRIVATE
    ${CMAKE_CURRENT_SOURCE_DIR}
    ${CMAKE_CURRENT_SOURCE_DIR}/include
    ${GGML_FPGA_CORE_DIR}
    ${CMAKE_SOURCE_DIR}/ggml/src)

if (NOT GGML_BACKEND_DL)
    # ggml 本体（ggml-backend-reg.cpp）要找 ggml-fpga.h
    target_include_directories(ggml PUBLIC ${CMAKE_CURRENT_SOURCE_DIR}/include)

    # 量化函数 ggml_get_type_traits_cpu 在 ggml-cpu 里。ggml-cpu 是能直接链的库时拿真函数
    # （与 CPU 内核算同一个 MUL_MAT 时用的量化函数逐位相同）；ggml-cpu 是动态加载时退回模型自带的参考实现。
    if (TARGET ggml-cpu)
        target_link_libraries(ggml-fpga PRIVATE ggml-cpu)
        target_compile_definitions(ggml-fpga PRIVATE GGML_FPGA_HAVE_CPU_QUANT)
    endif()
endif()
