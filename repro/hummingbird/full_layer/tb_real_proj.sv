// tb_real_proj.sv
//
// Full-width real-weight projection test for the integrated layer-0 top's
// contract.  It instantiates the *existing* hb_gemv and hb_scale_resid blocks
// with the top's q-stage parameters:
//
//   N=4096 outputs, K=4096 inputs, NG=32 groups, GMAX=96 (top shared scale
//   block), W4 group-128 weights, INT24 activations, INT48 dots, Q16.16 y.
//
// The TB owns the top's glue: zero the whole N*GMAX dot region before the
// GEMV, snapshot each 128-output y_valid block into the dot bank, stream the
// N*GMAX scale region (zeros for groups >= NG), write the residual, run
// hb_scale_resid, and dump both the dots and the Q16.16 y.
//
// Files (all relative to the xsim cwd):
//   ../vectors/q.w.hex       g -> ob -> k weight beats, lane 0 in bits 7:0
//   ../vectors/q.x.hex       INT24 activation
//   ../vectors/q.scale.hex   output-major, GMAX groups per output
//   ../vectors/q.resid.hex   Q16.16 residual
//   ../vectors/q.expected.hex Q16.16 expected (not used for pass/fail here)
//   q.dots.rtl.hex, q.y.rtl.hex outputs
//
// Plusarg: SHIFT (E = W + e_act).  PREFIX defaults to ../vectors/q and is not
// passed through xsim's argument parser (a ".." plusarg is rejected here).

`timescale 1ns / 1ps

module tb_real_proj #(
  parameter int N        = 4096,
  parameter int K        = 4096,
  parameter int GMAX     = 96,
  parameter int NG       = 32,
  parameter int LANES    = 128,
  parameter int MAX_BEATS = N * NG,
  parameter int AW = (N > 1) ? $clog2(N) : 1,
  parameter int GW = (GMAX > 1) ? $clog2(GMAX) : 1,
  parameter int DW = ((N * GMAX) > 1) ? $clog2(N * GMAX) : 1
);

  localparam int NBLOCKS = N / LANES;

  logic clk = 1'b0;
  logic rst_n = 1'b0;

  // hb_gemv
  logic start = 1'b0;
  logic [15:0] n_out = N[15:0];
  logic [7:0]  n_groups = NG[7:0];
  logic [$clog2(K)-1:0] x_idx;
  logic [23:0] s;
  logic w_req;
  logic w_valid = 1'b1;
  logic [LANES*8-1:0] w;
  logic [31:0] beat_idx;
  logic y_valid;
  logic [LANES*48-1:0] y;
  logic gemv_busy, gemv_done;

  // hb_scale_resid
  logic sr_start = 1'b0;
  logic [7:0] scale_shift = '0;
  logic dot_we;
  logic [DW-1:0] dot_addr;
  logic signed [47:0] dot_data;
  logic scl_we = 1'b0;
  logic [DW-1:0] scl_addr = '0;
  logic signed [31:0] scl_data = '0;
  logic r_we = 1'b0;
  logic [AW-1:0] r_addr = '0;
  logic signed [31:0] r_data = '0;
  logic sr_busy, sr_done;
  logic [AW-1:0] y_addr = '0;
  logic signed [31:0] y_data;

  logic [LANES*8-1:0]  wmem [0:MAX_BEATS-1];
  logic [23:0]         xv   [0:K-1];
  logic signed [31:0]  scv  [0:N*GMAX-1];
  logic signed [31:0]  rv   [0:N-1];
  logic signed [31:0]  ev   [0:N-1];

  // Dot-bank copy state.  dot_we/address/data are combinational so the DUT
  // samples the intended lane at the same posedge the TB advances copy_lane.
  logic        copy_pending = 1'b0;
  int          copy_lane = 0;
  int          copy_block = 0;
  int          block_count = 0;
  logic [47:0] ysnap [0:LANES-1];

  // Zero-fill state (S_PJ_ZERODOT equivalent).
  logic        zero_fill = 1'b0;
  int          zero_idx = 0;

  assign dot_we   = zero_fill ? 1'b1 : copy_pending;
  assign dot_addr = zero_fill
                    ? zero_idx[DW-1:0]
                    : DW'(((copy_block % NBLOCKS) * LANES + copy_lane) * GMAX
                          + (copy_block / NBLOCKS));
  assign dot_data = zero_fill ? 48'sd0 : ysnap[copy_lane];

  assign s = (x_idx < K) ? xv[x_idx] : 24'sd0;
  assign w = (beat_idx < MAX_BEATS) ? wmem[beat_idx] : '0;

  hb_gemv #(
    .LANES(LANES), .MAX_K(K), .OUT_W(48)
  ) u_gemv (
    .clk(clk), .rst_n(rst_n), .start(start),
    .n_out(n_out), .n_groups(n_groups),
    .x_idx(x_idx), .s(s),
    .w_req(w_req), .w_valid(w_valid), .w(w),
    .beat_idx(beat_idx), .y_valid(y_valid), .y(y),
    .busy(gemv_busy), .done(gemv_done)
  );

  hb_scale_resid #(
    .N(N), .G(GMAX), .AW(AW), .GW(GW), .DW(DW)
  ) u_sr (
    .clk(clk), .rst_n(rst_n), .start(sr_start),
    .scale_shift(scale_shift),
    .dot_we(dot_we), .dot_addr(dot_addr), .dot_data(dot_data),
    .scl_we(scl_we), .scl_addr(scl_addr), .scl_data(scl_data),
    .r_we(r_we), .r_addr(r_addr), .r_data(r_data),
    .busy(sr_busy), .done(sr_done),
    .y_addr(y_addr), .y_data(y_data)
  );

  always #5 clk = ~clk;

  int cyc = 0;
  always @(posedge clk) cyc <= cyc + 1;

  int fd_dots;
  int fd_y;
  int checked_dots = 0;
  int checked_y = 0;
  string prefix;
  int shift_arg;
  int i;
  bit gemv_done_seen = 1'b0;

  // Snapshot the 128 outputs of one group/block, then copy them into the dot
  // bank over the next 128 cycles.  hb_gemv's next y_valid is >128 cycles
  // later (S_CLEAR + S_PRIME + 128 beats + S_DRAIN), so copies never overlap.
  always @(posedge clk) begin
    if (!rst_n) begin
      copy_pending <= 1'b0;
      copy_lane <= 0;
      copy_block <= 0;
      block_count <= 0;
      gemv_done_seen <= 1'b0;
    end else begin
      if (gemv_done) gemv_done_seen <= 1'b1;

      if (y_valid) begin
        for (int l = 0; l < LANES; l++)
          ysnap[l] <= y[l*48 +: 48];
        copy_pending <= 1'b1;
        copy_lane <= 0;
        copy_block <= block_count;
        block_count <= block_count + 1;
      end

      if (copy_pending) begin
        $fdisplay(fd_dots, "%012x", ysnap[copy_lane]);
        checked_dots <= checked_dots + 1;
        if (copy_lane == LANES - 1)
          copy_pending <= 1'b0;
        else
          copy_lane <= copy_lane + 1;
      end
    end
  end

  initial begin
    if (!$value$plusargs("PREFIX=%s", prefix)) prefix = "../vectors/q";
    if (!$value$plusargs("SHIFT=%d", shift_arg)) begin
      $display("PROJ_FAIL no SHIFT plusarg");
      $fatal(1);
    end
    scale_shift = shift_arg[7:0];

    $readmemh({prefix, ".w.hex"}, wmem);
    $readmemh({prefix, ".x.hex"}, xv);
    $readmemh({prefix, ".scale.hex"}, scv);
    $readmemh({prefix, ".resid.hex"}, rv);
    $readmemh({prefix, ".expected.hex"}, ev);

    fd_dots = $fopen({prefix, ".dots.rtl.hex"}, "w");
    fd_y    = $fopen({prefix, ".y.rtl.hex"}, "w");
    if (fd_dots == 0 || fd_y == 0) begin
      $display("PROJ_FAIL cannot open output files");
      $fatal(1);
    end

    rst_n = 1'b0;
    repeat (5) @(posedge clk);
    @(negedge clk); rst_n = 1'b1;
    repeat (2) @(negedge clk);

    // S_PJ_ZERODOT: clear the whole N*GMAX shared dot region.
    zero_fill = 1'b1;
    for (i = 0; i < N*GMAX; i = i + 1) begin
      zero_idx = i;
      @(posedge clk);
      #1;
    end
    zero_fill = 1'b0;
    @(negedge clk);

    // GEMV, with the copy FSM writing real dots into the bank.
    @(negedge clk); start = 1'b1;
    @(negedge clk); start = 1'b0;

    while (!(gemv_done_seen && !copy_pending
             && block_count == NBLOCKS*NG))
      @(negedge clk);

    // S_PJ_SCL: stream the whole N*GMAX scale region.
    for (i = 0; i < N*GMAX; i = i + 1) begin
      scl_we = 1'b1;
      scl_addr = i[DW-1:0];
      scl_data = scv[i];
      @(posedge clk);
      #1;
    end
    scl_we = 1'b0;

    // S_PJ_RES: residual write.
    for (i = 0; i < N; i = i + 1) begin
      r_we = 1'b1;
      r_addr = i[AW-1:0];
      r_data = rv[i];
      @(posedge clk);
      #1;
    end
    r_we = 1'b0;

    @(negedge clk); sr_start = 1'b1;
    @(negedge clk); sr_start = 1'b0;
    while (!sr_done) @(negedge clk);

    // Read back Q16.16 y.
    for (i = 0; i < N; i = i + 1) begin
      y_addr = i[AW-1:0];
      @(posedge clk);
      #1;
      $fdisplay(fd_y, "%08x", y_data);
      checked_y = checked_y + 1;
    end

    $fclose(fd_dots);
    $fclose(fd_y);

    if (block_count != NBLOCKS*NG) begin
      $display("PROJ_FAIL blocks=%0d expected=%0d", block_count, NBLOCKS*NG);
      $fatal(1);
    end
    if (checked_dots != NG*N || checked_y != N) begin
      $display("PROJ_FAIL dots=%0d y=%0d", checked_dots, checked_y);
      $fatal(1);
    end
    $display("PROJ_CYCLES %0d", cyc);
    $display("PROJ_DONE dots=%0d y=%0d shift=%0d", checked_dots, checked_y,
             scale_shift);
    $finish;
  end

  initial begin
    #(200_000_000);
    $display("PROJ_FAIL timeout cyc=%0d blocks=%0d", cyc, block_count);
    $fatal(1);
  end

endmodule
