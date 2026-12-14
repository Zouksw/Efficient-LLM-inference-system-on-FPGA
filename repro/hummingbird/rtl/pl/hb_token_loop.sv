`timescale 1ns/1ps
// ---------------------------------------------------------------------------
// hb_token_loop -- 36-layer x 2-token control-plane walker.
//
// For each event (pos = token 0/1, layer 0..35) it emits:
//   * the 12 job descriptors of scheduler.cpp, in the same op order, with the
//     same byte budgets and the per-layer tensor source addresses;
//   * eight KV append records in parallel (one per KV head) for this
//     (layer,pos), using the kv_cache.py C-order byte layout;
//   * the attention read-window geometry for this layer/pos.
//
// Descriptors are prefetched through a two-entry ring, so the next job is
// already in flight in the output register when the current one is accepted.
// A new event is started only after `event_done` is accepted in S_WAIT; the
// producer must use `event_ready` so a completion cannot be dropped.
//
// `tile_bytes` is the number of bytes the control-plane prefetcher loads into
// one ping-pong buffer.  The job `bytes` field keeps the full scheduler budget.
// ---------------------------------------------------------------------------
module hb_token_loop #(
  parameter int LAYERS     = 36,
  parameter int TOKENS     = 2,
  parameter int TILE_BYTES = 4096
)(
  input  logic             clk,
  input  logic             rst_n,
  input  logic             start,
  input  logic             event_done,
  output logic             event_ready,
  output logic             busy,
  output logic             done,
  output logic             token_done,
  // job descriptor stream
  output logic             job_valid,
  input  logic             job_ready,
  output logic [3:0]       job_op,
  output logic [5:0]       job_layer,
  output logic             job_token,
  output logic [31:0]      job_src,
  output logic [31:0]      job_dst,
  output logic [31:0]      job_bytes,
  output logic [7:0]       job_flags,
  output logic [12:0]      job_tile,
  output logic [9:0]       job_index,
  output logic             job_last,
  output logic [6:0]       event_index,
  output logic             event_valid,
  // KV append (8 heads, one record per head)
  output logic [7:0]       kv_valid,
  input  logic             kv_ready,
  output logic [7:0]       kv_we,
  output logic [5:0]       kv_layer,
  output logic [11:0]      kv_pos,
  output logic [8*32-1:0]  kv_k_addr,
  output logic [8*32-1:0]  kv_v_addr,
  output logic [8*32-1:0]  kv_ks_addr,
  output logic [8*32-1:0]  kv_vs_addr,
  output logic [15:0]      kv_len_bytes,
  output logic [15:0]      kv_scale_bytes,
  // attention read window
  output logic             win_valid,
  output logic [5:0]       win_layer,
  output logic [11:0]      win_positions,
  output logic [31:0]      win_base_k,
  output logic [31:0]      win_base_v,
  output logic [31:0]      win_ks_base,
  output logic [31:0]      win_vs_base,
  output logic [31:0]      win_head_stride,
  output logic [31:0]      win_scale_head_stride,
  output logic [31:0]      win_len_bytes,
  output logic [31:0]      win_scale_len_bytes,
  output logic [7:0]       win_heads
);

  localparam int JOBS_PER_EVENT = 12;
  localparam int EVENTS         = LAYERS * TOKENS;
  localparam int JOBS_TOTAL     = EVENTS * JOBS_PER_EVENT;
  localparam logic [12:0] TILE13 = TILE_BYTES;

  typedef enum logic [2:0] {
    S_IDLE,
    S_JOBS,
    S_KV,
    S_WAIT,
    S_DONE
  } state_t;

  state_t       state;
  logic         busy_r;
  logic [5:0]   ev_layer;
  logic         ev_token;
  logic [6:0]   ev_index;
  logic [3:0]   gen_job;       // job descriptors generated for this event
  logic [2:0]   fifo_cnt;
  logic         rd_ptr;        // two-entry ring: 1-bit pointers wrap naturally
  logic         wr_ptr;
  logic [127:0] fifo [0:1];
  logic         event_valid_r;
  logic         kv_done;       // KV append for this event has been issued

  // -------------------------------------------------------------------------
  // Descriptor packing: {tile[12:0], flags[7:0], bytes[31:0], dst[31:0],
  //                      src[31:0], token, layer[5:0], op[3:0]} = 128 bits
  // -------------------------------------------------------------------------
  function automatic logic [127:0] make_desc(input logic [5:0] layer,
                                             input logic       token,
                                             input logic [3:0] idx);
    logic [31:0] s;
    logic [31:0] d;
    logic [31:0] b;
    logic [7:0]  f;
    logic [12:0] t;
    s = hb_pl_pkg::hb_pl_job_src(int'(idx), int'(layer));
    d = hb_pl_pkg::hb_pl_job_dst(int'(idx));
    b = hb_pl_pkg::hb_pl_job_bytes(int'(idx));
    f = hb_pl_pkg::hb_pl_job_flags(int'(idx));
    t = (b < TILE13) ? b[12:0] : TILE13;
    make_desc = {t, f, b, d, s, token, layer, idx};
  endfunction

  logic [127:0] head;
  logic         job_fire;
  logic         push;
  logic         pop;
  logic [4:0]   accepted;
  logic [3:0]   job_limit;

  assign head       = fifo[rd_ptr];
  assign job_valid  = (fifo_cnt != 3'd0);
  assign job_fire   = job_valid && job_ready;
  assign job_limit  = kv_done ? 4'd12 : 4'd3;  // pause after QkNormRope
  assign push       = (state == S_JOBS) && (gen_job < job_limit) &&
                      ((fifo_cnt < 3'd2) || job_fire);
  assign pop        = job_fire;
  assign accepted   = gen_job - fifo_cnt;

  assign job_op     = head[3:0];
  assign job_layer  = head[9:4];
  assign job_token  = head[10];
  assign job_src    = head[42:11];
  assign job_dst    = head[74:43];
  assign job_bytes  = head[106:75];
  assign job_flags  = head[114:107];
  assign job_tile   = head[127:115];
  assign job_index  = ev_index * JOBS_PER_EVENT + accepted[3:0];
  assign job_last   = (accepted == 5'd11);
  assign event_index= ev_index;

  assign busy       = busy_r;
  assign event_ready= (state == S_WAIT);
  assign event_valid= event_valid_r;

  // -------------------------------------------------------------------------
  // Main walker
  // -------------------------------------------------------------------------
  always_ff @(posedge clk) begin
    if (!rst_n) begin
      state         <= S_IDLE;
      busy_r        <= 1'b0;
      ev_layer      <= 6'd0;
      ev_token      <= 1'b0;
      ev_index      <= 7'd0;
      gen_job       <= 4'd0;
      fifo_cnt      <= 3'd0;
      rd_ptr        <= 1'b0;
      wr_ptr        <= 1'b0;
      done          <= 1'b0;
      token_done    <= 1'b0;
      event_valid_r <= 1'b0;
      kv_done       <= 1'b0;
    end else begin
      done          <= 1'b0;
      token_done    <= 1'b0;
      event_valid_r <= 1'b0;

      case (state)
        // -------------------------------------------------------------------
        S_IDLE: begin
          if (start) begin
            busy_r   <= 1'b1;
            ev_layer <= 6'd0;
            ev_token <= 1'b0;
            ev_index <= 7'd0;
            gen_job  <= 4'd0;
            fifo_cnt <= 3'd0;
            rd_ptr   <= 1'b0;
            wr_ptr   <= 1'b0;
            kv_done  <= 1'b0;
            state    <= S_JOBS;
          end
        end
        // -------------------------------------------------------------------
        S_JOBS: begin
          if (push && pop) begin
            fifo[wr_ptr] <= make_desc(ev_layer, ev_token, gen_job);
            wr_ptr       <= ~wr_ptr;
            rd_ptr       <= ~rd_ptr;
            gen_job      <= gen_job + 4'd1;
          end else if (push) begin
            fifo[wr_ptr] <= make_desc(ev_layer, ev_token, gen_job);
            wr_ptr       <= ~wr_ptr;
            fifo_cnt     <= fifo_cnt + 3'd1;
            gen_job      <= gen_job + 4'd1;
          end else if (pop) begin
            rd_ptr   <= ~rd_ptr;
            fifo_cnt <= fifo_cnt - 3'd1;
          end

          if (!kv_done && (gen_job == 4'd3) && (fifo_cnt == 3'd0)) begin
            state <= S_KV;
          end else if (kv_done && (gen_job == 4'd12) && (fifo_cnt == 3'd0)) begin
            event_valid_r <= 1'b1;
            state         <= S_WAIT;
          end
        end
        // -------------------------------------------------------------------
        S_KV: begin
          if (kv_ready) begin
            kv_done <= 1'b1;
            state   <= S_JOBS;
          end
        end
        // -------------------------------------------------------------------
        S_WAIT: begin
          if (event_done) begin
            gen_job  <= 4'd0;
            fifo_cnt <= 3'd0;
            rd_ptr   <= 1'b0;
            wr_ptr   <= 1'b0;
            kv_done  <= 1'b0;
            state    <= S_JOBS;

            if (ev_layer == (LAYERS - 1)) begin
              token_done <= 1'b1;
              if (ev_token == (TOKENS - 1)) begin
                done   <= 1'b1;
                busy_r <= 1'b0;
                state  <= S_DONE;
              end else begin
                ev_token <= 1'b1;
                ev_layer <= 6'd0;
                ev_index <= ev_index + 7'd1;
              end
            end else begin
              ev_layer <= ev_layer + 6'd1;
              ev_index <= ev_index + 7'd1;
            end
          end
        end
        // -------------------------------------------------------------------
        S_DONE: begin
          state <= S_IDLE;
        end
        // -------------------------------------------------------------------
        default: state <= S_IDLE;
      endcase
    end
  end

  // -------------------------------------------------------------------------
  // KV append records and read window (combinational, one event context)
  // -------------------------------------------------------------------------
  logic [63:0] win_base_k64;
  logic [63:0] win_base_v64;
  logic [63:0] win_ks_base64;
  logic [63:0] win_vs_base64;
  logic [11:0] pos_plus_1;

  assign win_base_k64  = hb_pl_pkg::HB_PL_K_BASE  + ev_layer * hb_pl_pkg::HB_PL_KV_LAYER_STRIDE;
  assign win_base_v64  = hb_pl_pkg::HB_PL_V_BASE  + ev_layer * hb_pl_pkg::HB_PL_KV_LAYER_STRIDE;
  assign win_ks_base64 = hb_pl_pkg::HB_PL_KS_BASE + ev_layer * hb_pl_pkg::HB_PL_SCALE_LAYER_STRIDE;
  assign win_vs_base64 = hb_pl_pkg::HB_PL_VS_BASE + ev_layer * hb_pl_pkg::HB_PL_SCALE_LAYER_STRIDE;
  assign pos_plus_1    = {11'd0, ev_token} + 12'd1;

  assign win_valid             = busy_r;
  assign win_layer             = ev_layer;
  assign win_positions         = pos_plus_1;
  assign win_base_k            = win_base_k64[31:0];
  assign win_base_v            = win_base_v64[31:0];
  assign win_ks_base           = win_ks_base64[31:0];
  assign win_vs_base           = win_vs_base64[31:0];
  assign win_head_stride       = hb_pl_pkg::HB_PL_CTX * hb_pl_pkg::HB_PL_HEAD_DIM;
  assign win_scale_head_stride = hb_pl_pkg::HB_PL_CTX * 4;
  assign win_len_bytes         = {20'd0, pos_plus_1} * 32'd128;
  assign win_scale_len_bytes   = {20'd0, pos_plus_1} * 32'd4;
  assign win_heads             = hb_pl_pkg::HB_PL_KV_HEADS;

  assign kv_valid       = (state == S_KV) ? 8'hFF : 8'h00;
  assign kv_we          = ((state == S_KV) && kv_ready) ? 8'hFF : 8'h00;
  assign kv_layer       = ev_layer;
  assign kv_pos         = {10'd0, ev_token};
  assign kv_len_bytes   = hb_pl_pkg::HB_PL_HEAD_DIM[15:0];
  assign kv_scale_bytes = 16'd4;

  always_comb begin
    for (int h = 0; h < hb_pl_pkg::HB_PL_KV_HEADS; h++) begin
      kv_k_addr [h*32 +: 32] = hb_pl_pkg::hb_pl_k_addr (int'(ev_layer), h, int'(ev_token));
      kv_v_addr [h*32 +: 32] = hb_pl_pkg::hb_pl_v_addr (int'(ev_layer), h, int'(ev_token));
      kv_ks_addr[h*32 +: 32] = hb_pl_pkg::hb_pl_ks_addr(int'(ev_layer), h, int'(ev_token));
      kv_vs_addr[h*32 +: 32] = hb_pl_pkg::hb_pl_vs_addr(int'(ev_layer), h, int'(ev_token));
    end
  end

`ifndef SYNTHESIS
  initial begin
    if ((TILE_BYTES % 16) != 0 || TILE_BYTES == 0 || TILE_BYTES > 4096) begin
      $error("hb_token_loop: TILE_BYTES=%0d must be a nonzero multiple of 16 <= 4096",
             TILE_BYTES);
    end
    if (EVENTS != 72 || JOBS_TOTAL != 864) begin
      $error("hb_token_loop: parameter mismatch events=%0d jobs=%0d", EVENTS, JOBS_TOTAL);
    end
  end
`endif

endmodule
