// M3 all-head testbench: one real Qwen3-8B layer0, 8 KV heads x 4 q heads,
// two KV positions.  The host model writes K/V on request and compares every
// 48-bit head output with the integer reference.
`timescale 1ns/1ps

module tb_m3_layer;
  localparam int CTX = 2;
  localparam int DIM = 128;
  localparam int GROUPS = 4;
  localparam int KV_HEADS = 8;
  localparam int Q_HEADS = 32;
  localparam int ACT_W = 24;
  localparam int OUT_W = 48;

  logic clk = 0;
  logic rst_n = 0;
  logic start = 0;
  logic [KV_HEADS*5-1:0] score_shift = '0;
  logic [$clog2(CTX+1)-1:0] valid_len = '0;
  logic [Q_HEADS*DIM*ACT_W-1:0] q_bus = '0;
  logic kv_we = 0;
  logic [$clog2(CTX)-1:0] kv_addr = '0;
  logic [DIM*8-1:0] kv_wdata = '0;
  logic k_load_req, v_load_req, head_valid;
  logic k_load_done = 0, v_load_done = 0, head_ack = 0;
  logic [$clog2(KV_HEADS)-1:0] head_idx;
  logic [GROUPS*DIM*OUT_W-1:0] head_out;
  logic busy, done;

  logic [ACT_W-1:0] q0v [0:Q_HEADS*DIM-1];
  logic [ACT_W-1:0] q1v [0:Q_HEADS*DIM-1];
  logic [DIM*8-1:0] k0v [0:KV_HEADS*CTX-1];
  logic [DIM*8-1:0] k1v [0:KV_HEADS*CTX-1];
  logic [DIM*8-1:0] v0v [0:KV_HEADS*CTX-1];
  logic [DIM*8-1:0] v1v [0:KV_HEADS*CTX-1];
  logic signed [OUT_W-1:0] e0v [0:Q_HEADS*DIM-1];
  logic signed [OUT_W-1:0] e1v [0:Q_HEADS*DIM-1];
  logic [4:0] shv [0:KV_HEADS-1];

  int errors = 0;
  int checked = 0;
  int fd0, fd1;
  int case_no = 0;
  string outdir;

  always #5 clk = ~clk;

  hb_attention_layer #(
    .CTX(CTX), .DIM(DIM), .GROUPS(GROUPS), .KV_HEADS(KV_HEADS),
    .Q_HEADS(Q_HEADS), .ACT_W(ACT_W), .OUT_W(OUT_W)
  ) dut (
    .clk(clk), .rst_n(rst_n), .start(start),
    .score_shift(score_shift), .valid_len(valid_len), .q(q_bus),
    .kv_we(kv_we), .kv_addr(kv_addr), .kv_wdata(kv_wdata),
    .k_load_req(k_load_req), .k_load_done(k_load_done),
    .v_load_req(v_load_req), .v_load_done(v_load_done),
    .head_valid(head_valid), .head_ack(head_ack), .head_idx(head_idx),
    .head_out(head_out), .busy(busy), .done(done)
  );

  task automatic reset_dut;
    begin
      rst_n = 0;
      start = 0;
      kv_we = 0;
      k_load_done = 0;
      v_load_done = 0;
      head_ack = 0;
      repeat (3) @(negedge clk);
      rst_n = 1;
      repeat (2) @(negedge clk);
    end
  endtask

  task automatic load_k(input int h);
    begin
      for (int r = 0; r < CTX; r++) begin
        @(negedge clk);
        kv_we = 1;
        kv_addr = r[0:0];
        if (case_no == 0) kv_wdata = k0v[h*CTX+r];
        else              kv_wdata = k1v[h*CTX+r];
      end
      @(negedge clk);
      kv_we = 0;
      k_load_done = 1;
      @(negedge clk);
      k_load_done = 0;
    end
  endtask

  task automatic load_v(input int h);
    begin
      for (int r = 0; r < CTX; r++) begin
        @(negedge clk);
        kv_we = 1;
        kv_addr = r[0:0];
        if (case_no == 0) kv_wdata = v0v[h*CTX+r];
        else              kv_wdata = v1v[h*CTX+r];
      end
      @(negedge clk);
      kv_we = 0;
      v_load_done = 1;
      @(negedge clk);
      v_load_done = 0;
    end
  endtask

  task automatic capture_head(input int h);
    logic signed [OUT_W-1:0] got, exp;
    int fd;
    begin
      fd = (case_no == 0) ? fd0 : fd1;
      for (int i = 0; i < GROUPS*DIM; i++) begin
        got = $signed(head_out[i*OUT_W +: OUT_W]);
        exp = (case_no == 0) ? e0v[h*GROUPS*DIM+i] : e1v[h*GROUPS*DIM+i];
        if (got !== exp) begin
          if (errors < 16)
            $display("M3_LAYER_MISMATCH case=%0d head=%0d i=%0d got=%0d exp=%0d",
                     case_no, h, i, got, exp);
          errors++;
        end
        checked++;
        $fdisplay(fd, "%012x", got);
      end
      @(negedge clk);
      head_ack = 1;
      @(negedge clk);
      head_ack = 0;
    end
  endtask

  task automatic run_case(input int c, input int nvalid, output int ok);
    begin
      case_no = c;
      reset_dut();
      for (int i = 0; i < Q_HEADS*DIM; i++)
        q_bus[i*ACT_W +: ACT_W] = (c == 0) ? q0v[i] : q1v[i];
      for (int h = 0; h < KV_HEADS; h++)
        score_shift[h*5 +: 5] = shv[h];
      valid_len = nvalid[1:0];
      @(negedge clk);
      start = 1;
      @(negedge clk);
      start = 0;

      while (!done) begin
        @(negedge clk);
        if (k_load_req) load_k(head_idx);
        if (v_load_req) load_v(head_idx);
        if (head_valid) capture_head(head_idx);
      end
      ok = (errors == 0);
    end
  endtask

  initial begin
    if (!$value$plusargs("outdir=%s", outdir)) outdir = ".";
    $readmemh({outdir, "/m3_all_case0_q.hex"}, q0v);
    $readmemh({outdir, "/m3_all_case1_q.hex"}, q1v);
    $readmemh({outdir, "/m3_all_case0_k.hex"}, k0v);
    $readmemh({outdir, "/m3_all_case1_k.hex"}, k1v);
    $readmemh({outdir, "/m3_all_case0_v.hex"}, v0v);
    $readmemh({outdir, "/m3_all_case1_v.hex"}, v1v);
    $readmemh({outdir, "/m3_all_case0_expected.hex"}, e0v);
    $readmemh({outdir, "/m3_all_case1_expected.hex"}, e1v);
    $readmemh({outdir, "/m3_all_shifts.hex"}, shv);

    fd0 = $fopen({outdir, "/m3_layer_case0_rtl.hex"}, "w");
    fd1 = $fopen({outdir, "/m3_layer_case1_rtl.hex"}, "w");

    fork
      begin
        #2000000;
        $display("M3_LAYER_TIMEOUT checked=%0d errors=%0d", checked, errors);
        $fatal(1);
      end
      begin
        int ok0, ok1;
        run_case(0, 1, ok0);
        run_case(1, 2, ok1);
        $fclose(fd0);
        $fclose(fd1);
        if (errors == 0)
          $display("M3_LAYER_PASS checked=%0d", checked);
        else
          $display("M3_LAYER_FAIL checked=%0d errors=%0d", checked, errors);
        $finish;
      end
    join_any
  end

endmodule
