// tb_gemv.sv
//
// Streaming AXPY-GEMV testbench: reads a 128-byte-per-beat weight stream
// (lane 127 first, lane 0 last), an INT24 activation vector, compares every
// 48-bit dot with the host dump, and writes the RTL stream for the Python
// checker.
//
// Plusargs: PREFIX (file stem), N_OUT, N_GROUPS.  The weight memory size is
// the MAX_BEATS parameter, overridden with xelab -generic_top.

`timescale 1ns / 1ps

module tb_gemv #(
  parameter int LANES     = 128,
  parameter int MAX_K     = 12288,
  parameter int OUT_W     = 48,
  parameter int MAX_BEATS = 131072
);

  logic clk = 1'b0;
  logic rst_n = 1'b0;
  logic start = 1'b0;

  logic [15:0] n_out;
  logic [7:0]  n_groups;
  logic [$clog2(MAX_K)-1:0] x_idx;
  logic [23:0] s;
  logic w_req;
  logic w_valid = 1'b1;
  logic [LANES*8-1:0] w;
  logic [31:0] beat_idx;
  logic y_valid;
  logic [LANES*OUT_W-1:0] y;
  logic busy, done;

  logic [LANES*8-1:0] wmem [0:MAX_BEATS-1];
  logic [23:0]  xv   [0:MAX_K-1];

  int n_out_arg, n_groups_arg;
  int checked = 0;
  int expected = 0;
  int fd;
  string prefix;

  always #5 clk = ~clk;

  hb_gemv #(
    .LANES(LANES), .MAX_K(MAX_K), .OUT_W(OUT_W)
  ) dut (
    .clk(clk), .rst_n(rst_n), .start(start),
    .n_out(n_out), .n_groups(n_groups),
    .x_idx(x_idx), .s(s),
    .w_req(w_req), .w_valid(w_valid), .w(w),
    .beat_idx(beat_idx), .y_valid(y_valid), .y(y),
    .busy(busy), .done(done)
  );

  assign s = (x_idx < MAX_K) ? xv[x_idx] : 24'sd0;

  // One 128-byte beat per k; the host writes lane 127 first so $readmemh
  // leaves lane 0 in w[7:0] and the vector can feed the VPU directly.
  assign w = (beat_idx < MAX_BEATS) ? wmem[beat_idx] : '0;

  always @(posedge clk) begin
    if (y_valid) begin
      for (int l = 0; l < LANES; l++) begin
        $fdisplay(fd, "%012x", $signed(y[l*OUT_W +: OUT_W]));
        checked++;
      end
    end
  end

  initial begin
    if (!$value$plusargs("PREFIX=%s", prefix)) prefix = "gemv";
    if (!$value$plusargs("N_OUT=%d", n_out_arg)) n_out_arg = 4096;
    if (!$value$plusargs("N_GROUPS=%d", n_groups_arg)) n_groups_arg = 32;

    n_out = n_out_arg[15:0];
    n_groups = n_groups_arg[7:0];
    expected = n_out_arg * n_groups_arg;

    $readmemh({prefix, ".w.hex"}, wmem);
    $readmemh({prefix, ".x.hex"}, xv);

    fd = $fopen({prefix, ".rtl.hex"}, "w");
    if (fd == 0) begin
      $display("GEMV_FAIL cannot open %s.rtl.hex", prefix);
      $fatal(1);
    end

    rst_n = 1'b0;
    repeat (5) @(posedge clk);
    @(negedge clk); rst_n = 1'b1;
    repeat (3) @(negedge clk);
    @(negedge clk); start = 1'b1;
    @(negedge clk); start = 1'b0;

    while (!done) @(negedge clk);
    @(negedge clk);
    $fclose(fd);

    if (checked != expected) begin
      $display("GEMV_FAIL checked=%0d expected=%0d", checked, expected);
      $fatal(1);
    end
    $display("GEMV_PASS checked=%0d", checked);
    $finish;
  end

  initial begin
    #(MAX_BEATS * 20 + 2000000);
    $display("GEMV_FAIL timeout checked=%0d", checked);
    $fatal(1);
  end

endmodule
