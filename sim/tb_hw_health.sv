//------------------------------------------------------------------------------
// tb_hw_health.sv —— hw_health IP 的 AXI4-Lite 主机 BFM + 自检查测试
//
// 验证：ID 读值 / SCRATCH 读写 / 心跳使能与推进 / 故障注入停跳 /
//       强制错误锁存 / W1C 清除 / LED 行为
// 用小分频参数（HB_DIV_BITS=4，每 16 拍 +1）加速仿真。
//------------------------------------------------------------------------------
`timescale 1ns / 1ps

module tb_hw_health;

    localparam real CLK_PERIOD = 8.0;     // 125 MHz
    localparam int  DIV_BITS   = 4;       // 心跳每 16 拍 +1

    reg         aclk = 1'b0;
    reg         aresetn = 1'b0;

    reg  [4:0]  awaddr = 0;
    reg         awvalid = 0;
    wire        awready;
    reg  [31:0] wdata = 0;
    reg  [3:0]  wstrb = 0;
    reg         wvalid = 0;
    wire        wready;
    wire [1:0]  bresp;
    wire        bvalid;
    reg         bready = 0;
    reg  [4:0]  araddr = 0;
    reg         arvalid = 0;
    wire        arready;
    wire [31:0] rdata;
    wire [1:0]  rresp;
    wire        rvalid;
    reg         rready = 0;

    wire [1:0]  led;

    int pass = 0;
    int fail = 0;

    hw_health #(
        .ID_VALUE    (32'h4857_4831),
        .HB_DIV_BITS (DIV_BITS)
    ) dut (
        .aclk(aclk), .aresetn(aresetn),
        .s_axi_awaddr(awaddr), .s_axi_awvalid(awvalid), .s_axi_awready(awready),
        .s_axi_wdata(wdata),  .s_axi_wstrb(wstrb),
        .s_axi_wvalid(wvalid), .s_axi_wready(wready),
        .s_axi_bresp(bresp),  .s_axi_bvalid(bvalid), .s_axi_bready(bready),
        .s_axi_araddr(araddr), .s_axi_arvalid(arvalid), .s_axi_arready(arready),
        .s_axi_rdata(rdata),  .s_axi_rresp(rresp),
        .s_axi_rvalid(rvalid), .s_axi_rready(rready),
        .led(led)
    );

    always #(CLK_PERIOD/2.0) aclk = ~aclk;

    // ---------------- AXI4-Lite 主机任务 ----------------
    task automatic axi_write(input [4:0] a, input [31:0] d);
        int got_a, got_d;
        begin
            @(posedge aclk);
            awaddr <= a;  awvalid <= 1'b1;
            wdata  <= d;  wstrb  <= 4'hF;  wvalid <= 1'b1;
            bready <= 1'b1;
            got_a = 0;  got_d = 0;
            while (!got_a || !got_d) begin
                @(posedge aclk);
                if (awvalid && awready) begin awvalid <= 1'b0; got_a = 1; end
                if (wvalid  && wready)  begin wvalid  <= 1'b0; got_d = 1; end
            end
            while (!bvalid) @(posedge aclk);
            @(posedge aclk);          // 响应完成拍
            bready <= 1'b0;
            if (bresp !== 2'b00) begin
                fail++; $display("[FAIL] write 0x%0h bad resp: %b", a, bresp);
            end
        end
    endtask

    task automatic axi_read(input [4:0] a, output [31:0] d);
        begin
            @(posedge aclk);
            araddr <= a;  arvalid <= 1'b1;  rready <= 1'b1;
            while (!(arvalid && arready)) @(posedge aclk);
            arvalid <= 1'b0;
            while (!(rvalid && rready)) @(posedge aclk);
            d = rdata;
            @(posedge aclk);
            rready <= 1'b0;
            if (rresp !== 2'b00) begin
                fail++; $display("[FAIL] read 0x%0h bad resp: %b", a, rresp);
            end
        end
    endtask

    task automatic check32(input [31:0] got, input [31:0] exp, input string name);
        if (got === exp) begin
            pass++; $display("[PASS] %-22s = 0x%08h", name, got);
        end else begin
            fail++; $display("[FAIL] %-22s = 0x%08h (expected 0x%08h)", name, got, exp);
        end
    endtask

    // 寄存器偏移（5 位地址空间，最大 0x14）
    localparam [4:0] R_ID = 5'h0, R_CTRL = 5'h4, R_STATUS = 5'h8,
                     R_HB  = 5'hC, R_INJ  = 5'h10, R_SCR  = 5'h14;

    reg [31:0] d, hb1, hb2;
    reg        l0a;
    int        toggled;

    initial begin
        // ---- 复位 ----
        repeat (5) @(posedge aclk);
        aresetn = 1'b1;
        repeat (2) @(posedge aclk);

        // ---- 1. ID ----
        axi_read(R_ID, d);
        check32(d, 32'h48574831, "ID");

        // ---- 2. SCRATCH 读写 ----
        axi_write(R_SCR, 32'hDEADBEEF);
        axi_read(R_SCR, d);
        check32(d, 32'hDEADBEEF, "SCRATCH readback");

        // ---- 3. 复位默认：心跳未使能 ----
        axi_read(R_STATUS, d);
        check32(d & 32'h1, 32'h0, "hb stopped after rst");

        // ---- 4. 使能心跳，计数推进 ----
        axi_write(R_CTRL, 32'h5);            // hb_en | led_en
        axi_read(R_STATUS, d);
        check32(d & 32'h1, 32'h1, "hb running");
        repeat (40) @(posedge aclk);
        axi_read(R_HB, hb1);
        repeat (40) @(posedge aclk);
        axi_read(R_HB, hb2);
        if (hb2 > hb1) begin
            pass++; $display("[PASS] %-22s %0d -> %0d", "hb advancing", hb1, hb2);
        end else begin
            fail++; $display("[FAIL] hb not advancing: %0d -> %0d", hb1, hb2);
        end

        // ---- 5. 注入停跳故障：心跳冻结 ----
        axi_write(R_INJ, 32'h1);             // stall
        axi_read(R_STATUS, d);
        check32(d & 32'h1, 32'h0, "hb stalled by inject");
        axi_read(R_HB, hb1);
        repeat (64) @(posedge aclk);
        axi_read(R_HB, hb2);
        check32(hb2, hb1, "hb count frozen");

        // ---- 6. 强制错误：锁存 + LED[1] ----
        axi_write(R_INJ, 32'h3);             // stall + force_err
        axi_read(R_STATUS, d);
        check32(d & 32'h6, 32'h6, "err latched+inject act");
        if (led[1] === 1'b1) begin
            pass++; $display("[PASS] %-22s = 1", "error LED on");
        end else begin
            fail++; $display("[FAIL] error LED not on");
        end

        // ---- 7. 解除注入 + W1C 清除 ----
        axi_write(R_INJ, 32'h0);
        axi_write(R_CTRL, 32'h7);            // hb_en | err_clear | led_en
        axi_write(R_CTRL, 32'h5);            // 清除 W1C 位
        axi_read(R_STATUS, d);
        check32(d & 32'h3, 32'h1, "recovered, no error");
        if (led[1] === 1'b0) begin
            pass++; $display("[PASS] %-22s = 0", "error LED off");
        end else begin
            fail++; $display("[FAIL] error LED not off");
        end

        // ---- 8. 心跳 LED 闪烁（40 拍窗口内检测到翻转即可）----
        l0a = led[0];
        toggled = 0;
        repeat (40) @(posedge aclk) begin
            if (led[0] !== l0a) toggled = 1;
        end
        if (toggled) begin
            pass++; $display("[PASS] %-22s toggled", "heartbeat LED blink");
        end else begin
            fail++; $display("[FAIL] heartbeat LED static");
        end

        $display("======================================");
        if (fail == 0)
            $display("SIM PASSED: PASS=%0d FAIL=%0d", pass, fail);
        else
            $display("SIM FAILED: PASS=%0d FAIL=%0d", pass, fail);
        $display("======================================");
        $finish;
    end

    initial begin
        #1_000_000;
        $display("[FAIL] watchdog timeout");
        $finish;
    end

endmodule
