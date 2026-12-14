// Q16.16 SiLU with a 4097-point LUT over [-8,8] and linear interpolation.
// Outside the table the function is clamped: x>8 -> x, x<-8 -> 0.
module hb_silu (
  input  logic                 clk,
  input  logic                 rst_n,
  input  logic                 in_valid,
  input  logic signed [31:0]   in_data,
  input  logic                 in_last,
  output logic                 out_valid,
  output logic signed [31:0]   out_data,
  output logic                 out_last,
  input  logic                 lut_we,
  input  logic [12:0]          lut_addr,
  input  logic signed [31:0]   lut_data
);

  localparam logic signed [31:0] LIM = 32'sd524288;  // 8 * 2^16

  logic signed [31:0] lut [0:4096];

  logic v0, v1;
  logic last0, last1;
  logic signed [31:0] x0, x1;
  logic [11:0] idx0;
  logic [7:0] frac0, frac1;
  logic special_hi0, special_lo0, special_hi1, special_lo1;
  logic signed [31:0] l0, l1;
  logic signed [63:0] interp;
  logic [20:0] u;

  always_ff @(posedge clk) begin
    if (lut_we) lut[lut_addr] <= lut_data;

    v0 <= in_valid;
    last0 <= in_last;
    x0 <= in_data;
    if (in_data >= LIM) begin
      special_hi0 <= 1'b1;
      special_lo0 <= 1'b0;
      idx0 <= '0;
      frac0 <= '0;
    end else if (in_data <= -LIM) begin
      special_hi0 <= 1'b0;
      special_lo0 <= 1'b1;
      idx0 <= '0;
      frac0 <= '0;
    end else begin
      u = in_data + LIM;
      special_hi0 <= 1'b0;
      special_lo0 <= 1'b0;
      idx0 <= u[19:8];
      frac0 <= u[7:0];
    end

    v1 <= v0;
    last1 <= last0;
    x1 <= x0;
    frac1 <= frac0;
    special_hi1 <= special_hi0;
    special_lo1 <= special_lo0;
    l0 <= lut[idx0];
    l1 <= lut[idx0 + 1'b1];

    out_valid <= v1;
    out_last <= last1;
    if (special_hi1) begin
      out_data <= x1;
    end else if (special_lo1) begin
      out_data <= '0;
    end else begin
      interp = ($signed(l1) - $signed(l0)) * $signed({1'b0, frac1});
      out_data <= l0 + (interp >>> 8);
    end
  end

endmodule
