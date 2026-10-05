#------------------------------------------------------------------------------
# program_fpga.tcl —— 通过板载 USB-JTAG 烧写 bitstream 到 PL（掉电丢失）
#
# 前提：ZCU102 已上电，micro-USB（J2，USB-JTAG/UART 口）连到本机，
#       设备管理器中能识别出 "Digilent USB Device"。
# 用法：vivado -mode batch -source scripts/program_fpga.tcl
#------------------------------------------------------------------------------

set script_dir [file normalize [file dirname [info script]]]
set repo_dir   [file normalize $script_dir/..]
set bitfile    $repo_dir/build/zcu102_led_demo/zcu102_led_demo.runs/impl_1/top_led_demo.bit

if {![file exists $bitfile]} {
    puts "ERROR: bitstream not found, run build_bitstream.tcl first"
    exit 1
}

connect_hw_server
open_hw_target

set dev [lindex [get_hw_devices] 0]
puts "INFO: target device: $dev"

set_property PROGRAM.FILE $bitfile $dev
program_hw_devices $dev

puts "INFO: done. LED behavior: SW0=mode, SW1=speed, center button=reset"
close_hw_target
disconnect_hw_server
