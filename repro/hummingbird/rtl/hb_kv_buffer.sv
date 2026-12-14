// Hummingbird KV buffer: 16 URAM banks, one KV head, 4096 x 128 INT8.
// K and V share the banks; kv_sel is a phase tag, never a second storage copy.
`timescale 1ns/1ps

module hb_kv_buffer #(
  parameter int CTX = 4096,
  parameter int DIM = 128
) (
  input  logic clk,
  input  logic kv_sel,            // 0 = K phase, 1 = V phase
  input  logic we,
  input  logic [$clog2(CTX)-1:0] addr,
  input  logic [DIM*8-1:0] wdata,
  input  logic re,
  input  logic [$clog2(CTX)-1:0] raddr,
  output logic [DIM*8-1:0] rdata,
  output logic k_resident,
  output logic v_resident
);

  localparam int BANKS = 16;
  localparam int BANK_W = 64;
  localparam int ADDR_W = $clog2(CTX);

  /* verilator lint_off UNUSEDSIGNAL */
  logic [BANKS-1:0][BANK_W-1:0] bank_rdata;
  /* verilator lint_on UNUSEDSIGNAL */

  genvar b;
  generate
    for (b = 0; b < BANKS; b++) begin : g_bank
`ifdef HB_URAM
      (* ram_style = "ultra" *)
`else
      (* ram_style = "block" *)
`endif
      logic [BANK_W-1:0] mem [0:CTX-1];
      always_ff @(posedge clk) begin
        if (we) begin
          mem[addr] <= wdata[b*BANK_W +: BANK_W];
        end
        if (re) begin
          bank_rdata[b] <= mem[raddr];
        end
      end
    end
  endgenerate

  always_comb begin
    for (int i = 0; i < BANKS; i++) begin
      rdata[i*BANK_W +: BANK_W] = bank_rdata[i];
    end
  end

  assign k_resident = ~kv_sel;
  assign v_resident = kv_sel;

endmodule
