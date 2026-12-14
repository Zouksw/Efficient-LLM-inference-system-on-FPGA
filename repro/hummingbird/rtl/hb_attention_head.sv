// One Hummingbird KV head: GQA=4, head_dim=128, CTX positions.
// K and V share the 16 URAM banks. All four queries' softmax results are
// produced while K is resident, then V replaces K for the AXPY phase.
`timescale 1ns/1ps

module hb_attention_head #(
  parameter int CTX = 4096,
  parameter int DIM = 128,
  parameter int GROUPS = 4,
  parameter int ACT_W = 24,
  parameter int OUT_W = 48
) (
  input  logic clk,
  input  logic rst_n,
  input  logic start,
  input  logic [4:0] score_shift,
  input  logic [$clog2(CTX+1)-1:0] valid_len,
  input  logic [GROUPS*DIM*ACT_W-1:0] q,
  input  logic kv_we,
  input  logic [$clog2(CTX)-1:0] kv_addr,
  input  logic [DIM*8-1:0] kv_wdata,
  output logic v_load_req,
  input  logic v_load_done,
  output logic busy,
  output logic done,
  output logic [GROUPS*DIM*OUT_W-1:0] head_out,
  output logic k_resident,
  output logic v_resident
);

  localparam int ADDR_W = $clog2(CTX);
  localparam int P_ADDR_W = $clog2(GROUPS * CTX);

  typedef enum logic [3:0] {
    S_IDLE, S_SCORE_X, S_SCORE_REQ, S_SCORE_WAIT, S_SCORE_DOT,
    S_SM_START, S_SM_WAIT, S_V_REQ, S_AXPY_X, S_AXPY_REQ, S_AXPY_LOAD,
    S_AXPY_WAIT, S_AXPY_DRAIN, S_DONE
  } state_t;

  state_t state;
  logic [1:0] g;
  logic [ADDR_W-1:0] t;
  logic [$clog2(CTX):0] axpy_seen;
  logic axpy_capture;
  logic kv_sel_q;

  logic kv_re;
  logic [DIM*8-1:0] kv_rdata;
  logic vpu_mode, vpu_load_x, vpu_load_s, vpu_acc_clear, vpu_in_valid;
  logic [1:0] vpu_acc_sel;
  logic [DIM*ACT_W-1:0] vpu_x;
  logic [ACT_W-1:0] vpu_s;
  logic [DIM*8-1:0] vpu_w;
  logic vpu_out_valid;
  logic [OUT_W-1:0] vpu_dot;
  logic [DIM*OUT_W-1:0] vpu_y;

  logic score_we;
  logic [ADDR_W-1:0] score_addr;
  logic signed [47:0] score_din_q;
  logic signed [47:0] score_din;
  logic sm_start, sm_busy, sm_done;
  logic p_re;
  logic [P_ADDR_W-1:0] p_raddr;
  logic [31:0] sm_p_base;
  logic [15:0] p_rdata;

  hb_kv_buffer #(.CTX(CTX), .DIM(DIM)) u_kv (
    .clk(clk),
    .kv_sel(kv_sel_q),
    .we(kv_we),
    .addr(kv_addr),
    .wdata(kv_wdata),
    .re(kv_re),
    .raddr(t),
    .rdata(kv_rdata),
    .k_resident(k_resident),
    .v_resident(v_resident)
  );

  hb_vpu #(
    .LANES(DIM), .CHAIN(4), .ACT_W(ACT_W), .W_W(8), .OUT_W(OUT_W)
  ) u_vpu (
    .clk(clk),
    .rst_n(rst_n),
    .mode(vpu_mode),
    .load_x(vpu_load_x),
    .x(vpu_x),
    .load_s(vpu_load_s),
    .s(vpu_s),
    .acc_clear(vpu_acc_clear),
    .acc_sel(vpu_acc_sel),
    .in_valid(vpu_in_valid),
    .w(vpu_w),
    .out_valid(vpu_out_valid),
    .dot(vpu_dot),
    .y(vpu_y)
  );

  hb_softmax #(.CTX(CTX), .GROUPS(GROUPS), .SCORE_W(48), .P_W(16)) u_sm (
    .clk(clk),
    .rst_n(rst_n),
    .start(sm_start),
    .valid_len(valid_len),
    .p_base(sm_p_base),
    .score_we(score_we),
    .score_addr(score_addr),
    .score_din(score_din),
    .busy(sm_busy),
    .done(sm_done),
    .p_re(p_re),
    .p_raddr(p_raddr),
    .p_rdata(p_rdata)
  );

  assign busy = (state != S_IDLE);
  assign v_load_req = (state == S_V_REQ);
  assign sm_p_base = 32'(g) * CTX;
  // Invalid KV slots get a very negative score so the softmax exp saturates
  // to zero.  Do not use INT48_MIN: max - INT48_MIN overflows 48-bit signed.
  assign score_din = score_din_q;

  // x/s/w source muxes. q is packed as [group][dim][24-bit].
  always_comb begin
    vpu_x = q[g*DIM*ACT_W +: DIM*ACT_W];
    vpu_w = kv_rdata;
    vpu_s = {{(ACT_W-16){1'b0}}, p_rdata};
    vpu_mode = (state inside {S_AXPY_X, S_AXPY_REQ, S_AXPY_LOAD, S_AXPY_WAIT, S_AXPY_DRAIN});
    vpu_acc_sel = 2'b00;
  end

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      state <= S_IDLE;
      g <= '0;
      t <= '0;
      axpy_seen <= '0;
      axpy_capture <= 1'b0;
      kv_sel_q <= 1'b0;
      kv_re <= 1'b0;
      vpu_load_x <= 1'b0;
      vpu_load_s <= 1'b0;
      vpu_acc_clear <= 1'b0;
      vpu_in_valid <= 1'b0;
      score_we <= 1'b0;
      score_addr <= '0;
      score_din_q <= '0;
      sm_start <= 1'b0;
      p_re <= 1'b0;
      p_raddr <= '0;
      done <= 1'b0;
      head_out <= '0;
    end else begin
      // Pulse defaults.
      kv_re <= 1'b0;
      vpu_load_x <= 1'b0;
      vpu_load_s <= 1'b0;
      vpu_acc_clear <= 1'b0;
      vpu_in_valid <= 1'b0;
      score_we <= 1'b0;
      sm_start <= 1'b0;
      p_re <= 1'b0;
      done <= 1'b0;

      if (state == S_AXPY_X) begin
        axpy_seen <= '0;
        axpy_capture <= 1'b0;
      end else if (vpu_out_valid && (state inside {
                     S_AXPY_REQ, S_AXPY_LOAD, S_AXPY_WAIT, S_AXPY_DRAIN})) begin
        axpy_seen <= axpy_seen + 1'b1;
      end

      unique case (state)
        S_IDLE: begin
          if (start) begin
            g <= '0;
            t <= '0;
            kv_sel_q <= 1'b0;   // K is preloaded by the host
            state <= S_SCORE_X;
          end
        end

        S_SCORE_X: begin
          vpu_load_x <= 1'b1;
          t <= '0;
          state <= S_SCORE_REQ;
        end

        S_SCORE_REQ: begin
          kv_re <= 1'b1;
          state <= S_SCORE_WAIT;
        end

        S_SCORE_WAIT: begin
          vpu_in_valid <= 1'b1;
          vpu_acc_clear <= 1'b1;
          state <= S_SCORE_DOT;
        end

        S_SCORE_DOT: begin
          if (vpu_out_valid) begin
            // Register the masked score with the address.  score_din must not
            // depend on the post-edge t, or a masked tail slot would overwrite
            // the previous valid score.
            score_din_q <= (t < valid_len)
                ? ($signed(vpu_dot) >>> score_shift)
                : -48'sd1_000_000;
            score_we <= 1'b1;
            score_addr <= t;
            if (t == ADDR_W'(CTX - 1)) begin
              state <= S_SM_START;
            end else begin
              t <= t + 1'b1;
              state <= S_SCORE_REQ;
            end
          end
        end

        S_SM_START: begin
          sm_start <= 1'b1;
          state <= S_SM_WAIT;
        end

        S_SM_WAIT: begin
          if (sm_done) begin
            if (g == GROUPS - 1) begin
              state <= S_V_REQ;
            end else begin
              g <= g + 1'b1;
              state <= S_SCORE_X;
            end
          end
        end

        S_V_REQ: begin
          kv_sel_q <= 1'b1;   // V replaces K in the shared banks
          if (v_load_done) begin
            g <= '0;
            t <= '0;
            state <= S_AXPY_X;
          end
        end

        S_AXPY_X: begin
          vpu_load_x <= 1'b1;
          vpu_acc_clear <= 1'b1;
          t <= '0;
          state <= S_AXPY_REQ;
        end

        S_AXPY_REQ: begin
          kv_re <= 1'b1;
          p_re <= 1'b1;
          p_raddr <= P_ADDR_W'(g) * CTX + P_ADDR_W'(t);
          state <= S_AXPY_LOAD;
        end

        S_AXPY_LOAD: begin
          vpu_load_s <= 1'b1;
          state <= S_AXPY_WAIT;
        end

        S_AXPY_WAIT: begin
          vpu_in_valid <= 1'b1;
          if (t == ADDR_W'(CTX - 1)) begin
            state <= S_AXPY_DRAIN;
          end else begin
            t <= t + 1'b1;
            state <= S_AXPY_REQ;
          end
        end

        S_AXPY_DRAIN: begin
          if (axpy_capture) begin
            for (int i = 0; i < DIM; i++) begin
              head_out[(g*DIM + i)*OUT_W +: OUT_W] <=
                  $signed(vpu_y[i*OUT_W +: OUT_W]) >>> 16;
            end
            axpy_capture <= 1'b0;
            if (g == GROUPS - 1) begin
              state <= S_DONE;
            end else begin
              g <= g + 1'b1;
              state <= S_AXPY_X;
            end
          end else if (vpu_out_valid && axpy_seen == (CTX - 1)) begin
            axpy_capture <= 1'b1;
          end
        end

        S_DONE: begin
          done <= 1'b1;
          state <= S_IDLE;
        end

        default: state <= S_IDLE;
      endcase
    end
  end

endmodule
