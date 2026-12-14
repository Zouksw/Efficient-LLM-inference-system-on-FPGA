#!/usr/bin/env bash
# check_bd_llm_k.sh —— 出 Qwen3-8B 线的比特流（探针版 / 最终版），并做方案写明的断言
#
# 用法：
#   bash scripts/check_bd_llm_k.sh            探针比特流（方案 S6，PROBE=1）
#   bash scripts/check_bd_llm_k.sh --final    最终比特流（方案 S7，PROBE=0；需要 build/qwen3-8b/ip/ 下的 v5 IP）
#   bash scripts/check_bd_llm_k.sh --bd-only  只搭 BD 并验证，不综合（开发时用）
#
# 断言（全部成立才退出码 0）：
#   探针版：比特流存在且比输入新；WNS ≥ 0；4 条 M_AXIS_MM2S 都接到消费者（各自的 S_AXIS_S2MM）；
#           4 个 M_AXI_MM2S 落在 4 个不同的 HP 口；4 个 M_AXI_S2MM 落在各自的 BRAM 控制器；
#           4 块 64 KiB 废料 BRAM 在实现后的网表里还在（块 RAM 原语 ≥ 64）；
#           新 XSA 的 psu_init 与现役镜像相比只多出 HP 口相关的写
#   最终版：综合、实现、write_bitstream 全部完成；WNS ≥ 0；资源在方案 §3.4 的包络内
#           （DSP ≤ 630、BRAM_18K ≤ 365、LUT ≤ 68,520）；psu_init 差异同上
#
# 可重复执行：产物都在且比输入新时不再启动 Vivado，只做断言。环境变量 FORCE=1 才重出。
# 其它环境变量：PL_CLK_MHZ（PL 时钟，默认 300）、JOBS（综合实现并行度，默认 8）、IP_DIR（v5 IP 目录）
#
# 设计出处：docs/archive/qwen3-8b/deployment-plan.md §3.4、§6.1 的 S6/S7 行、§7 第 8 步。

set -euo pipefail

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$repo"

mode=probe
stage=bit
while [ $# -gt 0 ]; do
    case "$1" in
        --final)   mode=final ;;
        --bd-only) stage=bd ;;
        *) echo "unknown argument: $1" >&2; exit 2 ;;
    esac
    shift
done

vivado_bat='E:\Vivado\2026.1\Vivado\bin\vivado.bat'
uv_exe='C:/Users/86187/.local/bin/uv.exe'
pl_clk_mhz=${PL_CLK_MHZ:-300}
jobs=${JOBS:-8}
out=build/qwen3-8b/vivado
export_dir=build/export
ip_dir=${IP_DIR:-build/qwen3-8b/ip}
if [ "$mode" = probe ]; then
    tag=llm_k_probe
    ip_dir=""
else
    tag=llm_k
fi
mkdir -p "$out" "$export_dir"

bit="$export_dir/$tag.bit"
xsa="$export_dir/$tag.xsa"
vlog="$out/${tag}_vivado.log"
topo="$out/${tag}_topology.txt"

fail() { echo "FAIL: $*" >&2; exit 1; }
note() { echo "[check_bd_llm_k] $*"; }

inputs=(scripts/create_bd_llm_k.tcl)
if [ "$mode" = final ]; then
    ip_zip=$(ls "$ip_dir"/xilinx_com_hls_gemv_k_*.zip 2>/dev/null | head -n 1 || true)
    [ -n "$ip_zip" ] || fail "没有找到 v5 IP：$ip_dir/xilinx_com_hls_gemv_k_*.zip（先跑 bash hls/gemv_k/run_checks.sh）"
    inputs+=("$ip_zip")
fi

newer_than_inputs() {
    # $1 是产物；它比 inputs 里每个文件都新才返回 0
    local f=$1 i
    [ -f "$f" ] || return 1
    for i in "${inputs[@]}"; do
        [ "$f" -nt "$i" ] || return 1
    done
    return 0
}

if [ "${FORCE:-0}" != 1 ] && [ "$stage" = bit ] && newer_than_inputs "$bit" && [ -f "$xsa" ] && [ -f "$vlog" ] && [ -f "$topo" ]; then
    note "产物已在且比输入新，跳过 Vivado，只做断言（FORCE=1 可强制重出）"
else
    tcl=$(cygpath -w "$repo/scripts/create_bd_llm_k.tcl" 2>/dev/null || echo "$repo/scripts/create_bd_llm_k.tcl")
    outw=$(cygpath -w "$repo/$out" 2>/dev/null || echo "$repo/$out")
    repow=$(cygpath -w "$repo" 2>/dev/null || echo "$repo")
    logw=$(cygpath -w "$repo/$vlog" 2>/dev/null || echo "$repo/$vlog")
    runbat="$out/run_${tag}_${stage}.bat"
    {
        echo '@echo off'
        echo 'chcp 65001'
        echo "cd /d $repow"
        if [ "$mode" = probe ]; then
            echo "set PROBE=1"
        else
            echo "set PROBE=0"
        fi
        echo "set JOBS=$jobs"
        echo "call $vivado_bat -mode batch -nojournal -log $logw -source $tcl -tclargs $repow $outw $pl_clk_mhz $stage $ip_dir"
        echo 'exit /b %ERRORLEVEL%'
    } > "$runbat"
    # .bat 文件要 CRLF
    sed -i 's/$/\r/' "$runbat"
    note "启动 Vivado（PROBE=$([ "$mode" = probe ] && echo 1 || echo 0)，PL 时钟 ${pl_clk_mhz} MHz，阶段 $stage）"
    MSYS_NO_PATHCONV=1 cmd.exe /d /c "$(cygpath -w "$repo/$runbat")" > "$out/${tag}_${stage}_console.out" 2>&1 || true

    # Vivado 自己的日志里有结论行；Tcl 里出错时没有 RESULT 行，把控制台输出接在后面
    if ! grep -q 'LLM_K_RESULT=' "$vlog" 2>/dev/null; then
        cat "$out/${tag}_${stage}_console.out" >> "$vlog" 2>/dev/null || true
    fi
    grep -q '^LLM_K_RESULT=OK' "$vlog" 2>/dev/null || fail "Vivado 没有跑成功（LLM_K_RESULT 不是 OK），看 $vlog 与 $out/${tag}_${stage}_console.out"
fi

[ "$stage" = bd ] && { note "BD 搭好并通过 validate_bd_design：$topo"; exit 0; }

#-------------------- 断言 --------------------
newer_than_inputs "$bit" || fail "比特流 $bit 不存在或比输入旧"
[ -f "$xsa" ] || fail "XSA $xsa 不存在"

wns=$(grep -a '^LLM_K_WNS=' "$vlog" | tail -n 1 | cut -d= -f2 | tr -d '\r ')
[ -n "$wns" ] || fail "日志里没有 LLM_K_WNS"
if "$uv_exe" run --frozen --no-sync --project hls4ml python -I -c "import sys; sys.exit(0 if float('$wns') >= 0.0 else 1)"; then
    note "WNS = $wns ns（≥ 0）"
else
    fail "WNS = $wns ns，小于 0"
fi

if [ "$mode" = probe ]; then
    for n in 0 1 2 3; do
        line=$(grep -a "^TOPO dma_$n/M_AXIS_MM2S -> " "$topo" || true)
        [ -n "$line" ] || fail "拓扑里没有 dma_$n/M_AXIS_MM2S"
        echo "$line" | grep -q "dma_$n/S_AXIS_S2MM" || fail "dma_$n 的读流没有消费者：$line"
        line=$(grep -a "^TOPO dma_$n/M_AXI_MM2S -> " "$topo" || true)
        echo "$line" | grep -q "ps_e_0/S_AXI_HP${n}_FPD" || fail "dma_$n 的读口不在 HP$n：$line"
        line=$(grep -a "^TOPO dma_$n/M_AXI_S2MM -> " "$topo" || true)
        echo "$line" | grep -q "bram_ctrl_$n/S_AXI" || fail "dma_$n 的写口不在 BRAM 控制器：$line"
        line=$(grep -a "^TOPO dma_$n/S_AXI_LITE -> " "$topo" || true)
        echo "$line" | grep -q "smartconnect_0/" || fail "dma_$n 的 AXI-Lite 从口没接 SmartConnect：$line"
    done
    note "拓扑断言通过：4 条读流都有消费者、4 个读口各在一个 HP 口、4 个写口各在自己的 BRAM 控制器"
    # 4 块 64 KiB 废料 BRAM（各 16 个 RAMB36）必须留在实现后的网表里：它们只写不读，
    # 2026-11-26 实测被 opt_design 整块扫掉过，而拓扑文件是综合前导出的，看不出这件事
    scratch=$(grep -a '^LLM_K_SCRATCH_BRAM_PRIMS=' "$vlog" | tail -n 1 | cut -d= -f2 | tr -d '\r ')
    [ "${scratch:-0}" -ge 64 ] || fail "废料 BRAM 在实现后只剩 ${scratch:-?} 个块 RAM 原语（应 ≥ 64），看 $out/${tag}_utilization_hier.rpt"
    note "废料 BRAM 保住了：$scratch 个块 RAM 原语"
fi

if [ "$mode" = final ]; then
    # 默认值仍是方案 §3.4 的包络；实测超包络时用环境变量显式放宽，避免悄悄改门槛。
    dsp_max=${DSP_MAX:-630}
    bram18_max=${BRAM18_MAX:-365}
    lut_max=${LUT_MAX:-68520}
    util() { grep -a "^LLM_K_UTIL {$1} = " "$vlog" | tail -n 1 | sed 's/.*= //' | tr -d '\r '; }
    dsp=$(util 'DSPs')
    lut=$(util 'CLB LUTs')
    r36=$(util 'RAMB36')
    r18=$(util 'RAMB18')
    for v in "$dsp" "$lut" "$r36" "$r18"; do
        [ -n "$v" ] || fail "日志里缺资源数字（DSPs=$dsp Slice LUTs=$lut RAMB36=$r36 RAMB18=$r18）"
    done
    bram18=$(( ${r36:-0} * 2 + ${r18:-0} ))
    note "资源：DSP $dsp，BRAM_18K $bram18（RAMB36 $r36 + RAMB18 $r18），LUT $lut"
    [ "$dsp" -le "$dsp_max" ] || fail "DSP $dsp 超过包络 $dsp_max"
    [ "$bram18" -le "$bram18_max" ] || fail "BRAM_18K $bram18 超过包络 $bram18_max"
    [ "$lut" -le "$lut_max" ] || fail "LUT $lut 超过包络 $lut_max"
fi

# psu_init：新 XSA 对现役镜像（build/export/llm_platform.xsa，现役 BOOT.BIN 的比特流出自它）
# 只有 0xFD360000–0xFD390000 一带（AFIFM，HP/HPC 口的 AXI FIFO 与 QoS）的写允许变化
"$uv_exe" run --frozen --no-sync --project hls4ml python -I -X utf8 - "$export_dir/llm_platform.xsa" "$xsa" "$out/${tag}_psinit.diff" <<'PYEOF'
import difflib, re, sys, zipfile

old_xsa, new_xsa, diff_path = sys.argv[1:4]

def psu_init(path):
    names = [n for n in zipfile.ZipFile(path).namelist() if n.endswith("psu_init.tcl")]
    if len(names) != 1:
        raise SystemExit(f"FAIL: {path} 里的 psu_init.tcl 不是恰好一个：{names}")
    text = zipfile.ZipFile(path).read(names[0]).decode("utf-8", errors="replace")
    return [ln.rstrip() for ln in text.replace("\r\n", "\n").split("\n") if ln.strip()]

old, new = psu_init(old_xsa), psu_init(new_xsa)
changed = []
for tag, i1, i2, j1, j2 in difflib.SequenceMatcher(None, old, new, autojunk=False).get_opcodes():
    if tag == "equal":
        continue
    for ln in old[i1:i2] + new[j1:j2]:
        changed.append((tag, ln))
# 每条 mask_write 的地址在第二个字段；只有 AFIFM 寄存器块（0xFD360000–0xFD3AFFFF）允许变化
allowed = re.compile(r"^\s*(mask_write|mask_poll)\s+0x0*FD3[6-9A-B][0-9A-Fa-f]{4}\b", re.I)
bad = [ln for _, ln in changed if not allowed.match(ln)]
with open(diff_path, "w", encoding="utf-8", newline="\n") as fh:
    fh.writelines(difflib.unified_diff(old, new, "current/psu_init.tcl", f"{new_xsa}/psu_init.tcl", lineterm="", n=2))
    fh.write("\n")
print(f"psu_init：现役 {len(old)} 行，新版 {len(new)} 行，变化 {len(changed)} 行，全部落在 AFIFM 区 = {not bad}")
for _, ln in changed:
    print("   ", "OK " if allowed.match(ln) else "BAD", ln[:150])
if bad:
    raise SystemExit(f"FAIL: psu_init 有 {len(bad)} 行变化不在 HP 口相关的 AFIFM 区，见 {diff_path}")
PYEOF

note "全部断言通过：$bit、$xsa"
exit 0
