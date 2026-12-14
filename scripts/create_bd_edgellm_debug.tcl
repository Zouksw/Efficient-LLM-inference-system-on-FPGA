# ZCU102 block design for the EdgeLLM LLaMA2-7B AWQ 4-bit core.
# DEBUG BUILD: DataPath_xN_debug.v adds AXI-Lite 0x28..0x38 read-only probes
# for the first four tag-35 logits and the sampler argmax.
#
# Usage:
#   vivado -mode batch -source create_bd_edgellm_zcu102.tcl -tclargs <out_dir> <stage>
#   stage = bd  : build/validate the BD and write its Tcl
#   stage = bit : also synthesize, implement, write bitstream and XSA
#
# The core is the generated DataPath_xN from the llama-fpga repository.  It has
# one 32-bit AXI4-Lite control port (S00_AXIL) and four 128-bit AXI4 HP master
# ports.  ZCU102 maps them to PS HPM0_FPD (control) and HP0..HP3 (weights).
# The HP masters carry 40-bit addresses (first model bank at 0x8_0000_0000), so
# AxiDatamover128b40 must be created with c_addr_width=40 like KV260's .xci;
# the IP 5.1 default of 32 truncates the high bank (logits become fp16 NaNs).
# The PL runs at 300 MHz.  The clock wizard is fed by PS pl_clk0 (99.990005 MHz)
# instead of the board Si570: the v5 bring-up showed the Si570/MMCM path can
# leave proc_sys_reset_0 holding the data plane in reset, which makes the first
# AXI-Lite access hang.
#
# Clock/reset topology is a 1:1 copy of the known-good KV260 block design:
#   * one clock domain (clk_wiz_0/clk_out1) feeds every PL AXI port and the core;
#   * the AXI infrastructure is reset from PS pl_resetn0 through rst_axi_0;
#   * the data plane is reset from (pl_resetn0 AND core softReset), so the 0xC0
#     soft-reset pulse the SDK issues never tears down the interconnects.
#     Both proc_sys_reset instances are active-LOW (C_EXT_RESET_HIGH=0), as in
#     kv260bd; softReset itself idles HIGH and pulses LOW.
#   * KV260 reaches 300 MHz straight from PS pl_clk0; the ZCU102 preset leaves
#     PL0 at 100 MHz, hence the clk_wiz in between.

set out_dir [expr {$argc > 0 ? [lindex $argv 0] : "D:/edgellm_zcu102"}]
set stage   [expr {$argc > 1 ? [lindex $argv 1] : "bd"}]

set repo "F:/FPGA"
set rtl  "$repo/build/tmp/repos/llama-fpga/kv260/kv260_vivado/kv260_vivado.srcs/sources_1/imports/EdgeLLM/DataPath_xN_debug.v"
set part "xczu9eg-ffvb1156-2-e"

file mkdir $out_dir
create_project -force edgellm_zcu102 $out_dir/proj_edgellm -part $part
set_property board_part xilinx.com:zcu102:part0:3.4 [current_project]
add_files -norecurse $rtl

# Recreate the AXI DataMover for the ZCU102 part.  The KV260 .xci is locked
# to xck26 / 2022.2 and cannot be reused.
create_ip -name axi_datamover -vendor xilinx.com -library ip -version 5.1 \
    -module_name AxiDatamover128b40
set_property -dict [list \
    CONFIG.c_include_mm2s {Full} \
    CONFIG.c_include_s2mm {Full} \
    CONFIG.c_m_axi_mm2s_data_width {128} \
    CONFIG.c_m_axis_mm2s_tdata_width {128} \
    CONFIG.c_mm2s_burst_size {64} \
    CONFIG.c_mm2s_btt_used {21} \
    CONFIG.c_m_axi_mm2s_addr_width {32} \
    CONFIG.c_m_axi_s2mm_data_width {128} \
    CONFIG.c_s2mm_burst_size {64} \
    CONFIG.c_s2mm_btt_used {21} \
    CONFIG.c_addr_width {40} \
] [get_ips AxiDatamover128b40]
catch { set_property CONFIG.c_s_axis_s2mm_tdata_width {128} [get_ips AxiDatamover128b40] }
generate_target all [get_files AxiDatamover128b40.xci]
# c_addr_width=40 is mandatory: DataPath_xN issues 40-bit addresses and the
# first model bank lives at 0x8_0000_0000.  With the 5.1 default (32) the IP
# truncates bits [39:32], so every high-bank read aliases into low DDR; the
# board then runs 32 layers on garbage and emits fp16 NaNs (logits 0x7e00,
# argmax 0).  Mirrors the KV260 .xci, whose generated values are 40.
# The in-memory prop can lag behind the xci, so check the generated xci text.
set dm_xci [get_files -quiet AxiDatamover128b40.xci]
set dm_txt ""
if {$dm_xci ne ""} {
    set fh [open $dm_xci r]; set dm_txt [read $fh]; close $fh
}
proc dm_addr40 {txt key} {
    set i [string first $key $txt]
    if {$i < 0} { return 0 }
    set seg [string range $txt $i [expr {$i + 60}]]
    set j [string first "value" $seg]
    if {$j < 0} { return 0 }
    set v [string range $seg $j [expr {$j + 16}]]
    return [expr {[string first 40 $v] >= 0}]
}
set dm_m40 [dm_addr40 $dm_txt "C_M_AXI_MM2S_ADDR_WIDTH"]
set dm_s40 [dm_addr40 $dm_txt "C_M_AXI_S2MM_ADDR_WIDTH"]
set dm40 [expr {$dm_m40 && $dm_s40}]
puts "EDGELLM_DATAMOVER_ADDR_WIDTH_40=$dm40"
if {!$dm40} {
    puts "EDGELLM_RESULT=BAD_DATAMOVER_ADDR_WIDTH"
    exit 1
}
update_compile_order -fileset sources_1

# Recreate the KV260 floating-point IPs (fp16*/fp32*, plus the two spare
# DataMovers) for this part.  Their .xci files are locked to xck26 / 2022.2, so
# create_fp_ips_zcu102.tcl replays the CONFIG values with create_ip.  This must
# run before create_bd_design so DataPath_xN's module reference resolves.
source [file join $repo scripts create_fp_ips_zcu102.tcl]

create_bd_design edgellm_bd

# ---------------------------------------------------------------- PS
set ps [create_bd_cell -type ip -vlnv xilinx.com:ip:zynq_ultra_ps_e:3.5 ps_e_0]
apply_bd_automation -rule xilinx.com:bd_rule:zynq_ultra_ps_e \
    -config {apply_board_preset "1"} [get_bd_cells ps_e_0]
set_property -dict [list \
    CONFIG.PSU__USE__S_AXI_GP0 {0} CONFIG.PSU__USE__S_AXI_GP1 {0} \
    CONFIG.PSU__USE__S_AXI_GP2 {1} CONFIG.PSU__USE__S_AXI_GP3 {1} \
    CONFIG.PSU__USE__S_AXI_GP4 {1} CONFIG.PSU__USE__S_AXI_GP5 {1} \
    CONFIG.PSU__USE__S_AXI_GP6 {0} \
    CONFIG.PSU__USE__M_AXI_GP0 {1} CONFIG.PSU__USE__M_AXI_GP1 {0} \
] [get_bd_cells ps_e_0]

# ---------------------------------------------------------------- clock
# PS pl_clk0 99.990005 MHz (single-ended) -> 300 MHz PL / AXI clock.
set cw [create_bd_cell -type ip -vlnv xilinx.com:ip:clk_wiz:6.0 clk_wiz_0]
set_property -dict [list \
    CONFIG.PRIM_SOURCE {Single_ended_clock_capable_pin} \
    CONFIG.PRIM_IN_FREQ {99.990005} \
    CONFIG.USE_RESET {false} \
    CONFIG.CLKOUT1_REQUESTED_OUT_FREQ {300.000000} \
] [get_bd_cells clk_wiz_0]
connect_bd_net [get_bd_pins ps_e_0/pl_clk0] [get_bd_pins clk_wiz_0/clk_in1]
puts "EDGELLM_CLK primary=[get_property CONFIG.PRIM_IN_FREQ [get_bd_cells clk_wiz_0]] pl=[get_property CONFIG.CLKOUT1_REQUESTED_OUT_FREQ [get_bd_cells clk_wiz_0]]"

# Two reset domains, mirroring kv260bd:
#   rst_axi_0        -> the five AXI smartconnects (source: PS pl_resetn0)
#   proc_sys_reset_0 -> the data plane          (source: pl_resetn0 AND core softReset)
# Both proc_sys_reset instances must be ACTIVE-LOW on ext_reset_in
# (C_EXT_RESET_HIGH=0 / C_AUX_RESET_HIGH=0), exactly as kv260bd builds them:
#   pl_resetn0 idles HIGH, and DataPath_xN's softReset is also active-low
#   (`assign resetOut = (!resetDly);` in DataPath_xN.v L2130 idles at 1).
# Leaving the 5.0 default of C_EXT_RESET_HIGH=1 would hold both domains in
# permanent reset and make the first AXI-Lite access hang.
set rst_axi [create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:5.0 rst_axi_0]
set rst [create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:5.0 proc_sys_reset_0]
foreach r {rst_axi_0 proc_sys_reset_0} {
    set_property -dict [list CONFIG.C_EXT_RESET_HIGH {0} CONFIG.C_AUX_RESET_HIGH {0}] [get_bd_cells $r]
    connect_bd_net [get_bd_pins clk_wiz_0/clk_out1] [get_bd_pins $r/slowest_sync_clk]
    connect_bd_net [get_bd_pins clk_wiz_0/locked] [get_bd_pins $r/dcm_locked]
}
connect_bd_net [get_bd_pins ps_e_0/pl_resetn0] [get_bd_pins rst_axi_0/ext_reset_in]

set zero8 [create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:1.1 xlconstant_1]
set_property -dict [list CONFIG.CONST_WIDTH {8} CONFIG.CONST_VAL {0}] [get_bd_cells xlconstant_1]
if {[llength [get_bd_pins -quiet ps_e_0/pl_ps_irq0]]} {
    connect_bd_net [get_bd_pins xlconstant_1/dout] [get_bd_pins ps_e_0/pl_ps_irq0]
}

# All PS PL-side AXI clocks use the 300 MHz output.
foreach p {saxihp0_fpd_aclk saxihp1_fpd_aclk saxihp2_fpd_aclk saxihp3_fpd_aclk maxihpm0_fpd_aclk} {
    if {[llength [get_bd_pins -quiet ps_e_0/$p]]} {
        connect_bd_net [get_bd_pins clk_wiz_0/clk_out1] [get_bd_pins ps_e_0/$p]
    }
}

# ---------------------------------------------------------------- core
set dp [create_bd_cell -type module -reference DataPath_xN datapath_0]
connect_bd_net [get_bd_pins clk_wiz_0/clk_out1] [get_bd_pins datapath_0/S00_ACLK]
connect_bd_net [get_bd_pins proc_sys_reset_0/peripheral_aresetn] \
    [get_bd_pins datapath_0/S00_ARESETN]

# Data-plane reset = pl_resetn0 AND core softReset (kv260bd: util_vector_logic_0,
# C_OPERATION={and}). softReset is active-low: it idles at 1 and pulses to 0 for
# ~4 cycles after a write to 0x000000C0, then resetDly stretches it. AND keeps the
# domain out of reset while idle (1&1=1) and asserts it during the pulse (0&1=0).
set and0 [create_bd_cell -type ip -vlnv xilinx.com:ip:util_vector_logic:2.0 util_vector_logic_0]
set_property -dict [list CONFIG.C_OPERATION {and} CONFIG.C_SIZE {1}] [get_bd_cells util_vector_logic_0]
connect_bd_net [get_bd_pins datapath_0/softReset] [get_bd_pins util_vector_logic_0/Op1]
connect_bd_net [get_bd_pins ps_e_0/pl_resetn0] [get_bd_pins util_vector_logic_0/Op2]
connect_bd_net [get_bd_pins util_vector_logic_0/Res] [get_bd_pins proc_sys_reset_0/ext_reset_in]

# The module reference infers its AXI interfaces at 100 MHz by default.
# Match the clk_wiz actual output (PS 99.990005 MHz -> 299.970015 MHz) and
# associate all five AXI interfaces with it.
set dp_clk [get_bd_pins datapath_0/S00_ACLK]
set_property -dict [list \
    CONFIG.FREQ_HZ {299970015} \
    CONFIG.ASSOCIATED_BUSIF {S00_AXIL:m_axi_hp_0_0:m_axi_hp_0_1:m_axi_hp_0_2:m_axi_hp_0_3} \
    CONFIG.ASSOCIATED_RESET {S00_ARESETN} \
] $dp_clk
foreach p {S00_AXIL m_axi_hp_0_0 m_axi_hp_0_1 m_axi_hp_0_2 m_axi_hp_0_3} {
    set_property CONFIG.FREQ_HZ {299970015} [get_bd_intf_pins datapath_0/$p]
}

puts "EDGELLM_INTF=[get_bd_intf_pins -quiet -of_objects [get_bd_cells datapath_0]]"
puts "EDGELLM_PINS=[get_bd_pins -quiet -of_objects [get_bd_cells datapath_0]]"

# ---------------------------------------------------------------- control
set sc_ctrl [create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect:1.0 smartconnect_ctrl]
set_property -dict [list CONFIG.NUM_SI {1} CONFIG.NUM_MI {1}] [get_bd_cells smartconnect_ctrl]
connect_bd_intf_net [get_bd_intf_pins ps_e_0/M_AXI_HPM0_FPD] \
    [get_bd_intf_pins smartconnect_ctrl/S00_AXI]
connect_bd_intf_net [get_bd_intf_pins smartconnect_ctrl/M00_AXI] \
    [get_bd_intf_pins datapath_0/S00_AXIL]
foreach p [get_bd_pins -quiet -of_objects [get_bd_cells smartconnect_ctrl] -filter {NAME =~ *aclk*}] {
    connect_bd_net [get_bd_pins clk_wiz_0/clk_out1] $p
}
connect_bd_net [get_bd_pins rst_axi_0/peripheral_aresetn] \
    [get_bd_pins smartconnect_ctrl/aresetn]

# ---------------------------------------------------------------- 4 x HP
for {set k 0} {$k < 4} {incr k} {
    set sc [create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect:1.0 smartconnect_hp$k]
    set_property -dict [list CONFIG.NUM_SI {1} CONFIG.NUM_MI {1}] [get_bd_cells smartconnect_hp$k]
    connect_bd_intf_net [get_bd_intf_pins datapath_0/m_axi_hp_0_$k] \
        [get_bd_intf_pins smartconnect_hp$k/S00_AXI]
    connect_bd_intf_net [get_bd_intf_pins smartconnect_hp$k/M00_AXI] \
        [get_bd_intf_pins ps_e_0/S_AXI_HP${k}_FPD]
    foreach p [get_bd_pins -quiet -of_objects [get_bd_cells smartconnect_hp$k] -filter {NAME =~ *aclk*}] {
        connect_bd_net [get_bd_pins clk_wiz_0/clk_out1] $p
    }
    connect_bd_net [get_bd_pins rst_axi_0/peripheral_aresetn] \
        [get_bd_pins smartconnect_hp$k/aresetn]
}

# ---------------------------------------------------------------- address
# The SDK uses EDGELLM_BASE_ADDR = 0x1000000000.
if {[catch {
    assign_bd_address -offset 0x1000000000 -range 0x10000 \
        [get_bd_addr_segs datapath_0/S00_AXIL/reg0]
} err]} {
    puts "EDGELLM_ADDR_EXPLICIT_FAILED: $err"
    assign_bd_address
}
# Map the PS HP DDR/other segments into the four HP master address spaces.
assign_bd_address
foreach s [get_bd_addr_segs] {
    puts "EDGELLM_SEG $s offset=[get_property OFFSET $s] range=[get_property RANGE $s]"
}

validate_bd_design
save_bd_design
generate_target all [get_files edgellm_bd.bd]
write_bd_tcl -force $out_dir/edgellm_bd.tcl
puts "EDGELLM_BD_VALIDATED"

if {$stage eq "bit"} {
    set wrapper [make_wrapper -files [get_files edgellm_bd.bd] -top]
    add_files -norecurse $wrapper
    set_property top edgellm_bd_wrapper [current_fileset]
    update_compile_order -fileset sources_1

    launch_runs synth_1 -jobs 1
    wait_on_run synth_1
    puts "EDGELLM_SYNTH status=[get_property STATUS [get_runs synth_1]] progress=[get_property PROGRESS [get_runs synth_1]]"
    if {[get_property PROGRESS [get_runs synth_1]] ne "100%"} {
        puts "EDGELLM_RESULT=SYNTH_FAILED"; close_project; exit 1
    }

    launch_runs impl_1 -to_step write_bitstream -jobs 1
    wait_on_run impl_1
    puts "EDGELLM_IMPL status=[get_property STATUS [get_runs impl_1]] progress=[get_property PROGRESS [get_runs impl_1]]"
    if {[get_property PROGRESS [get_runs impl_1]] ne "100%"} {
        puts "EDGELLM_RESULT=BITSTREAM_FAILED"; close_project; exit 1
    }

    open_run impl_1
    set wns [get_property SLACK [get_timing_paths -delay_type max -max_paths 1 -nworst 1]]
    set whs [get_property SLACK [get_timing_paths -delay_type min -max_paths 1 -nworst 1]]
    puts "EDGELLM_WNS=$wns"
    puts "EDGELLM_WHS=$whs"
    report_utilization -file $out_dir/edgellm_utilization.rpt
    report_timing_summary -max_paths 10 -file $out_dir/edgellm_timing.rpt

    set run [get_runs impl_1]
    set bit [file join [get_property DIRECTORY $run] edgellm_bd_wrapper.bit]
    file copy -force $bit $out_dir/edgellm_dbg_300mhz.bit
    write_hw_platform -fixed -include_bit -force $out_dir/edgellm_dbg_300mhz.xsa
    puts "EDGELLM_BIT=$out_dir/edgellm_dbg_300mhz.bit"
    puts "EDGELLM_XSA=$out_dir/edgellm_dbg_300mhz.xsa"
}
puts "EDGELLM_RESULT=OK"
close_project
exit 0
