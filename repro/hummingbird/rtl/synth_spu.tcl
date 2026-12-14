# Synthesize one Hummingbird SPU block for ZU9EG, out of context.
# Usage: vivado -mode batch -source synth_spu.tcl -tclargs <top> <outdir> [name=value ...]
set root [file normalize [file join [file dirname [info script]] .. .. ..]]
set rtl  [file join $root repro hummingbird rtl]
set top  [lindex $argv 0]
set out  [lindex $argv 1]

# Vivado splits `NAME=VALUE` in -tclargs at '=', so accept `NAME VALUE` pairs
# and rebuild the `-generic NAME=VALUE` spelling expected by synth_design.
set generics {}
for {set i 2} {$i + 1 < [llength $argv]} {incr i 2} {
    set name [lindex $argv $i]
    set val  [lindex $argv [expr {$i + 1}]]
    lappend generics -generic "$name=$val"
}

file mkdir $out
read_verilog -sv [file join $rtl hb_exp_lut_pkg.sv]
read_verilog -sv [file join $rtl hb_rmsnorm.sv]
read_verilog -sv [file join $rtl hb_norm_rope.sv]
read_verilog -sv [file join $rtl hb_silu.sv]
read_verilog -sv [file join $rtl hb_swiglu.sv]
read_verilog -sv [file join $rtl hb_scale_resid.sv]

synth_design -top $top -part xczu9eg-ffvb1156-2-e -mode out_of_context {*}$generics
create_clock -period 3.333 -name clk [get_ports clk]
report_utilization       -file [file join $out utilization.rpt]
report_timing_summary    -file [file join $out timing.rpt]
report_clocks            -file [file join $out clocks.rpt]
write_checkpoint         -force [file join $out post_synth.dcp]
puts "SYNTH_SPU_DONE top=$top out=$out"
exit
