// Fixed-point scale + residual for one W4 projection.
//
// Host supplies, per (output, group), scale_q = round(weight_scale * sx * 2^E)
// and the global E.  The block computes
//   y_q16[o] = (sum_g dot[o,g] * scale_q[o,g]) >>> (E-16) + resid_q16[o]
// so the existing g128 W4 format is preserved.  E is chosen by the host so
// scale_q fits in 32 bits and the 64-bit accumulator is safe.
module hb_scale_resid #(
  parameter int N = 4096,
  parameter int G = 32,
  parameter int AW = $clog2(N),
  parameter int GW = $clog2(G),
  parameter int DW = $clog2(N*G)
)(
  input  logic                 clk,
  input  logic                 rst_n,
  input  logic                 start,
  input  logic [7:0]           scale_shift,
  input  logic                 dot_we,
  input  logic [DW-1:0]        dot_addr,
  input  logic signed [47:0]   dot_data,
  input  logic                 scl_we,
  input  logic [DW-1:0]        scl_addr,
  input  logic signed [31:0]   scl_data,
  input  logic                 r_we,
  input  logic [AW-1:0]        r_addr,
  input  logic signed [31:0]   r_data,
  output logic                 busy,
  output logic                 done,
  input  logic [AW-1:0]        y_addr,
  output logic signed [31:0]   y_data
);

  logic signed [47:0] dot_mem [0:N*G-1];
  logic signed [31:0] scl_mem [0:N*G-1];
  logic signed [31:0] r_mem   [0:N-1];
  logic signed [31:0] y_mem   [0:N-1];

  logic [AW-1:0] o;
  logic [GW-1:0] g;
  logic signed [47:0] dot_q;
  logic signed [31:0] scl_q, r_q;
  logic signed [63:0] prod, acc, shifted, y_val;

  typedef enum logic [2:0] { S_IDLE, S_ADDR, S_MAC, S_SHIFT, S_DONE } state_t;
  state_t state;

  logic y_we;
  logic [AW-1:0] y_waddr;
  logic signed [31:0] y_wdata;

  always_ff @(posedge clk) begin
    if (dot_we) dot_mem[dot_addr] <= dot_data;
    if (scl_we) scl_mem[scl_addr] <= scl_data;
    if (r_we)   r_mem[r_addr] <= r_data;
    if (y_we)   y_mem[y_waddr] <= y_wdata;
    y_data <= y_mem[y_addr];
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state <= S_IDLE;
      busy <= 1'b0;
      done <= 1'b0;
      o <= '0;
      g <= '0;
      acc <= '0;
      y_we <= 1'b0;
      dot_q <= '0;
      scl_q <= '0;
      r_q <= '0;
    end else begin
      y_we <= 1'b0;
      case (state)
        S_IDLE: begin
          done <= 1'b0;
          busy <= 1'b0;
          if (start) begin
            busy <= 1'b1;
            acc <= '0;
            o <= '0;
            g <= '0;
            state <= S_ADDR;
          end
        end
        S_ADDR: begin
          dot_q <= dot_mem[o*G + g];
          scl_q <= scl_mem[o*G + g];
          if (g == '0) r_q <= r_mem[o];
          state <= S_MAC;
        end
        S_MAC: begin
          prod = dot_q * scl_q;
          acc <= acc + prod;
          if (g == G-1) begin
            state <= S_SHIFT;
          end else begin
            g <= g + 1'b1;
            state <= S_ADDR;
          end
        end
        S_SHIFT: begin
          if (scale_shift >= 8'd16) shifted = acc >>> (scale_shift - 8'd16);
          else                      shifted = acc <<< (8'd16 - scale_shift);
          y_val = shifted + r_q;
          y_we <= 1'b1;
          y_waddr <= o;
          y_wdata <= y_val[31:0];
          if (o == N-1) begin
            state <= S_DONE;
          end else begin
            o <= o + 1'b1;
            g <= '0;
            acc <= '0;
            state <= S_ADDR;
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
