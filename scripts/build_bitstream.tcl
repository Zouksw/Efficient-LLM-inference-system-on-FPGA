#------------------------------------------------------------------------------
# build_bitstream.tcl —— 综合 + 实现 + 生成 bitstream + 时序检查
#
# 用法：vivado -mode batch -source scripts/build_bitstream.tcl
# 产物：build/zcu102_led_demo/zcu102_led_demo.runs/impl_1/top_led_demo.bit
#       build/timing_summary.rpt
# 时序违例（WNS < 0）时以非零码退出。
#------------------------------------------------------------------------------

set script_dir [file normalize [file dirname [info script]]]
set repo_dir   [file normalize $script_dir/..]
set proj_xpr   $repo_dir/build/zcu102_led_demo/zcu102_led_demo.xpr

if {![file exists $proj_xpr]} {
    puts "INFO: project not found, creating it first..."
    source $script_dir/create_project.tcl
} else {
    open_project $proj_xpr
}

reset_run synth_1
launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1

if {[get_property PROGRESS [get_runs impl_1]] ne "100%"} {
    puts "ERROR: implementation incomplete, check logs under build/"
    exit 1
}

open_run impl_1
report_timing_summary -file $repo_dir/build/timing_summary.rpt

set wns [get_property SLACK [get_timing_paths -delay_type max -max_paths 1]]
puts "INFO: WNS (worst setup slack) = $wns ns"

set bit [get_property DIRECTORY [get_runs impl_1]]/top_led_demo.bit
if {$wns < 0} {
    puts "ERROR: timing violation! bitstream unusable: $bit"
    exit 1
}
puts "INFO: bitstream ready: $bit"
close_project
