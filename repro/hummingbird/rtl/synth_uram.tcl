set root [file normalize [file dirname [info script]]]
set out  [file normalize [file join $root .. .. .. build repro hummingbird synth_uram]]
file mkdir $out

read_verilog -sv -define HB_URAM [file join $root hb_exp_lut_pkg.sv]
read_verilog -sv -define HB_URAM [file join $root hb_prob_ram.sv]
read_verilog -sv -define HB_URAM [file join $root hb_kv_buffer.sv]
read_verilog -sv -define HB_URAM [file join $root hb_softmax.sv]
read_verilog -sv -define HB_URAM [file join $root hb_dsp_mac4.sv]
read_verilog -sv -define HB_URAM [file join $root hb_vpu.sv]
read_verilog -sv -define HB_URAM [file join $root hb_attention_head.sv]

synth_design -top hb_attention_head -part xczu7ev-ffvc1156-2-e -mode out_of_context
create_clock -period 3.333 -name clk [get_ports clk]

report_utilization -hierarchical -file [file join $out utilization_hier.rpt]
report_utilization -file [file join $out utilization.rpt]
report_timing_summary -delay_type max -max_paths 10 -file [file join $out timing.rpt]
report_clocks -file [file join $out clocks.rpt]

puts "SYNTH_URAM_DONE"
exit
