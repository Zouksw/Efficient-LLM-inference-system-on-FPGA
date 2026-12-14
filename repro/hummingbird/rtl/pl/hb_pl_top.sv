`timescale 1ns/1ps
// ---------------------------------------------------------------------------
// hb_pl_top -- thin control-plane integration for the Hummingbird prototype.
//
//   hb_token_loop -> 128-bit descriptor FIFO -> hb_dma_reader
//                 -> completed-buffer queue -> compute model handshake
//                 -> hb_irq_ctrl
//
// `compute_done` is driven by the testbench and models the datapath consuming
// one buffer.  The top releases that buffer on the completion pulse.  DMA may
// load the other buffer while compute is busy, so the ping-pong overlaps.
//
// Job descriptor bits are the same as hb_token_loop's packed format.
// ---------------------------------------------------------------------------
module hb_pl_top #(
  parameter int TILE_BYTES = 4096,
  parameter int BUF_BYTES  = 4096,
  parameter int FIFO_DEPTH = 4,
  parameter int BUF_AW     = $clog2(BUF_BYTES / 16)
)(
  input  logic             clk,
  input  logic             rst_n,
  input  logic             start,
  output logic             busy,
  output logic             done,
  output logic             token_done,
  // datapath model
  output logic             compute_req,
  output logic             compute_buf,
  input  logic             compute_done,
  // interrupt
  output logic             irq,
  input  logic             irq_enable,
  input  logic             irq_mask_job,
  input  logic             irq_mask_event,
  input  logic             w1c_job,
  input  logic             w1c_event,
  output logic [31:0]      irq_job_count,
  output logic [31:0]      irq_event_count,
  // ping-pong consumer read port (1-cycle latency)
  input  logic             buf_rsel,
  input  logic [BUF_AW-1:0] buf_raddr,
  output logic [127:0]     buf_rdata,
  // AXI4 read master
  output logic             m_arvalid,
  input  logic             m_arready,
  output logic [31:0]      m_araddr,
  output logic [7:0]       m_arlen,
  output logic [2:0]       m_arsize,
  output logic [1:0]       m_arburst,
  input  logic             m_rvalid,
  output logic             m_rready,
  input  logic [127:0]     m_rdata,
  input  logic             m_rlast,
  // KV append passthrough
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
  output logic [7:0]       win_heads,
  // counters / errors
  output logic [6:0]       events_done,
  output logic [9:0]       jobs_done,
  output logic [31:0]      dma_err
);

  localparam int FIFO_AW = (FIFO_DEPTH <= 2) ? 1 : $clog2(FIFO_DEPTH);

  // -------------------------------------------------------------------------
  // Cross-block signals
  // -------------------------------------------------------------------------
  logic        loop_job_valid;
  logic        loop_job_ready;
  logic [3:0]  loop_job_op;
  logic [5:0]  loop_job_layer;
  logic        loop_job_token;
  logic [31:0] loop_job_src;
  logic [31:0] loop_job_dst;
  logic [31:0] loop_job_bytes;
  logic [7:0]  loop_job_flags;
  logic [12:0] loop_job_tile;
  logic [9:0]  loop_job_index;
  logic        loop_job_last;
  logic [6:0]  loop_event_index;
  logic        loop_event_valid;
  logic        loop_event_ready;
  logic        loop_busy;
  logic        loop_done;
  logic        loop_token_done;
  logic [127:0] loop_pack;

  logic        dma_desc_valid;
  logic        dma_desc_ready;
  logic [31:0] dma_desc_src;
  logic [31:0] dma_desc_bytes;
  logic        dma_desc_buf;
  logic [1:0]  dma_buf_ready;
  logic [1:0]  dma_buf_release;
  logic [1:0]  dma_buf_free;
  logic        dma_irq;
  logic        dma_busy;
  logic        dma_done;
  logic        dma_done_buf;
  logic [31:0] dma_err_flags;
  logic        dma_sel;

  logic [1:0]  comp_n;
  logic        comp_buf0;
  logic        comp_buf1;
  logic        comp_overflow;
  logic        desc_fail;
  logic        pop_comp;
  logic        push_comp;
  logic        comp_head;

  logic [3:0]  jobs_in_event;
  logic        event_pending;
  logic        event_done_to_loop;

  logic [127:0]       dfifo [0:FIFO_DEPTH-1];
  logic [FIFO_AW:0]   fifo_cnt;
  logic [FIFO_AW-1:0] fifo_rd;
  logic [FIFO_AW-1:0] fifo_wr;
  logic [127:0]       fifo_head;
  logic               fifo_full;
  logic               fifo_push;
  logic               fifo_pop;

  // -------------------------------------------------------------------------
  // Token loop
  // -------------------------------------------------------------------------
  hb_token_loop #(
    .LAYERS     (36),
    .TOKENS     (2),
    .TILE_BYTES (TILE_BYTES)
  ) u_loop (
    .clk            (clk),
    .rst_n          (rst_n),
    .start          (start),
    .event_done     (event_done_to_loop),
    .event_ready    (loop_event_ready),
    .busy           (loop_busy),
    .done           (loop_done),
    .token_done     (loop_token_done),
    .job_valid      (loop_job_valid),
    .job_ready      (loop_job_ready),
    .job_op         (loop_job_op),
    .job_layer      (loop_job_layer),
    .job_token      (loop_job_token),
    .job_src        (loop_job_src),
    .job_dst        (loop_job_dst),
    .job_bytes      (loop_job_bytes),
    .job_flags      (loop_job_flags),
    .job_tile       (loop_job_tile),
    .job_index      (loop_job_index),
    .job_last       (loop_job_last),
    .event_index    (loop_event_index),
    .event_valid    (loop_event_valid),
    .kv_valid       (kv_valid),
    .kv_ready       (kv_ready),
    .kv_we          (kv_we),
    .kv_layer       (kv_layer),
    .kv_pos         (kv_pos),
    .kv_k_addr      (kv_k_addr),
    .kv_v_addr      (kv_v_addr),
    .kv_ks_addr     (kv_ks_addr),
    .kv_vs_addr     (kv_vs_addr),
    .kv_len_bytes   (kv_len_bytes),
    .kv_scale_bytes (kv_scale_bytes),
    .win_valid      (win_valid),
    .win_layer      (win_layer),
    .win_positions  (win_positions),
    .win_base_k     (win_base_k),
    .win_base_v     (win_base_v),
    .win_ks_base    (win_ks_base),
    .win_vs_base    (win_vs_base),
    .win_head_stride(win_head_stride),
    .win_scale_head_stride(win_scale_head_stride),
    .win_len_bytes  (win_len_bytes),
    .win_scale_len_bytes(win_scale_len_bytes),
    .win_heads      (win_heads)
  );

  assign loop_pack = {loop_job_tile, loop_job_flags, loop_job_bytes,
                      loop_job_dst, loop_job_src, loop_job_token,
                      loop_job_layer, loop_job_op};

  // -------------------------------------------------------------------------
  // Descriptor FIFO
  // -------------------------------------------------------------------------
  assign fifo_head      = dfifo[fifo_rd];
  assign fifo_full      = (fifo_cnt == FIFO_DEPTH);
  assign loop_job_ready = !fifo_full;
  assign fifo_push      = loop_job_valid && loop_job_ready;
  assign fifo_pop       = dma_desc_valid && dma_desc_ready;

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      fifo_cnt <= '0;
      fifo_rd  <= '0;
      fifo_wr  <= '0;
    end else begin
      if (fifo_push && fifo_pop) begin
        dfifo[fifo_wr] <= loop_pack;
        fifo_wr        <= fifo_wr + 1'b1;
        fifo_rd        <= fifo_rd + 1'b1;
      end else if (fifo_push) begin
        dfifo[fifo_wr] <= loop_pack;
        fifo_wr        <= fifo_wr + 1'b1;
        fifo_cnt       <= fifo_cnt + 1'b1;
      end else if (fifo_pop) begin
        fifo_rd  <= fifo_rd + 1'b1;
        fifo_cnt <= fifo_cnt - 1'b1;
      end
    end
  end

  // -------------------------------------------------------------------------
  // DMA reader
  // -------------------------------------------------------------------------
  assign dma_sel        = dma_buf_free[0] ? 1'b0 : 1'b1;
  assign dma_desc_valid = (fifo_cnt != 0) && (|dma_buf_free) && (comp_n < 2'd2);
  assign dma_desc_src   = fifo_head[42:11];
  // Move `tile` bytes into the ping-pong buffer; `bytes` is the op budget.
  assign dma_desc_bytes = {19'd0, fifo_head[127:115]};
  assign dma_desc_buf   = dma_sel;

  hb_dma_reader #(
    .ADDR_W    (32),
    .BUF_BYTES (BUF_BYTES)
  ) u_dma (
    .clk         (clk),
    .rst_n       (rst_n),
    .desc_valid  (dma_desc_valid),
    .desc_ready  (dma_desc_ready),
    .desc_src    (dma_desc_src),
    .desc_bytes  (dma_desc_bytes),
    .desc_buf    (dma_desc_buf),
    .buf_ready   (dma_buf_ready),
    .buf_release (dma_buf_release),
    .buf_free    (dma_buf_free),
    .buf_rsel    (buf_rsel),
    .buf_raddr   (buf_raddr),
    .buf_rdata   (buf_rdata),
    .irq         (dma_irq),
    .busy        (dma_busy),
    .done        (dma_done),
    .done_buf    (dma_done_buf),
    .err_flags   (dma_err_flags),
    .m_arvalid   (m_arvalid),
    .m_arready   (m_arready),
    .m_araddr    (m_araddr),
    .m_arlen     (m_arlen),
    .m_arsize    (m_arsize),
    .m_arburst   (m_arburst),
    .m_rvalid    (m_rvalid),
    .m_rready    (m_rready),
    .m_rdata     (m_rdata),
    .m_rlast     (m_rlast)
  );

  // -------------------------------------------------------------------------
  // Completed-buffer queue and compute-model handshake
  // -------------------------------------------------------------------------
  assign comp_head       = comp_buf0;
  assign compute_req     = (comp_n != 2'd0);
  assign compute_buf     = comp_head;
  assign pop_comp        = compute_done && (comp_n != 2'd0);
  // Only a successful transfer publishes a buffer; an errored descriptor is
  // counted by the IRQ block but not handed to the compute model.
  assign push_comp       = dma_irq && dma_buf_ready[dma_done_buf] &&
                           (comp_n < 2'd2);
  assign dma_buf_release = pop_comp ? ((comp_head == 1'b0) ? 2'b01 : 2'b10)
                                    : 2'b00;

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      comp_n        <= 2'd0;
      comp_buf0     <= 1'b0;
      comp_buf1     <= 1'b0;
      comp_overflow <= 1'b0;
      desc_fail     <= 1'b0;
    end else begin
      if (dma_irq && (comp_n == 2'd2)) begin
        comp_overflow <= 1'b1;
      end
      if (dma_irq && !dma_buf_ready[dma_done_buf]) begin
        desc_fail <= 1'b1;
      end

      if (push_comp && pop_comp) begin
        if (comp_n == 2'd2) begin
          comp_buf0 <= comp_buf1;
          comp_buf1 <= dma_done_buf;
        end else begin
          comp_buf0 <= dma_done_buf;
        end
      end else if (pop_comp) begin
        comp_buf0 <= comp_buf1;
        comp_n    <= comp_n - 2'd1;
      end else if (push_comp) begin
        if (comp_n == 2'd0) comp_buf0 <= dma_done_buf;
        else                comp_buf1 <= dma_done_buf;
        comp_n <= comp_n + 2'd1;
      end
    end
  end

  // -------------------------------------------------------------------------
  // Event/job counters and event handshake back to the loop
  // -------------------------------------------------------------------------
  assign event_done_to_loop = event_pending && loop_event_ready;

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      jobs_done     <= '0;
      events_done   <= '0;
      jobs_in_event <= '0;
      event_pending <= 1'b0;
    end else begin
      if (pop_comp) begin
        jobs_done <= jobs_done + 10'd1;
        if (jobs_in_event == 4'd11) begin
          jobs_in_event <= 4'd0;
          event_pending <= 1'b1;
        end else begin
          jobs_in_event <= jobs_in_event + 4'd1;
        end
      end

      if (event_done_to_loop) begin
        event_pending <= 1'b0;
        events_done   <= events_done + 7'd1;
      end
    end
  end

  // -------------------------------------------------------------------------
  // Interrupt controller
  // -------------------------------------------------------------------------
  hb_irq_ctrl u_irq (
    .clk          (clk),
    .rst_n        (rst_n),
    .job_done     (dma_done),
    .event_done   (event_done_to_loop),
    .irq_enable   (irq_enable),
    .irq_mask_job (irq_mask_job),
    .irq_mask_event(irq_mask_event),
    .w1c_job      (w1c_job),
    .w1c_event    (w1c_event),
    .irq          (irq),
    .job_count    (irq_job_count),
    .event_count  (irq_event_count),
    .job_pending  (),
    .event_pending()
  );

  // -------------------------------------------------------------------------
  // Status
  // -------------------------------------------------------------------------
  assign token_done = loop_token_done;
  assign done       = loop_done;
  assign busy       = loop_busy || (fifo_cnt != 0) || (comp_n != 0) ||
                      dma_busy || event_pending;
  assign dma_err    = dma_err_flags |
                      (comp_overflow ? 32'h0000_0008 : 32'h0000_0000) |
                      (desc_fail     ? 32'h0000_0010 : 32'h0000_0000);

endmodule
