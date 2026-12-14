# rebuild_reset_fix_qwen.tcl - incremental rebuild of the Qwen 270 MHz bitstream
# after the 2026-12-14 reset-polarity fix.
#
# Why this exists
# ---------------
# The Qwen netlist is generated with resetLowPolarity=false
# (qwen/edgellm/scala/src/main/scala/top/EdgeLLMInst.scala:70), so its
# `softReset` output is ACTIVE-HIGH: `assign resetOut = resetDly;` idles 0 and
# pulses 1 for a 0xC0 write.  The Qwen BD had copied the LLaMA wiring, which
# ANDs `softReset` directly with pl_resetn0 into an ACTIVE-LOW ext_reset_in.
# At idle that AND is 0, so proc_sys_reset_0 held the data plane (including
# datapath_0/S00_ARESETN) in reset forever; the first AXI-Lite read hung right
# after the app printed `axi_base=0x1000000000`.
#
# create_bd_qwen_zcu102.tcl now inserts util_vector_logic_1 (NOT) before the
# AND.  This script applies the same patch to the EXISTING project so the
# qwen_bd_datapath_0_0 OOC synthesis DCP is reused instead of re-synthesizing
# the whole 4.2 MB netlist (the full 2026-12-12 build took ~9 h).
#
# Usage (after the current Vivado build has exited; this needs ~8 GB RAM):
#   vivado -mode batch -source qwen/edgellm/scripts/rebuild_reset_fix_qwen.tcl
#
# Outputs (do not overwrite the known-bad qwen_270mhz.bit until the board test
# passes):
#   build/qwen3-8b/vivado/qwen_bd/qwen_270mhz_resetfix.bit
#   build/qwen3-8b/vivado/qwen_bd/qwen_270mhz_resetfix.xsa

set repo "F:/FPGA"
set out  "$repo/build/qwen3-8b/vivado/qwen_bd"
set proj "$out/proj_qwen/qwen_bd.xpr"
set ref  "$out/proj_qwen/qwen_bd.runs/impl_1/qwen_bd_wrapper_routed.dcp"

if {![file exists $proj]} { error "QWEN_XPR_MISSING $proj" }
open_project $proj

set bd_file [lindex [get_files -quiet qwen_bd.bd] 0]
if {$bd_file eq ""} { error "QWEN_BD_MISSING" }
open_bd_design $bd_file

# Drop the old direct net datapath_0/softReset -> util_vector_logic_0/Op1.
set old_net [get_bd_nets -quiet -of_objects [get_bd_pins util_vector_logic_0/Op1]]
if {[llength $old_net]} {
    disconnect_bd_net [lindex $old_net 0] [get_bd_pins util_vector_logic_0/Op1]
    puts "QWEN_PATCH disconnected [lindex $old_net 0]"
}

if {![llength [get_bd_cells -quiet util_vector_logic_1]]} {
    create_bd_cell -type ip -vlnv xilinx.com:ip:util_vector_logic:2.0 util_vector_logic_1
    set_property -dict [list CONFIG.C_OPERATION {not} CONFIG.C_SIZE {1}] \
        [get_bd_cells util_vector_logic_1]
    puts "QWEN_PATCH created util_vector_logic_1 (NOT)"
}

connect_bd_net [get_bd_pins datapath_0/softReset] [get_bd_pins util_vector_logic_1/Op1]
connect_bd_net [get_bd_pins util_vector_logic_1/Res] [get_bd_pins util_vector_logic_0/Op1]

validate_bd_design
save_bd_design
generate_target all [get_files qwen_bd.bd]
puts "QWEN_PATCH bd_validated"

# Top-level synth only; qwen_bd_datapath_0_0_synth_1 is unchanged and its DCP
# is reused.
reset_run synth_1
launch_runs synth_1 -jobs 4
wait_on_run synth_1
puts "QWEN_SYNTH status=[get_property STATUS [get_runs synth_1]] progress=[get_property PROGRESS [get_runs synth_1]]"
if {[get_property PROGRESS [get_runs synth_1]] ne "100%"} {
    puts "QWEN_RESULT=SYNTH_FAILED"; close_project; exit 1
}

# Incremental implementation against the 2026-12-12 routed DCP when available.
reset_run impl_1
if {[file exists $ref]} {
    if {[catch {set_property incremental_checkpoint $ref [get_runs impl_1]} err]} {
        puts "QWEN_INCR_SKIP $err"
    } else {
        puts "QWEN_INCR ref=$ref"
    }
}
launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1
puts "QWEN_IMPL status=[get_property STATUS [get_runs impl_1]] progress=[get_property PROGRESS [get_runs impl_1]]"
if {[get_property PROGRESS [get_runs impl_1]] ne "100%"} {
    puts "QWEN_RESULT=BITSTREAM_FAILED"; close_project; exit 1
}

open_run impl_1
set wns [get_property SLACK [get_timing_paths -delay_type max -max_paths 1 -nworst 1]]
set whs [get_property SLACK [get_timing_paths -delay_type min -max_paths 1 -nworst 1]]
puts "QWEN_WNS=$wns"
puts "QWEN_WHS=$whs"
if {$wns < 0 || $whs < 0} {
    puts "QWEN_TIMING_MET=0 wns=$wns whs=$whs clock_mhz=270"
} else {
    puts "QWEN_TIMING_MET=1 wns=$wns whs=$whs clock_mhz=270"
}

write_bitstream -force $out/qwen_270mhz_resetfix.bit
write_hw_platform -fixed -include_bit -force $out/qwen_270mhz_resetfix.xsa
puts "QWEN_BIT=$out/qwen_270mhz_resetfix.bit"
puts "QWEN_XSA_BIT=$out/qwen_270mhz_resetfix.xsa"
puts "QWEN_RESULT=OK"
close_project

