// hb_gemv.sv
//
// AXPY-mode GEMV wrapper around hb_vpu (SPEC.md section 11).
//
// The VPU computes 128 output channels in parallel:
//
//   for each group g (128 K values), output block ob (128 rows), k in 0..127:
//     s        = x[g*128 + k]
//     w[lane]  = W[ob*128 + lane, g*128 + k]
//     y[lane] += s * w[lane]
//
// After 128 beats y[128] holds one group's integer dots for 128 outputs.  The
// host/SPU applies scale[o,g]*sx and sums across groups, exactly matching
// W4Tensor.linear().  The group-128 weight format is therefore preserved.
//
// hb_vpu registers load_s before the DSP samples A, so s for beat k is loaded
// one cycle before the beat: S_PRIME loads x[0], and every accepted beat
// k<127 loads x[k+1] while beat k is in flight.  w is presented in the beat
// cycle and the DSP B input is sampled directly (AXPY has no B skew).
//
// Timing per block: 128 beats + 6 drain cycles + 1 clear + 1 prime.  No
// per-beat bubbles when w_valid stays high.
//
// `x_idx` is a stream index into the SPU activation buffer; `s` must be valid
// at the cycle load_s is high.  The module does not own the activation RAM.

`timescale 1ns / 1ps

module hb_gemv #(
  parameter int LANES  = 128,
  parameter int MAX_K  = 12288,
  parameter int OUT_W  = 48
)(
  input  logic clk,
  input  logic rst_n,
  input  logic start,
  input  logic [15:0] n_out,       // multiple of LANES
  input  logic [7:0]  n_groups,    // K / 128
  output logic [$clog2(MAX_K)-1:0] x_idx,
  input  logic [23:0] s,
  output logic w_req,
  input  logic w_valid,
  input  logic [LANES*8-1:0] w,
  output logic [31:0] beat_idx,
  output logic y_valid,
  output logic [LANES*OUT_W-1:0] y,
  output logic busy,
  output logic done
);

  localparam int KPER = 128;

  typedef enum logic [2:0] {
    S_IDLE, S_PRIME, S_RUN, S_DRAIN, S_CLEAR, S_DONE
  } state_t;

  state_t state;
  logic [7:0]  g;
  logic [15:0] ob;
  logic [6:0]  k;
  logic [31:0] beat;
  logic [2:0]  drain;
  logic [15:0] n_blocks;

  logic [LANES*OUT_W-1:0] y_reg;
  logic [LANES*OUT_W-1:0] vpu_y;
  logic                   vpu_out_valid;
  logic [OUT_W-1:0]       vpu_dot_unused;

  assign n_blocks = n_out >> 7;

  logic load_s;
  logic in_valid;
  logic acc_clear;

  assign busy      = (state != S_IDLE) && (state != S_DONE);
  assign w_req     = (state == S_RUN);
  assign in_valid  = (state == S_RUN) && w_valid;
  assign load_s    = (state == S_PRIME) ||
                     ((state == S_RUN) && w_valid && (k != 7'd127));
  assign acc_clear = (state == S_CLEAR);

  // Address of the *next* activation scalar.  At k==127 no load happens, so
  // clamp to the group base instead of running past MAX_K.
  always_comb begin
    if (state == S_PRIME)
      x_idx = g * KPER;
    else if (k == 7'd127)
      x_idx = g * KPER;
    else
      x_idx = g * KPER + k + 1;
  end

  assign beat_idx = beat;
  assign y        = y_reg;

  hb_vpu #(
    .LANES(LANES), .CHAIN(4), .ACT_W(24), .W_W(8), .OUT_W(OUT_W)
  ) u_vpu (
    .clk(clk), .rst_n(rst_n), .mode(1'b1),
    .load_x(1'b0), .x('0),
    .load_s(load_s), .s(s),
    .acc_clear(acc_clear), .acc_sel(2'b0),
    .in_valid(in_valid), .w(w),
    .out_valid(vpu_out_valid), .dot(vpu_dot_unused), .y(vpu_y)
  );

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      state   <= S_IDLE;
      g       <= '0;
      ob      <= '0;
      k       <= '0;
      beat    <= '0;
      drain   <= '0;
      y_valid <= 1'b0;
      y_reg   <= '0;
      done    <= 1'b0;
    end else begin
      y_valid <= 1'b0;
      done    <= 1'b0;
      case (state)
        S_IDLE: begin
          if (start) begin
            g     <= '0;
            ob    <= '0;
            k     <= '0;
            beat  <= '0;
            drain <= '0;
            state <= S_PRIME;
          end
        end

        S_PRIME: begin
          // load_s high in this cycle; x_idx == g*KPER.
          state <= S_RUN;
        end

        S_RUN: begin
          if (w_valid) begin
            beat <= beat + 1;
            if (k == 7'd127) begin
              k     <= '0;
              drain <= '0;
              state <= S_DRAIN;
            end else begin
              k <= k + 1;
            end
          end
        end

        S_DRAIN: begin
          // Last beat edge E: AXPY writes yacc at E+5, y is final during
          // E+5..E+6.  Capture at E+6 (drain==5).
          if (drain == 3'd5) begin
            y_reg   <= vpu_y;
            y_valid <= 1'b1;
            if (ob == n_blocks - 1) begin
              ob <= '0;
              if (g == n_groups - 1) begin
                state <= S_DONE;
              end else begin
                g     <= g + 1;
                state <= S_CLEAR;
              end
            end else begin
              ob    <= ob + 1;
              state <= S_CLEAR;
            end
          end else begin
            drain <= drain + 1;
          end
        end

        S_CLEAR: begin
          // acc_clear high; no beat is in flight here.
          state <= S_PRIME;
        end

        S_DONE: begin
          done  <= 1'b1;
          state <= S_IDLE;
        end

        default: state <= S_IDLE;
      endcase
    end
  end

  // synopsys translate_off
  initial begin
    if (LANES != 128) $error("hb_gemv: LANES must be 128");
    if (MAX_K % KPER != 0) $error("hb_gemv: MAX_K must be a multiple of 128");
  end
  // synopsys translate_on

endmodule
