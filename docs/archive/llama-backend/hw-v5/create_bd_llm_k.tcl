#------------------------------------------------------------------------------
# create_bd_llm_k.tcl —— Qwen3-8B@ZCU102 线的 Block Design 生成脚本
#
# 两个变体，由环境变量 PROBE 选择：
#   PROBE=1  探针比特流（方案 S6）：PS + 4 个 HP 口 + 4 个 AXI DMA（读流回环、废料写 BRAM）
#   PROBE=0  最终比特流（方案 S7）：PS + 4 个 HP 口 + v5 K-quant GEMV 核（HLS IP）
#
# 用法（一般经 scripts/check_bd_llm_k.sh 调用，不直接跑）：
#   vivado -mode batch -source scripts/create_bd_llm_k.tcl -tclargs <repo_dir> <out_dir> <pl_clk_mhz> <stage> [ip_dir]
#     <stage> = bd   只搭 BD、验证并导出拓扑，不综合
#     <stage> = bit  搭 BD 后一路做到 write_bitstream、出报告与 XSA
#   环境变量：PROBE（0/1，默认 1）、JOBS（综合实现并行度，默认 8）
#
# 设计来源：docs/archive/qwen3-8b/deployment-plan.md §3.4（通路表）、§6.1 的 S6/S7 行、§9.3 第 1、2、14 条。
# PS 的 HP 口要改的参数名是 PSU__USE__S_AXI_GP2..GP5（不是 PSU__USE_S_AXI_HPx）。
#------------------------------------------------------------------------------

set repo    [file normalize [lindex $argv 0]]
set out     [file normalize [lindex $argv 1]]
set clk_mhz [lindex $argv 2]
set stage   [lindex $argv 3]
set ip_dir  [expr {[llength $argv] > 4 ? [file normalize [lindex $argv 4]] : ""}]
set probe   [expr {![info exists ::env(PROBE)] || $::env(PROBE) ne "0"}]
set jobs    [expr {[info exists ::env(JOBS)] ? $::env(JOBS) : "8"}]
set tag     [expr {$probe ? "llm_k_probe" : "llm_k"}]
set part_name xczu9eg-ffvb1156-2-e
set bd_name   llm_k

if {!$probe && $ip_dir eq ""} {
    puts "ERROR: PROBE=0 需要第五个参数给出 HLS IP 目录（含 xilinx_com_hls_gemv_k_*.zip）"
    exit 2
}

file mkdir $out
create_project -force $tag $out/proj_$tag -part $part_name
set_property board_part xilinx.com:zcu102:part0:3.4 [current_project]
create_bd_design $bd_name

#-------------------- PS：板卡预设 + 4 个 HP 口 + HPM0_FPD 控制面 --------------------
set ps [create_bd_cell -type ip -vlnv xilinx.com:ip:zynq_ultra_ps_e:3.5 ps_e_0]
apply_bd_automation -rule xilinx.com:bd_rule:zynq_ultra_ps_e -config {apply_board_preset "1"} [get_bd_cells ps_e_0]
# S_AXI_GP2..GP5 == S_AXI_HP0..HP3_FPD；HPC0/HPC1（GP0/GP1 从口）开；M_AXI_GP0 即 HPM0_FPD
set_property -dict [list \
    CONFIG.PSU__USE__S_AXI_GP0 {1} CONFIG.PSU__USE__S_AXI_GP1 {1} \
    CONFIG.PSU__USE__S_AXI_GP2 {1} CONFIG.PSU__USE__S_AXI_GP3 {1} \
    CONFIG.PSU__USE__S_AXI_GP4 {1} CONFIG.PSU__USE__S_AXI_GP5 {1} \
    CONFIG.PSU__USE__S_AXI_GP6 {0} \
    CONFIG.PSU__USE__M_AXI_GP0 {1} CONFIG.PSU__USE__M_AXI_GP1 {0} \
] [get_bd_cells ps_e_0]

#-------------------- PL 时钟：PS pl_clk0 99.990005 MHz（单端）→ Clocking Wizard → PL 时钟 --------------------
set cw [create_bd_cell -type ip -vlnv xilinx.com:ip:clk_wiz:6.0 clk_wiz_0]
set_property -dict [list \
    CONFIG.PRIM_SOURCE {Single_ended_clock_capable_pin} \
    CONFIG.PRIM_IN_FREQ {99.990005} \
    CONFIG.USE_RESET {false} \
    CONFIG.CLKOUT1_REQUESTED_OUT_FREQ $clk_mhz \
] [get_bd_cells clk_wiz_0]
connect_bd_net [get_bd_pins ps_e_0/pl_clk0] [get_bd_pins clk_wiz_0/clk_in1]
puts "CLK_MHZ primary=[get_property CONFIG.PRIM_IN_FREQ [get_bd_cells clk_wiz_0]] pl=[get_property CONFIG.CLKOUT1_REQUESTED_OUT_FREQ [get_bd_cells clk_wiz_0]] actual=[get_property CONFIG.CLKOUT1_JITTER [get_bd_cells clk_wiz_0]]"

set rst [create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:5.0 proc_sys_reset_0]
set zero [create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:1.1 xlconstant_0]
set_property -dict [list CONFIG.CONST_WIDTH {1} CONFIG.CONST_VAL {0}] [get_bd_cells xlconstant_0]
connect_bd_net [get_bd_pins xlconstant_0/dout]  [get_bd_pins proc_sys_reset_0/ext_reset_in]
connect_bd_net [get_bd_pins clk_wiz_0/locked]   [get_bd_pins proc_sys_reset_0/dcm_locked]
connect_bd_net [get_bd_pins clk_wiz_0/clk_out1]   [get_bd_pins proc_sys_reset_0/slowest_sync_clk]
# 板卡预设带着 pl_ps_irq0（8 位）；本设计不用中断，用 8 位 0 把它接死，PS 的中断配置保持与现役镜像一致
set zero32 [create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:1.1 xlconstant_1]
set_property -dict [list CONFIG.CONST_WIDTH {8} CONFIG.CONST_VAL {0}] [get_bd_cells xlconstant_1]
if {[llength [get_bd_pins -quiet ps_e_0/pl_ps_irq0]]} {
    connect_bd_net [get_bd_pins xlconstant_1/dout] [get_bd_pins ps_e_0/pl_ps_irq0]
}

# PS 的 PL 侧时钟脚统一用 PL 时钟（HPC0/HPC1 没开，对应脚不存在）
foreach p {saxihp0_fpd_aclk saxihp1_fpd_aclk saxihp2_fpd_aclk saxihp3_fpd_aclk saxihpc0_fpd_aclk saxihpc1_fpd_aclk maxihpm0_fpd_aclk maxihpm1_fpd_aclk} {
    if {[llength [get_bd_pins -quiet ps_e_0/$p]]} {
        connect_bd_net [get_bd_pins clk_wiz_0/clk_out1] [get_bd_pins ps_e_0/$p]
    }
}

#-------------------- 控制面：M_AXI_HPM0_FPD → SmartConnect → 各从口 --------------------
set sc [create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect:1.0 smartconnect_0]
set num_slaves [expr {$probe ? 4 : 1}]
set_property -dict [list CONFIG.NUM_SI {1} CONFIG.NUM_MI $num_slaves] [get_bd_cells smartconnect_0]
connect_bd_intf_net [get_bd_intf_pins ps_e_0/M_AXI_HPM0_FPD] [get_bd_intf_pins smartconnect_0/S00_AXI]
# SmartConnect 只有一个时钟时只有 aclk 一个脚（早期失败就出在去找 aclk1/aclk2）
foreach p [get_bd_pins -quiet -of_objects [get_bd_cells smartconnect_0] -filter {NAME =~ *aclk*}] {
    connect_bd_net [get_bd_pins clk_wiz_0/clk_out1] $p
}
connect_bd_net [get_bd_pins proc_sys_reset_0/peripheral_aresetn] [get_bd_pins smartconnect_0/aresetn]

#-------------------- 探针：4 个 DMA，读流回环，废料写 BRAM --------------------
if {$probe} {
    foreach n {0 1 2 3} {
        set d [create_bd_cell -type ip -vlnv xilinx.com:ip:axi_dma:7.1 dma_$n]
        # 关 SG；存储口与流口都 128 位（流口留 32 位会让传播规则想把 S2MM 存储口改回 32 位）；
        # MM2S 突发 8 = 256 拍（关 SG 后默认掉到 4 = 16 拍，地址开销大），S2MM 突发 16 = 256 拍；40 位地址
        set r [catch {set_property -dict [list \
            CONFIG.c_include_sg {0} \
            CONFIG.c_m_axi_mm2s_data_width {128} CONFIG.c_m_axi_s2mm_data_width {128} \
            CONFIG.c_m_axis_mm2s_tdata_width {128} CONFIG.c_s_axis_s2mm_tdata_width {128} \
            CONFIG.c_mm2s_burst_size {8} CONFIG.c_s2mm_burst_size {16} \
            CONFIG.c_addr_width {40} \
        ] [get_bd_cells dma_$n]} e]
        if {$r} { puts "WARN: dma_$n 的高级参数没全部生效：$e" }
        foreach p {s_axi_lite_aclk m_axi_mm2s_aclk m_axi_s2mm_aclk} {
            connect_bd_net [get_bd_pins clk_wiz_0/clk_out1] [get_bd_pins dma_$n/$p]
        }
        connect_bd_net [get_bd_pins proc_sys_reset_0/peripheral_aresetn] [get_bd_pins dma_$n/axi_resetn]
        # 读流回环：MM2S 的读流接自己的 S2MM，读流才有消费者
        connect_bd_intf_net [get_bd_intf_pins dma_$n/M_AXIS_MM2S] [get_bd_intf_pins dma_$n/S_AXIS_S2MM]
        # 读口：各接一个 HP 口
        connect_bd_intf_net [get_bd_intf_pins dma_$n/M_AXI_MM2S] [get_bd_intf_pins ps_e_0/S_AXI_HP${n}_FPD]
        # 写口：接自己的 AXI BRAM 控制器 + 64 KiB scratch BRAM（废料不落 DDR）
        set bc [create_bd_cell -type ip -vlnv xilinx.com:ip:axi_bram_ctrl:4.1 bram_ctrl_$n]
        set_property -dict [list \
            CONFIG.PROTOCOL {AXI4} CONFIG.DATA_WIDTH {128} \
            CONFIG.SINGLE_PORT_BRAM {1} CONFIG.SUPPORTS_NARROW_BURST {0} \
        ] [get_bd_cells bram_ctrl_$n]
        connect_bd_net [get_bd_pins clk_wiz_0/clk_out1] [get_bd_pins bram_ctrl_$n/s_axi_aclk]
        connect_bd_net [get_bd_pins proc_sys_reset_0/peripheral_aresetn] [get_bd_pins bram_ctrl_$n/s_axi_aresetn]
        connect_bd_intf_net [get_bd_intf_pins dma_$n/M_AXI_S2MM] [get_bd_intf_pins bram_ctrl_$n/S_AXI]
        set bm [create_bd_cell -type ip -vlnv xilinx.com:ip:blk_mem_gen:8.4 bram_$n]
        set_property -dict [list \
            CONFIG.Memory_Type {Single_Port_RAM} CONFIG.use_bram_block {BRAM_Controller} \
            CONFIG.Write_Width_A {128} CONFIG.Write_Depth_A {4096} CONFIG.Read_Width_A {128} \
        ] [get_bd_cells bram_$n]
        connect_bd_intf_net [get_bd_intf_pins bram_ctrl_$n/BRAM_PORTA] [get_bd_intf_pins bram_$n/BRAM_PORTA]
        # AXI-Lite 从口经 SmartConnect 接 HPM0_FPD
        connect_bd_intf_net [get_bd_intf_pins smartconnect_0/M0${n}_AXI] [get_bd_intf_pins dma_$n/S_AXI_LITE]
    }
} else {
    #-------------------- 最终版：v5 核进 BD --------------------
    set_property ip_repo_paths [list $ip_dir] [current_project]
    update_ip_catalog
    set core [create_bd_cell -type ip -vlnv xilinx.com:hls:gemv_k:1.0 gemv_k_0]
    puts "GEMV_K pins: [lsort [get_bd_pins -quiet -of_objects [get_bd_cells gemv_k_0]]]"
    puts "GEMV_K intfs: [lsort [get_bd_intf_pins -quiet -of_objects [get_bd_cells gemv_k_0]]]"
    connect_bd_net [get_bd_pins clk_wiz_0/clk_out1] [get_bd_pins gemv_k_0/ap_clk]
    connect_bd_net [get_bd_pins proc_sys_reset_0/peripheral_aresetn] [get_bd_pins gemv_k_0/ap_rst_n]
    connect_bd_intf_net [get_bd_intf_pins smartconnect_0/M00_AXI] [get_bd_intf_pins gemv_k_0/s_axi_control]
    foreach {port hp} {m_axi_w0 0 m_axi_w1 1 m_axi_w2 2 m_axi_w3 3} {
        connect_bd_intf_net [get_bd_intf_pins gemv_k_0/$port] [get_bd_intf_pins ps_e_0/S_AXI_HP${hp}_FPD]
    }
    connect_bd_intf_net [get_bd_intf_pins gemv_k_0/m_axi_ring] [get_bd_intf_pins ps_e_0/S_AXI_HPC0_FPD]
    connect_bd_intf_net [get_bd_intf_pins gemv_k_0/m_axi_rout] [get_bd_intf_pins ps_e_0/S_AXI_HPC1_FPD]
}

#-------------------- 地址分配、验证、导出 --------------------
# 地址：DMA 的 AXI-Lite 从口放在 0xA000_0000 起，每个 64 KiB；BRAM 控制器各 64 KiB，放在 0xB000_0000 起，互不重叠
if {$probe} {
    for {set n 0} {$n < 4} {incr n} {
        assign_bd_address -offset [format "0xA%07X" [expr {$n * 0x10000}]] -range 0x10000 [get_bd_addr_segs dma_$n/S_AXI_LITE/Reg]
        assign_bd_address -offset [format "0xB%07X" [expr {$n * 0x10000}]] -range 0x10000 [get_bd_addr_segs bram_ctrl_$n/S_AXI/Mem0]
    }
} else {
    # v5 核 AXI-Lite 寄存器表跨度 2 MiB（descs 0x010000 / segments 0x020000 / result_ram 0x100000）；
    # 自动分配只给 64 KiB，后端第一次写 descs 就越界，必须显式给满 2 MiB。
    assign_bd_address -offset 0xA0000000 -range 0x00200000 [get_bd_addr_segs gemv_k_0/s_axi_control/Reg] -force
}
assign_bd_address
foreach s [get_bd_addr_segs] {
    puts "SEG $s offset=[get_property OFFSET $s] range=[get_property RANGE $s]"
}

# 把 BD 连接导出成文本，供 shell 脚本逐项断言
proc peers {pin} {
    set me [get_bd_intf_pins -quiet $pin]
    if {[llength $me] == 0} { return "NONE" }
    set r {}
    foreach n [get_bd_intf_nets -quiet -of_objects $me] {
        foreach p [get_bd_intf_pins -of_objects $n] {
            # 写全路径（如 /dma_0/S_AXIS_S2MM）：get_bd_pins 的 NAME 只是引脚短名，check_bd_llm_k.sh 的断言按全路径匹配
            if {$p ne $me} { lappend r $p }
        }
    }
    return [expr {[llength $r] == 0 ? "NONE" : [join [lsort $r] ","]}]
}
set topo [open $out/${tag}_topology.txt w]
if {$probe} {
    foreach n {0 1 2 3} {
        foreach p {M_AXIS_MM2S S_AXIS_S2MM M_AXI_MM2S M_AXI_S2MM S_AXI_LITE} {
            puts $topo "TOPO dma_$n/$p -> [peers dma_$n/$p]"
        }
    }
}
puts $topo "TOPO ps_e_0/M_AXI_HPM0_FPD -> [peers ps_e_0/M_AXI_HPM0_FPD]"
close $topo

validate_bd_design
save_bd_design
write_bd_tcl -force $out/${tag}_bd.tcl
puts "LLM_K_BD_VALIDATED"

if {$stage eq "bit"} {
    set wrapper [make_wrapper -files [get_files ${bd_name}.bd] -top]
    add_files -norecurse $wrapper
    if {$probe} {
        # 废料 BRAM 的读口悬空，实现时被 opt_design 当成死逻辑扫掉过（2026-11-26 实测：4 块 64 KiB BRAM 全没了，
        # 综合后只剩 DMA 自己的 12 块）：标 DONT_TOUCH 保住。几条实测出来的规矩：
        #   XDC 里不能用 if 等控制命令（Designutils 20-1307）；get_cells 的 -filter 里 [0-3] 这种字符类匹配不上，要逐个写；
        #   模式写成 */bram_N*（带 llm_k_i/ 前缀的那种在工程流程里匹配不上）；匹配不到对象时 set_property 报致命警告，约束等于没加；
        #   综合阶段这些 IP 还是空壳，匹配到的是层次单元本身——只在层次单元上标 DONT_TOUCH 同样保得住（实测 80 个 RAMB36E2 都在）。
        set flt "NAME =~ */bram_0* || NAME =~ */bram_1* || NAME =~ */bram_2* || NAME =~ */bram_3*"
        set keep $out/${tag}_keep_bram.xdc
        set fh [open $keep w]
        puts $fh "# generated by scripts/create_bd_llm_k.tcl: keep the four write-only scratch BRAMs"
        puts $fh "# (their read port is unconnected, so opt_design otherwise sweeps them away)"
        puts $fh "set_property DONT_TOUCH true \[get_cells -quiet -hier -filter {$flt}\]"
        close $fh
        add_files -norecurse -fileset constrs_1 $keep
    }
    set_property top ${bd_name}_wrapper [current_fileset]
    update_compile_order -fileset sources_1

    launch_runs synth_1 -jobs $jobs
    wait_on_run synth_1
    set sprog [get_property PROGRESS [get_runs synth_1]]
    puts "LLM_K_SYNTH status=[get_property STATUS [get_runs synth_1]] progress=$sprog"
    if {$sprog ne "100%"} { puts "LLM_K_RESULT=SYNTH_FAILED"; close_project; exit 1 }

    launch_runs impl_1 -to_step write_bitstream -jobs $jobs
    wait_on_run impl_1
    set iprog [get_property PROGRESS [get_runs impl_1]]
    puts "LLM_K_IMPL status=[get_property STATUS [get_runs impl_1]] progress=$iprog"
    if {$iprog ne "100%"} { puts "LLM_K_RESULT=BITSTREAM_FAILED"; close_project; exit 1 }

    open_run impl_1
    # -delay_type 不能与 -setup/-hold 并用（Vivado 12-608）：max 即建立时间路径，min 即保持时间路径
    set wns [get_property SLACK [get_timing_paths -delay_type max -max_paths 1 -nworst 1]]
    set whs [get_property SLACK [get_timing_paths -delay_type min -max_paths 1 -nworst 1]]
    puts "LLM_K_WNS=$wns"
    puts "LLM_K_WHS=$whs"
    report_utilization -file $out/${tag}_utilization.rpt
    report_timing_summary -max_paths 10 -file $out/${tag}_timing.rpt
    report_utilization -hierarchical -hierarchical_depth 3 -file $out/${tag}_utilization_hier.rpt
    # 「已用」数从利用率报告里读：表行形如 "| CLB LUTs |  6,527 | 274,080 | 2.38 |"（RAMB36 一行的名字是 RAMB36/FIFO*）。
    # 行名是 Vivado 2026.1 的写法：CLB LUTs、LUT as Memory、CLB Registers（不是老文档里的 Slice LUTs、LUT as RAM）。
    set fh [open $out/${tag}_utilization.rpt r]
    set lines [split [read -nonewline $fh] "\n"]
    close $fh
    foreach c [list "CLB LUTs" "LUT as Logic" "LUT as Memory" "CLB Registers" "Register as Flip Flop" "Block RAM Tile" "RAMB36" "RAMB18" "DSPs" "URAM"] {
        set used ""
        # 模式串用 format 生成：方括号在 Tcl 双引号串里是命令替换，不能直接写在 "..." 里
        set pat [format {^\|\s*%s[^|]*\|\s*([0-9,]+)\s*\|} $c]
        foreach ln $lines {
            if {[regexp $pat $ln -> n]} {
                set used [string map {, ""} $n]
                break
            }
        }
        if {$used eq ""} { set used 0 }   ;# 没用到的资源，报告里没有这一行
        puts "LLM_K_UTIL {$c} = $used"
    }
    # 废料 BRAM 里实际留下的块 RAM 原语个数（探针版应为 4 × 16 = 64；少于它说明又被优化掉了）。
    # 块 RAM 的 PRIMITIVE_GROUP 叫 BLOCKRAM（不是 BMEM）；-filter 里不能用 [0-3] 这样的字符类，模式写法同上。
    if {$probe} {
        set n_bram 0
        for {set n 0} {$n < 4} {incr n} {
            incr n_bram [llength [get_cells -quiet -hier -filter "NAME =~ */bram_$n* && PRIMITIVE_GROUP == BLOCKRAM"]]
        }
        puts "LLM_K_SCRATCH_BRAM_PRIMS=$n_bram"
    }

    # 交付物放 build/export/（与现役的 llm_platform.xsa 同目录）；报告与中间件留在 $out
    set export_dir $repo/build/export
    file mkdir $export_dir
    set run [get_runs impl_1]
    set bit [file join [get_property DIRECTORY $run] ${bd_name}_wrapper.bit]
    file copy -force $bit $export_dir/${tag}.bit
    write_hw_platform -fixed -include_bit -force $export_dir/${tag}.xsa
    puts "LLM_K_BIT=$export_dir/${tag}.bit"
    puts "LLM_K_XSA=$export_dir/${tag}.xsa"
}
puts "LLM_K_RESULT=OK"
close_project
exit 0
