// One 128-value head: q/k RMSNorm followed by NeoX rotate-half RoPE.
//
// The RMSNorm core is shared; cos/sin are Q16.16 and supplied by the host.
// x/w/cos/sin are loaded through write ports; y is read through y_addr.
module hb_norm_rope #(
  parameter int D = 128,
  parameter int AW = 7,
  parameter int HALF = 64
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
  input  logic                 cos_we,
  input  logic [5:0]           cos_addr,
  input  logic signed [31:0]   cos_data,
  input  logic                 sin_we,
  input  logic [5:0]           sin_addr,
  input  logic signed [31:0]   sin_data,
  input  logic                 lut_we,
  input  logic [10:0]          lut_addr,
  input  logic signed [31:0]   lut_data,
  output logic                 busy,
  output logic                 done,
  input  logic [AW-1:0]        y_addr,
  output logic signed [31:0]   y_data
);

  logic signed [31:0] cos_mem [0:HALF-1];
  logic signed [31:0] sin_mem [0:HALF-1];
  logic signed [31:0] out_mem [0:D-1];

  logic u_start;
  logic u_busy, u_done;
  logic [AW-1:0] u_y_addr;
  logic signed [31:0] u_y_data;

  hb_rmsnorm #(.N(D), .AW(AW), .LOG2N($clog2(D))) u_norm (
    .clk(clk), .rst_n(rst_n), .start(u_start),
    .x_we(x_we), .x_addr(x_addr), .x_data(x_data),
    .w_we(w_we), .w_addr(w_addr), .w_data(w_data),
    .lut_we(lut_we), .lut_addr(lut_addr), .lut_data(lut_data),
    .busy(u_busy), .done(u_done),
    .y_addr(u_y_addr), .y_data(u_y_data)
  );

  always_ff @(posedge clk) begin
    if (cos_we) cos_mem[cos_addr] <= cos_data;
    if (sin_we) sin_mem[sin_addr] <= sin_data;
    y_data <= out_mem[y_addr];
  end

  typedef enum logic [3:0] {
    S_IDLE, S_NORM, S_RD1, S_RD1_WAIT, S_RD1_CAP, S_RD2_WAIT, S_RD2_CAP, S_DONE
  } state_t;
  state_t state;
  logic [5:0] idx;
  logic signed [31:0] cos_q, sin_q;
  logic signed [31:0] y1_q;
  logic signed [63:0] p1, p2;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state <= S_IDLE;
      busy <= 1'b0;
      done <= 1'b0;
      u_start <= 1'b0;
      idx <= '0;
      cos_q <= '0;
      sin_q <= '0;
      y1_q <= '0;
      u_y_addr <= '0;
    end else begin
      case (state)
        S_IDLE: begin
          done <= 1'b0;
          busy <= 1'b0;
          if (start) begin
            u_start <= 1'b1;
            busy <= 1'b1;
            state <= S_NORM;
          end
        end
        S_NORM: begin
          u_start <= 1'b0;
          if (u_done) begin
            idx <= '0;
            state <= S_RD1;
          end
        end
        S_RD1: begin
          u_y_addr <= {1'b0, idx};
          cos_q <= cos_mem[idx];
          sin_q <= sin_mem[idx];
          state <= S_RD1_WAIT;
        end
        S_RD1_WAIT: begin
          state <= S_RD1_CAP;
        end
        S_RD1_CAP: begin
          y1_q <= u_y_data;
          u_y_addr <= {1'b1, idx};
          state <= S_RD2_WAIT;
        end
        S_RD2_WAIT: begin
          state <= S_RD2_CAP;
        end
        S_RD2_CAP: begin
          p1 = y1_q * cos_q - u_y_data * sin_q;
          p2 = u_y_data * cos_q + y1_q * sin_q;
          out_mem[idx] <= p1 >>> 16;
          out_mem[{1'b1, idx}] <= p2 >>> 16;
          if (idx == HALF-1) begin
            state <= S_DONE;
          end else begin
            idx <= idx + 1'b1;
            state <= S_RD1;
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
