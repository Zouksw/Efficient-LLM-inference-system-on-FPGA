#------------------------------------------------------------------------------
# create_project.tcl —— 创建 Vivado 工程（批处理或 GUI 内 source 均可）
#
# 用法：vivado -mode batch -source scripts/create_project.tcl
# 工程生成在 build/zcu102_led_demo/（已 gitignore）
#------------------------------------------------------------------------------

set script_dir [file normalize [file dirname [info script]]]
set repo_dir   [file normalize $script_dir/..]
set proj_name  zcu102_led_demo
set proj_dir   $repo_dir/build/$proj_name
set part_name  xczu9eg-ffvb1156-2-e   ;# ZCU102 核心器件 XCZU9EG-2FFVB1156

# 临时覆盖器件做验证用（如本机未装 Zynq US+ 器件族时，仅验证仿真/脚本）：
#   set PART=xcku5p-ffvb676-2-e && vivado -mode batch -source scripts/create_project.tcl
if {[info exists ::env(PART)] && $::env(PART) ne ""} {
    set part_name $::env(PART)
    puts "INFO: using PART env override: $part_name"
}

create_project $proj_name $proj_dir -part $part_name -force

# 板卡信息（用于 Block Design 里按板卡预设 PS；本示例纯 PL 用不到）
set zcu102_boards [get_board_parts -quiet *zcu102*]
puts "INFO: available ZCU102 board parts: $zcu102_boards"
if {[llength $zcu102_boards] > 0} {
    catch { set_property board_part [lindex $zcu102_boards end] [current_project] }
}

# 源文件
add_files -fileset sources_1 [list \
    $repo_dir/rtl/top_led_demo.v \
    $repo_dir/rtl/led_ctrl.v \
]
set_property top top_led_demo [current_fileset]

# 仿真文件
add_files -fileset sim_1 $repo_dir/sim/tb_led_ctrl.sv
set_property top tb_led_ctrl [get_filesets sim_1]

# 约束
add_files -fileset constrs_1 $repo_dir/constraints/zcu102_led.xdc

# 基本工程属性
set_property target_simulator xsim          [current_project]
set_property TARGET_LANGUAGE  Verilog       [current_project]
set_property SIMULATOR_LANGUAGE Mixed       [current_project]

update_compile_order -fileset sources_1
update_compile_order -fileset sim_1

puts "INFO: project created: $proj_dir/$proj_name.xpr"
