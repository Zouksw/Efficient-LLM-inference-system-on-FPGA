//------------------------------------------------------------------------------
// tb_led_ctrl.sv —— led_ctrl 的自检查测试平台（SystemVerilog，xsim 运行）
//
// 用小计数参数（CNT_SLOW=8, CNT_FAST=2）缩短仿真时间，
// 验证：复位值、全闪翻转、快速档切换、流水灯移位、再次复位。
// 结束时打印 PASS/FAIL 统计，全部通过才算成功。
//------------------------------------------------------------------------------
`timescale 1ns / 1ps

module tb_led_ctrl;

    localparam real  CLK_PERIOD = 8.0;   // 125 MHz
    localparam int   CNT_SLOW   = 8;
    localparam int   CNT_FAST   = 2;

    reg        clk   = 1'b0;
    reg        rst   = 1'b1;
    reg        mode  = 1'b0;
    reg        speed = 1'b0;
    wire [7:0] led;

    int pass = 0;
    int fail = 0;

    always #(CLK_PERIOD/2.0) clk = ~clk;

    led_ctrl #(
        .CNT_SLOW (CNT_SLOW),
        .CNT_FAST (CNT_FAST)
    ) dut (
        .clk   (clk),
        .rst   (rst),
        .mode  (mode),
        .speed (speed),
        .led   (led)
    );

    task automatic check(input logic [7:0] exp, input string name);
        if (led === exp) begin
            pass++;
            $display("[PASS] %-18s led=%b", name, led);
        end else begin
            fail++;
            $display("[FAIL] %-18s led=%b  (expected %b)", name, led, exp);
        end
    endtask

    initial begin
        // ---- 复位 ----
        repeat (4) @(posedge clk);
        rst = 1'b0;
        @(posedge clk);
        check(8'h01, "reset value");

        // ---- 模式 0 慢速全闪：等第一次 tick（led 取反为 FE）----
        wait (led === 8'hFE);
        $display("[INFO] slow blink: first toggle reached");
        check(8'hFE, "blink toggle #1");

        // ---- 切快速档：翻转节奏加快 ----
        speed = 1'b1;
        wait (led === 8'h01);
        check(8'h01, "blink toggle #2 fast");

        // ---- 切流水模式：单 bit 循环左移 ----
        mode  = 1'b1;
        speed = 1'b0;
        wait (led === 8'h02);
        check(8'h02, "chaser step 1");
        wait (led === 8'h04);
        check(8'h04, "chaser step 2");

        // ---- 再次复位 ----
        @(posedge clk);
        rst = 1'b1;
        repeat (3) @(posedge clk);
        check(8'h01, "re-reset value");
        rst = 1'b0;

        $display("======================================");
        if (fail == 0)
            $display("SIM PASSED: PASS=%0d FAIL=%0d", pass, fail);
        else
            $display("SIM FAILED: PASS=%0d FAIL=%0d", pass, fail);
        $display("======================================");
        $finish;
    end

    // ---- 看门狗：超时视为失败 ----
    initial begin
        #1_000_000;   // 1 ms 仿真时间，远大于全部场景所需
        $display("[FAIL] watchdog timeout");
        $finish;
    end

endmodule
