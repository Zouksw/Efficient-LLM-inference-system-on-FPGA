// Simple dual-port probability scratch: one full-word write port, one read
// port.  Kept in its own module so Vivado reliably maps it to a block/Ultra
// RAM instead of distributed LUTRAM.
`timescale 1ns/1ps

module hb_prob_ram #(
  parameter int DEPTH = 4096,
  parameter int WIDTH = 64
) (
  input  logic clk,
  input  logic we,
  input  logic [$clog2(DEPTH)-1:0] waddr,
  input  logic [WIDTH-1:0] wdata,
  input  logic re,
  input  logic [$clog2(DEPTH)-1:0] raddr,
  output logic [WIDTH-1:0] rdata
);

`ifdef HB_URAM
  (* ram_style = "ultra" *)
`else
  (* ram_style = "block" *)
`endif
  logic [WIDTH-1:0] mem [0:DEPTH-1];

  always_ff @(posedge clk) begin
    if (we) begin
      mem[waddr] <= wdata;
    end
  end

  always_ff @(posedge clk) begin
    if (re) begin
      rdata <= mem[raddr];
    end
  end

endmodule
