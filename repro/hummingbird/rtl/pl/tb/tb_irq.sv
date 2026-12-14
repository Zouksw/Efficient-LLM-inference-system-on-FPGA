`timescale 1ns/1ps
// ---------------------------------------------------------------------------
// tb_irq -- level IRQ, W1C, mask/enable, and 72 event interrupts.
// ---------------------------------------------------------------------------
module tb_irq;

  logic clk = 1'b0;
  logic rst_n = 1'b0;
  always #5 clk = ~clk;

  logic        job_done;
  logic        event_done;
  logic        irq_enable;
  logic        irq_mask_job;
  logic        irq_mask_event;
  logic        w1c_job;
  logic        w1c_event;
  logic        irq;
  logic [31:0] job_count;
  logic [31:0] event_count;
  logic        job_pending;
  logic        event_pending;

  hb_irq_ctrl dut (
    .clk           (clk),
    .rst_n         (rst_n),
    .job_done      (job_done),
    .event_done    (event_done),
    .irq_enable    (irq_enable),
    .irq_mask_job  (irq_mask_job),
    .irq_mask_event(irq_mask_event),
    .w1c_job       (w1c_job),
    .w1c_event     (w1c_event),
    .irq           (irq),
    .job_count     (job_count),
    .event_count   (event_count),
    .job_pending   (job_pending),
    .event_pending (event_pending)
  );

  int checks = 0;
  int event_edges = 0;
  logic irq_prev = 1'b0;
  logic count_phase = 1'b0;

  always_ff @(posedge clk) begin
    if (rst_n) begin
      if (count_phase && irq && !irq_prev) event_edges = event_edges + 1;
      irq_prev <= irq;
    end
  end

  task automatic fail(input string msg);
    $fatal(1, "TB_IRQ_FAIL: %s", msg);
  endtask

  task automatic pulse_job;
    @(negedge clk);
    job_done = 1'b1;
    @(posedge clk);
    @(negedge clk);
    job_done = 1'b0;
  endtask

  task automatic pulse_event;
    @(negedge clk);
    event_done = 1'b1;
    @(posedge clk);
    @(negedge clk);
    event_done = 1'b0;
  endtask

  task automatic clear_job;
    @(negedge clk);
    w1c_job = 1'b1;
    @(posedge clk);
    @(negedge clk);
    w1c_job = 1'b0;
  endtask

  task automatic clear_event;
    @(negedge clk);
    w1c_event = 1'b1;
    @(posedge clk);
    @(negedge clk);
    w1c_event = 1'b0;
  endtask

  initial begin
    job_done       = 1'b0;
    event_done     = 1'b0;
    irq_enable     = 1'b1;
    irq_mask_job   = 1'b0;
    irq_mask_event = 1'b0;
    w1c_job        = 1'b0;
    w1c_event      = 1'b0;

    repeat (5) @(negedge clk);
    rst_n = 1'b1;
    repeat (2) @(negedge clk);

    if (irq !== 1'b0) fail("irq high after reset");
    checks = checks + 1;

    // --- disabled ---------------------------------------------------------
    irq_enable = 1'b0;
    pulse_event();
    if (event_count !== 32'd1) fail("event not counted while disabled");
    if (irq !== 1'b0) fail("irq asserted while disabled");
    clear_event();
    irq_enable = 1'b1;
    checks = checks + 2;

    // --- event masked -----------------------------------------------------
    irq_mask_event = 1'b1;
    pulse_event();
    if (irq !== 1'b0) fail("masked event raised irq");
    irq_mask_event = 1'b0;
    #1;
    if (irq !== 1'b1) fail("unmasking pending event did not raise irq");
    clear_event();
    checks = checks + 3;

    // --- job source -------------------------------------------------------
    irq_mask_event = 1'b1;              // isolate the job pending bit
    for (int i = 0; i < 12; i++) pulse_job();
    if (job_count !== 32'd12) fail("job_count != 12");
    if (irq !== 1'b1) fail("job pending did not raise irq");
    if (event_count !== 32'd0) fail("event_count changed on job pulses");
    clear_job();
    if (job_count !== 32'd0) fail("W1C job did not clear counter");
    if (irq !== 1'b0) fail("irq stuck after job clear");
    irq_mask_event = 1'b0;
    checks = checks + 5;

    // --- three events before one clear: no lost interrupt -----------------
    pulse_event();
    pulse_event();
    pulse_event();
    if (event_count !== 32'd3) fail("lost event pulses before clear");
    if (irq !== 1'b1) fail("irq not level-held");
    clear_event();
    if (event_count !== 32'd0) fail("event counter not cleared");
    if (irq !== 1'b0) fail("irq not lowered by W1C");
    checks = checks + 4;

    // --- pulse and W1C in the same cycle ----------------------------------
    @(negedge clk);
    event_done = 1'b1;
    w1c_event  = 1'b1;
    @(posedge clk);
    @(negedge clk);
    event_done = 1'b0;
    w1c_event  = 1'b0;
    if (event_count !== 32'd1) fail("simultaneous pulse/W1C lost the event");
    if (irq !== 1'b1) fail("simultaneous pulse/W1C did not leave irq high");
    clear_event();
    checks = checks + 2;

    // --- 72 events, 12 jobs each, event-source IRQ edges ------------------
    irq_mask_job = 1'b1;                // count only event rising edges
    count_phase  = 1'b1;
    for (int e = 0; e < 72; e++) begin
      for (int j = 0; j < 12; j++) pulse_job();
      pulse_event();
      if (event_count !== 32'd1) fail($sformatf("event %0d count", e));
      if (job_count !== (e + 1) * 12) fail($sformatf("event %0d job count", e));
      if (irq !== 1'b1) fail($sformatf("event %0d no irq", e));
      clear_event();
      if (event_count !== 32'd0) fail($sformatf("event %0d clear", e));
      if (irq !== 1'b0) fail($sformatf("event %0d irq stuck", e));
      checks = checks + 5;
    end
    count_phase = 1'b0;
    if (event_edges != 72) fail($sformatf("event IRQ edges=%0d", event_edges));
    if (job_count !== 32'd864) fail("job_count != 864");
    if (irq !== 1'b0) fail("irq high at end");
    checks = checks + 3;

    $display("TB_IRQ_PASS events=72 job_pulses=864 irq_edges=72 checks=%0d", checks);
    $finish;
  end

  initial begin
    #1000000;
    $fatal(1, "TB_IRQ_FAIL: watchdog");
  end

endmodule
