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

# ---- BD patch (idempotent) ------------------------------------------------
# Desired wired state:
#   datapath_0/softReset -> util_vector_logic_1 (NOT) -> util_vector_logic_0
#   (AND, other input pl_resetn0) -> proc_sys_reset_0/ext_reset_in.
# The 2026-12-14 run was killed after save_bd_design, so the project may
# already be in the patched state.  Re-running the disconnect on a patched BD
# would cut the NOT->AND link, so detect and skip the rewire.
set and_cell [get_bd_cells -quiet util_vector_logic_0]
if {[llength $and_cell] == 0} { error "QWEN_PATCH_AND_MISSING util_vector_logic_0" }
set and_op [get_property -quiet CONFIG.C_OPERATION $and_cell]
set and_sz [get_property -quiet CONFIG.C_SIZE $and_cell]
if {$and_op ne "and" || $and_sz ne "1"} {
    error "QWEN_PATCH_AND_BAD op=$and_op size=$and_sz (want and/1)"
}
puts "QWEN_PATCH_AND op=$and_op size=$and_sz"

set patched 0
if {[llength [get_bd_cells -quiet util_vector_logic_1]]} {
    set ds_net   [get_bd_nets -quiet -of_objects [get_bd_pins datapath_0/softReset]]
    set not_net  [get_bd_nets -quiet -of_objects [get_bd_pins util_vector_logic_1/Op1]]
    set and_net  [get_bd_nets -quiet -of_objects [get_bd_pins util_vector_logic_0/Op1]]
    set notr_net [get_bd_nets -quiet -of_objects [get_bd_pins util_vector_logic_1/Res]]
    if {[llength $ds_net] && [llength $not_net] &&
        [lindex $ds_net 0] eq [lindex $not_net 0] &&
        [llength $and_net] && [llength $notr_net] &&
        [lindex $and_net 0] eq [lindex $notr_net 0]} {
        set patched 1
    }
}

if {$patched} {
    puts "QWEN_PATCH_ALREADY_APPLIED softReset->NOT->AND"
} else {
    # Drop the old direct net datapath_0/softReset -> util_vector_logic_0/Op1.
    # Disconnect pin by pin and re-resolve the net each time: Vivado may delete
    # a net as soon as its last pin goes.
    set old_net [get_bd_nets -quiet -of_objects [get_bd_pins util_vector_logic_0/Op1]]
    if {[llength $old_net]} {
        set n [lindex $old_net 0]
        set old_pins [get_bd_pins -quiet -of_objects $n]
        puts "QWEN_PATCH old_net=$n pins=$old_pins"
        if {[llength $old_pins]} {
            foreach p $old_pins {
                set pn [get_bd_nets -quiet -of_objects $p]
                if {[llength $pn]} {
                    disconnect_bd_net [lindex $pn 0] $p
                    puts "QWEN_PATCH disconnected $p from [lindex $pn 0]"
                }
            }
        } else {
            disconnect_bd_net $n [get_bd_pins util_vector_logic_0/Op1]
        }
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
    puts "QWEN_PATCH wired softReset->NOT->AND"
}

set not_cell [get_bd_cells -quiet util_vector_logic_1]
if {[llength $not_cell] == 0} { error "QWEN_PATCH_NOT_MISSING util_vector_logic_1" }
set not_op [get_property -quiet CONFIG.C_OPERATION $not_cell]
set not_sz [get_property -quiet CONFIG.C_SIZE $not_cell]
if {$not_op ne "not" || $not_sz ne "1"} {
    error "QWEN_PATCH_NOT_BAD op=$not_op size=$not_sz (want not/1)"
}

# Remove the old empty net left by the rewire (silences BD 41-166 grounding
# warnings); only do so when it has no pins.
set stray [get_bd_nets -quiet datapath_0_softReset]
if {[llength $stray]} {
    set stray_pins [get_bd_pins -quiet -of_objects [lindex $stray 0]]
    if {[llength $stray_pins] == 0} {
        delete_bd_objs [lindex $stray 0]
        puts "QWEN_PATCH removed empty net datapath_0_softReset"
    }
}

# The whole fix only holds if proc_sys_reset_0/ext_reset_in is active-low.
# C_EXT_RESET_HIGH is read-only in this Vivado version (BD 41-737), so do not
# trust the set_property call: read the resolved value back and stop if a
# future default flips it to active-high.
foreach r {rst_axi_0 proc_sys_reset_0} {
    set v [get_property -quiet CONFIG.C_EXT_RESET_HIGH [get_bd_cells $r]]
    puts "QWEN_PATCH_RSTPOL $r C_EXT_RESET_HIGH=$v"
    if {$v ne "0"} { error "QWEN_PATCH_RSTPOL_FAILED $r C_EXT_RESET_HIGH=$v (need 0)" }
}
if {[llength [get_bd_nets -quiet -of_objects [get_bd_pins util_vector_logic_1/Res]]] == 0} {
    error "QWEN_PATCH_NOT_UNCONNECTED util_vector_logic_1/Res"
}
puts "QWEN_PATCH not=util_vector_logic_1 and=util_vector_logic_0 polarity=active-low"

validate_bd_design
save_bd_design
generate_target all [get_files qwen_bd.bd]
puts "QWEN_PATCH bd_validated"

# Top-level synth only; qwen_bd_datapath_0_0_synth_1 is unchanged and its DCP
# is reused.  The new NOT IP gets its own OOC run; the killed 2026-12-14
# attempt created it but never started it (no runme.log), so reset that run
# explicitly before launching the parent.  The existing AND IP run
# (qwen_bd_util_vector_logic_0_0_synth_1) is left alone to reuse its 12-12 DCP.
set not_run qwen_bd_util_vector_logic_1_0_synth_1
if {[llength [get_runs -quiet $not_run]]} {
    puts "QWEN_RUN_RESET $not_run status=[get_property STATUS [get_runs $not_run]]"
    reset_run $not_run
}
reset_run synth_1
launch_runs synth_1 -jobs 4
wait_on_run synth_1
puts "QWEN_SYNTH status=[get_property STATUS [get_runs synth_1]] progress=[get_property PROGRESS [get_runs synth_1]]"
if {[get_property PROGRESS [get_runs synth_1]] ne "100%"} {
    puts "QWEN_RESULT=SYNTH_FAILED"; close_project; exit 1
}

# Incremental implementation against the 2026-12-12 routed DCP when available.
# reset_run impl_1 deletes impl_1/qwen_bd_wrapper_routed.dcp, so copy the
# checkpoint somewhere safe *before* resetting; otherwise the file-exists test
# below always fails and the build silently falls back to a full place+route.
set ref_safe "$out/archive_pre_resetfix/qwen_bd_wrapper_routed.dcp"
if {[file exists $ref]} {
    file mkdir [file dirname $ref_safe]
    file copy -force $ref $ref_safe
    puts "QWEN_INCR_SAVED $ref_safe"
}
reset_run impl_1
if {[file exists $ref_safe]} {
    if {[catch {set_property incremental_checkpoint $ref_safe [get_runs impl_1]} err]} {
        puts "QWEN_INCR_SKIP $err"
    } else {
        puts "QWEN_INCR ref=$ref_safe"
    }
} else {
    puts "QWEN_INCR_NONE no pre-fix routed DCP at $ref"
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

