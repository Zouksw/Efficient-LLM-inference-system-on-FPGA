`timescale 1ns/1ps
// ---------------------------------------------------------------------------
// tb_pl_top -- full control-plane integration: scheduler -> FIFO -> DMA ->
// compute model -> IRQ, with a deterministic AXI slave and per-buffer
// integrity/overwrite checks.  TILE_BYTES=64 keeps the 864 descriptors short.
// ---------------------------------------------------------------------------
module tb_pl_top;

  localparam int TILE = 64;
  localparam int BUF  = 256;

  logic clk = 1'b0;
  logic rst_n = 1'b0;
  always #5 clk = ~clk;

  logic        start;
  logic        busy;
  logic        done;
  logic        token_done;
  logic        compute_req;
  logic        compute_buf;
  logic        compute_done;
  logic        irq;
  logic        irq_enable;
  logic        irq_mask_job;
  logic        irq_mask_event;
  logic        w1c_job;
  logic        w1c_event;
  logic [31:0] irq_job_count;
  logic [31:0] irq_event_count;

  logic        buf_rsel;
  logic [3:0]  buf_raddr;
  logic [127:0] buf_rdata;

  logic        m_arvalid;
  logic        m_arready;
  logic [31:0] m_araddr;
  logic [7:0]  m_arlen;
  logic [2:0]  m_arsize;
  logic [1:0]  m_arburst;
  logic        m_rvalid;
  logic        m_rready;
  logic [127:0] m_rdata;
  logic        m_rlast;

  logic [7:0]  kv_valid;
  logic        kv_ready;
  logic [7:0]  kv_we;
  logic [5:0]  kv_layer;
  logic [11:0] kv_pos;
  logic [8*32-1:0] kv_k_addr;
  logic [8*32-1:0] kv_v_addr;
  logic [8*32-1:0] kv_ks_addr;
  logic [8*32-1:0] kv_vs_addr;
  logic [15:0] kv_len_bytes;
  logic [15:0] kv_scale_bytes;

  logic        win_valid;
  logic [5:0]  win_layer;
  logic [11:0] win_positions;
  logic [31:0] win_base_k;
  logic [31:0] win_base_v;
  logic [31:0] win_ks_base;
  logic [31:0] win_vs_base;
  logic [31:0] win_head_stride;
  logic [31:0] win_scale_head_stride;
  logic [31:0] win_len_bytes;
  logic [31:0] win_scale_len_bytes;
  logic [7:0]  win_heads;

  logic [6:0]  events_done;
  logic [9:0]  jobs_done;
  logic [31:0] dma_err;

  hb_pl_top #(
    .TILE_BYTES (TILE),
    .BUF_BYTES  (BUF),
    .FIFO_DEPTH (4)
  ) dut (
    .clk             (clk),
    .rst_n           (rst_n),
    .start           (start),
    .busy            (busy),
    .done            (done),
    .token_done      (token_done),
    .compute_req     (compute_req),
    .compute_buf     (compute_buf),
    .compute_done    (compute_done),
    .irq             (irq),
    .irq_enable      (irq_enable),
    .irq_mask_job    (irq_mask_job),
    .irq_mask_event  (irq_mask_event),
    .w1c_job         (w1c_job),
    .w1c_event       (w1c_event),
    .irq_job_count   (irq_job_count),
    .irq_event_count (irq_event_count),
    .buf_rsel        (buf_rsel),
    .buf_raddr       (buf_raddr),
    .buf_rdata       (buf_rdata),
    .m_arvalid       (m_arvalid),
    .m_arready       (m_arready),
    .m_araddr        (m_araddr),
    .m_arlen         (m_arlen),
    .m_arsize        (m_arsize),
    .m_arburst       (m_arburst),
    .m_rvalid        (m_rvalid),
    .m_rready        (m_rready),
    .m_rdata         (m_rdata),
    .m_rlast         (m_rlast),
    .kv_valid        (kv_valid),
    .kv_ready        (kv_ready),
    .kv_we           (kv_we),
    .kv_layer        (kv_layer),
    .kv_pos          (kv_pos),
    .kv_k_addr       (kv_k_addr),
    .kv_v_addr       (kv_v_addr),
    .kv_ks_addr      (kv_ks_addr),
    .kv_vs_addr      (kv_vs_addr),
    .kv_len_bytes    (kv_len_bytes),
    .kv_scale_bytes  (kv_scale_bytes),
    .win_valid       (win_valid),
    .win_layer       (win_layer),
    .win_positions   (win_positions),
    .win_base_k      (win_base_k),
    .win_base_v      (win_base_v),
    .win_ks_base     (win_ks_base),
    .win_vs_base     (win_vs_base),
    .win_head_stride (win_head_stride),
    .win_scale_head_stride(win_scale_head_stride),
    .win_len_bytes   (win_len_bytes),
    .win_scale_len_bytes(win_scale_len_bytes),
    .win_heads       (win_heads),
    .events_done     (events_done),
    .jobs_done       (jobs_done),
    .dma_err         (dma_err)
  );

  tb_axi_slave #(.STALL(1'b0)) u_mem (
    .clk       (clk),
    .rst_n     (rst_n),
    .s_arvalid (m_arvalid),
    .s_arready (m_arready),
    .s_araddr  (m_araddr),
    .s_arlen   (m_arlen),
    .s_arsize  (m_arsize),
    .s_arburst (m_arburst),
    .s_rvalid  (m_rvalid),
    .s_rready  (m_rready),
    .s_rdata   (m_rdata),
    .s_rlast   (m_rlast)
  );

  assign kv_ready = 1'b1;

  int checks = 0;
  int loop_jobs = 0;
  int dma_descs = 0;
  int kv_records = 0;
  int kv_events = 0;
  int event_irqs = 0;
  int irq_edges = 0;
  int token_dones = 0;
  int done_pulses = 0;
  int compute_pops = 0;
  int checked_words = 0;

  logic        irq_prev = 1'b0;
  logic        exp_valid [0:1];
  logic [31:0] exp_src   [0:1];
  int          exp_beats [0:1];
  logic        checked   [0:1];

  logic [31:0] compute_delay;
  logic        compute_busy;
  logic        compute_cool;
  logic        event_ack;

  function automatic logic [127:0] payload(input logic [31:0] a);
    payload = {a ^ 32'hDEAD_BEEF, ~a, a + 32'h0101_0101, a};
  endfunction

  task automatic fail(input string msg);
    $fatal(1, "TB_PL_TOP_FAIL: %s", msg);
  endtask

  // -------------------------------------------------------------------------
  // Datapath model: consume one buffer, two-cycle latency.
  // -------------------------------------------------------------------------
  always_ff @(posedge clk) begin
    if (!rst_n) begin
      compute_done  <= 1'b0;
      compute_delay <= '0;
      compute_busy  <= 1'b0;
      compute_cool  <= 1'b0;
    end else begin
      compute_done <= 1'b0;
      if (compute_cool) begin
        compute_cool <= 1'b0;          // one-cycle cooldown after a pop
      end else if (!compute_busy) begin
        if (compute_req) begin
          compute_busy  <= 1'b1;
          compute_delay <= 32'd2;
        end
      end else if (compute_delay != 0) begin
        compute_delay <= compute_delay - 32'd1;
      end else begin
        compute_done <= 1'b1;
        compute_busy <= 1'b0;
        compute_cool <= 1'b1;
      end
    end
  end

  // -------------------------------------------------------------------------
  // IRQ acknowledgement: clear the event source once per event.
  // Job source is masked in this test.
  // -------------------------------------------------------------------------
  always_ff @(posedge clk) begin
    if (!rst_n) begin
      w1c_event  <= 1'b0;
      w1c_job    <= 1'b0;
      event_ack  <= 1'b0;
    end else begin
      w1c_event <= 1'b0;
      w1c_job   <= 1'b0;
      if (!event_ack && (irq_event_count != 0)) begin
        if (irq_event_count != 32'd1) fail("duplicate event IRQ before clear");
        event_irqs <= event_irqs + 1;
        event_ack  <= 1'b1;
        w1c_event  <= 1'b1;
      end else begin
        event_ack <= 1'b0;
      end
      if (compute_done) begin
        compute_pops <= compute_pops + 1;
      end
    end
  end

  // -------------------------------------------------------------------------
  // Job stream / DMA / integrity / KV monitors
  // -------------------------------------------------------------------------
  always @(posedge clk) begin
    if (rst_n) begin
      if (dut.loop_job_valid && dut.loop_job_ready) begin
        if (dut.loop_job_index != loop_jobs[9:0])
          fail($sformatf("loop job index %0d != %0d", dut.loop_job_index, loop_jobs));
        if (dut.loop_job_op != (loop_jobs % 12))
          fail("loop job op order");
        if (dut.loop_job_layer != ((loop_jobs / 12) % 36))
          fail("loop job layer order");
        if (dut.loop_job_token != (((loop_jobs / 12) / 36) & 1))
          fail("loop job token order");
        if (dut.loop_job_tile != TILE[12:0]) fail("loop job tile");
        loop_jobs = loop_jobs + 1;
        checks = checks + 5;
      end

      if (dut.dma_desc_valid && dut.dma_desc_ready) begin
        int b;
        b = dut.dma_desc_buf;
        if (dut.dma_buf_ready[b]) fail("DMA overwrote a ready buffer");
        if (exp_valid[b] && !checked[b]) fail("buffer reloaded before check");
        exp_valid[b] = 1'b1;
        exp_src[b]   = dut.dma_desc_src;
        exp_beats[b] = int'(dut.dma_desc_bytes) / 16;
        checked[b]   = 1'b0;
        dma_descs = dma_descs + 1;
        checks = checks + 2;
      end

      for (int b = 0; b < 2; b++) begin
        if (dut.dma_buf_ready[b] && exp_valid[b] && !checked[b]) begin
          for (int i = 0; i < exp_beats[b]; i++) begin
            if (dut.u_dma.mem[b * (BUF / 16) + i] !== payload(exp_src[b] + i * 16))
              fail($sformatf("DMA payload mismatch buf=%0d beat=%0d", b, i));
            checked_words = checked_words + 1;
          end
          checked[b] = 1'b1;
        end
      end

      if (dut.compute_req) begin
        if (!dut.dma_buf_ready[dut.compute_buf])
          fail("compute_req without a ready buffer");
        checks = checks + 1;
      end
      if ((dut.kv_valid == 8'hFF) && dut.kv_ready) begin
        if (dut.kv_we !== 8'hFF) fail("kv_we incomplete");
        if (dut.kv_layer != ((kv_events % 36))) fail("kv layer order");
        if (dut.kv_pos != ((kv_events / 36) & 15)) fail("kv pos order");
        for (int h = 0; h < 8; h++) begin
          if (dut.kv_k_addr[h*32 +: 32] >= 32'hE800_0000) fail("kv k range");
          if (dut.kv_v_addr[h*32 +: 32] >= 32'hE800_0000) fail("kv v range");
        end
        kv_records = kv_records + 8;
        kv_events  = kv_events + 1;
        checks = checks + 2;
      end

      if (token_done) token_dones = token_dones + 1;
      if (done)       done_pulses = done_pulses + 1;
      if (irq && !irq_prev) irq_edges = irq_edges + 1;
      irq_prev <= irq;
    end
  end

  // -------------------------------------------------------------------------
  // Stimulus and final checks
  // -------------------------------------------------------------------------
  initial begin
    start          = 1'b0;
    irq_enable     = 1'b1;
    irq_mask_job   = 1'b1;
    irq_mask_event = 1'b0;
    buf_rsel       = 1'b0;
    buf_raddr      = 4'd0;

    for (int b = 0; b < 2; b++) begin
      exp_valid[b] = 1'b0;
      exp_src[b]   = '0;
      exp_beats[b] = 0;
      checked[b]   = 1'b1;
    end

    repeat (5) @(negedge clk);
    rst_n = 1'b1;
    @(negedge clk);
    start = 1'b1;
    @(posedge clk);
    @(negedge clk);
    start = 1'b0;

    while (!done) @(negedge clk);
    repeat (30) @(negedge clk);

    if (loop_jobs != 864) fail($sformatf("loop jobs=%0d", loop_jobs));
    if (dma_descs != 864) fail($sformatf("dma descriptors=%0d", dma_descs));
    if (kv_records != 576) fail($sformatf("kv records=%0d", kv_records));
    if (kv_events != 72) fail($sformatf("kv events=%0d", kv_events));
    if (event_irqs != 72) fail($sformatf("event irqs=%0d", event_irqs));
    if (irq_edges != 72) fail($sformatf("irq edges=%0d", irq_edges));
    if (events_done != 72) fail($sformatf("events_done=%0d", events_done));
    if (jobs_done != 864) fail($sformatf("jobs_done=%0d", jobs_done));
    if (irq_job_count != 864) fail($sformatf("irq_job_count=%0d", irq_job_count));
    if (irq_event_count != 0) fail("event count not acknowledged");
    if (token_dones != 2) fail($sformatf("token_done=%0d", token_dones));
    if (done_pulses != 1) fail($sformatf("done=%0d", done_pulses));
    if (compute_pops != 864) fail($sformatf("compute pops=%0d", compute_pops));
    if (checked_words != 3456) fail($sformatf("checked words=%0d", checked_words));
    if (dma_err != 0) fail($sformatf("dma_err=%0h", dma_err));
    if (busy !== 1'b0) fail("busy still high at end");
    if (irq !== 1'b0) fail("irq high at end");

    $display("TB_PL_TOP_PASS events=72 jobs=864 kv=576 irq=72 checks=%0d", checks);
    $finish;
  end

  initial begin
    #2000000;
    $fatal(1, "TB_PL_TOP_FAIL: watchdog");
  end

endmodule
