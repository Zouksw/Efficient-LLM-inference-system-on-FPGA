#!/usr/bin/env bash
# run_checks.sh —— v5 K-quant GEMV 核的主机检查（方案 S4 的 ①–④）
#
# 用法：bash hls/gemv_k/run_checks.sh [--with-hls]
#   不带参数：只做不依赖 Vitis 的三项（几秒钟）
#   --with-hls：再读 Vitis HLS 留下的日志与报告（先跑过 hls/gemv_k/run_hls.py 的 csim、synth、cosim 三步）
#
# 检查项与判据（全部成立才退出码 0，最后一行是 GEMV_K_CHECKS PASSED）：
#   ① 可移植模型对拍：hls/gemv_k/run_host_check.sh 打印 GEMV_K_HOST_CHECK PASSED
#      （四种类型每个 256 权重块的整数和与 llama.cpp 通用点积逐位相同，行结果相对误差 ≤ 1e-5）
#   ② 独立 C 仿真：系统 g++ + Vitis HLS 的头文件编测试平台与 HLS 源码，CSIM PASSED: 25 个用例通过，0 个失败，
#      没有「流里留有数据」的警告；三种权重、三个出口（A、B、C）、多段段表、多描述符、出错码都对上黄金结果
#   ③ 寄存器表：hls/gemv_k/gemv_k_regs.h（run_hls.py 从工具生成的驱动头文件抄出）与 gemv_k_abi.h 逐项相同，
#      并且没有 ABI 头里没列的寄存器（比如按引用传参又被回读时多出来的输入寄存器）。没有 regs.h 就跳过并说明
#   ④ --with-hls：
#      a. Vitis 的 C 仿真日志里有 CSIM PASSED
#      b. 综合报告（hls/gemv_k/reports/csynth_<tag>.rpt）顶层没有违例、时序余量 ≥ 0，
#         DSP ≤ 630、BRAM_18K ≤ 365、LUT ≤ 68,520（方案 §3.4 的资源包络）；
#         各条流水线的启动间隔（II）不大于设计值
#      c. 协同仿真的日志通过；测试平台打印的每个用例里，读回拍数 ≥ 1024 的，AR 数 ÷ 拍数 ≤ 1/64（平均每条突发 ≥ 64 拍）
# 环境变量：GXX（C++ 编译器）、HLS_INC（Vitis HLS 头文件目录，默认 E:/Vivado/2026.1/Vitis/include）、
#            GEMV_K_TAG（报告后缀，与 run_hls.py 的同名变量一致，默认 v5）。

set -uo pipefail

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
cd "$repo"

here=hls/gemv_k
gxx=${GXX:-C:/msys64/ucrt64/bin/g++.exe}
hls_inc=${HLS_INC:-E:/Vivado/2026.1/Vitis/include}
tag=${GEMV_K_TAG:-v5}
with_hls=0
for a in "$@"; do
    case "$a" in
        --with-hls) with_hls=1 ;;
        *) echo "用法：bash hls/gemv_k/run_checks.sh [--with-hls]" >&2; exit 2 ;;
    esac
done

fail_n=0
exe=$repo/build/qwen3-8b/gemv_k_hls/tb.exe

say()  { echo "[run_checks] $*"; }
bad()  { echo "FAIL: $*"; fail_n=$((fail_n + 1)); }

#-------------------- ① 可移植模型对拍 --------------------
say "① 可移植模型对拍（run_host_check.sh）"
if out1=$(GXX="$gxx" bash "$here/run_host_check.sh" 2>&1); then
    say "$(printf '%s\n' "$out1" | tail -n 1)"
else
    bad "run_host_check.sh 退出码非 0：$(printf '%s\n' "$out1" | tail -n 3 | tr '\n' ' ')"
fi

#-------------------- ② 独立 C 仿真 --------------------
say "② 独立 C 仿真（系统 g++ + Vitis HLS 头文件）"
inc_unix=$(cygpath -u "$hls_inc" 2>/dev/null || echo "$hls_inc")
mkdir -p "$(dirname "$exe")"
rm -f "$exe"                       # 一定要删旧的：编不过时留着旧的可执行文件，跑出来的是过期结果
# -ffp-contract=off：C 仿真里不许把「乘再加」融合成 FMA，RTL 里没有这种融合
if ! "$gxx" -std=c++17 -O1 -ffp-contract=off -Wall -Wextra -Wno-unused-parameter -Wno-unused-variable \
        -I "$inc_unix" -I "$here" -o "$exe" "$here/gemv_k_tb.cpp" "$here/gemv_k_hls.cpp" "$here/gemv_k.cpp" 2> "$exe.build.log"; then
    tail -n 20 "$exe.build.log"
    bad "独立 C 仿真编译失败"
else
    log=$repo/build/qwen3-8b/gemv_k_hls/csim.log
    PATH="$(dirname "$(cygpath -u "$gxx")"):$PATH" "$exe" < /dev/null > "$log" 2>&1 || true
    if grep -q "^CSIM PASSED: 25 个用例通过，0 个失败" "$log"; then
        say "CSIM PASSED: 25 个用例通过，0 个失败（$log）"
    else
        grep "^\[FAIL\]\|CSIM" "$log" | head -n 30
        bad "独立 C 仿真没有全过"
    fi
    if grep -q "contains leftover data" "$log"; then
        bad "C 仿真结束时有流里留着数据（RTL 里会串到下一个描述符，或者挂死）"
    fi
fi

#-------------------- ③ 寄存器表 --------------------
say "③ 寄存器表与 ABI 头逐项核对"
regs=$here/gemv_k_regs.h
abi=$here/gemv_k_abi.h
if [ ! -f "$regs" ]; then
    say "没有 $regs（还没跑过 run_hls.py 的综合步），跳过"
else
    # get <文件> <宏名>：取 #define 的值（按 16/10 进制读成十进制）
    get() { awk -v n="$2" '$1 == "#define" && $2 == n { print ($3 ~ /^0[xX]/ ? strtonum($3) : $3 + 0); exit }' "$1"; }
    n_pair=0
    while read -r a h; do
        va=$(get "$abi" "$a")
        vh=$(get "$regs" "$h")
        if [ -z "$va" ] || [ -z "$vh" ]; then
            bad "寄存器表核对：取不到 $a（ABI 头）或 $h（regs.h）的值"
        elif [ "$va" != "$vh" ]; then
            bad "寄存器表核对：$a = $va，ABI 头写的是 $vh"
        fi
        n_pair=$((n_pair + 1))
    done <<EOF
GEMV_K_REG_CTRL GEMV_K_HLS_CONTROL_ADDR_AP_CTRL
GEMV_K_REG_FIRST GEMV_K_HLS_CONTROL_ADDR_FIRST_DATA
GEMV_K_REG_COUNT GEMV_K_HLS_CONTROL_ADDR_COUNT_DATA
GEMV_K_REG_EXIT GEMV_K_HLS_CONTROL_ADDR_EXIT_MODE_DATA
GEMV_K_REG_ID GEMV_K_HLS_CONTROL_ADDR_ID_DATA
GEMV_K_REG_ERR GEMV_K_HLS_CONTROL_ADDR_ERR_DATA
GEMV_K_REG_AR_CNT GEMV_K_HLS_CONTROL_ADDR_AR_CNT_DATA
GEMV_K_REG_BEAT_CNT GEMV_K_HLS_CONTROL_ADDR_BEAT_CNT_DATA
GEMV_K_REG_MUL_CNT GEMV_K_HLS_CONTROL_ADDR_MUL_CNT_DATA
GEMV_K_REG_SYNC_CNT GEMV_K_HLS_CONTROL_ADDR_SYNC_CNT_DATA
GEMV_K_REG_DONE_CNT GEMV_K_HLS_CONTROL_ADDR_DONE_CNT_R_DATA
GEMV_K_DESC_RING GEMV_K_HLS_CONTROL_ADDR_DESCS_BASE
GEMV_K_SEG_TABLE GEMV_K_HLS_CONTROL_ADDR_SEGMENTS_BASE
GEMV_K_RESULT_RAM GEMV_K_HLS_CONTROL_ADDR_RESULT_RAM_BASE
EOF
    # 跨度：工具给的是最后一块存储的末址，ABI 给的是字节数
    span=$(get "$regs" GEMV_K_HLS_CONTROL_ADDR_RESULT_RAM_HIGH)
    span_abi=$(get "$abi" GEMV_K_ADDR_SPAN)
    if [ -n "$span" ] && [ "$span_abi" != "$((span + 1))" ]; then
        bad "寄存器表核对：AXI-Lite 跨度 ABI 是 $span_abi 字节，工具给的末址是 $span（差 1 才对）"
    fi
    # 三块存储的容量：工具的深度是「多少个 WIDTH 位的字」，换算成字节跟 ABI 头比
    cap_check() {   # $1 说明  $2 ABI 字节数  $3 存储名（工具宏名里的那一段）
        local d=$(get "$regs" "GEMV_K_HLS_CONTROL_DEPTH_$3") w=$(get "$regs" "GEMV_K_HLS_CONTROL_WIDTH_$3")
        if [ -n "$d" ] && [ -n "$w" ] && [ "$2" != "$((d * w / 8))" ]; then
            bad "寄存器表核对：$1 ABI 是 $2 字节，工具给的是 $3 深 $d × $w 位 = $((d * w / 8)) 字节"
        fi
    }
    cap_check "描述符环" "$(( $(get "$abi" GEMV_K_DESC_RING_SIZE) * $(get "$abi" GEMV_K_DESC_BYTES) ))" DESCS
    cap_check "段表"     "$(( $(get "$abi" GEMV_K_SEG_COUNT) * $(get "$abi" GEMV_K_SEG_BYTES) ))"         SEGMENTS
    cap_check "结果 RAM" "$(( $(get "$abi" GEMV_K_RESULT_FLOATS) * 4 ))"                                   RESULT_RAM
    # 工具给的每个地址都要认得：ABI 头列的寄存器；每个输出寄存器后面跟的控制字（*_CTRL）；三块存储的末址（*_HIGH）。
    # 多出来的都算不对——尤其是按引用传参又被回读时生成的输入寄存器（*_I_DATA、*_O_DATA），有了它偏移就跟 ABI 头错开
    while read -r name; do
        case "$name" in
            GEMV_K_HLS_CONTROL_ADDR_AP_CTRL|GEMV_K_HLS_CONTROL_ADDR_GIE|GEMV_K_HLS_CONTROL_ADDR_IER|\
            GEMV_K_HLS_CONTROL_ADDR_ISR|GEMV_K_HLS_CONTROL_ADDR_FIRST_DATA|GEMV_K_HLS_CONTROL_ADDR_COUNT_DATA|\
            GEMV_K_HLS_CONTROL_ADDR_EXIT_MODE_DATA|GEMV_K_HLS_CONTROL_ADDR_ID_DATA|GEMV_K_HLS_CONTROL_ADDR_ID_CTRL|\
            GEMV_K_HLS_CONTROL_ADDR_ERR_DATA|GEMV_K_HLS_CONTROL_ADDR_ERR_CTRL|GEMV_K_HLS_CONTROL_ADDR_AR_CNT_DATA|\
            GEMV_K_HLS_CONTROL_ADDR_AR_CNT_CTRL|GEMV_K_HLS_CONTROL_ADDR_BEAT_CNT_DATA|GEMV_K_HLS_CONTROL_ADDR_BEAT_CNT_CTRL|\
            GEMV_K_HLS_CONTROL_ADDR_MUL_CNT_DATA|GEMV_K_HLS_CONTROL_ADDR_MUL_CNT_CTRL|GEMV_K_HLS_CONTROL_ADDR_SYNC_CNT_DATA|\
            GEMV_K_HLS_CONTROL_ADDR_SYNC_CNT_CTRL|GEMV_K_HLS_CONTROL_ADDR_DONE_CNT_R_DATA|\
            GEMV_K_HLS_CONTROL_ADDR_DONE_CNT_R_CTRL|GEMV_K_HLS_CONTROL_ADDR_DESCS_BASE|GEMV_K_HLS_CONTROL_ADDR_DESCS_HIGH|\
            GEMV_K_HLS_CONTROL_ADDR_SEGMENTS_BASE|GEMV_K_HLS_CONTROL_ADDR_SEGMENTS_HIGH|\
            GEMV_K_HLS_CONTROL_ADDR_RESULT_RAM_BASE|GEMV_K_HLS_CONTROL_ADDR_RESULT_RAM_HIGH) ;;
            *) bad "寄存器表里有 ABI 头没列的地址 $name" ;;
        esac
    done < <(awk '$1 == "#define" && $2 ~ /^GEMV_K_HLS_CONTROL_ADDR_/ { print $2 }' "$regs")
    n_addr=$(grep -c "#define GEMV_K_HLS_CONTROL_ADDR_" "$regs")
    if [ "$fail_n" -eq 0 ]; then
        say "寄存器表与 ABI 头一致（$n_pair 项偏移、$n_addr 个地址都在 ABI 头里、三块存储的容量、跨度）"
    fi
fi

#-------------------- ⑤ P2 Q2_K tiled GEMM 主机对拍 --------------------
say "⑤ P2 Q2_K tiled GEMM 主机对拍"
if GXX="$gxx" bash "$here/run_gemm_tiled_check.sh"; then
    say "P2 Q2_K tiled GEMM 主机对拍通过"
else
    bad "P2 Q2_K tiled GEMM 主机对拍失败"
fi

#-------------------- ④ Vitis HLS 留下的日志与报告 --------------------
if [ "$with_hls" = 1 ]; then
    hls_out=$repo/build/qwen3-8b/hls
    say "④a Vitis 的 C 仿真日志"
    vc=$(ls -t "$hls_out/$tag"/csim/csim.log 2>/dev/null | head -n 1)
    if [ -z "$vc" ]; then
        bad "找不到 $hls_out/$tag/csim/csim.log（先跑 run_hls.py 的 csim 步）"
    elif grep -q "CSIM PASSED" "$vc"; then
        say "Vitis C 仿真：$(grep "CSIM PASSED" "$vc" | tail -n 1)"
    else
        bad "Vitis 的 C 仿真日志里没有 CSIM PASSED"
    fi

    say "④b 综合报告：违例、时序、资源包络、流水线启动间隔"
    rpt=$here/reports/csynth_$tag.rpt
    if [ ! -f "$rpt" ]; then
        bad "找不到综合报告 $rpt（先跑 run_hls.py 的 synth 步）"
    else
        # 顶层那一行：违例类型、时序余量、BRAM_18K、DSP、FF、LUT
        top=$(awk -F'|' '/^\|\+ *gemv_k / { gsub(/ /, "", $0); print; exit }' "$rpt")
        if [ -z "$top" ]; then
            bad "综合报告里找不到顶层 gemv_k 那一行"
        else
            IFS='|' read -r _ name issue viol _ _ _ _ _ _ slack bram dsp ff lut _ <<< "$top"
            bram_n=${bram%%(*}; dsp_n=${dsp%%(*}; lut_n=${lut%%(*}; ff_n=${ff%%(*}
            say "综合报告 $(basename "$rpt")：违例类型 ${issue}，时序余量 ${slack} ns，BRAM_18K ${bram_n}，DSP ${dsp_n}，LUT ${lut_n}，FF ${ff_n}"
            [ "$issue" = "-" ] || bad "综合报告的顶层带违例：${issue}"
            awk -v s="$slack" 'BEGIN { exit !(s + 0 >= 0) }' || bad "综合后的时序余量是 ${slack} ns（要 ≥ 0）"
            [ "$bram_n" -le 365 ]    || bad "BRAM_18K ${bram_n} 超过包络 365"
            [ "$dsp_n" -le 630 ]     || bad "DSP ${dsp_n} 超过包络 630"
            [ "$lut_n" -le 68520 ]   || bad "LUT ${lut_n} 超过包络 68,520"
        fi
        # 各条流水线的启动间隔：循环行紧跟在它的流水线模块行后面，模块行的名字里有函数名
        awk -F'|' -v fail_ref=0 '
            function trim(s) { gsub(/^ +| +$/, "", s); return s }
            /Pipeline/ { if (match($0, /p_anonymous_namespace_[A-Za-z0-9_]*Pipeline/)) { cur = substr($0, RSTART + 21, RLENGTH - 21); sub(/_[0-9]+_Pipeline.*$/, "", cur); sub(/_Pipeline.*$/, "", cur) } }
            /^ *\| *o *VITIS_LOOP/ {
                fn = cur; lat = trim($5); ii = trim($6); trip = trim($7); piped = trim($8)
                printf "[run_checks]     流水线 %-10s 每次迭代 %-6s 拍，启动间隔 %-4s，迭代次数 %-14s pipelined=%s\n", fn, lat, ii, trip, piped
                if (fn == "") next
                want = tgt[fn]
                if (piped != "yes") { printf "FAIL: 流水线 %s 没有流水化（piped=%s）\n", fn, piped; fail_ref = 1 }
                else if (want != "" && ii != "-" && (ii + 0) > want) { printf "FAIL: 流水线 %s 的启动间隔是 %s，设计值 ≤ %s\n", fn, ii, want; fail_ref = 1 }
            }
            BEGIN { tgt["load_act"] = 1; tgt["reader"] = 1; tgt["fill"] = 1; tgt["repeat"] = 1; tgt["unit"] = 1
                    tgt["accum"] = 1; tgt["basecalc"] = 8; tgt["rowsnap"] = 1; tgt["plan"] = 2; tgt["finish"] = 8; tgt["store_out"] = 1 }
            END { exit fail_ref }' "$rpt" || bad "有流水线的启动间隔大于设计值（见上面 FAIL 行）"
    fi

    say "④c 协同仿真"
    vcx=$(ls -t "$hls_out/$tag"/cosim/cosim.rpt 2>/dev/null | head -n 1)
    vsim=$(ls -t "$hls_out/$tag"/cosim/simulate.log 2>/dev/null | head -n 1)
    if [ -z "$vcx" ] || [ -z "$vsim" ]; then
        bad "找不到 $hls_out/$tag/cosim/ 下的 cosim.rpt 与 simulate.log（先跑 run_hls.py 的 cosim 步）"
    else
        grep -q "CSIM PASSED" "$vsim" || bad "协同仿真的测试平台输出里没有 CSIM PASSED"
        # 读回拍数多的用例：AR 数 ÷ 拍数要 ≤ 1/64。小用例每个口只读十几拍，天然到不了这条线，不算
        n_ar=0
        while IFS='|' read -r label beats ars; do
            if [ "$beats" -ge 1024 ]; then
                n_ar=$((n_ar + 1))
                [ "$((ars * 64))" -le "$beats" ] || bad "协同仿真用例「$label」：读 $beats 拍用了 $ars 个 AR，平均每条突发不到 64 拍"
            fi
        done < <(sed -n 's/^\[PASS\] \(.*\)  *err=[0-9]* done=[0-9]* beats=\([0-9]*\) ars=\([0-9]*\).*/\1|\2|\3/p' "$vsim" | sed 's/  */ /g; s/ |$/|/')
        if [ "$n_ar" -eq 0 ]; then
            bad "协同仿真的日志里没有读回拍数 ≥ 1024 的用例，没法核 AR ÷ 拍数"
        else
            say "协同仿真：$n_ar 个大用例的 AR ÷ 拍数都 ≤ 1/64"
        fi
    fi
fi

if [ "$fail_n" -eq 0 ]; then
    echo "GEMV_K_CHECKS PASSED"
    exit 0
fi
echo "GEMV_K_CHECKS FAILED: $fail_n 项不过"
exit 1
