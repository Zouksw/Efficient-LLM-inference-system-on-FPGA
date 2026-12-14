// tb_vpu.sv
//
// Bit-exact acceptance test for hb_vpu (SPEC.md section 5).
//
//   * 16 DOT rows from Python-generated vectors; every row is checked against
//     the reference model including the 4-entry ring accumulator, so rows that
//     reuse a slot accumulate (row 1 is the explicit two-segment case).
//   * 8 AXPY vectors with acc_clear between them; all 128 lanes checked after
//     every vector.
//   * DOT latency is checked to be exactly 17 clk, AXPY exactly 5 clk.
//
// Vectors are produced by gen_vpu_vectors.py into the run directory; xsim is
// run from that directory so the $readmemh names resolve.

`timescale 1ns / 1ps

module tb_vpu;

  localparam int LANES = 128;
  localparam int ACT_W = 24;
  localparam int W_W   = 8;
  localparam int OUT_W = 48;
  localparam int NDOT  = 16;
  localparam int NAXPY = 8;
  localparam int LAT_DOT  = 17;
  localparam int LAT_AXPY = 5;

  logic clk = 1'b0;
  logic rst_n = 1'b0;

  logic                    mode;
  logic                    load_x;
  logic [LANES*ACT_W-1:0]  x;
  logic                    load_s;
  logic [ACT_W-1:0]        s;
  logic                    acc_clear;
  logic [1:0]              acc_sel;
  logic                    in_valid;
  logic [LANES*W_W-1:0]    w;
  logic                    out_valid;
  logic [OUT_W-1:0]        dot;
  logic [LANES*OUT_W-1:0]  y;

  int mismatches = 0;
  int vec_checks = 0;
  int lane_checks = 0;

  always #5 clk = ~clk;

  hb_vpu #(
    .LANES (LANES),
    .CHAIN (4),
    .ACT_W (ACT_W),
    .W_W   (W_W),
    .OUT_W (OUT_W)
  ) dut (
    .clk, .rst_n, .mode, .load_x, .x, .load_s, .s, .acc_clear, .acc_sel,
    .in_valid, .w, .out_valid, .dot, .y
  );

  // ---------------------------------------------------------------------
  // Vector memories
  // ---------------------------------------------------------------------
  logic [ACT_W-1:0] v_x    [0:NDOT*LANES-1];
  logic [W_W-1:0]   v_w    [0:NDOT*LANES-1];
  logic [1:0]       v_sel  [0:NDOT-1];
  logic [OUT_W-1:0] v_dot  [0:NDOT-1];
  logic [OUT_W-1:0] v_tree [0:NDOT-1];
  logic [ACT_W-1:0] v_s    [0:NAXPY-1];
  logic [W_W-1:0]   v_aw   [0:NAXPY*LANES-1];
  logic [OUT_W-1:0] v_y    [0:NAXPY*LANES-1];
  logic [3:0]       v_clr  [0:NAXPY-1];

  // ---------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------
  task automatic wait_out(output int lat);
    lat = 0;
    for (int k = 1; k <= 40; k++) begin
      @(posedge clk); #1;
      if (out_valid) begin
        lat = k;
        break;
      end
    end
  endtask

  task automatic one_dot(input int row);
    int unsigned lat;
    logic [OUT_W-1:0] got;

    @(negedge clk);
    in_valid = 1'b1;
    acc_sel  = v_sel[row];
    for (int l = 0; l < LANES; l++) w[l*W_W +: W_W] = v_w[row*LANES + l];
    @(negedge clk);
    in_valid = 1'b0;
    // The P-cascade needs the weight vector stable for the full chain
    // latency; attention holds each KV vector until out_valid, so mirror
    // that here instead of clearing w after one cycle.
    wait_out(lat);
    w = '0;
    got = dot;
    vec_checks++;
    if (lat != LAT_DOT) begin
      $display("VPU_LAT_DOT row=%0d lat=%0d expected=%0d", row, lat, LAT_DOT);
      mismatches++;
    end
    if (got !== v_dot[row]) begin
      $display("VPU_DOT_MISMATCH row=%0d got=%0h exp=%0h",
               row, got, v_dot[row]);
      mismatches++;
    end
    repeat (3) @(negedge clk);
  endtask

  task automatic one_axpy(input int v, input bit do_clear, input logic [ACT_W-1:0] sv);
    int unsigned lat;

    // capture s (and clear the accumulator while the pipe is empty)
    @(negedge clk);
    mode      = 1'b1;
    load_s    = 1'b1;
    s         = sv;
    acc_clear = do_clear;
    @(negedge clk);
    load_s    = 1'b0;
    acc_clear = 1'b0;
    repeat (2) @(negedge clk);

    @(negedge clk);
    in_valid = 1'b1;
    for (int l = 0; l < LANES; l++) w[l*W_W +: W_W] = v_aw[v*LANES + l];
    @(negedge clk);
    in_valid = 1'b0;
    w = '0;

    wait_out(lat);
    vec_checks++;
    if (lat != LAT_AXPY) begin
      $display("VPU_LAT_AXPY vec=%0d lat=%0d expected=%0d", v, lat, LAT_AXPY);
      mismatches++;
    end
    for (int l = 0; l < LANES; l++) begin
      lane_checks++;
      if (y[l*OUT_W +: OUT_W] !== v_y[v*LANES + l]) begin
        if (mismatches < 25)
          $display("VPU_AXPY_MISMATCH vec=%0d lane=%0d got=%0h exp=%0h",
                   v, l, y[l*OUT_W +: OUT_W], v_y[v*LANES + l]);
        mismatches++;
      end
    end
    repeat (3) @(negedge clk);
  endtask

  // Two DOT transactions in consecutive cycles: the systolic B skew must keep
  // them apart.  Uses an all-ones x (tree = 128) and reads the ring slots that
  // the 16 vector rows left behind.
  task automatic dot_back_to_back(input logic [OUT_W-1:0] exp_a,
                                  input logic [OUT_W-1:0] exp_b);
    logic [OUT_W-1:0] got_a, got_b;
    bit seen_a, seen_b;
    int k, lat_a, lat_b;

    seen_a = 1'b0; seen_b = 1'b0; got_a = '0; got_b = '0;
    lat_a = 0; lat_b = 0;

    @(negedge clk);
    in_valid = 1'b1;
    acc_sel  = 2'd0;
    for (int l = 0; l < LANES; l++) w[l*W_W +: W_W] = 8'sd1;
    @(negedge clk);
    acc_sel  = 2'd1;
    @(negedge clk);
    in_valid = 1'b0;
    w = '0;

    for (k = 1; k <= 24; k++) begin
      @(posedge clk); #1;
      if (out_valid) begin
        if (!seen_a) begin
          seen_a = 1'b1; got_a = dot; lat_a = k;
        end else if (!seen_b) begin
          seen_b = 1'b1; got_b = dot; lat_b = k;
          break;
        end
      end
    end

    // k counts posedges from the negedge that ends the burst, and the burst
    // keeps in_valid high for two edges, so a transaction sampled at edge E is
    // reported at k = LAT_DOT - 1 (one edge earlier than in one_dot()).
    vec_checks++;
    if (!seen_a || !seen_b) begin
      $display("VPU_B2B_MISSING a=%0d b=%0d", seen_a, seen_b);
      mismatches++;
    end else begin
      if (lat_a != LAT_DOT - 1 || lat_b != LAT_DOT) begin
        $display("VPU_B2B_LAT a=%0d b=%0d expected=%0d/%0d",
                 lat_a, lat_b, LAT_DOT - 1, LAT_DOT);
        mismatches++;
      end
      if (got_a !== exp_a) begin
        $display("VPU_B2B_MISMATCH a got=%0h exp=%0h", got_a, exp_a);
        mismatches++;
      end
      if (got_b !== exp_b) begin
        $display("VPU_B2B_MISMATCH b got=%0h exp=%0h", got_b, exp_b);
        mismatches++;
      end
    end
    repeat (3) @(negedge clk);
  endtask

  // ---------------------------------------------------------------------
  // Stimulus
  // ---------------------------------------------------------------------
  initial begin
    mode = 1'b0; load_x = 1'b0; load_s = 1'b0;
    acc_clear = 1'b0; acc_sel = 2'b00; in_valid = 1'b0;
    x = '0; s = '0; w = '0;

    $readmemh("vpu_dot_x.hex",    v_x);
    $readmemh("vpu_dot_w.hex",    v_w);
    $readmemh("vpu_dot_sel.hex",  v_sel);
    $readmemh("vpu_dot_tree.hex", v_tree);
    $readmemh("vpu_dot_exp.hex",  v_dot);
    $readmemh("vpu_axpy_s.hex",   v_s);
    $readmemh("vpu_axpy_clr.hex", v_clr);
    $readmemh("vpu_axpy_w.hex",   v_aw);
    $readmemh("vpu_axpy_exp.hex", v_y);

    rst_n = 1'b0;
    repeat (5) @(posedge clk);
    @(negedge clk); rst_n = 1'b1;
    repeat (4) @(negedge clk);

    // The generator guarantees row 1 is a second segment on slot 0.
    if (v_dot[1] !== (v_dot[0] + v_tree[1])) begin
      $display("VPU_VECTOR_SELFCHECK row1=%0h row0=%0h tree1=%0h",
               v_dot[1], v_dot[0], v_tree[1]);
      mismatches++;
    end

    // ---------------- DOT phase -------------------------------------
    mode = 1'b0;
    repeat (6) @(negedge clk);
    for (int r = 0; r < NDOT; r++) begin
      @(negedge clk);
      load_x = 1'b1;
      for (int l = 0; l < LANES; l++) x[l*ACT_W +: ACT_W] = v_x[r*LANES + l];
      @(negedge clk);
      load_x = 1'b0;
      repeat (3) @(negedge clk);
      one_dot(r);
    end

    // ---------------- AXPY phase ------------------------------------
    repeat (14) @(negedge clk);
    mode = 1'b1;
    repeat (6) @(negedge clk);
    for (int v = 0; v < NAXPY; v++) begin
      one_axpy(v, v_clr[v] != 0, v_s[v]);
    end

    // ---------------- idle checks -----------------------------------
    repeat (20) @(posedge clk); #1;
    if (out_valid !== 1'b0) begin
      $display("VPU_OUT_VALID_STUCK");
      mismatches++;
    end

    if (mismatches == 0)
      $display("VPU_PASS dot_rows=%0d axpy_vecs=%0d vec_checks=%0d lane_checks=%0d mismatches=0",
               NDOT, NAXPY, vec_checks, lane_checks);
    else
      $display("VPU_FAIL mismatches=%0d vec_checks=%0d lane_checks=%0d",
               mismatches, vec_checks, lane_checks);
    $finish;
  end

  // Watchdog
  initial begin
    #2000000;
    $display("VPU_FAIL timeout");
    $finish;
  end

endmodule
