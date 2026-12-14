# Recreate the Qwen3-8B 40-bit AXI DataMover (AxiDatamover512b40) for ZCU102.
#
# Why this file exists
#   The Qwen configuration puts core 0's 2,032,594,944 B image at physical DDR
#   0x0 (DDR_LOW) and core 1's at 0x8_0000_0000 (DDR_HIGH).  A flat 32-bit
#   address space cannot hold both (2 x 2,032,594,944 B > 4 GiB) and the PL
#   cannot reach DDR_HIGH through a SmartConnect segment offset, so the per-core
#   AXI masters are 40 bits wide.  DataPath selects the datamover IP by name:
#
#       postFix = if (cmdAddrWidth == 32) "" else "b" + cmdAddrWidth
#       "AxiDatamover" + busWidth + postFix      ->  AxiDatamover512b40
#
#   The LLaMA2 tree only ever needed 32-bit datamovers (AxiDatamover128 /
#   AxiDatamover512 in F:/FPGA/scripts/create_fp_ips_zcu102.tcl), so this module
#   does not exist there.  Do not edit that script; this is the Qwen delta.
#
# Usage, inside an open project on xczu9eg-ffvb1156-2-e:
#
#     source F:/FPGA/scripts/create_fp_ips_zcu102.tcl          ;# shared fp16*/fp32*
#     source F:/FPGA/qwen/edgellm/scripts/create_fp_ips_qwen_zcu102.tcl
#
#   create_bd_qwen_zcu102.tcl and build/qwen3-8b/sim_layer/run_layer_sim.tcl both
#   source this file when AxiDatamover512b40 is missing, so the .xci is always
#   produced by the same CONFIG list.
#
# The CONFIG values are AxiDatamover512 verbatim (create_fp_ips_zcu102.tcl, which
# replays the KV260 .xci) with every address width widened from 32 to 40.  The
# command/status stream layout is unchanged: c_mm2s/c_s2mm_btt_used stays 23
# (8 MiB per command), which is what the command generator's 32-bit command word
# already encodes, so only the 40-bit address field grows (cmd stream 72 -> 80
# bits, cmdBytes = 5 + cmdAddrWidth/8 = 10).

if {[llength [get_projects -quiet]] == 0} {
    error "create_fp_ips_qwen_zcu102.tcl: open a project before sourcing this file"
}

if {[llength [get_ips -quiet AxiDatamover512b40]] != 0} {
    puts "QWEN_FPIP AxiDatamover512b40 present, nothing to do"
} else {
    puts "QWEN_FPIP create AxiDatamover512b40 xilinx.com:ip:axi_datamover:5.1 data=512 addr=40"
    create_ip -name axi_datamover -vendor xilinx.com -library ip -version 5.1 \
        -module_name AxiDatamover512b40
    set_property -dict [list \
        CONFIG.c_include_mm2s {Full} \
        CONFIG.c_mm2s_stscmd_is_async {false} \
        CONFIG.c_m_axi_mm2s_data_width {512} \
        CONFIG.c_m_axis_mm2s_tdata_width {512} \
        CONFIG.c_include_mm2s_dre {false} \
        CONFIG.c_mm2s_burst_size {64} \
        CONFIG.c_include_mm2s_stsfifo {true} \
        CONFIG.c_mm2s_stscmd_fifo_depth {4} \
        CONFIG.c_mm2s_btt_used {23} \
        CONFIG.c_mm2s_addr_pipe_depth {3} \
        CONFIG.c_m_axi_mm2s_addr_width {40} \
        CONFIG.c_include_s2mm {Full} \
        CONFIG.c_s2mm_stscmd_is_async {false} \
        CONFIG.c_m_axi_s2mm_data_width {512} \
        CONFIG.c_s_axis_s2mm_tdata_width {512} \
        CONFIG.c_include_s2mm_dre {false} \
        CONFIG.c_s2mm_burst_size {64} \
        CONFIG.c_include_s2mm_stsfifo {true} \
        CONFIG.c_s2mm_stscmd_fifo_depth {4} \
        CONFIG.c_s2mm_btt_used {23} \
        CONFIG.c_s2mm_addr_pipe_depth {4} \
        CONFIG.c_m_axi_s2mm_addr_width {40} \
        CONFIG.c_s2mm_support_indet_btt {false} \
        CONFIG.c_mm2s_include_sf {true} \
        CONFIG.c_s2mm_include_sf {true} \
        CONFIG.c_m_axi_mm2s_id_width {4} \
        CONFIG.c_m_axi_mm2s_arid {0} \
        CONFIG.c_m_axi_s2mm_id_width {4} \
        CONFIG.c_m_axi_s2mm_awid {0} \
        CONFIG.c_enable_cache_user {false} \
        CONFIG.c_enable_mm2s {1} \
        CONFIG.c_enable_s2mm {1} \
        CONFIG.c_enable_mm2s_adv_sig {0} \
        CONFIG.c_enable_s2mm_adv_sig {0} \
        CONFIG.c_addr_width {40} \
        CONFIG.c_dummy {0} \
        CONFIG.c_single_interface {0} \
    ] [get_ips AxiDatamover512b40]

    generate_target all [get_files AxiDatamover512b40.xci]
}

# Proof that the widened address ports really took: the model parameters are what
# both the simulation netlist and synthesis are generated from, so a 32 here
# would mean DataPath_xN's 40-bit m_axi_*_araddr/awaddr ports are truncated.
# Plain string scanning instead of regexp: the .xci is JSON and every brace in a
# Tcl regexp would have to be escaped twice.
proc qwen_xci_param {text name} {
    set i [string first "\"$name\":" $text]
    if {$i < 0} { return "" }
    set j [string first "\"value\": \"" $text $i]
    if {$j < 0} { return "" }
    set k [string first "\"" $text [expr {$j + 10}]]
    if {$k < 0} { return "" }
    return [string range $text [expr {$j + 10}] [expr {$k - 1}]]
}

set xci [get_files -quiet AxiDatamover512b40.xci]
set fh [open $xci r]
set xci_text [read $fh]
close $fh
set bad 0
foreach p {C_M_AXI_MM2S_ADDR_WIDTH C_M_AXI_S2MM_ADDR_WIDTH} {
    set val [qwen_xci_param $xci_text $p]
    puts "QWEN_FPIP $p=$val"
    if {$val ne "40"} { incr bad }
}
if {$bad != 0} {
    error "AxiDatamover512b40: address width is not 40 bit (see QWEN_FPIP lines above)"
}
puts "QWEN_FPIP AxiDatamover512b40 OK addr_width=40 data_width=512 btt_used=23"
