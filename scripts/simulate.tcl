#------------------------------------------------------------------------------
# simulate.tcl —— 用 xsim 跑行为仿真（自检查测试平台，输出 PASS/FAIL）
#
# 用法：vivado -mode batch -source scripts/simulate.tcl
# 结果看控制台 [PASS]/[FAIL] 与最后统计行。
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

set_property top tb_led_ctrl [get_filesets sim_1]
update_compile_order -fileset sim_1

launch_simulation
run all          ;# 测试平台内部 $finish 结束后返回这里
close_sim -force -quiet

puts "INFO: simulation finished"
close_project -quiet
