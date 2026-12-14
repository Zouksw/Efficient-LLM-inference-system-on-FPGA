// Q16.16 RMSNorm with a 1536-entry rsqrt LUT over [1,4).
//
// x and weight are Q16.16.  The sum of squares is Q32.32; the mean is
// normalised to m in [1,4) with an even exponent e, then
//   1/sqrt(mean) = rsqrt_lut(m) * 2^(-e/2).
// The LUT is loaded through lut_we/lut_addr/lut_data so the testbench and the
// host generator own the table contents.
module hb_rmsnorm #(
  parameter int N = 4096,
  parameter int AW = $clog2(N),
  parameter int LOG2N = $clog2(N)
)(
  input  logic                 clk,
  input  logic                 rst_n,
  input  logic                 start,
  input  logic                 x_we,
  input  logic [AW-1:0]        x_addr,
  input  logic signed [31:0]   x_data,
  input  logic                 w_we,
  input  logic [AW-1:0]        w_addr,
  input  logic signed [31:0]   w_data,
  input  logic                 lut_we,
  input  logic [10:0]          lut_addr,
  input  logic signed [31:0]   lut_data,
  output logic                 busy,
  output logic                 done,
  input  logic [AW-1:0]        y_addr,
  output logic signed [31:0]   y_data
);

  localparam logic [63:0] EPS_Q32 = 64'd4295;  // 1e-6 * 2^32

  logic signed [31:0] x_mem [0:N-1];
  logic signed [31:0] w_mem [0:N-1];
  logic signed [31:0] y_mem [0:N-1];
  logic signed [31:0] lut   [0:1535];

  logic [95:0] sum_sq;
  logic [63:0] mean_eps;
  logic [63:0] m_q16;
  logic [10:0] lut_idx;
  logic signed [31:0] lut_q;
  logic signed [31:0] rsqrt_q;
  (* keep = "true" *) logic signed [31:0] x_q;
  (* keep = "true" *) logic signed [31:0] w_q;
  logic signed [63:0] sq64;
  logic signed [63:0] prod_q;
  logic signed [63:0] norm_q_r;
  logic signed [63:0] y_prod;
  logic signed [7:0]  ee_q;

  integer k, er, ee, sh;
  always_comb begin
    k = 0;
    for (int i = 0; i < 64; i++) begin
      if (mean_eps[i]) k = i;
    end
    er = k - 32;
    ee = (er % 2 == 0) ? er : er - 1;
    sh = ee + 16;
    if (mean_eps == 64'd0) begin
      m_q16 = 64'd65536;
    end else if (sh >= 0) begin
      m_q16 = mean_eps >> sh;
    end else begin
      m_q16 = mean_eps << (-sh);
    end
    lut_idx = (m_q16[17:0] - 18'd65536) >> 7;
  end

  typedef enum logic [3:0] {
    S_IDLE, S_SUM_RD, S_SUM_MUL, S_SUM_ACC, S_MEAN, S_RSQ_RD, S_NORM_RD,
    S_NORM_MUL, S_NORM_SHIFT, S_NORM_MUL2, S_NORM_WR, S_DONE
  } state_t;
  state_t state;
  logic [AW-1:0] idx;
  logic [AW-1:0] idx_q;

  logic y_we;
  logic [AW-1:0] y_waddr;
  logic signed [31:0] y_wdata;

  always_ff @(posedge clk) begin
    if (x_we)   x_mem[x_addr] <= x_data;
    if (w_we)   w_mem[w_addr] <= w_data;
    if (lut_we) lut[lut_addr] <= lut_data;
    if (y_we)   y_mem[y_waddr] <= y_wdata;
    y_data <= y_mem[y_addr];
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state <= S_IDLE;
      busy <= 1'b0;
      done <= 1'b0;
      sum_sq <= '0;
      idx <= '0;
      idx_q <= '0;
      y_we <= 1'b0;
      ee_q <= '0;
      rsqrt_q <= '0;
      prod_q <= '0;
      norm_q_r <= '0;
      y_prod <= '0;
    end else begin
      y_we <= 1'b0;
      case (state)
        S_IDLE: begin
          done <= 1'b0;
          busy <= 1'b0;
          if (start) begin
            busy <= 1'b1;
            sum_sq <= '0;
            idx <= '0;
            state <= S_SUM_RD;
          end
        end
        S_SUM_RD: begin
          x_q <= x_mem[idx];
          idx_q <= idx;
          state <= S_SUM_MUL;
        end
        S_SUM_MUL: begin
          sq64 <= x_q * x_q;
          state <= S_SUM_ACC;
        end
        S_SUM_ACC: begin
          sum_sq <= sum_sq + sq64;
          if (idx_q == N-1) begin
            state <= S_MEAN;
          end else begin
            idx <= idx_q + 1'b1;
            state <= S_SUM_RD;
          end
        end
        S_MEAN: begin
          mean_eps <= (sum_sq[63:0] >> LOG2N) + EPS_Q32;
          state <= S_RSQ_RD;
        end
        S_RSQ_RD: begin
          ee_q <= ee[7:0];
          lut_q <= lut[lut_idx];
          idx <= '0;
          state <= S_NORM_RD;
        end
        S_NORM_RD: begin
          // The LUT read is registered above, so rsqrt_q is formed here from
          // the previous cycle's lut_q and ee_q.
          if (ee_q >= 0) rsqrt_q <= lut_q >>> (ee_q / 2);
          else           rsqrt_q <= lut_q <<< ((-ee_q) / 2);
          x_q <= x_mem[idx];
          w_q <= w_mem[idx];
          idx_q <= idx;
          state <= S_NORM_MUL;
        end
        S_NORM_MUL: begin
          prod_q <= x_q * rsqrt_q;
          state <= S_NORM_SHIFT;
        end
        S_NORM_SHIFT: begin
          norm_q_r <= prod_q >>> 16;
          state <= S_NORM_MUL2;
        end
        S_NORM_MUL2: begin
          y_prod <= norm_q_r * w_q;
          state <= S_NORM_WR;
        end
        S_NORM_WR: begin
          y_we <= 1'b1;
          y_waddr <= idx_q;
          y_wdata <= y_prod[47:16];
          if (idx_q == N-1) begin
            state <= S_DONE;
          end else begin
            idx <= idx_q + 1'b1;
            state <= S_NORM_RD;
          end
        end
        S_DONE: begin
          busy <= 1'b0;
          done <= 1'b1;
          state <= S_IDLE;
        end
        default: state <= S_IDLE;
      endcase
    end
  end

endmodule
