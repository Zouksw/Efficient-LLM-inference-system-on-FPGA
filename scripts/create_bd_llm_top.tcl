#------------------------------------------------------------------------------
# create_bd_llm_top.tcl —— ChipDoctor/LLM 加速平台的 Block Design 生成脚本
#
# 内容：
#   1. 把 rtl/hw_health.v 打包成 AXI IP（ipx::package_project 自动推断 AXI4-Lite）
#   2. 创建 BD：zynq_ultra_ps_e（zcu102 板卡预设）+ SmartConnect + hw_health
#   3. LED 外接（AG14/AF13），FCLK0 100MHz 驱动 hw_health
#   4. 生成 wrapper、bitstream、导出 XSA（供 PetaLinux --get-hw-description）
#
# 用法：vivado -mode batch -source scripts/create_bd_llm_top.tcl
# 产物：build/llm_platform/ 工程 + build/export/llm_platform.xsa
#------------------------------------------------------------------------------

set script_dir [file normalize [file dirname [info script]]]
set repo_dir   [file normalize $script_dir/..]
set proj_dir   $repo_dir/build/llm_platform
set ip_dir     $repo_dir/ip/hw_health_1.0
set export_dir $repo_dir/build/export
set part_name  xczu9eg-ffvb1156-2-e

#-------------------- 1) 打包 hw_health 为 AXI IP --------------------
puts "INFO: [1/4] packaging hw_health as AXI IP..."
file delete -force $ip_dir
file mkdir $ip_dir

create_project ip_pack $repo_dir/build/ip_pack -part $part_name -force
add_files $repo_dir/rtl/hw_health.v
set_property top hw_health [current_fileset]
update_compile_order -fileset sources_1

ipx::package_project -root_dir $ip_dir -vendor xilinx.com -library user \
    -taxonomy /UserIP -import_files -force
set core [ipx::current_core]

# 确保 AXI4-Lite 从接口被推断出来（s_axi_* 命名应已自动识别）
ipx::infer_bus_interfaces xilinx.com:interface:axi4lite_rtl:1.0 $core

# 确保 memory map 与地址块存在（地址编辑器需要）
set mm [ipx::get_memory_maps -quiet s_axi -of_objects $core]
if {$mm eq ""} {
    ipx::add_memory_map s_axi $core
    set mm [ipx::get_memory_maps s_axi -of_objects $core]
}
set ab [ipx::get_address_blocks -quiet reg0 -of_objects $mm]
if {$ab eq ""} {
    ipx::add_address_block reg0 $mm
    set ab [ipx::get_address_blocks reg0 -of_objects $mm]
}
set_property range 4K $ab

# 关联时钟到 AXI 接口
foreach bi [ipx::get_bus_interfaces -quiet s_axi* -of_objects $core] {
    catch {
        ipx::associate_bus_interfaces -busif $bi \
            -clock [ipx::get_bus_interfaces aclk -of_objects $core] $core
    }
}
ipx::save_core $core
close_project -quiet
puts "INFO: IP packaged at $ip_dir"

#-------------------- 2) 创建平台工程与 BD --------------------
puts "INFO: [2/4] creating block design..."
create_project llm_platform $proj_dir -part $part_name -force
set_property board_part [lindex [get_board_parts *zcu102*] end] [current_project]
set_property ip_repo_paths $ip_dir [current_project]
update_ip_catalog

create_bd_design "llm_top"

# PS：zcu102 板卡预设
set ps_vlnv [lindex [get_ipdefs -all xilinx.com:ip:zynq_ultra_ps_e:*] end]
set ps [create_bd_cell -type ip -vlnv $ps_vlnv ps_e_0]
apply_bd_automation -rule xilinx.com:bd_rule:zynq_ultra_ps_e \
    -config {apply_board_preset "1" } [get_bd_cells ps_e_0]

# 使能 FPD 主接口（M_AXI_HPM0_FPD）；关闭未使用的 GP1
set_property -dict [list \
    CONFIG.PSU__USE__M_AXI_GP0 {1} \
] [get_bd_cells ps_e_0]
catch { set_property -dict [list CONFIG.PSU__USE__M_AXI_GP1 {0}] [get_bd_cells ps_e_0] }

# hw_health IP
set hh [create_bd_cell -type ip -vlnv xilinx.com:user:hw_health:1.0 hw_health_0]

# axi_interconnect 互联（PS 64 位 AXI4 主 → 32 位 AXI-Lite 从，自动插入协议/位宽转换）
set ic_vlnv [lindex [get_ipdefs -all -quiet xilinx.com:ip:axi_interconnect:*] end]
if {$ic_vlnv eq ""} { set ic_vlnv "xilinx.com:ip:axi_interconnect:2.1" }
puts "INFO: axi_interconnect VLNV = $ic_vlnv"
create_bd_cell -type ip -vlnv $ic_vlnv axi_ic_0
set_property -dict [list CONFIG.NUM_MI {1}] [get_bd_cells axi_ic_0]

connect_bd_intf_net [get_bd_intf_pins ps_e_0/M_AXI_HPM0_FPD] \
    [get_bd_intf_pins axi_ic_0/S00_AXI]
connect_bd_intf_net [get_bd_intf_pins axi_ic_0/M00_AXI] \
    [get_bd_intf_pins hw_health_0/s_axi]

# 时钟：pl_clk0（2026.1 板卡预设默认启用）驱动全部 PL 时钟
connect_bd_net [get_bd_pins ps_e_0/pl_clk0] \
    [get_bd_pins axi_ic_0/ACLK] [get_bd_pins axi_ic_0/S00_ACLK] \
    [get_bd_pins axi_ic_0/M00_ACLK] [get_bd_pins hw_health_0/aclk] \
    [get_bd_pins ps_e_0/maxihpm0_fpd_aclk]

# 若 GP1 主口时钟仍存在（预设强制启用），一并驱动
if {[llength [get_bd_pins -quiet ps_e_0/maxihpm1_fpd_aclk]]} {
    connect_bd_net [get_bd_pins ps_e_0/pl_clk0] [get_bd_pins ps_e_0/maxihpm1_fpd_aclk]
}

# 复位：优先 ps_e_0/pl_resetn0（板卡预设默认启用）；否则常量 1 兜底
if {[llength [get_bd_pins -quiet ps_e_0/pl_resetn0]]} {
    connect_bd_net [get_bd_pins ps_e_0/pl_resetn0] \
        [get_bd_pins axi_ic_0/ARESETN] [get_bd_pins axi_ic_0/S00_ARESETN] \
        [get_bd_pins axi_ic_0/M00_ARESETN] [get_bd_pins hw_health_0/aresetn]
} else {
    puts "INFO: pl_resetn0 not present, using constant-1 reset"
    set xc_vlnv [lindex [get_ipdefs -quiet xilinx.com:ip:xlconstant:*] end]
    create_bd_cell -type ip -vlnv $xc_vlnv rst_vcc
    set_property -dict [list CONFIG.CONST_VAL {1} CONFIG.CONST_WIDTH {1}] [get_bd_cells rst_vcc]
    connect_bd_net [get_bd_pins rst_vcc/dout] \
        [get_bd_pins axi_ic_0/ARESETN] [get_bd_pins axi_ic_0/S00_ARESETN] \
        [get_bd_pins axi_ic_0/M00_ARESETN] [get_bd_pins hw_health_0/aresetn]
}

# LED 外接（先建端口再连线）
create_bd_port -dir O -from 1 -to 0 led
connect_bd_net [get_bd_pins hw_health_0/led] [get_bd_ports led]

assign_bd_address
validate_bd_design

#-------------------- 3) wrapper + 约束 + bitstream --------------------
puts "INFO: [3/4] generating wrapper/bitstream..."
set wrapper [make_wrapper -files [get_files llm_top.bd] -top]
add_files -norecurse $wrapper
set_property top llm_top_wrapper [current_fileset]

# 写 LED 约束（来自 ZCU102 Master XDC）
set xdc $repo_dir/constraints/bd_led.xdc
set fd [open $xdc w]
puts $fd {# BD 平台 LED 约束（来自 ZCU102 Master XDC）
set_property -dict {LOC AG14 IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8} [get_ports {led[0]}]
set_property -dict {LOC AF13 IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8} [get_ports {led[1]}]}
close $fd
add_files -fileset constrs_1 $xdc

update_compile_order -fileset sources_1
launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] ne "100%"} {
    puts "ERROR: bitstream failed"
    exit 1
}

#-------------------- 4) 导出 XSA --------------------
puts "INFO: [4/4] exporting XSA..."
file mkdir $export_dir
write_hw_platform -fixed -include_bit -force $export_dir/llm_platform.xsa
puts "INFO: DONE. XSA = $export_dir/llm_platform.xsa"
close_project
