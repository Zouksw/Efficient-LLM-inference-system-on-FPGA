set root [file normalize [file dirname [info script]]]
set out  [file normalize [file join $root .. .. .. build repro hummingbird synth_gemv]]
file mkdir $out

read_verilog -sv [file join $root hb_dsp_mac4.sv]
read_verilog -sv [file join $root hb_vpu.sv]
read_verilog -sv [file join $root hb_gemv.sv]

synth_design -top hb_gemv -part xczu9eg-ffvb1156-2-e -mode out_of_context
create_clock -period 3.333 -name clk [get_ports clk]

report_utilization -hierarchical -file [file join $out utilization_hier.rpt]
report_utilization -file [file join $out utilization.rpt]
report_timing_summary -delay_type max -max_paths 10 -file [file join $out timing.rpt]
report_clocks -file [file join $out clocks.rpt]

puts "SYNTH_GEMV_DONE"
exit
