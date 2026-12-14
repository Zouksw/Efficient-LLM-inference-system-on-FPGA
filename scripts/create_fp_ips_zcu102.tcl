# Recreate the KV260 floating-point IPs (plus the spare DataMovers) for the
# ZCU102 part xczu9eg-ffvb1156-2-e.
#
# The KV260 .xci files are locked to xck26 / 2022.2 and cannot be added to a
# ZCU102 project, so this script re-creates each IP with create_ip and copies
# the CONFIG values verbatim from the KV260 instance.  Component_Name, Part,
# Architecture and ARCHITECTURE are deliberately not applied: the module name
# comes from -module_name, and the part/family come from the open project.
#
# Source from an open Vivado project (e.g. from
# create_bd_edgellm_zcu102.tcl, after AxiDatamover128b40 and before
# create_bd_design, so the DataPath_xN module reference resolves):
#
#     source F:/FPGA/scripts/create_fp_ips_zcu102.tcl
#
# Source .xci directory:
#   build/tmp/repos/llama-fpga/kv260/kv260_vivado/kv260_vivado.srcs/
#   sources_1/ip
#
# IPs recreated: 30.  AxiDatamover128b40 is excluded (already created by
# create_bd_edgellm_zcu102.tcl).

if {[llength [get_projects -quiet]] == 0} {
    error "create_fp_ips_zcu102.tcl: open a project before sourcing this file"
}

set fpip_count 0

# ---------------------------------------------------------------- AxiDatamover128
puts "EDGELLM_FPIP create AxiDatamover128 xilinx.com:ip:axi_datamover:5.1 configs=37"
create_ip -name axi_datamover -vendor xilinx.com -library ip -version 5.1 \
    -module_name AxiDatamover128
set_property -dict [list \
    CONFIG.c_include_mm2s {Full} \
    CONFIG.c_mm2s_stscmd_is_async {false} \
    CONFIG.c_m_axi_mm2s_data_width {128} \
    CONFIG.c_m_axis_mm2s_tdata_width {128} \
    CONFIG.c_include_mm2s_dre {false} \
    CONFIG.c_mm2s_burst_size {64} \
    CONFIG.c_include_mm2s_stsfifo {true} \
    CONFIG.c_mm2s_stscmd_fifo_depth {4} \
    CONFIG.c_mm2s_btt_used {21} \
    CONFIG.c_mm2s_addr_pipe_depth {3} \
    CONFIG.c_m_axi_mm2s_addr_width {32} \
    CONFIG.c_include_s2mm {Full} \
    CONFIG.c_s2mm_stscmd_is_async {false} \
    CONFIG.c_m_axi_s2mm_data_width {128} \
    CONFIG.c_s_axis_s2mm_tdata_width {128} \
    CONFIG.c_include_s2mm_dre {false} \
    CONFIG.c_s2mm_burst_size {64} \
    CONFIG.c_include_s2mm_stsfifo {true} \
    CONFIG.c_s2mm_stscmd_fifo_depth {4} \
    CONFIG.c_s2mm_btt_used {21} \
    CONFIG.c_s2mm_addr_pipe_depth {4} \
    CONFIG.c_m_axi_s2mm_addr_width {32} \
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
    CONFIG.c_addr_width {32} \
    CONFIG.c_dummy {0} \
    CONFIG.c_single_interface {0} \
] [get_ips AxiDatamover128]
generate_target all [get_files AxiDatamover128.xci]
incr fpip_count

# ---------------------------------------------------------------- AxiDatamover512
puts "EDGELLM_FPIP create AxiDatamover512 xilinx.com:ip:axi_datamover:5.1 configs=37"
create_ip -name axi_datamover -vendor xilinx.com -library ip -version 5.1 \
    -module_name AxiDatamover512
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
    CONFIG.c_m_axi_mm2s_addr_width {32} \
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
    CONFIG.c_m_axi_s2mm_addr_width {32} \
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
    CONFIG.c_addr_width {32} \
    CONFIG.c_dummy {0} \
    CONFIG.c_single_interface {0} \
] [get_ips AxiDatamover512]
generate_target all [get_files AxiDatamover512.xci]
incr fpip_count

# ---------------------------------------------------------------- fp16acc16
puts "EDGELLM_FPIP create fp16acc16 xilinx.com:ip:floating_point:7.1 configs=42"
create_ip -name floating_point -vendor xilinx.com -library ip -version 7.1 \
    -module_name fp16acc16
set_property -dict [list \
    CONFIG.Operation_Type {Accumulator} \
    CONFIG.Add_Sub_Value {Add} \
    CONFIG.C_Compare_Operation {Programmable} \
    CONFIG.A_Precision_Type {Half} \
    CONFIG.C_A_Exponent_Width {5} \
    CONFIG.C_A_Fraction_Width {11} \
    CONFIG.Result_Precision_Type {Half} \
    CONFIG.C_Result_Exponent_Width {5} \
    CONFIG.C_Result_Fraction_Width {11} \
    CONFIG.C_Accum_Msb {32} \
    CONFIG.C_Accum_Lsb {-24} \
    CONFIG.C_Accum_Input_Msb {15} \
    CONFIG.C_Optimization {Speed_Optimized} \
    CONFIG.C_Mult_Usage {Medium_Usage} \
    CONFIG.C_BRAM_Usage {No_Usage} \
    CONFIG.Flow_Control {NonBlocking} \
    CONFIG.Axi_Optimize_Goal {Resources} \
    CONFIG.Has_RESULT_TREADY {false} \
    CONFIG.Maximum_Latency {false} \
    CONFIG.C_Latency {16} \
    CONFIG.C_Rate {1} \
    CONFIG.Has_ACLKEN {false} \
    CONFIG.Has_ARESETn {true} \
    CONFIG.C_Has_UNDERFLOW {false} \
    CONFIG.C_Has_OVERFLOW {false} \
    CONFIG.C_Has_INVALID_OP {false} \
    CONFIG.C_Has_DIVIDE_BY_ZERO {false} \
    CONFIG.C_Has_ACCUM_OVERFLOW {false} \
    CONFIG.C_Has_ACCUM_INPUT_OVERFLOW {false} \
    CONFIG.Has_A_TLAST {true} \
    CONFIG.Has_A_TUSER {false} \
    CONFIG.A_TUSER_Width {1} \
    CONFIG.Has_B_TLAST {false} \
    CONFIG.Has_B_TUSER {false} \
    CONFIG.B_TUSER_Width {1} \
    CONFIG.Has_C_TLAST {false} \
    CONFIG.Has_C_TUSER {false} \
    CONFIG.C_TUSER_Width {1} \
    CONFIG.Has_OPERATION_TLAST {false} \
    CONFIG.Has_OPERATION_TUSER {false} \
    CONFIG.OPERATION_TUSER_Width {1} \
    CONFIG.RESULT_TLAST_Behv {Pass_A_TLAST} \
] [get_ips fp16acc16]
generate_target all [get_files fp16acc16.xci]
incr fpip_count

# ---------------------------------------------------------------- fp16add6
puts "EDGELLM_FPIP create fp16add6 xilinx.com:ip:floating_point:7.1 configs=42"
create_ip -name floating_point -vendor xilinx.com -library ip -version 7.1 \
    -module_name fp16add6
set_property -dict [list \
    CONFIG.Operation_Type {Add_Subtract} \
    CONFIG.Add_Sub_Value {Add} \
    CONFIG.C_Compare_Operation {Programmable} \
    CONFIG.A_Precision_Type {Half} \
    CONFIG.C_A_Exponent_Width {5} \
    CONFIG.C_A_Fraction_Width {11} \
    CONFIG.Result_Precision_Type {Half} \
    CONFIG.C_Result_Exponent_Width {5} \
    CONFIG.C_Result_Fraction_Width {11} \
    CONFIG.C_Accum_Msb {32} \
    CONFIG.C_Accum_Lsb {-24} \
    CONFIG.C_Accum_Input_Msb {15} \
    CONFIG.C_Optimization {Speed_Optimized} \
    CONFIG.C_Mult_Usage {Medium_Usage} \
    CONFIG.C_BRAM_Usage {No_Usage} \
    CONFIG.Flow_Control {NonBlocking} \
    CONFIG.Axi_Optimize_Goal {Resources} \
    CONFIG.Has_RESULT_TREADY {false} \
    CONFIG.Maximum_Latency {false} \
    CONFIG.C_Latency {6} \
    CONFIG.C_Rate {1} \
    CONFIG.Has_ACLKEN {false} \
    CONFIG.Has_ARESETn {false} \
    CONFIG.C_Has_UNDERFLOW {false} \
    CONFIG.C_Has_OVERFLOW {false} \
    CONFIG.C_Has_INVALID_OP {false} \
    CONFIG.C_Has_DIVIDE_BY_ZERO {false} \
    CONFIG.C_Has_ACCUM_OVERFLOW {false} \
    CONFIG.C_Has_ACCUM_INPUT_OVERFLOW {false} \
    CONFIG.Has_A_TLAST {false} \
    CONFIG.Has_A_TUSER {false} \
    CONFIG.A_TUSER_Width {1} \
    CONFIG.Has_B_TLAST {false} \
    CONFIG.Has_B_TUSER {false} \
    CONFIG.B_TUSER_Width {1} \
    CONFIG.Has_C_TLAST {false} \
    CONFIG.Has_C_TUSER {false} \
    CONFIG.C_TUSER_Width {1} \
    CONFIG.Has_OPERATION_TLAST {false} \
    CONFIG.Has_OPERATION_TUSER {false} \
    CONFIG.OPERATION_TUSER_Width {1} \
    CONFIG.RESULT_TLAST_Behv {Null} \
] [get_ips fp16add6]
generate_target all [get_files fp16add6.xci]
incr fpip_count

# ---------------------------------------------------------------- fp16add8
puts "EDGELLM_FPIP create fp16add8 xilinx.com:ip:floating_point:7.1 configs=42"
create_ip -name floating_point -vendor xilinx.com -library ip -version 7.1 \
    -module_name fp16add8
set_property -dict [list \
    CONFIG.Operation_Type {Add_Subtract} \
    CONFIG.Add_Sub_Value {Add} \
    CONFIG.C_Compare_Operation {Programmable} \
    CONFIG.A_Precision_Type {Half} \
    CONFIG.C_A_Exponent_Width {5} \
    CONFIG.C_A_Fraction_Width {11} \
    CONFIG.Result_Precision_Type {Half} \
    CONFIG.C_Result_Exponent_Width {5} \
    CONFIG.C_Result_Fraction_Width {11} \
    CONFIG.C_Accum_Msb {32} \
    CONFIG.C_Accum_Lsb {-24} \
    CONFIG.C_Accum_Input_Msb {15} \
    CONFIG.C_Optimization {Speed_Optimized} \
    CONFIG.C_Mult_Usage {Medium_Usage} \
    CONFIG.C_BRAM_Usage {No_Usage} \
    CONFIG.Flow_Control {NonBlocking} \
    CONFIG.Axi_Optimize_Goal {Resources} \
    CONFIG.Has_RESULT_TREADY {false} \
    CONFIG.Maximum_Latency {false} \
    CONFIG.C_Latency {8} \
    CONFIG.C_Rate {1} \
    CONFIG.Has_ACLKEN {false} \
    CONFIG.Has_ARESETn {false} \
    CONFIG.C_Has_UNDERFLOW {false} \
    CONFIG.C_Has_OVERFLOW {false} \
    CONFIG.C_Has_INVALID_OP {false} \
    CONFIG.C_Has_DIVIDE_BY_ZERO {false} \
    CONFIG.C_Has_ACCUM_OVERFLOW {false} \
    CONFIG.C_Has_ACCUM_INPUT_OVERFLOW {false} \
    CONFIG.Has_A_TLAST {false} \
    CONFIG.Has_A_TUSER {false} \
    CONFIG.A_TUSER_Width {1} \
    CONFIG.Has_B_TLAST {false} \
    CONFIG.Has_B_TUSER {false} \
    CONFIG.B_TUSER_Width {1} \
    CONFIG.Has_C_TLAST {false} \
    CONFIG.Has_C_TUSER {false} \
    CONFIG.C_TUSER_Width {1} \
    CONFIG.Has_OPERATION_TLAST {false} \
    CONFIG.Has_OPERATION_TUSER {false} \
    CONFIG.OPERATION_TUSER_Width {1} \
    CONFIG.RESULT_TLAST_Behv {Null} \
] [get_ips fp16add8]
generate_target all [get_files fp16add8.xci]
incr fpip_count

# ---------------------------------------------------------------- fp16div12
puts "EDGELLM_FPIP create fp16div12 xilinx.com:ip:floating_point:7.1 configs=42"
create_ip -name floating_point -vendor xilinx.com -library ip -version 7.1 \
    -module_name fp16div12
set_property -dict [list \
    CONFIG.Operation_Type {Divide} \
    CONFIG.Add_Sub_Value {Both} \
    CONFIG.C_Compare_Operation {Programmable} \
    CONFIG.A_Precision_Type {Half} \
    CONFIG.C_A_Exponent_Width {5} \
    CONFIG.C_A_Fraction_Width {11} \
    CONFIG.Result_Precision_Type {Half} \
    CONFIG.C_Result_Exponent_Width {5} \
    CONFIG.C_Result_Fraction_Width {11} \
    CONFIG.C_Accum_Msb {32} \
    CONFIG.C_Accum_Lsb {-24} \
    CONFIG.C_Accum_Input_Msb {15} \
    CONFIG.C_Optimization {Speed_Optimized} \
    CONFIG.C_Mult_Usage {No_Usage} \
    CONFIG.C_BRAM_Usage {No_Usage} \
    CONFIG.Flow_Control {NonBlocking} \
    CONFIG.Axi_Optimize_Goal {Resources} \
    CONFIG.Has_RESULT_TREADY {false} \
    CONFIG.Maximum_Latency {false} \
    CONFIG.C_Latency {12} \
    CONFIG.C_Rate {1} \
    CONFIG.Has_ACLKEN {false} \
    CONFIG.Has_ARESETn {false} \
    CONFIG.C_Has_UNDERFLOW {false} \
    CONFIG.C_Has_OVERFLOW {false} \
    CONFIG.C_Has_INVALID_OP {false} \
    CONFIG.C_Has_DIVIDE_BY_ZERO {false} \
    CONFIG.C_Has_ACCUM_OVERFLOW {false} \
    CONFIG.C_Has_ACCUM_INPUT_OVERFLOW {false} \
    CONFIG.Has_A_TLAST {false} \
    CONFIG.Has_A_TUSER {false} \
    CONFIG.A_TUSER_Width {1} \
    CONFIG.Has_B_TLAST {false} \
    CONFIG.Has_B_TUSER {false} \
    CONFIG.B_TUSER_Width {1} \
    CONFIG.Has_C_TLAST {false} \
    CONFIG.Has_C_TUSER {false} \
    CONFIG.C_TUSER_Width {1} \
    CONFIG.Has_OPERATION_TLAST {false} \
    CONFIG.Has_OPERATION_TUSER {false} \
    CONFIG.OPERATION_TUSER_Width {1} \
    CONFIG.RESULT_TLAST_Behv {Null} \
] [get_ips fp16div12]
generate_target all [get_files fp16div12.xci]
incr fpip_count

# ---------------------------------------------------------------- fp16ex12
puts "EDGELLM_FPIP create fp16ex12 xilinx.com:ip:floating_point:7.1 configs=42"
create_ip -name floating_point -vendor xilinx.com -library ip -version 7.1 \
    -module_name fp16ex12
set_property -dict [list \
    CONFIG.Operation_Type {Exponential} \
    CONFIG.Add_Sub_Value {Both} \
    CONFIG.C_Compare_Operation {Programmable} \
    CONFIG.A_Precision_Type {Half} \
    CONFIG.C_A_Exponent_Width {5} \
    CONFIG.C_A_Fraction_Width {11} \
    CONFIG.Result_Precision_Type {Half} \
    CONFIG.C_Result_Exponent_Width {5} \
    CONFIG.C_Result_Fraction_Width {11} \
    CONFIG.C_Accum_Msb {32} \
    CONFIG.C_Accum_Lsb {-24} \
    CONFIG.C_Accum_Input_Msb {15} \
    CONFIG.C_Optimization {Speed_Optimized} \
    CONFIG.C_Mult_Usage {Full_Usage} \
    CONFIG.C_BRAM_Usage {No_Usage} \
    CONFIG.Flow_Control {NonBlocking} \
    CONFIG.Axi_Optimize_Goal {Resources} \
    CONFIG.Has_RESULT_TREADY {false} \
    CONFIG.Maximum_Latency {false} \
    CONFIG.C_Latency {12} \
    CONFIG.C_Rate {1} \
    CONFIG.Has_ACLKEN {false} \
    CONFIG.Has_ARESETn {false} \
    CONFIG.C_Has_UNDERFLOW {false} \
    CONFIG.C_Has_OVERFLOW {false} \
    CONFIG.C_Has_INVALID_OP {false} \
    CONFIG.C_Has_DIVIDE_BY_ZERO {false} \
    CONFIG.C_Has_ACCUM_OVERFLOW {false} \
    CONFIG.C_Has_ACCUM_INPUT_OVERFLOW {false} \
    CONFIG.Has_A_TLAST {false} \
    CONFIG.Has_A_TUSER {false} \
    CONFIG.A_TUSER_Width {1} \
    CONFIG.Has_B_TLAST {false} \
    CONFIG.Has_B_TUSER {false} \
    CONFIG.B_TUSER_Width {1} \
    CONFIG.Has_C_TLAST {false} \
    CONFIG.Has_C_TUSER {false} \
    CONFIG.C_TUSER_Width {1} \
    CONFIG.Has_OPERATION_TLAST {false} \
    CONFIG.Has_OPERATION_TUSER {false} \
    CONFIG.OPERATION_TUSER_Width {1} \
    CONFIG.RESULT_TLAST_Behv {Null} \
] [get_ips fp16ex12]
generate_target all [get_files fp16ex12.xci]
incr fpip_count

# ---------------------------------------------------------------- fp16int5d4
puts "EDGELLM_FPIP create fp16int5d4 xilinx.com:ip:floating_point:7.1 configs=42"
create_ip -name floating_point -vendor xilinx.com -library ip -version 7.1 \
    -module_name fp16int5d4
set_property -dict [list \
    CONFIG.Operation_Type {Fixed_to_float} \
    CONFIG.Add_Sub_Value {Both} \
    CONFIG.C_Compare_Operation {Programmable} \
    CONFIG.A_Precision_Type {Custom} \
    CONFIG.C_A_Exponent_Width {5} \
    CONFIG.C_A_Fraction_Width {0} \
    CONFIG.Result_Precision_Type {Half} \
    CONFIG.C_Result_Exponent_Width {5} \
    CONFIG.C_Result_Fraction_Width {11} \
    CONFIG.C_Accum_Msb {32} \
    CONFIG.C_Accum_Lsb {-13} \
    CONFIG.C_Accum_Input_Msb {15} \
    CONFIG.C_Optimization {Speed_Optimized} \
    CONFIG.C_Mult_Usage {No_Usage} \
    CONFIG.C_BRAM_Usage {No_Usage} \
    CONFIG.Flow_Control {NonBlocking} \
    CONFIG.Axi_Optimize_Goal {Resources} \
    CONFIG.Has_RESULT_TREADY {false} \
    CONFIG.Maximum_Latency {false} \
    CONFIG.C_Latency {4} \
    CONFIG.C_Rate {1} \
    CONFIG.Has_ACLKEN {false} \
    CONFIG.Has_ARESETn {false} \
    CONFIG.C_Has_UNDERFLOW {false} \
    CONFIG.C_Has_OVERFLOW {false} \
    CONFIG.C_Has_INVALID_OP {false} \
    CONFIG.C_Has_DIVIDE_BY_ZERO {false} \
    CONFIG.C_Has_ACCUM_OVERFLOW {false} \
    CONFIG.C_Has_ACCUM_INPUT_OVERFLOW {false} \
    CONFIG.Has_A_TLAST {false} \
    CONFIG.Has_A_TUSER {false} \
    CONFIG.A_TUSER_Width {1} \
    CONFIG.Has_B_TLAST {false} \
    CONFIG.Has_B_TUSER {false} \
    CONFIG.B_TUSER_Width {1} \
    CONFIG.Has_C_TLAST {false} \
    CONFIG.Has_C_TUSER {false} \
    CONFIG.C_TUSER_Width {1} \
    CONFIG.Has_OPERATION_TLAST {false} \
    CONFIG.Has_OPERATION_TUSER {false} \
    CONFIG.OPERATION_TUSER_Width {1} \
    CONFIG.RESULT_TLAST_Behv {Null} \
] [get_ips fp16int5d4]
generate_target all [get_files fp16int5d4.xci]
incr fpip_count

# ---------------------------------------------------------------- fp16int9d4
puts "EDGELLM_FPIP create fp16int9d4 xilinx.com:ip:floating_point:7.1 configs=42"
create_ip -name floating_point -vendor xilinx.com -library ip -version 7.1 \
    -module_name fp16int9d4
set_property -dict [list \
    CONFIG.Operation_Type {Fixed_to_float} \
    CONFIG.Add_Sub_Value {Both} \
    CONFIG.C_Compare_Operation {Programmable} \
    CONFIG.A_Precision_Type {Custom} \
    CONFIG.C_A_Exponent_Width {9} \
    CONFIG.C_A_Fraction_Width {0} \
    CONFIG.Result_Precision_Type {Half} \
    CONFIG.C_Result_Exponent_Width {5} \
    CONFIG.C_Result_Fraction_Width {11} \
    CONFIG.C_Accum_Msb {32} \
    CONFIG.C_Accum_Lsb {-31} \
    CONFIG.C_Accum_Input_Msb {32} \
    CONFIG.C_Optimization {Speed_Optimized} \
    CONFIG.C_Mult_Usage {No_Usage} \
    CONFIG.C_BRAM_Usage {No_Usage} \
    CONFIG.Flow_Control {NonBlocking} \
    CONFIG.Axi_Optimize_Goal {Resources} \
    CONFIG.Has_RESULT_TREADY {false} \
    CONFIG.Maximum_Latency {false} \
    CONFIG.C_Latency {4} \
    CONFIG.C_Rate {1} \
    CONFIG.Has_ACLKEN {false} \
    CONFIG.Has_ARESETn {false} \
    CONFIG.C_Has_UNDERFLOW {false} \
    CONFIG.C_Has_OVERFLOW {false} \
    CONFIG.C_Has_INVALID_OP {false} \
    CONFIG.C_Has_DIVIDE_BY_ZERO {false} \
    CONFIG.C_Has_ACCUM_OVERFLOW {false} \
    CONFIG.C_Has_ACCUM_INPUT_OVERFLOW {false} \
    CONFIG.Has_A_TLAST {false} \
    CONFIG.Has_A_TUSER {false} \
    CONFIG.A_TUSER_Width {1} \
    CONFIG.Has_B_TLAST {false} \
    CONFIG.Has_B_TUSER {false} \
    CONFIG.B_TUSER_Width {1} \
    CONFIG.Has_C_TLAST {false} \
    CONFIG.Has_C_TUSER {false} \
    CONFIG.C_TUSER_Width {1} \
    CONFIG.Has_OPERATION_TLAST {false} \
    CONFIG.Has_OPERATION_TUSER {false} \
    CONFIG.OPERATION_TUSER_Width {1} \
    CONFIG.RESULT_TLAST_Behv {Null} \
] [get_ips fp16int9d4]
generate_target all [get_files fp16int9d4.xci]
incr fpip_count

# ---------------------------------------------------------------- fp16lt0
puts "EDGELLM_FPIP create fp16lt0 xilinx.com:ip:floating_point:7.1 configs=42"
create_ip -name floating_point -vendor xilinx.com -library ip -version 7.1 \
    -module_name fp16lt0
set_property -dict [list \
    CONFIG.Operation_Type {Compare} \
    CONFIG.Add_Sub_Value {Both} \
    CONFIG.C_Compare_Operation {Less_Than} \
    CONFIG.A_Precision_Type {Half} \
    CONFIG.C_A_Exponent_Width {5} \
    CONFIG.C_A_Fraction_Width {11} \
    CONFIG.Result_Precision_Type {Custom} \
    CONFIG.C_Result_Exponent_Width {1} \
    CONFIG.C_Result_Fraction_Width {0} \
    CONFIG.C_Accum_Msb {32} \
    CONFIG.C_Accum_Lsb {-24} \
    CONFIG.C_Accum_Input_Msb {15} \
    CONFIG.C_Optimization {Speed_Optimized} \
    CONFIG.C_Mult_Usage {No_Usage} \
    CONFIG.C_BRAM_Usage {No_Usage} \
    CONFIG.Flow_Control {NonBlocking} \
    CONFIG.Axi_Optimize_Goal {Resources} \
    CONFIG.Has_RESULT_TREADY {false} \
    CONFIG.Maximum_Latency {false} \
    CONFIG.C_Latency {0} \
    CONFIG.C_Rate {1} \
    CONFIG.Has_ACLKEN {false} \
    CONFIG.Has_ARESETn {false} \
    CONFIG.C_Has_UNDERFLOW {false} \
    CONFIG.C_Has_OVERFLOW {false} \
    CONFIG.C_Has_INVALID_OP {false} \
    CONFIG.C_Has_DIVIDE_BY_ZERO {false} \
    CONFIG.C_Has_ACCUM_OVERFLOW {false} \
    CONFIG.C_Has_ACCUM_INPUT_OVERFLOW {false} \
    CONFIG.Has_A_TLAST {false} \
    CONFIG.Has_A_TUSER {false} \
    CONFIG.A_TUSER_Width {1} \
    CONFIG.Has_B_TLAST {false} \
    CONFIG.Has_B_TUSER {false} \
    CONFIG.B_TUSER_Width {1} \
    CONFIG.Has_C_TLAST {false} \
    CONFIG.Has_C_TUSER {false} \
    CONFIG.C_TUSER_Width {1} \
    CONFIG.Has_OPERATION_TLAST {false} \
    CONFIG.Has_OPERATION_TUSER {false} \
    CONFIG.OPERATION_TUSER_Width {1} \
    CONFIG.RESULT_TLAST_Behv {Null} \
] [get_ips fp16lt0]
generate_target all [get_files fp16lt0.xci]
incr fpip_count

# ---------------------------------------------------------------- fp16mul6
puts "EDGELLM_FPIP create fp16mul6 xilinx.com:ip:floating_point:7.1 configs=42"
create_ip -name floating_point -vendor xilinx.com -library ip -version 7.1 \
    -module_name fp16mul6
set_property -dict [list \
    CONFIG.Operation_Type {Multiply} \
    CONFIG.Add_Sub_Value {Both} \
    CONFIG.C_Compare_Operation {Programmable} \
    CONFIG.A_Precision_Type {Half} \
    CONFIG.C_A_Exponent_Width {5} \
    CONFIG.C_A_Fraction_Width {11} \
    CONFIG.Result_Precision_Type {Half} \
    CONFIG.C_Result_Exponent_Width {5} \
    CONFIG.C_Result_Fraction_Width {11} \
    CONFIG.C_Accum_Msb {32} \
    CONFIG.C_Accum_Lsb {-24} \
    CONFIG.C_Accum_Input_Msb {15} \
    CONFIG.C_Optimization {Speed_Optimized} \
    CONFIG.C_Mult_Usage {Full_Usage} \
    CONFIG.C_BRAM_Usage {No_Usage} \
    CONFIG.Flow_Control {NonBlocking} \
    CONFIG.Axi_Optimize_Goal {Resources} \
    CONFIG.Has_RESULT_TREADY {false} \
    CONFIG.Maximum_Latency {true} \
    CONFIG.C_Latency {6} \
    CONFIG.C_Rate {1} \
    CONFIG.Has_ACLKEN {false} \
    CONFIG.Has_ARESETn {false} \
    CONFIG.C_Has_UNDERFLOW {false} \
    CONFIG.C_Has_OVERFLOW {false} \
    CONFIG.C_Has_INVALID_OP {false} \
    CONFIG.C_Has_DIVIDE_BY_ZERO {false} \
    CONFIG.C_Has_ACCUM_OVERFLOW {false} \
    CONFIG.C_Has_ACCUM_INPUT_OVERFLOW {false} \
    CONFIG.Has_A_TLAST {false} \
    CONFIG.Has_A_TUSER {false} \
    CONFIG.A_TUSER_Width {1} \
    CONFIG.Has_B_TLAST {false} \
    CONFIG.Has_B_TUSER {false} \
    CONFIG.B_TUSER_Width {1} \
    CONFIG.Has_C_TLAST {false} \
    CONFIG.Has_C_TUSER {false} \
    CONFIG.C_TUSER_Width {1} \
    CONFIG.Has_OPERATION_TLAST {false} \
    CONFIG.Has_OPERATION_TUSER {false} \
    CONFIG.OPERATION_TUSER_Width {1} \
    CONFIG.RESULT_TLAST_Behv {Null} \
] [get_ips fp16mul6]
generate_target all [get_files fp16mul6.xci]
incr fpip_count

# ---------------------------------------------------------------- fp16mul7s
puts "EDGELLM_FPIP create fp16mul7s xilinx.com:ip:floating_point:7.1 configs=42"
create_ip -name floating_point -vendor xilinx.com -library ip -version 7.1 \
    -module_name fp16mul7s
set_property -dict [list \
    CONFIG.Operation_Type {Multiply} \
    CONFIG.Add_Sub_Value {Both} \
    CONFIG.C_Compare_Operation {Programmable} \
    CONFIG.A_Precision_Type {Half} \
    CONFIG.C_A_Exponent_Width {5} \
    CONFIG.C_A_Fraction_Width {11} \
    CONFIG.Result_Precision_Type {Half} \
    CONFIG.C_Result_Exponent_Width {5} \
    CONFIG.C_Result_Fraction_Width {11} \
    CONFIG.C_Accum_Msb {32} \
    CONFIG.C_Accum_Lsb {-24} \
    CONFIG.C_Accum_Input_Msb {15} \
    CONFIG.C_Optimization {Speed_Optimized} \
    CONFIG.C_Mult_Usage {Full_Usage} \
    CONFIG.C_BRAM_Usage {No_Usage} \
    CONFIG.Flow_Control {Blocking} \
    CONFIG.Axi_Optimize_Goal {Resources} \
    CONFIG.Has_RESULT_TREADY {true} \
    CONFIG.Maximum_Latency {true} \
    CONFIG.C_Latency {7} \
    CONFIG.C_Rate {1} \
    CONFIG.Has_ACLKEN {false} \
    CONFIG.Has_ARESETn {false} \
    CONFIG.C_Has_UNDERFLOW {false} \
    CONFIG.C_Has_OVERFLOW {false} \
    CONFIG.C_Has_INVALID_OP {false} \
    CONFIG.C_Has_DIVIDE_BY_ZERO {false} \
    CONFIG.C_Has_ACCUM_OVERFLOW {false} \
    CONFIG.C_Has_ACCUM_INPUT_OVERFLOW {false} \
    CONFIG.Has_A_TLAST {false} \
    CONFIG.Has_A_TUSER {false} \
    CONFIG.A_TUSER_Width {1} \
    CONFIG.Has_B_TLAST {false} \
    CONFIG.Has_B_TUSER {false} \
    CONFIG.B_TUSER_Width {1} \
    CONFIG.Has_C_TLAST {false} \
    CONFIG.Has_C_TUSER {false} \
    CONFIG.C_TUSER_Width {1} \
    CONFIG.Has_OPERATION_TLAST {false} \
    CONFIG.Has_OPERATION_TUSER {false} \
    CONFIG.OPERATION_TUSER_Width {1} \
    CONFIG.RESULT_TLAST_Behv {Null} \
] [get_ips fp16mul7s]
generate_target all [get_files fp16mul7s.xci]
incr fpip_count

# ---------------------------------------------------------------- fp16rsqrt4
puts "EDGELLM_FPIP create fp16rsqrt4 xilinx.com:ip:floating_point:7.1 configs=42"
create_ip -name floating_point -vendor xilinx.com -library ip -version 7.1 \
    -module_name fp16rsqrt4
set_property -dict [list \
    CONFIG.Operation_Type {Rec_Square_Root} \
    CONFIG.Add_Sub_Value {Both} \
    CONFIG.C_Compare_Operation {Programmable} \
    CONFIG.A_Precision_Type {Half} \
    CONFIG.C_A_Exponent_Width {5} \
    CONFIG.C_A_Fraction_Width {11} \
    CONFIG.Result_Precision_Type {Half} \
    CONFIG.C_Result_Exponent_Width {5} \
    CONFIG.C_Result_Fraction_Width {11} \
    CONFIG.C_Accum_Msb {32} \
    CONFIG.C_Accum_Lsb {-24} \
    CONFIG.C_Accum_Input_Msb {15} \
    CONFIG.C_Optimization {Speed_Optimized} \
    CONFIG.C_Mult_Usage {No_Usage} \
    CONFIG.C_BRAM_Usage {Full_Usage} \
    CONFIG.Flow_Control {NonBlocking} \
    CONFIG.Axi_Optimize_Goal {Resources} \
    CONFIG.Has_RESULT_TREADY {false} \
    CONFIG.Maximum_Latency {true} \
    CONFIG.C_Latency {4} \
    CONFIG.C_Rate {1} \
    CONFIG.Has_ACLKEN {false} \
    CONFIG.Has_ARESETn {false} \
    CONFIG.C_Has_UNDERFLOW {false} \
    CONFIG.C_Has_OVERFLOW {false} \
    CONFIG.C_Has_INVALID_OP {false} \
    CONFIG.C_Has_DIVIDE_BY_ZERO {false} \
    CONFIG.C_Has_ACCUM_OVERFLOW {false} \
    CONFIG.C_Has_ACCUM_INPUT_OVERFLOW {false} \
    CONFIG.Has_A_TLAST {false} \
    CONFIG.Has_A_TUSER {false} \
    CONFIG.A_TUSER_Width {1} \
    CONFIG.Has_B_TLAST {false} \
    CONFIG.Has_B_TUSER {false} \
    CONFIG.B_TUSER_Width {1} \
    CONFIG.Has_C_TLAST {false} \
    CONFIG.Has_C_TUSER {false} \
    CONFIG.C_TUSER_Width {1} \
    CONFIG.Has_OPERATION_TLAST {false} \
    CONFIG.Has_OPERATION_TUSER {false} \
    CONFIG.OPERATION_TUSER_Width {1} \
    CONFIG.RESULT_TLAST_Behv {Null} \
] [get_ips fp16rsqrt4]
generate_target all [get_files fp16rsqrt4.xci]
incr fpip_count

# ---------------------------------------------------------------- fp16sub8
puts "EDGELLM_FPIP create fp16sub8 xilinx.com:ip:floating_point:7.1 configs=42"
create_ip -name floating_point -vendor xilinx.com -library ip -version 7.1 \
    -module_name fp16sub8
set_property -dict [list \
    CONFIG.Operation_Type {Add_Subtract} \
    CONFIG.Add_Sub_Value {Subtract} \
    CONFIG.C_Compare_Operation {Programmable} \
    CONFIG.A_Precision_Type {Half} \
    CONFIG.C_A_Exponent_Width {5} \
    CONFIG.C_A_Fraction_Width {11} \
    CONFIG.Result_Precision_Type {Half} \
    CONFIG.C_Result_Exponent_Width {5} \
    CONFIG.C_Result_Fraction_Width {11} \
    CONFIG.C_Accum_Msb {32} \
    CONFIG.C_Accum_Lsb {-24} \
    CONFIG.C_Accum_Input_Msb {15} \
    CONFIG.C_Optimization {Speed_Optimized} \
    CONFIG.C_Mult_Usage {Medium_Usage} \
    CONFIG.C_BRAM_Usage {No_Usage} \
    CONFIG.Flow_Control {NonBlocking} \
    CONFIG.Axi_Optimize_Goal {Resources} \
    CONFIG.Has_RESULT_TREADY {false} \
    CONFIG.Maximum_Latency {false} \
    CONFIG.C_Latency {8} \
    CONFIG.C_Rate {1} \
    CONFIG.Has_ACLKEN {false} \
    CONFIG.Has_ARESETn {false} \
    CONFIG.C_Has_UNDERFLOW {false} \
    CONFIG.C_Has_OVERFLOW {false} \
    CONFIG.C_Has_INVALID_OP {false} \
    CONFIG.C_Has_DIVIDE_BY_ZERO {false} \
    CONFIG.C_Has_ACCUM_OVERFLOW {false} \
    CONFIG.C_Has_ACCUM_INPUT_OVERFLOW {false} \
    CONFIG.Has_A_TLAST {false} \
    CONFIG.Has_A_TUSER {false} \
    CONFIG.A_TUSER_Width {1} \
    CONFIG.Has_B_TLAST {false} \
    CONFIG.Has_B_TUSER {false} \
    CONFIG.B_TUSER_Width {1} \
    CONFIG.Has_C_TLAST {false} \
    CONFIG.Has_C_TUSER {false} \
    CONFIG.C_TUSER_Width {1} \
    CONFIG.Has_OPERATION_TLAST {false} \
    CONFIG.Has_OPERATION_TUSER {false} \
    CONFIG.OPERATION_TUSER_Width {1} \
    CONFIG.RESULT_TLAST_Behv {Null} \
] [get_ips fp16sub8]
generate_target all [get_files fp16sub8.xci]
incr fpip_count

# ---------------------------------------------------------------- fp16toFp32
puts "EDGELLM_FPIP create fp16toFp32 xilinx.com:ip:floating_point:7.1 configs=42"
create_ip -name floating_point -vendor xilinx.com -library ip -version 7.1 \
    -module_name fp16toFp32
set_property -dict [list \
    CONFIG.Operation_Type {Float_to_float} \
    CONFIG.Add_Sub_Value {Both} \
    CONFIG.C_Compare_Operation {Programmable} \
    CONFIG.A_Precision_Type {Half} \
    CONFIG.C_A_Exponent_Width {5} \
    CONFIG.C_A_Fraction_Width {11} \
    CONFIG.Result_Precision_Type {Single} \
    CONFIG.C_Result_Exponent_Width {8} \
    CONFIG.C_Result_Fraction_Width {24} \
    CONFIG.C_Accum_Msb {32} \
    CONFIG.C_Accum_Lsb {-24} \
    CONFIG.C_Accum_Input_Msb {15} \
    CONFIG.C_Optimization {Speed_Optimized} \
    CONFIG.C_Mult_Usage {No_Usage} \
    CONFIG.C_BRAM_Usage {No_Usage} \
    CONFIG.Flow_Control {NonBlocking} \
    CONFIG.Axi_Optimize_Goal {Resources} \
    CONFIG.Has_RESULT_TREADY {false} \
    CONFIG.Maximum_Latency {true} \
    CONFIG.C_Latency {2} \
    CONFIG.C_Rate {1} \
    CONFIG.Has_ACLKEN {false} \
    CONFIG.Has_ARESETn {false} \
    CONFIG.C_Has_UNDERFLOW {false} \
    CONFIG.C_Has_OVERFLOW {false} \
    CONFIG.C_Has_INVALID_OP {false} \
    CONFIG.C_Has_DIVIDE_BY_ZERO {false} \
    CONFIG.C_Has_ACCUM_OVERFLOW {false} \
    CONFIG.C_Has_ACCUM_INPUT_OVERFLOW {false} \
    CONFIG.Has_A_TLAST {false} \
    CONFIG.Has_A_TUSER {false} \
    CONFIG.A_TUSER_Width {1} \
    CONFIG.Has_B_TLAST {false} \
    CONFIG.Has_B_TUSER {false} \
    CONFIG.B_TUSER_Width {1} \
    CONFIG.Has_C_TLAST {false} \
    CONFIG.Has_C_TUSER {false} \
    CONFIG.C_TUSER_Width {1} \
    CONFIG.Has_OPERATION_TLAST {false} \
    CONFIG.Has_OPERATION_TUSER {false} \
    CONFIG.OPERATION_TUSER_Width {1} \
    CONFIG.RESULT_TLAST_Behv {Null} \
] [get_ips fp16toFp32]
generate_target all [get_files fp16toFp32.xci]
incr fpip_count

# ---------------------------------------------------------------- fp16toFp32s
puts "EDGELLM_FPIP create fp16toFp32s xilinx.com:ip:floating_point:7.1 configs=42"
create_ip -name floating_point -vendor xilinx.com -library ip -version 7.1 \
    -module_name fp16toFp32s
set_property -dict [list \
    CONFIG.Operation_Type {Float_to_float} \
    CONFIG.Add_Sub_Value {Both} \
    CONFIG.C_Compare_Operation {Programmable} \
    CONFIG.A_Precision_Type {Half} \
    CONFIG.C_A_Exponent_Width {5} \
    CONFIG.C_A_Fraction_Width {11} \
    CONFIG.Result_Precision_Type {Single} \
    CONFIG.C_Result_Exponent_Width {8} \
    CONFIG.C_Result_Fraction_Width {24} \
    CONFIG.C_Accum_Msb {32} \
    CONFIG.C_Accum_Lsb {-24} \
    CONFIG.C_Accum_Input_Msb {15} \
    CONFIG.C_Optimization {Speed_Optimized} \
    CONFIG.C_Mult_Usage {No_Usage} \
    CONFIG.C_BRAM_Usage {No_Usage} \
    CONFIG.Flow_Control {Blocking} \
    CONFIG.Axi_Optimize_Goal {Resources} \
    CONFIG.Has_RESULT_TREADY {true} \
    CONFIG.Maximum_Latency {true} \
    CONFIG.C_Latency {3} \
    CONFIG.C_Rate {1} \
    CONFIG.Has_ACLKEN {false} \
    CONFIG.Has_ARESETn {false} \
    CONFIG.C_Has_UNDERFLOW {false} \
    CONFIG.C_Has_OVERFLOW {false} \
    CONFIG.C_Has_INVALID_OP {false} \
    CONFIG.C_Has_DIVIDE_BY_ZERO {false} \
    CONFIG.C_Has_ACCUM_OVERFLOW {false} \
    CONFIG.C_Has_ACCUM_INPUT_OVERFLOW {false} \
    CONFIG.Has_A_TLAST {false} \
    CONFIG.Has_A_TUSER {false} \
    CONFIG.A_TUSER_Width {1} \
    CONFIG.Has_B_TLAST {false} \
    CONFIG.Has_B_TUSER {false} \
    CONFIG.B_TUSER_Width {1} \
    CONFIG.Has_C_TLAST {false} \
    CONFIG.Has_C_TUSER {false} \
    CONFIG.C_TUSER_Width {1} \
    CONFIG.Has_OPERATION_TLAST {false} \
    CONFIG.Has_OPERATION_TUSER {false} \
    CONFIG.OPERATION_TUSER_Width {1} \
    CONFIG.RESULT_TLAST_Behv {Null} \
] [get_ips fp16toFp32s]
generate_target all [get_files fp16toFp32s.xci]
incr fpip_count

# ---------------------------------------------------------------- fp16toint9d4
puts "EDGELLM_FPIP create fp16toint9d4 xilinx.com:ip:floating_point:7.1 configs=42"
create_ip -name floating_point -vendor xilinx.com -library ip -version 7.1 \
    -module_name fp16toint9d4
set_property -dict [list \
    CONFIG.Operation_Type {Float_to_fixed} \
    CONFIG.Add_Sub_Value {Both} \
    CONFIG.C_Compare_Operation {Programmable} \
    CONFIG.A_Precision_Type {Half} \
    CONFIG.C_A_Exponent_Width {5} \
    CONFIG.C_A_Fraction_Width {11} \
    CONFIG.Result_Precision_Type {Custom} \
    CONFIG.C_Result_Exponent_Width {9} \
    CONFIG.C_Result_Fraction_Width {0} \
    CONFIG.C_Accum_Msb {32} \
    CONFIG.C_Accum_Lsb {-24} \
    CONFIG.C_Accum_Input_Msb {15} \
    CONFIG.C_Optimization {Speed_Optimized} \
    CONFIG.C_Mult_Usage {No_Usage} \
    CONFIG.C_BRAM_Usage {No_Usage} \
    CONFIG.Flow_Control {NonBlocking} \
    CONFIG.Axi_Optimize_Goal {Resources} \
    CONFIG.Has_RESULT_TREADY {false} \
    CONFIG.Maximum_Latency {false} \
    CONFIG.C_Latency {4} \
    CONFIG.C_Rate {1} \
    CONFIG.Has_ACLKEN {false} \
    CONFIG.Has_ARESETn {false} \
    CONFIG.C_Has_UNDERFLOW {false} \
    CONFIG.C_Has_OVERFLOW {false} \
    CONFIG.C_Has_INVALID_OP {false} \
    CONFIG.C_Has_DIVIDE_BY_ZERO {false} \
    CONFIG.C_Has_ACCUM_OVERFLOW {false} \
    CONFIG.C_Has_ACCUM_INPUT_OVERFLOW {false} \
    CONFIG.Has_A_TLAST {false} \
    CONFIG.Has_A_TUSER {false} \
    CONFIG.A_TUSER_Width {1} \
    CONFIG.Has_B_TLAST {false} \
    CONFIG.Has_B_TUSER {false} \
    CONFIG.B_TUSER_Width {1} \
    CONFIG.Has_C_TLAST {false} \
    CONFIG.Has_C_TUSER {false} \
    CONFIG.C_TUSER_Width {1} \
    CONFIG.Has_OPERATION_TLAST {false} \
    CONFIG.Has_OPERATION_TUSER {false} \
    CONFIG.OPERATION_TUSER_Width {1} \
    CONFIG.RESULT_TLAST_Behv {Null} \
] [get_ips fp16toint9d4]
generate_target all [get_files fp16toint9d4.xci]
incr fpip_count

# ---------------------------------------------------------------- fp32acc22
puts "EDGELLM_FPIP create fp32acc22 xilinx.com:ip:floating_point:7.1 configs=42"
create_ip -name floating_point -vendor xilinx.com -library ip -version 7.1 \
    -module_name fp32acc22
set_property -dict [list \
    CONFIG.Operation_Type {Accumulator} \
    CONFIG.Add_Sub_Value {Add} \
    CONFIG.C_Compare_Operation {Programmable} \
    CONFIG.A_Precision_Type {Single} \
    CONFIG.C_A_Exponent_Width {8} \
    CONFIG.C_A_Fraction_Width {24} \
    CONFIG.Result_Precision_Type {Single} \
    CONFIG.C_Result_Exponent_Width {8} \
    CONFIG.C_Result_Fraction_Width {24} \
    CONFIG.C_Accum_Msb {32} \
    CONFIG.C_Accum_Lsb {-31} \
    CONFIG.C_Accum_Input_Msb {32} \
    CONFIG.C_Optimization {Speed_Optimized} \
    CONFIG.C_Mult_Usage {Medium_Usage} \
    CONFIG.C_BRAM_Usage {No_Usage} \
    CONFIG.Flow_Control {NonBlocking} \
    CONFIG.Axi_Optimize_Goal {Resources} \
    CONFIG.Has_RESULT_TREADY {false} \
    CONFIG.Maximum_Latency {true} \
    CONFIG.C_Latency {22} \
    CONFIG.C_Rate {1} \
    CONFIG.Has_ACLKEN {false} \
    CONFIG.Has_ARESETn {true} \
    CONFIG.C_Has_UNDERFLOW {false} \
    CONFIG.C_Has_OVERFLOW {false} \
    CONFIG.C_Has_INVALID_OP {false} \
    CONFIG.C_Has_DIVIDE_BY_ZERO {false} \
    CONFIG.C_Has_ACCUM_OVERFLOW {false} \
    CONFIG.C_Has_ACCUM_INPUT_OVERFLOW {false} \
    CONFIG.Has_A_TLAST {true} \
    CONFIG.Has_A_TUSER {false} \
    CONFIG.A_TUSER_Width {1} \
    CONFIG.Has_B_TLAST {false} \
    CONFIG.Has_B_TUSER {false} \
    CONFIG.B_TUSER_Width {1} \
    CONFIG.Has_C_TLAST {false} \
    CONFIG.Has_C_TUSER {false} \
    CONFIG.C_TUSER_Width {1} \
    CONFIG.Has_OPERATION_TLAST {false} \
    CONFIG.Has_OPERATION_TUSER {false} \
    CONFIG.OPERATION_TUSER_Width {1} \
    CONFIG.RESULT_TLAST_Behv {Pass_A_TLAST} \
] [get_ips fp32acc22]
generate_target all [get_files fp32acc22.xci]
incr fpip_count

# ---------------------------------------------------------------- fp32add11
puts "EDGELLM_FPIP create fp32add11 xilinx.com:ip:floating_point:7.1 configs=42"
create_ip -name floating_point -vendor xilinx.com -library ip -version 7.1 \
    -module_name fp32add11
set_property -dict [list \
    CONFIG.Operation_Type {Add_Subtract} \
    CONFIG.Add_Sub_Value {Add} \
    CONFIG.C_Compare_Operation {Programmable} \
    CONFIG.A_Precision_Type {Single} \
    CONFIG.C_A_Exponent_Width {8} \
    CONFIG.C_A_Fraction_Width {24} \
    CONFIG.Result_Precision_Type {Single} \
    CONFIG.C_Result_Exponent_Width {8} \
    CONFIG.C_Result_Fraction_Width {24} \
    CONFIG.C_Accum_Msb {32} \
    CONFIG.C_Accum_Lsb {-31} \
    CONFIG.C_Accum_Input_Msb {32} \
    CONFIG.C_Optimization {Speed_Optimized} \
    CONFIG.C_Mult_Usage {Medium_Usage} \
    CONFIG.C_BRAM_Usage {No_Usage} \
    CONFIG.Flow_Control {NonBlocking} \
    CONFIG.Axi_Optimize_Goal {Resources} \
    CONFIG.Has_RESULT_TREADY {false} \
    CONFIG.Maximum_Latency {true} \
    CONFIG.C_Latency {11} \
    CONFIG.C_Rate {1} \
    CONFIG.Has_ACLKEN {false} \
    CONFIG.Has_ARESETn {false} \
    CONFIG.C_Has_UNDERFLOW {false} \
    CONFIG.C_Has_OVERFLOW {false} \
    CONFIG.C_Has_INVALID_OP {false} \
    CONFIG.C_Has_DIVIDE_BY_ZERO {false} \
    CONFIG.C_Has_ACCUM_OVERFLOW {false} \
    CONFIG.C_Has_ACCUM_INPUT_OVERFLOW {false} \
    CONFIG.Has_A_TLAST {false} \
    CONFIG.Has_A_TUSER {false} \
    CONFIG.A_TUSER_Width {1} \
    CONFIG.Has_B_TLAST {false} \
    CONFIG.Has_B_TUSER {false} \
    CONFIG.B_TUSER_Width {1} \
    CONFIG.Has_C_TLAST {false} \
    CONFIG.Has_C_TUSER {false} \
    CONFIG.C_TUSER_Width {1} \
    CONFIG.Has_OPERATION_TLAST {false} \
    CONFIG.Has_OPERATION_TUSER {false} \
    CONFIG.OPERATION_TUSER_Width {1} \
    CONFIG.RESULT_TLAST_Behv {Null} \
] [get_ips fp32add11]
generate_target all [get_files fp32add11.xci]
incr fpip_count

# ---------------------------------------------------------------- fp32div28
puts "EDGELLM_FPIP create fp32div28 xilinx.com:ip:floating_point:7.1 configs=42"
create_ip -name floating_point -vendor xilinx.com -library ip -version 7.1 \
    -module_name fp32div28
set_property -dict [list \
    CONFIG.Operation_Type {Divide} \
    CONFIG.Add_Sub_Value {Both} \
    CONFIG.C_Compare_Operation {Programmable} \
    CONFIG.A_Precision_Type {Single} \
    CONFIG.C_A_Exponent_Width {8} \
    CONFIG.C_A_Fraction_Width {24} \
    CONFIG.Result_Precision_Type {Single} \
    CONFIG.C_Result_Exponent_Width {8} \
    CONFIG.C_Result_Fraction_Width {24} \
    CONFIG.C_Accum_Msb {32} \
    CONFIG.C_Accum_Lsb {-31} \
    CONFIG.C_Accum_Input_Msb {32} \
    CONFIG.C_Optimization {Speed_Optimized} \
    CONFIG.C_Mult_Usage {No_Usage} \
    CONFIG.C_BRAM_Usage {No_Usage} \
    CONFIG.Flow_Control {NonBlocking} \
    CONFIG.Axi_Optimize_Goal {Resources} \
    CONFIG.Has_RESULT_TREADY {false} \
    CONFIG.Maximum_Latency {true} \
    CONFIG.C_Latency {28} \
    CONFIG.C_Rate {1} \
    CONFIG.Has_ACLKEN {false} \
    CONFIG.Has_ARESETn {false} \
    CONFIG.C_Has_UNDERFLOW {false} \
    CONFIG.C_Has_OVERFLOW {false} \
    CONFIG.C_Has_INVALID_OP {false} \
    CONFIG.C_Has_DIVIDE_BY_ZERO {false} \
    CONFIG.C_Has_ACCUM_OVERFLOW {false} \
    CONFIG.C_Has_ACCUM_INPUT_OVERFLOW {false} \
    CONFIG.Has_A_TLAST {false} \
    CONFIG.Has_A_TUSER {false} \
    CONFIG.A_TUSER_Width {1} \
    CONFIG.Has_B_TLAST {false} \
    CONFIG.Has_B_TUSER {false} \
    CONFIG.B_TUSER_Width {1} \
    CONFIG.Has_C_TLAST {false} \
    CONFIG.Has_C_TUSER {false} \
    CONFIG.C_TUSER_Width {1} \
    CONFIG.Has_OPERATION_TLAST {false} \
    CONFIG.Has_OPERATION_TUSER {false} \
    CONFIG.OPERATION_TUSER_Width {1} \
    CONFIG.RESULT_TLAST_Behv {Null} \
] [get_ips fp32div28]
generate_target all [get_files fp32div28.xci]
incr fpip_count

# ---------------------------------------------------------------- fp32exp20
puts "EDGELLM_FPIP create fp32exp20 xilinx.com:ip:floating_point:7.1 configs=42"
create_ip -name floating_point -vendor xilinx.com -library ip -version 7.1 \
    -module_name fp32exp20
set_property -dict [list \
    CONFIG.Operation_Type {Exponential} \
    CONFIG.Add_Sub_Value {Both} \
    CONFIG.C_Compare_Operation {Programmable} \
    CONFIG.A_Precision_Type {Single} \
    CONFIG.C_A_Exponent_Width {8} \
    CONFIG.C_A_Fraction_Width {24} \
    CONFIG.Result_Precision_Type {Single} \
    CONFIG.C_Result_Exponent_Width {8} \
    CONFIG.C_Result_Fraction_Width {24} \
    CONFIG.C_Accum_Msb {32} \
    CONFIG.C_Accum_Lsb {-31} \
    CONFIG.C_Accum_Input_Msb {32} \
    CONFIG.C_Optimization {Speed_Optimized} \
    CONFIG.C_Mult_Usage {Medium_Usage} \
    CONFIG.C_BRAM_Usage {No_Usage} \
    CONFIG.Flow_Control {NonBlocking} \
    CONFIG.Axi_Optimize_Goal {Resources} \
    CONFIG.Has_RESULT_TREADY {false} \
    CONFIG.Maximum_Latency {true} \
    CONFIG.C_Latency {20} \
    CONFIG.C_Rate {1} \
    CONFIG.Has_ACLKEN {false} \
    CONFIG.Has_ARESETn {false} \
    CONFIG.C_Has_UNDERFLOW {false} \
    CONFIG.C_Has_OVERFLOW {false} \
    CONFIG.C_Has_INVALID_OP {false} \
    CONFIG.C_Has_DIVIDE_BY_ZERO {false} \
    CONFIG.C_Has_ACCUM_OVERFLOW {false} \
    CONFIG.C_Has_ACCUM_INPUT_OVERFLOW {false} \
    CONFIG.Has_A_TLAST {false} \
    CONFIG.Has_A_TUSER {false} \
    CONFIG.A_TUSER_Width {1} \
    CONFIG.Has_B_TLAST {false} \
    CONFIG.Has_B_TUSER {false} \
    CONFIG.B_TUSER_Width {1} \
    CONFIG.Has_C_TLAST {false} \
    CONFIG.Has_C_TUSER {false} \
    CONFIG.C_TUSER_Width {1} \
    CONFIG.Has_OPERATION_TLAST {false} \
    CONFIG.Has_OPERATION_TUSER {false} \
    CONFIG.OPERATION_TUSER_Width {1} \
    CONFIG.RESULT_TLAST_Behv {Null} \
] [get_ips fp32exp20]
generate_target all [get_files fp32exp20.xci]
incr fpip_count

# ---------------------------------------------------------------- fp32int16d4
puts "EDGELLM_FPIP create fp32int16d4 xilinx.com:ip:floating_point:7.1 configs=42"
create_ip -name floating_point -vendor xilinx.com -library ip -version 7.1 \
    -module_name fp32int16d4
set_property -dict [list \
    CONFIG.Operation_Type {Fixed_to_float} \
    CONFIG.Add_Sub_Value {Both} \
    CONFIG.C_Compare_Operation {Programmable} \
    CONFIG.A_Precision_Type {Custom} \
    CONFIG.C_A_Exponent_Width {16} \
    CONFIG.C_A_Fraction_Width {0} \
    CONFIG.Result_Precision_Type {Single} \
    CONFIG.C_Result_Exponent_Width {8} \
    CONFIG.C_Result_Fraction_Width {24} \
    CONFIG.C_Accum_Msb {32} \
    CONFIG.C_Accum_Lsb {-31} \
    CONFIG.C_Accum_Input_Msb {32} \
    CONFIG.C_Optimization {Speed_Optimized} \
    CONFIG.C_Mult_Usage {No_Usage} \
    CONFIG.C_BRAM_Usage {No_Usage} \
    CONFIG.Flow_Control {NonBlocking} \
    CONFIG.Axi_Optimize_Goal {Resources} \
    CONFIG.Has_RESULT_TREADY {false} \
    CONFIG.Maximum_Latency {false} \
    CONFIG.C_Latency {4} \
    CONFIG.C_Rate {1} \
    CONFIG.Has_ACLKEN {false} \
    CONFIG.Has_ARESETn {false} \
    CONFIG.C_Has_UNDERFLOW {false} \
    CONFIG.C_Has_OVERFLOW {false} \
    CONFIG.C_Has_INVALID_OP {false} \
    CONFIG.C_Has_DIVIDE_BY_ZERO {false} \
    CONFIG.C_Has_ACCUM_OVERFLOW {false} \
    CONFIG.C_Has_ACCUM_INPUT_OVERFLOW {false} \
    CONFIG.Has_A_TLAST {false} \
    CONFIG.Has_A_TUSER {false} \
    CONFIG.A_TUSER_Width {1} \
    CONFIG.Has_B_TLAST {false} \
    CONFIG.Has_B_TUSER {false} \
    CONFIG.B_TUSER_Width {1} \
    CONFIG.Has_C_TLAST {false} \
    CONFIG.Has_C_TUSER {false} \
    CONFIG.C_TUSER_Width {1} \
    CONFIG.Has_OPERATION_TLAST {false} \
    CONFIG.Has_OPERATION_TUSER {false} \
    CONFIG.OPERATION_TUSER_Width {1} \
    CONFIG.RESULT_TLAST_Behv {Null} \
] [get_ips fp32int16d4]
generate_target all [get_files fp32int16d4.xci]
incr fpip_count

# ---------------------------------------------------------------- fp32int16d6
puts "EDGELLM_FPIP create fp32int16d6 xilinx.com:ip:floating_point:7.1 configs=42"
create_ip -name floating_point -vendor xilinx.com -library ip -version 7.1 \
    -module_name fp32int16d6
set_property -dict [list \
    CONFIG.Operation_Type {Fixed_to_float} \
    CONFIG.Add_Sub_Value {Both} \
    CONFIG.C_Compare_Operation {Programmable} \
    CONFIG.A_Precision_Type {Custom} \
    CONFIG.C_A_Exponent_Width {16} \
    CONFIG.C_A_Fraction_Width {0} \
    CONFIG.Result_Precision_Type {Single} \
    CONFIG.C_Result_Exponent_Width {8} \
    CONFIG.C_Result_Fraction_Width {24} \
    CONFIG.C_Accum_Msb {32} \
    CONFIG.C_Accum_Lsb {-31} \
    CONFIG.C_Accum_Input_Msb {32} \
    CONFIG.C_Optimization {Speed_Optimized} \
    CONFIG.C_Mult_Usage {No_Usage} \
    CONFIG.C_BRAM_Usage {No_Usage} \
    CONFIG.Flow_Control {Blocking} \
    CONFIG.Axi_Optimize_Goal {Resources} \
    CONFIG.Has_RESULT_TREADY {true} \
    CONFIG.Maximum_Latency {false} \
    CONFIG.C_Latency {6} \
    CONFIG.C_Rate {1} \
    CONFIG.Has_ACLKEN {false} \
    CONFIG.Has_ARESETn {false} \
    CONFIG.C_Has_UNDERFLOW {false} \
    CONFIG.C_Has_OVERFLOW {false} \
    CONFIG.C_Has_INVALID_OP {false} \
    CONFIG.C_Has_DIVIDE_BY_ZERO {false} \
    CONFIG.C_Has_ACCUM_OVERFLOW {false} \
    CONFIG.C_Has_ACCUM_INPUT_OVERFLOW {false} \
    CONFIG.Has_A_TLAST {false} \
    CONFIG.Has_A_TUSER {false} \
    CONFIG.A_TUSER_Width {1} \
    CONFIG.Has_B_TLAST {false} \
    CONFIG.Has_B_TUSER {false} \
    CONFIG.B_TUSER_Width {1} \
    CONFIG.Has_C_TLAST {false} \
    CONFIG.Has_C_TUSER {false} \
    CONFIG.C_TUSER_Width {1} \
    CONFIG.Has_OPERATION_TLAST {false} \
    CONFIG.Has_OPERATION_TUSER {false} \
    CONFIG.OPERATION_TUSER_Width {1} \
    CONFIG.RESULT_TLAST_Behv {Null} \
] [get_ips fp32int16d6]
generate_target all [get_files fp32int16d6.xci]
incr fpip_count

# ---------------------------------------------------------------- fp32lt0
puts "EDGELLM_FPIP create fp32lt0 xilinx.com:ip:floating_point:7.1 configs=42"
create_ip -name floating_point -vendor xilinx.com -library ip -version 7.1 \
    -module_name fp32lt0
set_property -dict [list \
    CONFIG.Operation_Type {Compare} \
    CONFIG.Add_Sub_Value {Both} \
    CONFIG.C_Compare_Operation {Less_Than} \
    CONFIG.A_Precision_Type {Single} \
    CONFIG.C_A_Exponent_Width {8} \
    CONFIG.C_A_Fraction_Width {24} \
    CONFIG.Result_Precision_Type {Custom} \
    CONFIG.C_Result_Exponent_Width {1} \
    CONFIG.C_Result_Fraction_Width {0} \
    CONFIG.C_Accum_Msb {32} \
    CONFIG.C_Accum_Lsb {-31} \
    CONFIG.C_Accum_Input_Msb {32} \
    CONFIG.C_Optimization {Speed_Optimized} \
    CONFIG.C_Mult_Usage {No_Usage} \
    CONFIG.C_BRAM_Usage {No_Usage} \
    CONFIG.Flow_Control {NonBlocking} \
    CONFIG.Axi_Optimize_Goal {Resources} \
    CONFIG.Has_RESULT_TREADY {false} \
    CONFIG.Maximum_Latency {false} \
    CONFIG.C_Latency {0} \
    CONFIG.C_Rate {1} \
    CONFIG.Has_ACLKEN {false} \
    CONFIG.Has_ARESETn {false} \
    CONFIG.C_Has_UNDERFLOW {false} \
    CONFIG.C_Has_OVERFLOW {false} \
    CONFIG.C_Has_INVALID_OP {false} \
    CONFIG.C_Has_DIVIDE_BY_ZERO {false} \
    CONFIG.C_Has_ACCUM_OVERFLOW {false} \
    CONFIG.C_Has_ACCUM_INPUT_OVERFLOW {false} \
    CONFIG.Has_A_TLAST {false} \
    CONFIG.Has_A_TUSER {false} \
    CONFIG.A_TUSER_Width {1} \
    CONFIG.Has_B_TLAST {false} \
    CONFIG.Has_B_TUSER {false} \
    CONFIG.B_TUSER_Width {1} \
    CONFIG.Has_C_TLAST {false} \
    CONFIG.Has_C_TUSER {false} \
    CONFIG.C_TUSER_Width {1} \
    CONFIG.Has_OPERATION_TLAST {false} \
    CONFIG.Has_OPERATION_TUSER {false} \
    CONFIG.OPERATION_TUSER_Width {1} \
    CONFIG.RESULT_TLAST_Behv {Null} \
] [get_ips fp32lt0]
generate_target all [get_files fp32lt0.xci]
incr fpip_count

# ---------------------------------------------------------------- fp32mul8
puts "EDGELLM_FPIP create fp32mul8 xilinx.com:ip:floating_point:7.1 configs=42"
create_ip -name floating_point -vendor xilinx.com -library ip -version 7.1 \
    -module_name fp32mul8
set_property -dict [list \
    CONFIG.Operation_Type {Multiply} \
    CONFIG.Add_Sub_Value {Both} \
    CONFIG.C_Compare_Operation {Programmable} \
    CONFIG.A_Precision_Type {Single} \
    CONFIG.C_A_Exponent_Width {8} \
    CONFIG.C_A_Fraction_Width {24} \
    CONFIG.Result_Precision_Type {Single} \
    CONFIG.C_Result_Exponent_Width {8} \
    CONFIG.C_Result_Fraction_Width {24} \
    CONFIG.C_Accum_Msb {32} \
    CONFIG.C_Accum_Lsb {-31} \
    CONFIG.C_Accum_Input_Msb {32} \
    CONFIG.C_Optimization {Speed_Optimized} \
    CONFIG.C_Mult_Usage {Full_Usage} \
    CONFIG.C_BRAM_Usage {No_Usage} \
    CONFIG.Flow_Control {NonBlocking} \
    CONFIG.Axi_Optimize_Goal {Resources} \
    CONFIG.Has_RESULT_TREADY {false} \
    CONFIG.Maximum_Latency {true} \
    CONFIG.C_Latency {8} \
    CONFIG.C_Rate {1} \
    CONFIG.Has_ACLKEN {false} \
    CONFIG.Has_ARESETn {false} \
    CONFIG.C_Has_UNDERFLOW {false} \
    CONFIG.C_Has_OVERFLOW {false} \
    CONFIG.C_Has_INVALID_OP {false} \
    CONFIG.C_Has_DIVIDE_BY_ZERO {false} \
    CONFIG.C_Has_ACCUM_OVERFLOW {false} \
    CONFIG.C_Has_ACCUM_INPUT_OVERFLOW {false} \
    CONFIG.Has_A_TLAST {false} \
    CONFIG.Has_A_TUSER {false} \
    CONFIG.A_TUSER_Width {1} \
    CONFIG.Has_B_TLAST {false} \
    CONFIG.Has_B_TUSER {false} \
    CONFIG.B_TUSER_Width {1} \
    CONFIG.Has_C_TLAST {false} \
    CONFIG.Has_C_TUSER {false} \
    CONFIG.C_TUSER_Width {1} \
    CONFIG.Has_OPERATION_TLAST {false} \
    CONFIG.Has_OPERATION_TUSER {false} \
    CONFIG.OPERATION_TUSER_Width {1} \
    CONFIG.RESULT_TLAST_Behv {Null} \
] [get_ips fp32mul8]
generate_target all [get_files fp32mul8.xci]
incr fpip_count

# ---------------------------------------------------------------- fp32mul8s
puts "EDGELLM_FPIP create fp32mul8s xilinx.com:ip:floating_point:7.1 configs=42"
create_ip -name floating_point -vendor xilinx.com -library ip -version 7.1 \
    -module_name fp32mul8s
set_property -dict [list \
    CONFIG.Operation_Type {Multiply} \
    CONFIG.Add_Sub_Value {Both} \
    CONFIG.C_Compare_Operation {Programmable} \
    CONFIG.A_Precision_Type {Single} \
    CONFIG.C_A_Exponent_Width {8} \
    CONFIG.C_A_Fraction_Width {24} \
    CONFIG.Result_Precision_Type {Single} \
    CONFIG.C_Result_Exponent_Width {8} \
    CONFIG.C_Result_Fraction_Width {24} \
    CONFIG.C_Accum_Msb {32} \
    CONFIG.C_Accum_Lsb {-31} \
    CONFIG.C_Accum_Input_Msb {32} \
    CONFIG.C_Optimization {Speed_Optimized} \
    CONFIG.C_Mult_Usage {Full_Usage} \
    CONFIG.C_BRAM_Usage {No_Usage} \
    CONFIG.Flow_Control {Blocking} \
    CONFIG.Axi_Optimize_Goal {Resources} \
    CONFIG.Has_RESULT_TREADY {true} \
    CONFIG.Maximum_Latency {false} \
    CONFIG.C_Latency {8} \
    CONFIG.C_Rate {1} \
    CONFIG.Has_ACLKEN {false} \
    CONFIG.Has_ARESETn {false} \
    CONFIG.C_Has_UNDERFLOW {false} \
    CONFIG.C_Has_OVERFLOW {false} \
    CONFIG.C_Has_INVALID_OP {false} \
    CONFIG.C_Has_DIVIDE_BY_ZERO {false} \
    CONFIG.C_Has_ACCUM_OVERFLOW {false} \
    CONFIG.C_Has_ACCUM_INPUT_OVERFLOW {false} \
    CONFIG.Has_A_TLAST {false} \
    CONFIG.Has_A_TUSER {false} \
    CONFIG.A_TUSER_Width {1} \
    CONFIG.Has_B_TLAST {false} \
    CONFIG.Has_B_TUSER {false} \
    CONFIG.B_TUSER_Width {1} \
    CONFIG.Has_C_TLAST {false} \
    CONFIG.Has_C_TUSER {false} \
    CONFIG.C_TUSER_Width {1} \
    CONFIG.Has_OPERATION_TLAST {false} \
    CONFIG.Has_OPERATION_TUSER {false} \
    CONFIG.OPERATION_TUSER_Width {1} \
    CONFIG.RESULT_TLAST_Behv {Null} \
] [get_ips fp32mul8s]
generate_target all [get_files fp32mul8s.xci]
incr fpip_count

# ---------------------------------------------------------------- fp32rsqrt32
puts "EDGELLM_FPIP create fp32rsqrt32 xilinx.com:ip:floating_point:7.1 configs=42"
create_ip -name floating_point -vendor xilinx.com -library ip -version 7.1 \
    -module_name fp32rsqrt32
set_property -dict [list \
    CONFIG.Operation_Type {Rec_Square_Root} \
    CONFIG.Add_Sub_Value {Both} \
    CONFIG.C_Compare_Operation {Programmable} \
    CONFIG.A_Precision_Type {Single} \
    CONFIG.C_A_Exponent_Width {8} \
    CONFIG.C_A_Fraction_Width {24} \
    CONFIG.Result_Precision_Type {Single} \
    CONFIG.C_Result_Exponent_Width {8} \
    CONFIG.C_Result_Fraction_Width {24} \
    CONFIG.C_Accum_Msb {32} \
    CONFIG.C_Accum_Lsb {-24} \
    CONFIG.C_Accum_Input_Msb {15} \
    CONFIG.C_Optimization {Speed_Optimized} \
    CONFIG.C_Mult_Usage {Full_Usage} \
    CONFIG.C_BRAM_Usage {No_Usage} \
    CONFIG.Flow_Control {NonBlocking} \
    CONFIG.Axi_Optimize_Goal {Resources} \
    CONFIG.Has_RESULT_TREADY {false} \
    CONFIG.Maximum_Latency {true} \
    CONFIG.C_Latency {32} \
    CONFIG.C_Rate {1} \
    CONFIG.Has_ACLKEN {false} \
    CONFIG.Has_ARESETn {false} \
    CONFIG.C_Has_UNDERFLOW {false} \
    CONFIG.C_Has_OVERFLOW {false} \
    CONFIG.C_Has_INVALID_OP {false} \
    CONFIG.C_Has_DIVIDE_BY_ZERO {false} \
    CONFIG.C_Has_ACCUM_OVERFLOW {false} \
    CONFIG.C_Has_ACCUM_INPUT_OVERFLOW {false} \
    CONFIG.Has_A_TLAST {false} \
    CONFIG.Has_A_TUSER {false} \
    CONFIG.A_TUSER_Width {1} \
    CONFIG.Has_B_TLAST {false} \
    CONFIG.Has_B_TUSER {false} \
    CONFIG.B_TUSER_Width {1} \
    CONFIG.Has_C_TLAST {false} \
    CONFIG.Has_C_TUSER {false} \
    CONFIG.C_TUSER_Width {1} \
    CONFIG.Has_OPERATION_TLAST {false} \
    CONFIG.Has_OPERATION_TUSER {false} \
    CONFIG.OPERATION_TUSER_Width {1} \
    CONFIG.RESULT_TLAST_Behv {Null} \
] [get_ips fp32rsqrt32]
generate_target all [get_files fp32rsqrt32.xci]
incr fpip_count

# ---------------------------------------------------------------- fp32sub11
puts "EDGELLM_FPIP create fp32sub11 xilinx.com:ip:floating_point:7.1 configs=42"
create_ip -name floating_point -vendor xilinx.com -library ip -version 7.1 \
    -module_name fp32sub11
set_property -dict [list \
    CONFIG.Operation_Type {Add_Subtract} \
    CONFIG.Add_Sub_Value {Subtract} \
    CONFIG.C_Compare_Operation {Programmable} \
    CONFIG.A_Precision_Type {Single} \
    CONFIG.C_A_Exponent_Width {8} \
    CONFIG.C_A_Fraction_Width {24} \
    CONFIG.Result_Precision_Type {Single} \
    CONFIG.C_Result_Exponent_Width {8} \
    CONFIG.C_Result_Fraction_Width {24} \
    CONFIG.C_Accum_Msb {32} \
    CONFIG.C_Accum_Lsb {-31} \
    CONFIG.C_Accum_Input_Msb {32} \
    CONFIG.C_Optimization {Speed_Optimized} \
    CONFIG.C_Mult_Usage {Full_Usage} \
    CONFIG.C_BRAM_Usage {No_Usage} \
    CONFIG.Flow_Control {NonBlocking} \
    CONFIG.Axi_Optimize_Goal {Resources} \
    CONFIG.Has_RESULT_TREADY {false} \
    CONFIG.Maximum_Latency {true} \
    CONFIG.C_Latency {11} \
    CONFIG.C_Rate {1} \
    CONFIG.Has_ACLKEN {false} \
    CONFIG.Has_ARESETn {false} \
    CONFIG.C_Has_UNDERFLOW {false} \
    CONFIG.C_Has_OVERFLOW {false} \
    CONFIG.C_Has_INVALID_OP {false} \
    CONFIG.C_Has_DIVIDE_BY_ZERO {false} \
    CONFIG.C_Has_ACCUM_OVERFLOW {false} \
    CONFIG.C_Has_ACCUM_INPUT_OVERFLOW {false} \
    CONFIG.Has_A_TLAST {false} \
    CONFIG.Has_A_TUSER {false} \
    CONFIG.A_TUSER_Width {1} \
    CONFIG.Has_B_TLAST {false} \
    CONFIG.Has_B_TUSER {false} \
    CONFIG.B_TUSER_Width {1} \
    CONFIG.Has_C_TLAST {false} \
    CONFIG.Has_C_TUSER {false} \
    CONFIG.C_TUSER_Width {1} \
    CONFIG.Has_OPERATION_TLAST {false} \
    CONFIG.Has_OPERATION_TUSER {false} \
    CONFIG.OPERATION_TUSER_Width {1} \
    CONFIG.RESULT_TLAST_Behv {Null} \
] [get_ips fp32sub11]
generate_target all [get_files fp32sub11.xci]
incr fpip_count

# ---------------------------------------------------------------- fp32toFp16
puts "EDGELLM_FPIP create fp32toFp16 xilinx.com:ip:floating_point:7.1 configs=42"
create_ip -name floating_point -vendor xilinx.com -library ip -version 7.1 \
    -module_name fp32toFp16
set_property -dict [list \
    CONFIG.Operation_Type {Float_to_float} \
    CONFIG.Add_Sub_Value {Both} \
    CONFIG.C_Compare_Operation {Programmable} \
    CONFIG.A_Precision_Type {Single} \
    CONFIG.C_A_Exponent_Width {8} \
    CONFIG.C_A_Fraction_Width {24} \
    CONFIG.Result_Precision_Type {Half} \
    CONFIG.C_Result_Exponent_Width {5} \
    CONFIG.C_Result_Fraction_Width {11} \
    CONFIG.C_Accum_Msb {32} \
    CONFIG.C_Accum_Lsb {-31} \
    CONFIG.C_Accum_Input_Msb {32} \
    CONFIG.C_Optimization {Speed_Optimized} \
    CONFIG.C_Mult_Usage {No_Usage} \
    CONFIG.C_BRAM_Usage {No_Usage} \
    CONFIG.Flow_Control {NonBlocking} \
    CONFIG.Axi_Optimize_Goal {Resources} \
    CONFIG.Has_RESULT_TREADY {false} \
    CONFIG.Maximum_Latency {true} \
    CONFIG.C_Latency {3} \
    CONFIG.C_Rate {1} \
    CONFIG.Has_ACLKEN {false} \
    CONFIG.Has_ARESETn {false} \
    CONFIG.C_Has_UNDERFLOW {false} \
    CONFIG.C_Has_OVERFLOW {false} \
    CONFIG.C_Has_INVALID_OP {false} \
    CONFIG.C_Has_DIVIDE_BY_ZERO {false} \
    CONFIG.C_Has_ACCUM_OVERFLOW {false} \
    CONFIG.C_Has_ACCUM_INPUT_OVERFLOW {false} \
    CONFIG.Has_A_TLAST {false} \
    CONFIG.Has_A_TUSER {false} \
    CONFIG.A_TUSER_Width {1} \
    CONFIG.Has_B_TLAST {false} \
    CONFIG.Has_B_TUSER {false} \
    CONFIG.B_TUSER_Width {1} \
    CONFIG.Has_C_TLAST {false} \
    CONFIG.Has_C_TUSER {false} \
    CONFIG.C_TUSER_Width {1} \
    CONFIG.Has_OPERATION_TLAST {false} \
    CONFIG.Has_OPERATION_TUSER {false} \
    CONFIG.OPERATION_TUSER_Width {1} \
    CONFIG.RESULT_TLAST_Behv {Null} \
] [get_ips fp32toFp16]
generate_target all [get_files fp32toFp16.xci]
incr fpip_count

# ---------------------------------------------------------------- fp32toint32d6
puts "EDGELLM_FPIP create fp32toint32d6 xilinx.com:ip:floating_point:7.1 configs=42"
create_ip -name floating_point -vendor xilinx.com -library ip -version 7.1 \
    -module_name fp32toint32d6
set_property -dict [list \
    CONFIG.Operation_Type {Float_to_fixed} \
    CONFIG.Add_Sub_Value {Both} \
    CONFIG.C_Compare_Operation {Programmable} \
    CONFIG.A_Precision_Type {Single} \
    CONFIG.C_A_Exponent_Width {8} \
    CONFIG.C_A_Fraction_Width {24} \
    CONFIG.Result_Precision_Type {Int32} \
    CONFIG.C_Result_Exponent_Width {32} \
    CONFIG.C_Result_Fraction_Width {0} \
    CONFIG.C_Accum_Msb {32} \
    CONFIG.C_Accum_Lsb {-31} \
    CONFIG.C_Accum_Input_Msb {32} \
    CONFIG.C_Optimization {Speed_Optimized} \
    CONFIG.C_Mult_Usage {No_Usage} \
    CONFIG.C_BRAM_Usage {No_Usage} \
    CONFIG.Flow_Control {NonBlocking} \
    CONFIG.Axi_Optimize_Goal {Resources} \
    CONFIG.Has_RESULT_TREADY {false} \
    CONFIG.Maximum_Latency {false} \
    CONFIG.C_Latency {6} \
    CONFIG.C_Rate {1} \
    CONFIG.Has_ACLKEN {false} \
    CONFIG.Has_ARESETn {false} \
    CONFIG.C_Has_UNDERFLOW {false} \
    CONFIG.C_Has_OVERFLOW {false} \
    CONFIG.C_Has_INVALID_OP {false} \
    CONFIG.C_Has_DIVIDE_BY_ZERO {false} \
    CONFIG.C_Has_ACCUM_OVERFLOW {false} \
    CONFIG.C_Has_ACCUM_INPUT_OVERFLOW {false} \
    CONFIG.Has_A_TLAST {false} \
    CONFIG.Has_A_TUSER {false} \
    CONFIG.A_TUSER_Width {1} \
    CONFIG.Has_B_TLAST {false} \
    CONFIG.Has_B_TUSER {false} \
    CONFIG.B_TUSER_Width {1} \
    CONFIG.Has_C_TLAST {false} \
    CONFIG.Has_C_TUSER {false} \
    CONFIG.C_TUSER_Width {1} \
    CONFIG.Has_OPERATION_TLAST {false} \
    CONFIG.Has_OPERATION_TUSER {false} \
    CONFIG.OPERATION_TUSER_Width {1} \
    CONFIG.RESULT_TLAST_Behv {Null} \
] [get_ips fp32toint32d6]
generate_target all [get_files fp32toint32d6.xci]
incr fpip_count

update_compile_order -fileset sources_1
puts "EDGELLM_FPIP_DONE count=$fpip_count"
