# Rebuild the v5 Qwen3-8B bitstream at 137.5 MHz by editing the copied
# 125 MHz project.  The gemv/PS/proc/smartconnect OOC DCPs are reused; only
# the clk_wiz OOC, top synth and impl are rerun.
set proj "F:/FPGA/build/qwen3-8b/vivado/proj_llm_k_137/llm_k.xpr"
set out  "F:/FPGA/build/qwen3-8b/vivado/proj_llm_k_137"
set part "xczu9eg-ffvb1156-2-e"

set_param general.maxThreads 1
open_project $proj

set bd [get_files llm_k.bd]
if {[llength $bd] == 0} {
    puts "LLM137_FAIL no llm_k.bd"
    exit 1
}
open_bd_design $bd
set cw [get_bd_cells clk_wiz_0]
puts "LLM137_OLD_FREQ=[get_property CONFIG.CLKOUT1_REQUESTED_OUT_FREQ $cw]"
set_property -dict [list CONFIG.CLKOUT1_REQUESTED_OUT_FREQ {137.5}] $cw
puts "LLM137_NEW_FREQ=[get_property CONFIG.CLKOUT1_REQUESTED_OUT_FREQ $cw]"
puts "LLM137_PRIM_IN=[get_property CONFIG.PRIM_IN_FREQ $cw]"
validate_bd_design
save_bd_design
generate_target all $bd

# Show what Vivado thinks is valid before launching anything.
foreach r [get_runs] {
    puts "LLM137_RUN $r status=[get_property STATUS $r] progress=[get_property PROGRESS $r]"
}

reset_run llm_k_clk_wiz_0_0_synth_1
launch_runs llm_k_clk_wiz_0_0_synth_1 -jobs 1
wait_on_run llm_k_clk_wiz_0_0_synth_1
puts "LLM137_CLK_OOC status=[get_property STATUS [get_runs llm_k_clk_wiz_0_0_synth_1]] progress=[get_property PROGRESS [get_runs llm_k_clk_wiz_0_0_synth_1]]"

reset_run synth_1
launch_runs synth_1 -jobs 1
wait_on_run synth_1
puts "LLM137_SYNTH status=[get_property STATUS [get_runs synth_1]] progress=[get_property PROGRESS [get_runs synth_1]]"
if {[get_property PROGRESS [get_runs synth_1]] ne "100%"} {
    puts "LLM137_RESULT=SYNTH_FAILED"
    close_project
    exit 1
}

reset_run impl_1
launch_runs impl_1 -to_step write_bitstream -jobs 1
wait_on_run impl_1
puts "LLM137_IMPL status=[get_property STATUS [get_runs impl_1]] progress=[get_property PROGRESS [get_runs impl_1]]"
if {[get_property PROGRESS [get_runs impl_1]] ne "100%"} {
    puts "LLM137_RESULT=IMPL_FAILED"
    close_project
    exit 1
}

open_run impl_1
set wns [get_property SLACK [get_timing_paths -delay_type max -max_paths 1 -nworst 1]]
set whs [get_property SLACK [get_timing_paths -delay_type min -max_paths 1 -nworst 1]]
puts "LLM137_WNS=$wns"
puts "LLM137_WHS=$whs"
report_utilization -file $out/llm_k_137_utilization.rpt
report_timing_summary -max_paths 10 -file $out/llm_k_137_timing.rpt

set run [get_runs impl_1]
set bit [file join [get_property DIRECTORY $run] llm_k_wrapper.bit]
file copy -force $bit $out/llm_k_137mhz.bit
write_hw_platform -fixed -include_bit -force $out/llm_k_137mhz.xsa
puts "LLM137_BIT=$out/llm_k_137mhz.bit"
puts "LLM137_XSA=$out/llm_k_137mhz.xsa"
puts "LLM137_RESULT=OK"
close_project
exit 0
