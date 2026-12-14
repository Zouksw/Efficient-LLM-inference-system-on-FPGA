`timescale 1ns/1ps
// ---------------------------------------------------------------------------
// tb_dma -- hb_dma_reader ping-pong, integrity, overlap and error checks.
// ---------------------------------------------------------------------------
module tb_dma;

  localparam int BUF_BYTES = 256;   // 16 beats, keeps simulation short

  logic clk = 1'b0;
  logic rst_n = 1'b0;
  always #5 clk = ~clk;

  logic        desc_valid;
  logic        desc_ready;
  logic [31:0] desc_src;
  logic [31:0] desc_bytes;
  logic        desc_buf;
  logic [1:0]  buf_ready;
  logic [1:0]  buf_release;
  logic [1:0]  buf_free;
  logic        buf_rsel;
  logic [3:0]  buf_raddr;
  logic [127:0] buf_rdata;
  logic        irq;
  logic        busy;
  logic        done;
  logic        done_buf;
  logic [31:0] err_flags;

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

  hb_dma_reader #(
    .ADDR_W    (32),
    .BUF_BYTES (BUF_BYTES)
  ) dut (
    .clk         (clk),
    .rst_n       (rst_n),
    .desc_valid  (desc_valid),
    .desc_ready  (desc_ready),
    .desc_src    (desc_src),
    .desc_bytes  (desc_bytes),
    .desc_buf    (desc_buf),
    .buf_ready   (buf_ready),
    .buf_release (buf_release),
    .buf_free    (buf_free),
    .buf_rsel    (buf_rsel),
    .buf_raddr   (buf_raddr),
    .buf_rdata   (buf_rdata),
    .irq         (irq),
    .busy        (busy),
    .done        (done),
    .done_buf    (done_buf),
    .err_flags   (err_flags),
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

  tb_axi_slave #(.STALL(1'b1)) u_mem (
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

  int checks = 0;
  int sent = 0;
  int irqs = 0;
  int dones = 0;
  logic irq_prev = 1'b0;
  logic done_prev = 1'b0;

  function automatic logic [127:0] payload(input logic [31:0] a);
    payload = {a ^ 32'hDEAD_BEEF, ~a, a + 32'h0101_0101, a};
  endfunction

  task automatic fail(input string msg);
    $fatal(1, "TB_DMA_FAIL: %s", msg);
  endtask

  always_ff @(posedge clk) begin
    if (rst_n) begin
      if (irq) begin
        irqs = irqs + 1;
        if (irq_prev) fail("irq stayed high for more than one cycle");
      end
      irq_prev <= irq;
      if (done) begin
        dones = dones + 1;
        if (done_prev) fail("done stayed high for more than one cycle");
      end
      done_prev <= done;
    end
  end

  task automatic send_desc(input logic [31:0] src,
                           input logic [31:0] bytes,
                           input logic        b);
    @(negedge clk);
    desc_valid = 1'b1;
    desc_src   = src;
    desc_bytes = bytes;
    desc_buf   = b;
    #1;
    while (!desc_ready) begin
      @(negedge clk);
      #1;
    end
    @(posedge clk);       // handshake
    @(negedge clk);
    desc_valid = 1'b0;
    sent = sent + 1;
  endtask

  task automatic wait_ready(input logic b);
    int guard = 0;
    @(negedge clk);
    while (!buf_ready[b]) begin
      @(negedge clk);
      guard = guard + 1;
      if (guard > 2000) fail("timeout waiting for buf_ready");
    end
    checks = checks + 1;
  endtask

  task automatic release_buf(input logic b);
    @(negedge clk);
    buf_release[b] = 1'b1;
    @(posedge clk);
    @(negedge clk);
    buf_release[b] = 1'b0;
  endtask

  task automatic check_buf(input logic b, input int beats, input logic [31:0] src);
    for (int i = 0; i < beats; i++) begin
      if (dut.mem[int'(b) * (BUF_BYTES / 16) + i] !== payload(src + i * 16)) begin
        fail($sformatf("data mismatch buf=%0d beat=%0d", b, i));
      end
      checks = checks + 1;
    end
  endtask

  // Exercise the consumer read port (1-cycle latency) while the buffer is held.
  task automatic check_read_port(input logic b, input int idx, input logic [31:0] src);
    @(negedge clk);
    buf_rsel  = b;
    buf_raddr = idx[3:0];
    #1;
    @(posedge clk);
    @(negedge clk);
    if (buf_rdata !== payload(src + idx * 16))
      fail($sformatf("read-port mismatch buf=%0d beat=%0d", b, idx));
    checks = checks + 1;
  endtask

  task automatic expect_blocked(input logic b, input int cycles);
    @(negedge clk);
    desc_valid = 1'b1;
    desc_src   = 32'h0000_3000;
    desc_bytes = 32'd16;
    desc_buf   = b;
    #1;
    for (int i = 0; i < cycles; i++) begin
      if (desc_ready !== 1'b0) fail("desc_ready high for a held buffer");
      checks = checks + 1;
      @(negedge clk);
      #1;
    end
    desc_valid = 1'b0;
  endtask

  initial begin
    desc_valid  = 1'b0;
    desc_src    = '0;
    desc_bytes  = '0;
    desc_buf    = 1'b0;
    buf_release = 2'b00;
    buf_rsel    = 1'b0;
    buf_raddr   = 4'd0;

    repeat (5) @(negedge clk);
    rst_n = 1'b1;
    repeat (2) @(negedge clk);

    // --- descriptor A loads into buffer 0 ---------------------------------
    send_desc(32'h0000_1000, 32'd64, 1'b0);
    if (busy !== 1'b1) fail("busy not set during descriptor A");
    wait_ready(1'b0);
    check_buf(1'b0, 4, 32'h0000_1000);
    checks = checks + 1;

    // --- B loads while A is still full and unreleased (overlap) -----------
    send_desc(32'h0000_2000, 32'd48, 1'b1);
    while (!buf_ready[1]) begin
      // A remains published and byte-stable for the whole B transfer.
      if (buf_ready[0] !== 1'b1) fail("A dropped during B load");
      if (dut.mem[0] !== payload(32'h0000_1000)) fail("A corrupted during B load");
      @(negedge clk);
    end
    wait_ready(1'b1);
    check_buf(1'b1, 3, 32'h0000_2000);
    check_buf(1'b0, 4, 32'h0000_1000);       // A survived B's transfer
    check_read_port(1'b0, 0, 32'h0000_1000);
    check_read_port(1'b1, 2, 32'h0000_2000);
    if (buf_ready !== 2'b11) fail("both buffers should be full");
    checks = checks + 1;

    // --- A cannot be overwritten until released ---------------------------
    expect_blocked(1'b0, 6);
    release_buf(1'b0);
    checks = checks + 1;
    send_desc(32'h0000_4000, 32'd32, 1'b0);
    wait_ready(1'b0);
    check_buf(1'b0, 2, 32'h0000_4000);

    // --- length errors consume a descriptor but never publish data --------
    release_buf(1'b1);
    send_desc(32'h0000_5000, 32'd0,   1'b1);   // zero
    send_desc(32'h0000_5100, 32'd300, 1'b1);   // > BUF_BYTES
    send_desc(32'h0000_5200, 32'd20,  1'b1);   // not 16 B aligned
    if (err_flags[0] !== 1'b1) fail("err_len not raised");
    if (err_flags[1] !== 1'b0) fail("unexpected protocol error");
    if (err_flags[2] !== 1'b0) fail("unexpected release error");
    checks = checks + 3;

    release_buf(1'b0);

    // --- back-to-back alternating descriptors ------------------------------
    for (int i = 0; i < 8; i++) begin
      logic [31:0] s;
      logic        b;
      s = 32'h0000_6000 + i * 32'h100;
      b = i[0];
      send_desc(s, 32'd32, b);
      wait_ready(b);
      check_buf(b, 2, s);
      release_buf(b);
    end

    repeat (4) @(negedge clk);
    if (busy !== 1'b0) fail("busy still set at end");
    if (irqs != sent) fail($sformatf("irq count %0d != descriptors %0d", irqs, sent));
    if (dones != sent) fail("done pulse count mismatch");
    if (buf_ready !== 2'b00) fail("buffer left ready at end");
    if (buf_free !== 2'b11) fail("buffers not free at end");
    checks = checks + 4;

    $display("TB_DMA_PASS checks=%0d descriptors=%0d overlap=1 integrity=1",
             checks, sent);
    $finish;
  end

  initial begin
    #500000;
    $fatal(1, "TB_DMA_FAIL: watchdog");
  end

endmodule
