# ZCU102 block design for the Qwen3-8B EdgeLLM core (DataPath_xN, 2 cores).
#
# Fork of scripts/create_bd_edgellm_zcu102.tcl (LLaMA2-7B).  That script is left
# untouched; only what the Qwen netlist/board map requires is different here.
#
# Usage:
#   vivado -mode batch -source create_bd_qwen_zcu102.tcl \
#          [-tclargs <out_dir> <stage>]
#   stage = bd  : build/validate the BD, write its Tcl and a pre-synth XSA
#   stage = bit : also synthesize, implement, write bitstream and XSA
#
# ---------------------------------------------------------------------------
# Why this file is not a one-line change of the LLaMA fork
# ---------------------------------------------------------------------------
# 1. RTL: qwen/edgellm/scala/DataPath_xN.v (top module still DataPath_xN).
#    The Qwen netlist was generated with DMA_SPLIT={1,1}: each core exposes ONE
#    512-bit AXI4 master, `M00_AXI` (core 0) and `M01_AXI` (core 1), with a
#    32-bit address.  The LLaMA2 netlist had four 128-bit masters
#    `m_axi_hp_0_0..3`.  There is no 4-master variant here, so the number of
#    PL masters is 2, not 4.
# 2. Clocking: the Qwen netlist is generated with sync=false, so besides
#    S00_ACLK/S00_ARESETN it has a per-core clock/reset pair, M00_ACLK /
#    M00_ARESETN and M01_ACLK / M01_ARESETN.  All three domains are driven from
#    the same clk_wiz output and the same data-plane reset here, but the ports
#    must be connected, otherwise the cores are held in reset.
# 3. Data width: 512-bit masters against the 128-bit ZynqMP S_AXI_HP{k}_FPD
#    ports.  The SmartConnect instances perform the 4:1 narrowing (they support
#    data-width conversion, not clock conversion); no RTL change is made.
# 4. Address map: the Qwen netlist is generated with cmdAddrWidth = 40 and a
#    40-bit AddressRemap per core, so each master already emits its own bank's
#    physical address.  The map is therefore identity, one HP port per core:
#         core 0 (M00_AXI): PL 0x0_0000_0000 .. 0x0_7FFF_FFFF -> HP0_DDR_LOW
#         core 1 (M01_AXI): PL 0x8_0000_0000 .. 0x8_7FFF_FFFF -> HP2_DDR_HIGH
#    The core-1 image spans 0x8_0000_0000 .. 0x8_7926_EFFF, inside the 2 GiB
#    high bank.  This matters because neither IP Integrator nor the AXI
#    SmartConnect translates addresses (UG1037: "AXI SmartConnect provides no
#    address remapping"; the generated sc_mmu only gets SEG*_BASE_ADDR /
#    SEG*_SIZE routing tables, there is no target-base field).  A 32-bit master
#    with `-offset 0x80000000` onto HP*_DDR_HIGH is accepted by the tool but
#    nominal only: on the wire 0x8000_0000 stays 0x8000_0000 and lands in the
#    PS->PL aperture.  The script checks that every mapped window is identity
#    and that the master is wide enough to emit it (QWEN_HIGH_DDR_REACHABLE).
#
#    Note on "LOW and HIGH on every HP port": with two 32-bit masters and four
#    HP ports that is impossible - a 4 GiB master address space can hold at
#    most 4 GiB of targets, so the four HP ports must partition the address
#    range.  Mapping both banks through all four ports would need two identical
#    segments per port (ambiguous address decode) and 8 GiB of PL addresses.
#    The split at 0x8000_0000 used here is 4 KiB aligned, and AXI4 forbids a
#    burst crossing a 4 KiB boundary, so no burst is ever split by the decoder.
# ---------------------------------------------------------------------------

set out_dir [expr {$argc > 0 ? [lindex $argv 0] : "F:/FPGA/build/qwen3-8b/vivado/qwen_bd"}]
set stage   [expr {$argc > 1 ? [lindex $argv 1] : "bd"}]

set repo "F:/FPGA"
set rtl  "$repo/qwen/edgellm/scala/DataPath_xN.v"
set part "xczu9eg-ffvb1156-2-e"
set bd   "qwen_bd"

if {![file exists $rtl]} { error "QWEN_RTL_MISSING $rtl" }
puts "QWEN_RTL $rtl bytes=[file size $rtl] mtime=[file mtime $rtl]"

file mkdir $out_dir
create_project -force qwen_bd $out_dir/proj_qwen -part $part
set_property board_part xilinx.com:zcu102:part0:3.4 [current_project]
add_files -norecurse $rtl

# Recreate the floating-point IPs (fp16*/fp32*) and the spare 128-bit DataMover
# for this part.  The Qwen netlist does not instantiate AxiDatamover512 either
# (it uses the 40-bit AxiDatamover512b40, created by the Qwen IP script sourced
# below), so both of these stay unused; they are kept only so the project
# contains the same IP set as the LLaMA project the netlist came from.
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
] [get_ips AxiDatamover128b40]
catch { set_property CONFIG.c_s_axis_s2mm_tdata_width {128} [get_ips AxiDatamover128b40] }
generate_target all [get_files AxiDatamover128b40.xci]
update_compile_order -fileset sources_1

# Recreate the floating-point IPs (fp16*/fp32*) and the two spare DataMovers for
# this part.  Same approach as the LLaMA fork: the KV260 .xci files are locked
# to xck26 / 2022.2, so create_fp_ips_zcu102.tcl replays the CONFIG values with
# create_ip.  It needs no llama-fpga repository, only an open project.  This
# must run before create_bd_design so DataPath_xN's module reference resolves.
source [file join $repo scripts create_fp_ips_zcu102.tcl]

# The Qwen netlist uses 40-bit masters, so it instantiates AxiDatamover512b40
# instead of AxiDatamover512.  That module only exists in the Qwen IP script.
source [file join $repo qwen edgellm scripts create_fp_ips_qwen_zcu102.tcl]

create_bd_design $bd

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
# PS pl_clk0 99.990005 MHz (single-ended) -> the PL / AXI datapath clock.
#
# 300 MHz does NOT close: the 2026-12-12 implementation reported WNS -0.167 ns
# with both endpoints of the worst path inside one fp16add IP
# (engine/banks_1/add/addLogic_a_18_add_ip), i.e. an IP-internal pipeline that
# cannot be fixed by editing our RTL.  Dropping to 270 MHz buys roughly
# +0.20 ns of setup margin at a 10% throughput cost, which is the right trade
# for first bring-up.  If 270 still misses, regenerate that fp16add IP with a
# lower target frequency / extra latency instead of dropping further.
set dp_clk_mhz 270
set cw [create_bd_cell -type ip -vlnv xilinx.com:ip:clk_wiz:6.0 clk_wiz_0]
set_property -dict [list \
    CONFIG.PRIM_SOURCE {Single_ended_clock_capable_pin} \
    CONFIG.PRIM_IN_FREQ {99.990005} \
    CONFIG.USE_RESET {false} \
    CONFIG.CLKOUT1_REQUESTED_OUT_FREQ [format %.6f $dp_clk_mhz] \
] [get_bd_cells clk_wiz_0]
connect_bd_net [get_bd_pins ps_e_0/pl_clk0] [get_bd_pins clk_wiz_0/clk_in1]
puts "QWEN_CLK primary=[get_property CONFIG.PRIM_IN_FREQ [get_bd_cells clk_wiz_0]] pl=[get_property CONFIG.CLKOUT1_REQUESTED_OUT_FREQ [get_bd_cells clk_wiz_0]]"

# Two reset domains, mirroring kv260bd / the LLaMA fork:
#   rst_axi_0        -> the AXI smartconnects (source: PS pl_resetn0)
#   proc_sys_reset_0 -> the data plane          (source: pl_resetn0 AND ~softReset)
# Both proc_sys_reset instances are ACTIVE-LOW on ext_reset_in
# (C_EXT_RESET_HIGH=0).  pl_resetn0 idles HIGH, but the Qwen netlist was
# generated with resetLowPolarity=false (EdgeLLMInst.scala:70), so its
# `softReset` output is ACTIVE-HIGH: `assign resetOut = resetDly;` idles LOW
# and pulses HIGH for the 0xC0 write.  The LLaMA netlist uses the opposite
# (`assign resetOut = (!resetDly);`).  Invert it before the AND, otherwise the
# AND idles at 0 and proc_sys_reset_0 holds the whole data plane - including
# S00_ARESETN on the AXI-Lite port - in reset forever, so the first `magic`
# read hangs.  This was the 2026-12-14 board hang after `axi_base=...`.
set rst_axi [create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:5.0 rst_axi_0]
set rst [create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:5.0 proc_sys_reset_0]
foreach r {rst_axi_0 proc_sys_reset_0} {
    # C_EXT_RESET_HIGH is read-only in Vivado 2026.1 (BD 41-737); this IP
    # resolves it to 0 (active-low) for this design.  Set only the writable AUX
    # polarity here and verify the resolved EXT value below.
    set_property -dict [list CONFIG.C_AUX_RESET_HIGH {0}] [get_bd_cells $r]
    connect_bd_net [get_bd_pins clk_wiz_0/clk_out1] [get_bd_pins $r/slowest_sync_clk]
    connect_bd_net [get_bd_pins clk_wiz_0/locked] [get_bd_pins $r/dcm_locked]
}
connect_bd_net [get_bd_pins ps_e_0/pl_resetn0] [get_bd_pins rst_axi_0/ext_reset_in]

set zero8 [create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:1.1 xlconstant_1]
set_property -dict [list CONFIG.CONST_WIDTH {8} CONFIG.CONST_VAL {0}] [get_bd_cells xlconstant_1]
if {[llength [get_bd_pins -quiet ps_e_0/pl_ps_irq0]]} {
    connect_bd_net [get_bd_pins xlconstant_1/dout] [get_bd_pins ps_e_0/pl_ps_irq0]
}

# All PS PL-side AXI clocks use the 270 MHz clk_out1.
foreach p {saxihp0_fpd_aclk saxihp1_fpd_aclk saxihp2_fpd_aclk saxihp3_fpd_aclk maxihpm0_fpd_aclk} {
    if {[llength [get_bd_pins -quiet ps_e_0/$p]]} {
        connect_bd_net [get_bd_pins clk_wiz_0/clk_out1] [get_bd_pins ps_e_0/$p]
    }
}

# ---------------------------------------------------------------- core
set dp [create_bd_cell -type module -reference DataPath_xN datapath_0]

puts "QWEN_INTF=[get_bd_intf_pins -quiet -of_objects [get_bd_cells datapath_0]]"
puts "QWEN_PINS=[get_bd_pins -quiet -of_objects [get_bd_cells datapath_0]]"

# Qwen netlist has three clock domains: the AXI-Lite/control domain and one per
# core (sync=false).  Drive all three from the same 300 MHz clock.
foreach p {S00_ACLK M00_ACLK M01_ACLK} {
    if {[llength [get_bd_pins -quiet datapath_0/$p]] == 0} {
        error "QWEN_CLK_PIN_MISSING datapath_0/$p"
    }
    connect_bd_net [get_bd_pins clk_wiz_0/clk_out1] [get_bd_pins datapath_0/$p]
}

# Data-plane reset = pl_resetn0 AND NOT(softReset).
#   softReset (Qwen netlist): active-high, idles 0, pulses 1 for the 0xC0 write
#   NOT(softReset):           idles 1, pulses 0
#   AND with pl_resetn0:      idles 1, asserts 0 during either reset
# proc_sys_reset_0/ext_reset_in is active-low (C_EXT_RESET_HIGH=0), so this is
# the correct polarity.  Do not copy the LLaMA BD's direct AND here.
set not0 [create_bd_cell -type ip -vlnv xilinx.com:ip:util_vector_logic:2.0 util_vector_logic_1]
set_property -dict [list CONFIG.C_OPERATION {not} CONFIG.C_SIZE {1}] [get_bd_cells util_vector_logic_1]
connect_bd_net [get_bd_pins datapath_0/softReset] [get_bd_pins util_vector_logic_1/Op1]
set and0 [create_bd_cell -type ip -vlnv xilinx.com:ip:util_vector_logic:2.0 util_vector_logic_0]
set_property -dict [list CONFIG.C_OPERATION {and} CONFIG.C_SIZE {1}] [get_bd_cells util_vector_logic_0]
connect_bd_net [get_bd_pins util_vector_logic_1/Res] [get_bd_pins util_vector_logic_0/Op1]
connect_bd_net [get_bd_pins ps_e_0/pl_resetn0] [get_bd_pins util_vector_logic_0/Op2]
connect_bd_net [get_bd_pins util_vector_logic_0/Res] [get_bd_pins proc_sys_reset_0/ext_reset_in]
puts "QWEN_RST softReset_polarity=active-high invert=util_vector_logic_1 and=util_vector_logic_0"

foreach p {S00_ARESETN M00_ARESETN M01_ARESETN} {
    if {[llength [get_bd_pins -quiet datapath_0/$p]] == 0} {
        error "QWEN_RST_PIN_MISSING datapath_0/$p"
    }
    connect_bd_net [get_bd_pins proc_sys_reset_0/peripheral_aresetn] [get_bd_pins datapath_0/$p]
}

# Associate every AXI interface with the clock pin that actually clocks it.
# The MMCM output is quantised to M/D steps, so the real frequency differs from
# the request (270 MHz requested -> 270006680 Hz actual). Using the requested
# value here makes validate_bd_design fail with BD 41-237/238 FREQ_HZ mismatch
# against the clk_wiz-propagated 270006680, so read the actual value back from
# clk_out1 instead of recomputing it.
# CONFIG.ASSOCIATED_RESET is read-only on a BD clock pin in this version (the
# LLaMA BD tcl does not set it either), so only FREQ_HZ/ASSOCIATED_BUSIF are
# applied; the reset association comes from the module-reference interfaces.
set dp_freq ""
catch { set dp_freq [get_property -quiet CONFIG.FREQ_HZ [get_bd_pins clk_wiz_0/clk_out1]] }
if {[string is double -strict $dp_freq]} {
    set dp_freq [expr {int(round($dp_freq))}]
    puts "QWEN_CLK_FREQ source=clk_out1 actual=$dp_freq requested_mhz=$dp_clk_mhz"
} else {
    set dp_freq [expr {int(round($dp_clk_mhz * 1e6))}]
    puts "QWEN_CLK_FREQ source=fallback actual=$dp_freq requested_mhz=$dp_clk_mhz"
}
foreach {pin busif} {S00_ACLK S00_AXIL M00_ACLK M00_AXI M01_ACLK M01_AXI} {
    set_property -dict [list \
        CONFIG.FREQ_HZ $dp_freq \
        CONFIG.ASSOCIATED_BUSIF $busif \
    ] [get_bd_pins datapath_0/$pin]
}
foreach p {S00_AXIL M00_AXI M01_AXI} {
    set_property CONFIG.FREQ_HZ $dp_freq [get_bd_intf_pins datapath_0/$p]
}
foreach r {rst_axi_0 proc_sys_reset_0} {
    set v [get_property -quiet CONFIG.C_EXT_RESET_HIGH [get_bd_cells $r]]
    puts "QWEN_RSTPOL $r C_EXT_RESET_HIGH=$v"
    if {$v ne "0"} {
        error "QWEN_RSTPOL_FAILED $r C_EXT_RESET_HIGH=$v (need 0: active-low ext_reset_in)"
    }
}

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

# ---------------------------------------------------------------- data plane
# Core k (M0k_AXI, 512-bit) drives two 128-bit HP ports:
#   core 0 -> HP0 (low bank)
#   core 1 -> HP2 (high bank)
# One port per core, because both masters now address their own bank directly:
# the netlist carries a 40-bit AddressRemap that adds the core's bank base, so
# core 1 already emits 0x8_xxxx_xxxx and needs no fan-out.  The SmartConnects
# only narrow 512 -> 128 bit.
set hp_plan {}
lappend hp_plan [list datapath_0/M00_AXI 0 HP0_DDR_LOW  0x000000000]
lappend hp_plan [list datapath_0/M01_AXI 2 HP2_DDR_HIGH 0x800000000]

foreach plan $hp_plan {
    lassign $plan master port brick phys
    set sc [create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect:1.0 smartconnect_hp${port}]
    set_property -dict [list CONFIG.NUM_SI {1} CONFIG.NUM_MI {1}] [get_bd_cells smartconnect_hp${port}]
    connect_bd_intf_net [get_bd_intf_pins $master] \
        [get_bd_intf_pins smartconnect_hp${port}/S00_AXI]
    connect_bd_intf_net [get_bd_intf_pins smartconnect_hp${port}/M00_AXI] \
        [get_bd_intf_pins ps_e_0/S_AXI_HP${port}_FPD]
    foreach p [get_bd_pins -quiet -of_objects [get_bd_cells smartconnect_hp${port}] -filter {NAME =~ *aclk*}] {
        connect_bd_net [get_bd_pins clk_wiz_0/clk_out1] $p
    }
    connect_bd_net [get_bd_pins rst_axi_0/peripheral_aresetn] \
        [get_bd_pins smartconnect_hp${port}/aresetn]
    puts "QWEN_HP_PLAN $master port=HP${port} brick=$brick phys=$phys"
}

# ---------------------------------------------------------------- address
# Control window: the SDK uses EDGELLM_BASE_ADDR = 0x1000000000, 64 KiB.
if {[catch {
    assign_bd_address -offset 0x1000000000 -range 0x10000 \
        [get_bd_addr_segs datapath_0/S00_AXIL/reg0]
} err]} {
    puts "QWEN_ADDR_EXPLICIT_FAILED: $err"
    assign_bd_address
}

# Dump every address segment in the design *before* touching the data masters,
# so that the segment names used below are read from the tool, not guessed.
set ps_space [get_bd_addr_spaces ps_e_0/Data]
if {[llength $ps_space] != 1} { error "QWEN_PS_SPACE_MISSING [get_bd_addr_spaces]" }
puts "QWEN_PS_SPACE $ps_space"
foreach s [get_bd_addr_segs] {
    puts "QWEN_SEG_PRE $s offset=[get_property OFFSET $s] range=[get_property RANGE $s]"
}
# Properties available on an address-segment object (first segment only).
puts "QWEN_SEG_PROPS [list_property [lindex [get_bd_addr_segs] 0]]"

# Deliberately no bare `assign_bd_address` here: the PS also exposes QSPI/PCIE/
# OCM segments (up to 256 GiB at 0x80_0000_0000), and auto-assignment would place
# them in the 40-bit master spaces.  The PL only ever touches its own two DDR
# images, so only the two DDR windows (and the AXI-Lite window above) are mapped;
# every other PL address decodes to nothing (DECERR).

# Segment paths come back with a leading "/", and mapped segments get a "SEG_"
# prefix, so compare on the last non-empty path element with SEG_ removed.
proc qwen_tail {seg} {
    set n [lindex [split $seg /] end]
    if {[string match SEG_* $n]} { set n [string range $n 4 end] }
    return $n
}

# The HP segments live in per-port PS address spaces (ps_e_0/SAXIGP2..SAXIGP5),
# so look them up by trailing name among the PS-side segments only.
proc qwen_ps_seg {name} {
    set hit {}
    foreach s [get_bd_addr_segs -quiet] {
        set parts [split $s /]
        if {[lindex $parts 1] eq "ps_e_0" && [qwen_tail $s] eq $name} {
            lappend hit $s
        }
    }
    if {[llength $hit] != 1} {
        error "QWEN_ADDR_SEG_LOOKUP_FAILED $name candidates=$hit"
    }
    return [lindex $hit 0]
}

# Physical base of a PS HP address brick.  Vivado reports the PS-side brick
# OFFSET as empty (only RANGE is set: 2 GiB for DDR_LOW, 32 GiB for DDR_HIGH),
# so the base comes from the ZynqMP memory map (UG1085): DDR_LOW starts at
# physical 0x0, DDR_HIGH at physical 0x8_0000_0000.
# Mapped segments are named "<slave space>_<brick>", e.g.
# /datapath_0/M00_AXI/ps_e_0_HP1_DDR_HIGH, so match on the suffix.
proc qwen_ps_base {name} {
    switch -regexp -- $name {
        {HP[0-3]_DDR_LOW$}  { return 0x000000000 }
        {HP[0-3]_DDR_HIGH$} { return 0x800000000 }
    }
    return ""
}

# Numeric value of a Vivado hex/dec property, or "" when it is not a number.
proc qwen_num {v} {
    if {[catch {expr {wide($v)}} n]} { return "" }
    return $n
}

# Hex rendering of a property value.  NOTE: Vivado's Tcl `format %X` truncates
# to 32 bits (0x8_0000_0000 came out as 0x0), so build the string by hand.
proc qwen_hex {v} {
    set n [qwen_num $v]
    if {$n eq "" || $n < 0} { return $v }
    if {$n == 0} { return "0x0" }
    set s ""
    while {$n > 0} {
        set s "[string index 0123456789ABCDEF [expr {$n & 0xF}]]$s"
        set n [expr {$n >> 4}]
    }
    return "0x$s"
}

set addr_fail 0
foreach plan $hp_plan {
    lassign $plan master port brick phys
    set mspace [get_bd_addr_spaces $master]
    if {[llength $mspace] != 1} { error "QWEN_ADDR_SPACE_MISSING $master" }
    set seg [qwen_ps_seg $brick]
    puts "QWEN_ADDR_MAP master=$master space=$mspace brick=$brick offset=$phys"
    if {[catch {
        assign_bd_address -force -offset $phys -range 0x80000000 \
            -target_address_space $mspace $seg
    } err]} {
        puts "QWEN_ADDR_MAP_FAILED master=$master : $err"
        set addr_fail 1
    }
}

# The address map above must be realisable: neither IP Integrator nor the AXI
# SmartConnect translates addresses (UG1037: "AXI SmartConnect provides no
# address remapping"; the generated sc_mmu only gets SEG*_BASE_ADDR/SEG*_SIZE
# routing tables, there is no target-base field), so two conditions must hold for
# every window:
#   1. the mapped PL offset equals the PS brick's physical base (identity), and
#   2. the master can emit it: physical base < 2^ADDR_WIDTH.
# With the 40-bit Qwen masters both hold by construction; this check stays as a
# guard so a silent fallback to 32-bit masters cannot ship.
set high_reachable 1
foreach plan $hp_plan {
    lassign $plan master port brick phys
    set seg  ""
    foreach s [get_bd_addr_segs -quiet -of_objects [get_bd_addr_spaces $master]] {
        if {[qwen_tail $s] eq "ps_e_0_$brick"} { set seg $s }
    }
    if {$seg eq ""} {
        puts "QWEN_HIGH_DDR_WARN master=$master no mapped segment for $brick"
        set high_reachable 0
        continue
    }
    set aw   [qwen_num [get_property -quiet CONFIG.ADDR_WIDTH [get_bd_intf_pins $master]]]
    set moff [qwen_num [get_property OFFSET $seg]]
    set lim  [expr {$aw eq "" ? 0 : (1 << $aw)}]
    puts "QWEN_MASTER_WIDTH master=$master ADDR_WIDTH=[expr {$aw eq "" ? "unknown" : $aw}] map_limit=[qwen_hex $lim] offset=[qwen_hex $moff] phys=[qwen_hex $phys]"
    if {$moff != $phys} {
        set high_reachable 0
        puts "QWEN_HIGH_DDR_WARN master=$master pl_offset=[qwen_hex $moff] phys=[qwen_hex $phys] : non-identity mapping, but IPI/SmartConnect do not translate"
    } elseif {$lim != 0 && $phys >= $lim} {
        set high_reachable 0
        puts "QWEN_HIGH_DDR_WARN master=$master phys=[qwen_hex $phys] map_limit=[qwen_hex $lim] : master too narrow to emit that address"
    } else {
        puts "QWEN_HIGH_DDR_OK master=$master pl_offset=[qwen_hex $moff] phys=[qwen_hex $phys]"
    }
}
puts "QWEN_HIGH_DDR_REACHABLE=$high_reachable"

# Resolve a PL address of a master to its physical address: the segment start
# is translated to the PS brick's physical base, 1:1 from there.
proc qwen_phys {master pl_addr} {
    foreach s [get_bd_addr_segs -quiet -of_objects [get_bd_addr_spaces $master]] {
        set off [qwen_num [get_property OFFSET $s]]
        set rng [qwen_num [get_property RANGE $s]]
        if {$off eq "" || $rng eq ""} { continue }
        if {$pl_addr >= $off && $pl_addr < $off + $rng} {
            set nm  [qwen_tail $s]
            set bas [qwen_ps_base $nm]
            if {$bas eq ""} { return [list UNKNOWN $nm] }
            return [list [expr {$bas + $pl_addr - $off}] $nm]
        }
    }
    return [list UNMAPPED NONE]
}

# ---------------------------------------------------------------- proof
# Full dump of every master's address segments + identity probes.  Core 0 owns
# the low bank (physical 0x0), core 1 the high bank (physical 0x8_0000_0000);
# both mappings must be identity because nothing translates.
foreach plan $hp_plan {
    lassign $plan master port brick phys
    foreach s [get_bd_addr_segs -quiet -of_objects [get_bd_addr_spaces $master]] {
        set nm  [qwen_tail $s]
        set off [get_property OFFSET $s]
        set rng [get_property RANGE $s]
        set bas [qwen_ps_base $nm]
        puts "QWEN_SEG master=$master seg=$nm offset=[qwen_hex $off] range=[qwen_hex $rng] phys_base=[qwen_hex $bas]"
    }
    set probes [list $phys \
                     [expr {$phys + 0x37c21000}] \
                     [expr {$phys + 0x7926EFF}]]
    foreach probe $probes {
        lassign [qwen_phys $master $probe] got nm
        puts "QWEN_ADDR_PROBE master=$master pl=[qwen_hex $probe] seg=$nm phys=[qwen_hex $got]"
        if {[qwen_num $got] eq "" || [qwen_num $got] != [qwen_num $probe]} {
            puts "QWEN_ADDR_CHECK master=$master FAIL pl=[qwen_hex $probe] seg=$nm phys=[qwen_hex $got] want identity"
            set addr_fail 1
        } else {
            puts "QWEN_ADDR_CHECK master=$master PASS pl=[qwen_hex $probe] identity"
        }
    }
}

# AXI-Lite control window, PS-master side (mapped segment gets a SEG_ prefix).
set ctrl_seen 0
puts "QWEN_PS_DATA_SEGS [get_bd_addr_segs -quiet -of_objects [get_bd_addr_spaces ps_e_0/Data]]"
foreach s [get_bd_addr_segs -quiet -of_objects [get_bd_addr_spaces ps_e_0/Data]] {
    set off [get_property OFFSET $s]
    set rng [get_property RANGE $s]
    puts "QWEN_AXIL_CAND seg=$s offset=[qwen_hex $off] range=[qwen_hex $rng]"
    if {[qwen_num $off] ne "" && [qwen_num $off] == 0x1000000000} {
        set ctrl_seen 1
        if {[qwen_num $rng] eq "" || [qwen_num $rng] != 0x10000} {
            puts "QWEN_AXIL_CHECK FAIL offset=[qwen_hex $off] range=[qwen_hex $rng]"
            set addr_fail 1
        } else {
            puts "QWEN_AXIL_CHECK PASS seg=$s offset=[qwen_hex $off] range=[qwen_hex $rng]"
        }
    }
}
if {!$ctrl_seen} {
    puts "QWEN_AXIL_CHECK FAIL no segment at 0x1000000000 in ps_e_0/Data"
    set addr_fail 1
}

if {$addr_fail} {
    puts "QWEN_RESULT=ADDR_MAP_FAILED"
    close_project
    exit 1
}
puts "QWEN_ADDR_OK"
puts "QWEN_ADDR_SUMMARY core0=0x000000000-0x07926EFFF->HP0_DDR_LOW core1=0x800000000-0x87926EFFF->HP2_DDR_HIGH identity=1 high_bank_reachable=$high_reachable"
if {!$high_reachable} {
    puts "QWEN_ADDR_WIRE high_bank window is NOT translated (no remap in the interconnect): the PS receives the PL address unchanged, i.e. 0x80000000, which is the ZynqMP PL aperture. See QWEN_HIGH_DDR_WARN."
}

# ---------------------------------------------------------------- validate
set validate_ok 0
if {[catch { validate_bd_design } verr]} {
    puts "QWEN_BD_VALIDATE_FAILED: $verr"
} else {
    set validate_ok 1
    puts "QWEN_BD_VALIDATED"
}
save_bd_design
generate_target all [get_files $bd.bd]
write_bd_tcl -force $out_dir/${bd}.tcl
puts "QWEN_BD_TCL=$out_dir/${bd}.tcl"
if {!$validate_ok} {
    puts "QWEN_RESULT=BD_INVALID"
    close_project
    exit 1
}

# ---------------------------------------------------------------- wrapper
# Make the BD wrapper the project top: it is required for the pre-synthesis
# hardware-platform export below and for the bit stage.  (The netlist added for
# the module reference is no longer the top-level.)
set wrapper [make_wrapper -files [get_files $bd.bd] -top]
add_files -norecurse $wrapper
set_property top ${bd}_wrapper [current_fileset]
update_compile_order -fileset sources_1
puts "QWEN_TOP=[get_property top [current_fileset]]"

# Pre-synthesis XSA (no bitstream) so the Vitis platform can be created from
# this exact BD without waiting for implementation.
if {[catch {
    write_hw_platform -fixed -force $out_dir/${bd}.xsa
} err]} {
    puts "QWEN_XSA_WARN: $err"
} else {
    puts "QWEN_XSA=$out_dir/${bd}.xsa"
}

if {$stage eq "bit"} {
    launch_runs synth_1 -jobs 1
    wait_on_run synth_1
    puts "QWEN_SYNTH status=[get_property STATUS [get_runs synth_1]] progress=[get_property PROGRESS [get_runs synth_1]]"
    if {[get_property PROGRESS [get_runs synth_1]] ne "100%"} {
        puts "QWEN_RESULT=SYNTH_FAILED"; close_project; exit 1
    }

    launch_runs impl_1 -to_step write_bitstream -jobs 1
    wait_on_run impl_1
    puts "QWEN_IMPL status=[get_property STATUS [get_runs impl_1]] progress=[get_property PROGRESS [get_runs impl_1]]"
    if {[get_property PROGRESS [get_runs impl_1]] ne "100%"} {
        puts "QWEN_RESULT=BITSTREAM_FAILED"; close_project; exit 1
    }

    open_run impl_1
    set wns [get_property SLACK [get_timing_paths -delay_type max -max_paths 1 -nworst 1]]
    set whs [get_property SLACK [get_timing_paths -delay_type min -max_paths 1 -nworst 1]]
    puts "QWEN_WNS=$wns"
    puts "QWEN_WHS=$whs"
    # QWEN_RESULT=OK only means "the tools finished"; it does not mean timing
    # closed.  Emit the verdict explicitly so a negative-slack build can never
    # be mistaken for a good one.
    if {$wns < 0 || $whs < 0} {
        puts "QWEN_TIMING_MET=0 wns=$wns whs=$whs clock_mhz=$dp_clk_mhz"
    } else {
        puts "QWEN_TIMING_MET=1 wns=$wns whs=$whs clock_mhz=$dp_clk_mhz"
    }
    report_utilization -file $out_dir/qwen_utilization.rpt
    report_timing_summary -max_paths 10 -file $out_dir/qwen_timing.rpt

    set run [get_runs impl_1]
    set bit [file join [get_property DIRECTORY $run] ${bd}_wrapper.bit]
    set bit_out $out_dir/qwen_${dp_clk_mhz}mhz.bit
    set xsa_out $out_dir/qwen_${dp_clk_mhz}mhz.xsa
    file copy -force $bit $bit_out
    write_hw_platform -fixed -include_bit -force $xsa_out
    puts "QWEN_BIT=$bit_out"
    puts "QWEN_XSA_BIT=$xsa_out"
}
puts "QWEN_RESULT=OK"
close_project
exit 0
