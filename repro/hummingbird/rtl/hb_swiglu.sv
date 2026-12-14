// RTL SwiGLU: silu(gate) * up, Q16.16 in / Q16.16 out.
//
// hb_silu has a three-cycle pipeline.  The up stream is delayed by the same
// three cycles, then the product is captured on the edge where hb_silu's
// result becomes valid.
module hb_swiglu (
  input  logic                 clk,
  input  logic                 rst_n,
  input  logic                 in_valid,
  input  logic signed [31:0]   in_gate,
  input  logic signed [31:0]   in_up,
  input  logic                 in_last,
  output logic                 out_valid,
  output logic signed [31:0]   out_data,
  output logic                 out_last,
  input  logic                 lut_we,
  input  logic [12:0]          lut_addr,
  input  logic signed [31:0]   lut_data
);

  logic silu_valid, silu_last;
  logic signed [31:0] silu_data;
  logic signed [31:0] up_pipe [0:2];
  logic signed [63:0] prod64;

  hb_silu u_silu (
    .clk(clk),
    .rst_n(rst_n),
    .in_valid(in_valid),
    .in_data(in_gate),
    .in_last(in_last),
    .out_valid(silu_valid),
    .out_data(silu_data),
    .out_last(silu_last),
    .lut_we(lut_we),
    .lut_addr(lut_addr),
    .lut_data(lut_data)
  );

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      up_pipe[0] <= '0;
      up_pipe[1] <= '0;
      up_pipe[2] <= '0;
      out_valid <= 1'b0;
      out_data <= '0;
      out_last <= 1'b0;
    end else begin
      up_pipe[0] <= in_up;
      up_pipe[1] <= up_pipe[0];
      up_pipe[2] <= up_pipe[1];

      out_valid <= silu_valid;
      out_last <= silu_last;
      prod64 = silu_data * up_pipe[2];
      out_data <= prod64 >>> 16;
    end
  end

endmodule
