#------------------------------------------------------------------------------
# ZCU102 (Rev 1.0 / 1.1) 约束文件 —— LED 闪烁/流水灯示例
#
# 引脚来源：与官方 Master XDC（RDF0405）及 corundum 开源项目
#          (fpga/mqnic/ZCU102) 交叉核对。
# 若你的板卡版本不同，请以 AMD 官网下载的 Master XDC 为准。
#------------------------------------------------------------------------------

## 125 MHz 差分系统时钟
set_property -dict {LOC G21 IOSTANDARD LVDS_25} [get_ports sys_clk_p]
set_property -dict {LOC F21 IOSTANDARD LVDS_25} [get_ports sys_clk_n]
create_clock -period 8.000 -name sys_clk -waveform {0.000 4.000} [get_ports sys_clk_p]

## 8 个 GPIO LED（3.3 V bank）
set_property -dict {LOC AG14 IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8} [get_ports {led[0]}]
set_property -dict {LOC AF13 IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8} [get_ports {led[1]}]
set_property -dict {LOC AE13 IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8} [get_ports {led[2]}]
set_property -dict {LOC AJ14 IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8} [get_ports {led[3]}]
set_property -dict {LOC AJ15 IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8} [get_ports {led[4]}]
set_property -dict {LOC AH13 IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8} [get_ports {led[5]}]
set_property -dict {LOC AH14 IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8} [get_ports {led[6]}]
set_property -dict {LOC AL12 IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8} [get_ports {led[7]}]

## 中心按键（按下为高电平）→ 复位
set_property -dict {LOC AG13 IOSTANDARD LVCMOS33} [get_ports btn_c]

## 拨码开关（高电平为 ON）
set_property -dict {LOC AN14 IOSTANDARD LVCMOS33} [get_ports sw_mode]
set_property -dict {LOC AP14 IOSTANDARD LVCMOS33} [get_ports sw_speed]

#------------------------------------------------------------------------------
# 完整引脚参考（本设计未使用；需要时在顶层加端口并取消对应约束）
#------------------------------------------------------------------------------
## 其余 4 个按键：上=AG15  下=AE15  左=AF15  右=AE14（均为 LVCMOS33，按下为高）
## 其余拨码开关 sw[7:2]：AM14 AN13 AN12 AP12 AL13 AK13（均为 LVCMOS33）
## PL 侧 UART（USB-UART 复用）：txd=F13 rxd=E13（LVCMOS33）
## USER_SI570 可编程时钟（默认 300 MHz）：p=AL8 n=AL7，DIFF_SSTL12，
##   create_clock -period 3.333 [get_ports clk_user_si570_p]
#------------------------------------------------------------------------------
