// One real Qwen3-8B layer's full GQA attention: 8 KV heads x 4 query heads.
// A single 128-lane hb_attention_head is time-multiplexed across the 8 KV
// heads; K is reloaded for every head because V overwrites the shared banks.
`timescale 1ns/1ps

module hb_attention_layer #(
  parameter int CTX = 4096,
  parameter int DIM = 128,
  parameter int GROUPS = 4,
  parameter int KV_HEADS = 8,
  parameter int Q_HEADS = 32,
  parameter int ACT_W = 24,
  parameter int OUT_W = 48
) (
  input  logic clk,
  input  logic rst_n,
  input  logic start,
  // Per-KV-head right shift, packed [head][5-bit].
  input  logic [KV_HEADS*5-1:0] score_shift,
  input  logic [$clog2(CTX+1)-1:0] valid_len,
  input  logic [Q_HEADS*DIM*ACT_W-1:0] q,
  input  logic kv_we,
  input  logic [$clog2(CTX)-1:0] kv_addr,
  input  logic [DIM*8-1:0] kv_wdata,
  output logic k_load_req,
  input  logic k_load_done,
  output logic v_load_req,
  input  logic v_load_done,
  output logic head_valid,
  input  logic head_ack,
  output logic [$clog2(KV_HEADS)-1:0] head_idx,
  output logic [GROUPS*DIM*OUT_W-1:0] head_out,
  output logic busy,
  output logic done
);

  localparam int HEAD_W = (KV_HEADS > 1) ? $clog2(KV_HEADS) : 1;

  typedef enum logic [1:0] {
    S_IDLE, S_K, S_RUN, S_HEAD
  } state_t;

  state_t state;
  logic [HEAD_W-1:0] idx;
  logic core_start, core_done;
  logic [GROUPS*DIM*ACT_W-1:0] core_q;
  logic [4:0] core_shift;
  logic core_v_load_req;
  logic [GROUPS*DIM*OUT_W-1:0] core_head_out;

  hb_attention_head #(
    .CTX(CTX), .DIM(DIM), .GROUPS(GROUPS), .ACT_W(ACT_W), .OUT_W(OUT_W)
  ) u_core (
    .clk(clk),
    .rst_n(rst_n),
    .start(core_start),
    .score_shift(core_shift),
    .valid_len(valid_len),
    .q(core_q),
    .kv_we(kv_we),
    .kv_addr(kv_addr),
    .kv_wdata(kv_wdata),
    .v_load_req(core_v_load_req),
    .v_load_done(v_load_done),
    .busy(),
    .done(core_done),
    .head_out(core_head_out),
    .k_resident(),
    .v_resident()
  );

  assign k_load_req = (state == S_K);
  assign v_load_req = core_v_load_req;
  assign head_valid = (state == S_HEAD);
  assign head_idx = idx;
  assign head_out = core_head_out;
  assign busy = (state != S_IDLE);

  // Select this KV head's four query heads and its score shift.
  always_comb begin
    core_shift = score_shift[idx*5 +: 5];
    for (int g = 0; g < GROUPS; g++) begin
      core_q[g*DIM*ACT_W +: DIM*ACT_W] =
          q[((idx*GROUPS + g)*DIM*ACT_W) +: DIM*ACT_W];
    end
  end

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      state <= S_IDLE;
      idx <= '0;
      core_start <= 1'b0;
      done <= 1'b0;
    end else begin
      core_start <= 1'b0;
      done <= 1'b0;

      unique case (state)
        S_IDLE: begin
          if (start) begin
            idx <= '0;
            state <= S_K;
          end
        end

        S_K: begin
          // Host has written this head's K rows; K banks are overwritten by V
          // after every head, so K must be reloaded each time.
          if (k_load_done) begin
            core_start <= 1'b1;
            state <= S_RUN;
          end
        end

        S_RUN: begin
          if (core_done) begin
            state <= S_HEAD;
          end
        end

        S_HEAD: begin
          if (head_ack) begin
            if (idx == KV_HEADS - 1) begin
              done <= 1'b1;
              state <= S_IDLE;
            end else begin
              idx <= idx + 1'b1;
              state <= S_K;
            end
          end
        end

        default: state <= S_IDLE;
      endcase
    end
  end

endmodule
