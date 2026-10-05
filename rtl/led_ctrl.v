//------------------------------------------------------------------------------
// led_ctrl.v —— LED 闪烁/流水灯控制核（纯 RTL，可复用）
//
// 功能：
//   mode  = 0 : 8 个 LED 整体取反闪烁
//   mode  = 1 : 单个 LED 循环左移流水
//   speed = 0 : 慢速（tick 周期 = CNT_SLOW 个时钟）
//   speed = 1 : 快速（tick 周期 = CNT_FAST 个时钟）
//
// 复位为同步复位（高有效），复位值 led = 8'h01 保证流水灯有种子位。
// 仿真时把 CNT_SLOW/CNT_FAST 改小即可快速验证（见 sim/tb_led_ctrl.sv）。
//------------------------------------------------------------------------------
`timescale 1ns / 1ps

module led_ctrl #(
    parameter CNT_SLOW = 62_500_000,   // 125 MHz 下 0.5 s → 全闪 1 Hz
    parameter CNT_FAST = 15_625_000    // 125 MHz 下 0.125 s → 全闪 4 Hz
)(
    input  wire       clk,             // 系统时钟
    input  wire       rst,             // 同步复位，高有效
    input  wire       mode,            // 0=全闪 1=流水
    input  wire       speed,           // 0=慢 1=快
    output reg  [7:0] led
);

    // 计数器位宽（要求 CNT_SLOW >= CNT_FAST >= 2）
    localparam WIDTH = $clog2(CNT_SLOW);

    reg  [WIDTH-1:0] cnt;
    wire [WIDTH-1:0] term = speed ? (CNT_FAST - 1) : (CNT_SLOW - 1);
    wire             tick = (cnt == term);

    always @(posedge clk) begin
        if (rst) begin
            cnt <= {WIDTH{1'b0}};
            led <= 8'h01;
        end else begin
            cnt <= tick ? {WIDTH{1'b0}} : cnt + 1'b1;
            if (tick) begin
                if (mode)
                    led <= {led[6:0], led[7]};   // 循环左移：流水灯
                else
                    led <= ~led;                 // 整体取反：全闪
            end
        end
    end

endmodule
