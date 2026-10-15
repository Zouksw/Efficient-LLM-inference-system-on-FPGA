#------------------------------------------------------------------------------
# create_bd_llm_top.tcl —— LLM 加速平台底座（纯 PS）的 Block Design 生成脚本
#
# 内容：
#   1. 创建 BD：zynq_ultra_ps_e（zcu102 板卡预设），GP0 主口使能（控制面预留）
#   2. 生成 wrapper、bitstream、导出 XSA（供 PetaLinux --get-hw-description）
#
# M1 集成挂载点（GEMV 算子就绪后在此扩展）：
#   - S_AXI_HP0/HP1 连 PS DDR，作为 GEMV 权重/激活流读端口（128/64 位）
#   - M_AXI_GP0（本脚本已使能）连 GEMV 控制寄存器（启停/忙闲/性能计数器，
#     复用 chipdoctor/tools/regio.py 白名单读写库）
#
# 用法：vivado -mode batch -source scripts/create_bd_llm_top.tcl
# 产物：build/llm_platform/ 工程 + build/export/llm_platform.xsa
#------------------------------------------------------------------------------

set script_dir [file normalize [file dirname [info script]]]
set repo_dir   [file normalize $script_dir/..]
set proj_dir   $repo_dir/build/llm_platform
set export_dir $repo_dir/build/export
set part_name  xczu9eg-ffvb1156-2-e

#-------------------- 1) 创建平台工程与 BD --------------------
puts "INFO: [1/3] creating block design (PS-only base)..."
create_project llm_platform $proj_dir -part $part_name -force
set_property board_part [lindex [get_board_parts *zcu102*] end] [current_project]

create_bd_design "llm_top"

# PS：zcu102 板卡预设（DDR/UART/SD/网口自动配好）
set ps_vlnv [lindex [get_ipdefs -all xilinx.com:ip:zynq_ultra_ps_e:*] end]
set ps [create_bd_cell -type ip -vlnv $ps_vlnv ps_e_0]
apply_bd_automation -rule xilinx.com:bd_rule:zynq_ultra_ps_e \
    -config {apply_board_preset "1" } [get_bd_cells ps_e_0]

# 控制面预留：GP0 主口使能（M1 GEMV 控制寄存器挂这里）；GP1 关闭
set_property -dict [list \
    CONFIG.PSU__USE__M_AXI_GP0 {1} \
] [get_bd_cells ps_e_0]
catch { set_property -dict [list CONFIG.PSU__USE__M_AXI_GP1 {0}] [get_bd_cells ps_e_0] }

# HP 口预留：M1 GEMV 权重流读入用（S_AXI_HP0/HP1，挂载 GEMV 时在 BD 接出）
# 板卡预设已含默认 HP 配置，此处不改动，集成时按算子 bundle 数量启用。

# pl_clk0 自环给 PS 主口时钟（板卡预设默认启用 pl_clk0）
if {[llength [get_bd_pins -quiet ps_e_0/pl_clk0]]} {
    catch { connect_bd_net [get_bd_pins ps_e_0/pl_clk0] \
        [get_bd_pins ps_e_0/maxihpm0_fpd_aclk] }
    if {[llength [get_bd_pins -quiet ps_e_0/maxihpm1_fpd_aclk]]} {
        catch { connect_bd_net [get_bd_pins ps_e_0/pl_clk0] \
            [get_bd_pins ps_e_0/maxihpm1_fpd_aclk] }
    }
}

validate_bd_design

#-------------------- 2) wrapper + bitstream --------------------
puts "INFO: [2/3] generating wrapper/bitstream..."
set wrapper [make_wrapper -files [get_files llm_top.bd] -top]
add_files -norecurse $wrapper
set_property top llm_top_wrapper [current_fileset]

update_compile_order -fileset sources_1
launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] ne "100%"} {
    puts "ERROR: bitstream failed"
    exit 1
}

#-------------------- 3) 导出 XSA --------------------
puts "INFO: [3/3] exporting XSA..."
file mkdir $export_dir
write_hw_platform -fixed -include_bit -force $export_dir/llm_platform.xsa
puts "INFO: DONE. XSA = $export_dir/llm_platform.xsa"
close_project
