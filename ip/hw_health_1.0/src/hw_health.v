//------------------------------------------------------------------------------
// hw_health.v —— ChipDoctor 的"患者" IP：AXI4-Lite 从机健康寄存器组
//
// 寄存器映射（与 chipdoctor/tools/hw_health_map.py 严格一致）：
//   0x00 ID         RO  固定 0x48574831 ("HWH1")
//   0x04 CTRL       RW  bit0 心跳使能  bit1 错误清除(W1C)  bit2 LED 使能
//   0x08 STATUS     RO  bit0 心跳运行  bit1 错误锁存  bit2 故障注入生效
//   0x0C HEARTBEAT  RO  心跳计数器（使能时每 2^HB_DIV_BITS 个时钟 +1）
//   0x10 ERR_INJECT RW  bit0 停止心跳(模拟死机)  bit1 强制错误
//   0x14 SCRATCH    RW  读写测试寄存器
//
// LED: led[0]=心跳闪烁  led[1]=错误指示（常亮）
// 说明：AXI-Lite 32 位访问按整字处理（忽略 wstrb）；RESP 恒为 OKAY。
//------------------------------------------------------------------------------
`timescale 1ns / 1ps

module hw_health #(
    parameter [31:0]   ID_VALUE     = 32'h4857_4831,
    parameter integer  HB_DIV_BITS  = 24          // 125 MHz 下 2^24 ≈ 134ms
)(
    input  wire        aclk,
    input  wire        aresetn,

    // AXI4-Lite 从机接口（4 位地址译码 16 字节空间）
    input  wire [4:0]  s_axi_awaddr,
    input  wire        s_axi_awvalid,
    output wire        s_axi_awready,
    input  wire [31:0] s_axi_wdata,
    input  wire [3:0]  s_axi_wstrb,
    input  wire        s_axi_wvalid,
    output wire        s_axi_wready,
    output wire [1:0]  s_axi_bresp,
    output wire        s_axi_bvalid,
    input  wire        s_axi_bready,
    input  wire [4:0]  s_axi_araddr,
    input  wire        s_axi_arvalid,
    output wire        s_axi_arready,
    output wire [31:0] s_axi_rdata,
    output wire [1:0]  s_axi_rresp,
    output wire        s_axi_rvalid,
    input  wire        s_axi_rready,

    output wire [1:0]  led
);

    // ---------------- 寄存器组 ----------------
    reg        hb_en, led_en, err_latched;
    reg  [1:0] err_inject;
    reg [31:0] scratch;
    reg [31:0] hb_cnt;
    reg [HB_DIV_BITS-1:0] div_cnt;
    reg        hb_blink;

    wire hb_run = hb_en & ~err_inject[0];

    // ---------------- AXI 写通道 ----------------
    reg        got_aw, got_w, bvalid;
    reg  [4:0] aw_addr_q;
    reg [31:0] w_data_q;

    assign s_axi_awready = ~got_aw & ~bvalid;
    assign s_axi_wready  = ~got_w  & ~bvalid;
    assign s_axi_bresp   = 2'b00;                  // 恒 OKAY
    assign s_axi_bvalid  = bvalid;

    // 写效果生效时刻：地址与数据都已锁存且无未完成响应
    wire wr_fire = ~bvalid & got_aw & got_w;

    always @(posedge aclk) begin
        if (!aresetn) begin
            got_aw <= 1'b0;  got_w <= 1'b0;  bvalid <= 1'b0;
            aw_addr_q <= 5'd0;  w_data_q <= 32'd0;
        end else begin
            if (s_axi_awvalid && s_axi_awready) begin
                got_aw <= 1'b1;  aw_addr_q <= s_axi_awaddr;
            end
            if (s_axi_wvalid && s_axi_wready) begin
                got_w <= 1'b1;   w_data_q  <= s_axi_wdata;
            end
            if (wr_fire) begin
                got_aw <= 1'b0;  got_w <= 1'b0;  bvalid <= 1'b1;
            end else if (bvalid && s_axi_bready) begin
                bvalid <= 1'b0;
            end
        end
    end

    // ---------------- AXI 读通道 ----------------
    reg        rvalid;
    reg [31:0] rdata_q;

    assign s_axi_arready = ~rvalid;
    assign s_axi_rvalid  = rvalid;
    assign s_axi_rdata   = rdata_q;
    assign s_axi_rresp   = 2'b00;

    function [31:0] read_mux;
        input [4:0] addr;
        case (addr)
            5'h0:    read_mux = ID_VALUE;
            5'h4:    read_mux = {29'd0, led_en, 1'b0, hb_en};       // bit1 恒 0
            5'h8:    read_mux = {29'd0, err_inject[1], err_latched, hb_run};
            5'hC:    read_mux = hb_cnt;
            5'h10:   read_mux = {30'd0, err_inject};
            5'h14:   read_mux = scratch;
            default: read_mux = 32'd0;
        endcase
    endfunction

    always @(posedge aclk) begin
        if (!aresetn) begin
            rvalid  <= 1'b0;
            rdata_q <= 32'd0;
        end else begin
            if (!rvalid && s_axi_arvalid && s_axi_arready) begin
                rdata_q <= read_mux(s_axi_araddr);
                rvalid  <= 1'b1;
            end else if (rvalid && s_axi_rready) begin
                rvalid <= 1'b0;
            end
        end
    end

    // ---------------- 功能逻辑（与写效果合并在同一时序块，避免多驱动）----
    always @(posedge aclk) begin
        if (!aresetn) begin
            hb_en <= 1'b0;  led_en <= 1'b0;  err_latched <= 1'b0;
            err_inject <= 2'd0;  scratch <= 32'd0;
            div_cnt <= 0;  hb_cnt <= 32'd0;  hb_blink <= 1'b0;
        end else begin
            // 心跳计数（分频 + 计数 + 翻转）
            if (hb_run) begin
                if (div_cnt == {HB_DIV_BITS{1'b1}}) begin
                    div_cnt  <= 0;
                    hb_cnt   <= hb_cnt + 1'b1;
                    hb_blink <= ~hb_blink;
                end else begin
                    div_cnt <= div_cnt + 1'b1;
                end
            end
            // 错误锁存（注入强制错误时置位）
            if (err_inject[1])
                err_latched <= 1'b1;

            // 写通道效果（在同一时钟沿优先生效：清除 > 锁存）
            if (wr_fire) begin
                case (aw_addr_q)
                    5'h4: begin
                        hb_en  <= w_data_q[0];
                        led_en <= w_data_q[2];
                        if (w_data_q[1])
                            err_latched <= 1'b0;        // W1C
                    end
                    5'h10: err_inject <= w_data_q[1:0];
                    5'h14: scratch    <= w_data_q;
                    default: ;                            // RO 地址忽略写
                endcase
            end
        end
    end

    assign led = { led_en & err_latched,      // [1] 错误灯
                   led_en & hb_blink };       // [0] 心跳灯

endmodule
