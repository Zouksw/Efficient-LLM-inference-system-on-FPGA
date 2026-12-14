`timescale 1ns/1ps
// ---------------------------------------------------------------------------
// tb_axi_slave -- simple AXI4 read slave used by the PL testbenches.
// One outstanding AR, INCR bursts, 16-byte beats, deterministic payload that
// is a pure function of the beat address.  STALL=1 inserts a one-cycle R
// bubble after every fourth beat.
// ---------------------------------------------------------------------------
module tb_axi_slave #(
  parameter bit STALL = 1'b0
)(
  input  logic         clk,
  input  logic         rst_n,
  input  logic         s_arvalid,
  output logic         s_arready,
  input  logic [31:0]  s_araddr,
  input  logic [7:0]   s_arlen,
  input  logic [2:0]   s_arsize,
  input  logic [1:0]   s_arburst,
  output logic         s_rvalid,
  input  logic         s_rready,
  output logic [127:0] s_rdata,
  output logic         s_rlast
);

  logic        active;
  logic [31:0] base;
  logic [7:0]  len;
  logic [8:0]  beat;
  logic [1:0]  stall;

  function automatic logic [127:0] payload(input logic [31:0] a);
    payload = {a ^ 32'hDEAD_BEEF,
               ~a,
               a + 32'h0101_0101,
               a};
  endfunction

  assign s_arready = ~active;
  assign s_rvalid  = active && (stall == 2'd0);
  assign s_rdata   = payload(base + {24'd0, beat[7:0]} * 32'd16);
  assign s_rlast   = active && (beat[7:0] == len);

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      active <= 1'b0;
      base   <= '0;
      len    <= '0;
      beat   <= '0;
      stall  <= '0;
    end else if (s_arvalid && s_arready) begin
      active <= 1'b1;
      base   <= s_araddr;
      len    <= s_arlen;
      beat   <= '0;
      stall  <= '0;
    end else if (active) begin
      if (stall != 2'd0) begin
        stall <= stall - 2'd1;
      end else if (s_rvalid && s_rready) begin
        if (beat[7:0] == len) begin
          active <= 1'b0;
        end else begin
          beat  <= beat + 9'd1;
          stall <= (STALL && (beat[1:0] == 2'd3)) ? 2'd1 : 2'd0;
        end
      end
    end
  end

endmodule
