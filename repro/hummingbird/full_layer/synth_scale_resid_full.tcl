# Synthesize hb_scale_resid at the full layer-0 top parameters on ZU9EG.
# This is the measured memory blocker: the shared scale/residual bank is
# NMAX=12288 outputs x GMAX=96 groups.
set root [file normalize [file join [file dirname [info script]] .. .. ..]]
set rtl  [file join $root repro hummingbird rtl]
set out  [lindex $argv 0]
file mkdir $out

read_verilog -sv [file join $rtl hb_scale_resid.sv]
synth_design -top hb_scale_resid -part xczu9eg-ffvb1156-2-e -mode out_of_context \
    -generic N=12288 -generic G=96
create_clock -period 3.333 -name clk [get_ports clk]
# Utilization only.  The 2026-12-03 run reached "Synth Design complete" and
# then the timing report ran out of memory (the design is 2.87x the device
# BRAM), so do not request timing/checkpoint here.
report_utilization    -file [file join $out utilization.rpt]
puts "SYNTH_FULL_SCALE_RESID_DONE out=$out"
exit
