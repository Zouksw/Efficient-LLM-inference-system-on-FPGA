# synth_layer0.tcl
#
# Out-of-context synthesis of the integrated Hummingbird layer-0 top.
# Usage:
#   vivado -mode batch -nojournal -log <log> -source synth_layer0.tcl \
#          -tclargs <outdir> <clock_period_ns>
#
# Writes utilization / timing / clock / critical-path reports plus a small
# key<TAB>value file (timing_paths.txt) that run_synth_layer0.ps1 turns into
# report.json.  No RTL is modified here.

set root [file normalize [file join [file dirname [info script]] .. .. .. ..]]
set rtl  [file join $root repro hummingbird rtl]
set int  [file join $rtl integrated]

set out    [lindex $argv 0]
set period [lindex $argv 1]
if {$out eq ""} {
    set out [file normalize [file join $root build repro hummingbird integrated_synth target]]
}
if {$period eq ""} {
    set period 3.333
}

file mkdir $out
puts "SYNTH_LAYER0_START top=hb_layer0_top period_ns=$period out=$out"

# Dependency order: package, memories/arithmetic, SPU blocks, attention, top.
read_verilog -sv [file join $rtl hb_exp_lut_pkg.sv]
read_verilog -sv [file join $rtl hb_kv_buffer.sv]
read_verilog -sv [file join $rtl hb_prob_ram.sv]
read_verilog -sv [file join $rtl hb_softmax.sv]
read_verilog -sv [file join $rtl hb_dsp_mac4.sv]
read_verilog -sv [file join $rtl hb_vpu.sv]
read_verilog -sv [file join $rtl hb_gemv.sv]
read_verilog -sv [file join $rtl hb_rmsnorm.sv]
read_verilog -sv [file join $rtl hb_norm_rope.sv]
read_verilog -sv [file join $rtl hb_silu.sv]
read_verilog -sv [file join $rtl hb_swiglu.sv]
read_verilog -sv [file join $rtl hb_scale_resid.sv]
read_verilog -sv [file join $rtl hb_attention_head.sv]
read_verilog -sv [file join $rtl hb_attention_layer.sv]
read_verilog -sv [file join $int hb_layer0_top.sv]

synth_design -top hb_layer0_top -part xczu9eg-ffvb1156-2-e -mode out_of_context
create_clock -period $period -name clk [get_ports clk]

report_utilization -file [file join $out utilization.rpt]
report_utilization -hierarchical -hierarchical_depth 3 \
    -file [file join $out utilization_hier.rpt]
report_clocks -file [file join $out clocks.rpt]
report_timing_summary -delay_type max -max_paths 20 -nworst 4 \
    -file [file join $out timing.rpt]
report_timing -delay_type max -sort_by slack -max_paths 20 -nworst 4 \
    -path_type full -file [file join $out crit_paths.rpt]
write_checkpoint -force [file join $out post_synth.dcp]

# ---------------------------------------------------------------------------
# Machine-readable timing facts for report.json.
# ---------------------------------------------------------------------------
set fh [open [file join $out timing_paths.txt] w]
puts $fh "period_ns\t$period"

set worst [get_timing_paths -delay_type max -max_paths 1 -path_type full]
if {[llength $worst] == 0} {
    puts $fh "path_found\t0"
} else {
    set p [lindex $worst 0]
    puts $fh "path_found\t1"
    foreach {key prop} {
        slack       SLACK
        requirement REQUIREMENT
        startpoint  STARTPOINT_PIN
        endpoint    ENDPOINT_PIN
        path_group  PATH_GROUP
        levels      LOGIC_LEVELS
        datapath    DATAPATH_DELAY
    } {
        if {[catch {get_property $prop $p} val]} { set val "" }
        puts $fh "$key\t$val"
    }
}

# Up to 50 worst failing endpoints (bounded so a huge failure count stays fast).
set nfail 0
if {[catch {
    foreach p [get_timing_paths -delay_type max -max_paths 50 \
                   -slack_lesser_than 0 -path_type summary] {
        if {$nfail >= 50} { break }
        if {[catch {get_property SLACK $p} s]} { set s "" }
        if {[catch {get_property STARTPOINT_PIN $p} a]} { set a "" }
        if {[catch {get_property ENDPOINT_PIN $p} b]} { set b "" }
        puts $fh "fail$nfail\t$s\t$a\t$b"
        incr nfail
    }
} err]} {
    puts $fh "failing_path_query_error\t$err"
}
close $fh

puts "SYNTH_LAYER0_DONE top=hb_layer0_top period_ns=$period out=$out"
exit
