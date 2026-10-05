//------------------------------------------------------------------------------
// top_led_demo.v —— ZCU102 流程 A 示例顶层（纯 PL，不涉及 PS）
//
// 板级连接（引脚见 constraints/zcu102_led.xdc）：
//   sys_clk_p/n : 125 MHz 差分系统时钟（G21/F21）
//   btn_c       : 中心按键（按下为高电平）→ 复位
//   sw_mode     : SW0 拨码，0=全部闪烁 1=流水灯
//   sw_speed    : SW1 拨码，0=慢速(1 Hz) 1=快速(4 Hz)
//   led[7:0]    : 8 个 GPIO LED
//------------------------------------------------------------------------------
`timescale 1ns / 1ps

module top_led_demo (
    input  wire       sys_clk_p,
    input  wire       sys_clk_n,
    input  wire       btn_c,
    input  wire       sw_mode,
    input  wire       sw_speed,
    output wire [7:0] led
);

    // 差分时钟转单端
    // 注：ZCU102 的 125 MHz 时钟 bank 为 LVDS_25，不支持片上差分终端
    //     （DRC PORTPROP-6），按官方 Master XDC 不启用 DIFF_TERM
    wire clk;
    IBUFDS #(
        .DIFF_TERM ("FALSE"),
        .IOSTANDARD("LVDS_25")
    ) u_ibufds_clk (
        .I  (sys_clk_p),
        .IB (sys_clk_n),
        .O  (clk)
    );

    // 按键两级同步，生成同步复位（上电初值 2'b11，保证先处于复位态）
    reg [1:0] rst_sync = 2'b11;
    always @(posedge clk) begin
        rst_sync <= {rst_sync[0], btn_c};
    end
    wire rst = rst_sync[1];

    led_ctrl #(
        .CNT_SLOW (62_500_000),   // 125 MHz / 62.5e6 = 0.5 s 翻转一次
        .CNT_FAST (15_625_000)    // 0.125 s 翻转一次
    ) u_led_ctrl (
        .clk   (clk),
        .rst   (rst),
        .mode  (sw_mode),
        .speed (sw_speed),
        .led   (led)
    );

endmodule
