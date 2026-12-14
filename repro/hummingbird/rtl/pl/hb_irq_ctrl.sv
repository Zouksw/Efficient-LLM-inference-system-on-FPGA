`timescale 1ns/1ps
// ---------------------------------------------------------------------------
// hb_irq_ctrl -- job/event completion counters with a level-sensitive IRQ.
//
//   job_done   : one-cycle pulse per completed job descriptor (DMA finish)
//   event_done : one-cycle pulse per completed (pos,layer) event
//
// Both are counted.  An interrupt is pending while a source counter is
// non-zero; `irq` is the level OR of the unmasked pending sources.  A write-
// one-to-clear on a source clears that source's counter (W1C).  A pulse that
// lands in the same cycle as its W1C is not lost: the counter reloads to 1.
// ---------------------------------------------------------------------------
module hb_irq_ctrl (
  input  logic        clk,
  input  logic        rst_n,
  input  logic        job_done,
  input  logic        event_done,
  input  logic        irq_enable,
  input  logic        irq_mask_job,
  input  logic        irq_mask_event,
  input  logic        w1c_job,
  input  logic        w1c_event,
  output logic        irq,
  output logic [31:0] job_count,
  output logic [31:0] event_count,
  output logic        job_pending,
  output logic        event_pending
);

  logic [31:0] job_count_r;
  logic [31:0] event_count_r;

  assign job_count     = job_count_r;
  assign event_count   = event_count_r;
  assign job_pending   = (job_count_r != 32'd0) || job_done;
  assign event_pending = (event_count_r != 32'd0) || event_done;
  assign irq           = irq_enable &&
                         ((job_pending   && !irq_mask_job) ||
                          (event_pending && !irq_mask_event));

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      job_count_r   <= 32'd0;
      event_count_r <= 32'd0;
    end else begin
      if (w1c_job) begin
        job_count_r <= job_done ? 32'd1 : 32'd0;
      end else if (job_done) begin
        job_count_r <= job_count_r + 32'd1;
      end

      if (w1c_event) begin
        event_count_r <= event_done ? 32'd1 : 32'd0;
      end else if (event_done) begin
        event_count_r <= event_count_r + 32'd1;
      end
    end
  end

endmodule
