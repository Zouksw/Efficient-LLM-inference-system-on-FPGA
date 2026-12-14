set root [file normalize [file join [file dirname [info script]] .. .. ..]]
set out  [file join $root build repro hummingbird synth_softmax_uram]
file mkdir $out

read_verilog -sv -define HB_URAM [file join $root repro hummingbird rtl hb_exp_lut_pkg.sv]
read_verilog -sv -define HB_URAM [file join $root repro hummingbird rtl hb_prob_ram.sv]
read_verilog -sv -define HB_URAM [file join $root repro hummingbird rtl hb_softmax.sv]
synth_design -top hb_softmax -part xczu7ev-ffvc1156-2-e -mode out_of_context
create_clock -period 3.333 -name clk [get_ports clk]
report_utilization -file [file join $out util.rpt]
report_timing_summary -file [file join $out timing.rpt]
write_checkpoint -force [file join $out hb_softmax.dcp]
puts "SYNTH_SOFTMAX_URAM_DONE"
