#------------------------------------------------------------------------------
# sim_hw_health.tcl —— hw_health IP 的 AXI-Lite 仿真（独立小工程）
#
# 用法：vivado -mode batch -source scripts/sim_hw_health.tcl
# 结果看控制台 [PASS]/[FAIL] 与最后统计行。
#------------------------------------------------------------------------------

set script_dir [file normalize [file dirname [info script]]]
set repo_dir   [file normalize $script_dir/..]
set proj_name  hw_health_sim
set proj_dir   $repo_dir/build/$proj_name
set part_name  xczu9eg-ffvb1156-2-e

if {[info exists ::env(PART)] && $::env(PART) ne ""} {
    set part_name $::env(PART)
    puts "INFO: using PART env override: $part_name"
}

create_project $proj_name $proj_dir -part $part_name -force

add_files -fileset sources_1 $repo_dir/rtl/hw_health.v
add_files -fileset sim_1     $repo_dir/sim/tb_hw_health.sv
set_property top tb_hw_health [get_filesets sim_1]

set_property target_simulator xsim    [current_project]
set_property SIMULATOR_LANGUAGE Mixed [current_project]

update_compile_order -fileset sim_1
launch_simulation
run all
close_sim -force -quiet

puts "INFO: hw_health simulation finished"
close_project -quiet
