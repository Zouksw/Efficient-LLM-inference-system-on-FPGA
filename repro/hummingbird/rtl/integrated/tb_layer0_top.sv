// tb_layer0_top.sv
//
// Self-checking testbench for hb_layer0_top.  Runs two positions (pos 0 with
// valid_len=1, pos 1 appending a second KV row), supplies every weight/scale/
// LUT/norm vector from the golden files, checks every GEMV dot exactly and
// every stage vector against its documented LSB tolerance, and prints
// INTEGRATED_PASS only when all checks pass.
//
// Plusarg: VECDIR=<dir with golden hex files>
// Writes:  tb_report.txt (machine readable; golden_layer.py --finalize -> json)
`timescale 1ns/1ps

module tb_layer0_top;

  localparam int H     = 128;
  localparam int QH    = 4;
  localparam int KVH   = 2;
  localparam int D     = 128;
  localparam int I     = 256;
  localparam int CTX   = 2;
  localparam int GROUP = 128;

  localparam int QD     = QH * D;
  localparam int KVD    = KVH * D;
  localparam int GQA    = QH / KVH;
  localparam int NG_QKV = H / GROUP;
  localparam int NG_O   = QD / GROUP;
  localparam int NG_GU  = H / GROUP;
  localparam int NG_DWN = I / GROUP;
  localparam int GMAX   = 4;
  localparam int NMAX   = 512;
  localparam int MAXBEATS = NMAX * GMAX;   // 2048
  localparam int MAXSCL   = NMAX * GMAX;
  localparam int MAXD     = NMAX * GMAX;
  localparam int DBG_W    = 9;
  localparam int SCAW     = 11;   // clog2(NMAX*GMAX)

  logic clk = 1'b0;
  logic rst_n = 1'b0;
  logic start = 1'b0;
  logic [7:0] pos = '0;
  logic busy, done;

  logic x_init_we = 1'b0;
  logic [6:0] x_init_addr = '0;
  logic signed [31:0] x_init_data = '0;

  logic an_w_we = 1'b0, fn_w_we = 1'b0, qn_w_we = 1'b0, kn_w_we = 1'b0;
  logic [6:0] an_w_addr = '0, fn_w_addr = '0, qn_w_addr = '0, kn_w_addr = '0;
  logic signed [31:0] an_w_data = '0, fn_w_data = '0, qn_w_data = '0, kn_w_data = '0;
  logic rsqrt_we = 1'b0, silu_we = 1'b0, cos_we = 1'b0, sin_we = 1'b0;
  logic [10:0] rsqrt_addr = '0;
  logic signed [31:0] rsqrt_data = '0;
  logic [12:0] silu_addr = '0;
  logic signed [31:0] silu_data = '0;
  logic [5:0] cos_addr = '0, sin_addr = '0;
  logic signed [31:0] cos_data = '0, sin_data = '0;

  logic [2:0] wgt_sel, sc_sel;
  logic [31:0] wgt_idx;
  logic wgt_req;
  logic [SCAW-1:0] sc_addr;
  logic signed [31:0] sc_data;
  logic [7*8-1:0] wshift;

  logic [3:0] dbg_sel = '0;
  logic [DBG_W-1:0] dbg_addr = '0;
  logic signed [47:0] dbg_data;
  logic dbg_dots_valid;
  logic [2:0] dbg_dots_sel;

  // weight / scale streams
  logic [1023:0] w0 [0:MAXBEATS-1];
  logic [1023:0] w1 [0:MAXBEATS-1];
  logic [1023:0] w2 [0:MAXBEATS-1];
  logic [1023:0] w3 [0:MAXBEATS-1];
  logic [1023:0] w4 [0:MAXBEATS-1];
  logic [1023:0] w5 [0:MAXBEATS-1];
  logic [1023:0] w6 [0:MAXBEATS-1];
  logic signed [31:0] sc0 [0:MAXSCL-1];
  logic signed [31:0] sc1 [0:MAXSCL-1];
  logic signed [31:0] sc2 [0:MAXSCL-1];
  logic signed [31:0] sc3 [0:MAXSCL-1];
  logic signed [31:0] sc4 [0:MAXSCL-1];
  logic signed [31:0] sc5 [0:MAXSCL-1];
  logic signed [31:0] sc6 [0:MAXSCL-1];
  logic [7:0] wsh [0:6];

  logic signed [31:0] rlut [0:1535];
  logic signed [31:0] slut [0:4096];
  logic signed [31:0] anorm [0:H-1], fnorm [0:H-1];
  logic signed [31:0] qnorm [0:D-1], knorm [0:D-1];
  logic signed [31:0] x0 [0:H-1];
  logic signed [31:0] cosv [0:63], sinv [0:63];

  logic signed [31:0] e32 [0:NMAX-1];
  logic signed [47:0] etmp [0:NMAX-1];
  logic signed [47:0] dtmp [0:MAXD-1];

  string vecdir;
  string sname [0:14];
  int fd;
  int total_checked = 0;
  int stage_ok = 1;
  int dots_ok = 1;
  real min_y_cos = 1.0e30;
  real last_cos = 0.0;
  int cur_pos = 0;
  logic done_seen;

  always #5 clk = ~clk;

  hb_layer0_top #(
    .H(H), .QH(QH), .KVH(KVH), .D(D), .I(I), .CTX(CTX), .GROUP(GROUP)
  ) dut (
    .clk(clk), .rst_n(rst_n), .start(start), .pos(pos),
    .busy(busy), .done(done),
    .x_init_we(x_init_we), .x_init_addr(x_init_addr), .x_init_data(x_init_data),
    .an_w_we(an_w_we), .an_w_addr(an_w_addr), .an_w_data(an_w_data),
    .fn_w_we(fn_w_we), .fn_w_addr(fn_w_addr), .fn_w_data(fn_w_data),
    .qn_w_we(qn_w_we), .qn_w_addr(qn_w_addr), .qn_w_data(qn_w_data),
    .kn_w_we(kn_w_we), .kn_w_addr(kn_w_addr), .kn_w_data(kn_w_data),
    .rsqrt_we(rsqrt_we), .rsqrt_addr(rsqrt_addr), .rsqrt_data(rsqrt_data),
    .silu_we(silu_we), .silu_addr(silu_addr), .silu_data(silu_data),
    .cos_we(cos_we), .cos_addr(cos_addr), .cos_data(cos_data),
    .sin_we(sin_we), .sin_addr(sin_addr), .sin_data(sin_data),
    .wgt_sel(wgt_sel), .wgt_idx(wgt_idx), .wgt_req(wgt_req),
    .wgt_valid(1'b1), .wgt_data(wgt_mux(wgt_sel, wgt_idx)),
    .sc_sel(sc_sel), .sc_addr(sc_addr), .sc_data(sc_mux(sc_sel, sc_addr)),
    .wshift(wshift),
    .dbg_sel(dbg_sel), .dbg_addr(dbg_addr), .dbg_data(dbg_data),
    .dbg_dots_valid(dbg_dots_valid), .dbg_dots_sel(dbg_dots_sel)
  );

  assign wshift = {wsh[6], wsh[5], wsh[4], wsh[3], wsh[2], wsh[1], wsh[0]};

  // -------------------------------------------------------------------------
  // stream muxes
  // -------------------------------------------------------------------------
  function automatic [1023:0] wgt_mux(input int sel, input int idx);
    if (idx < 0 || idx >= MAXBEATS) return '0;
    case (sel)
      0: return w0[idx];
      1: return w1[idx];
      2: return w2[idx];
      3: return w3[idx];
      4: return w4[idx];
      5: return w5[idx];
      default: return w6[idx];
    endcase
  endfunction

  function automatic logic signed [31:0] sc_mux(input int sel, input int idx);
    if (idx < 0 || idx >= MAXSCL) return 32'sd0;
    case (sel)
      0: return sc0[idx];
      1: return sc1[idx];
      2: return sc2[idx];
      3: return sc3[idx];
      4: return sc4[idx];
      5: return sc5[idx];
      default: return sc6[idx];
    endcase
  endfunction

  function automatic int n_out_of(input int sel);
    case (sel)
      0: return QD;
      1: return KVD;
      2: return KVD;
      3: return H;
      4: return I;
      5: return I;
      default: return H;
    endcase
  endfunction

  function automatic int ng_of(input int sel);
    case (sel)
      0, 1, 2: return NG_QKV;
      3: return NG_O;
      4, 5: return NG_GU;
      default: return NG_DWN;
    endcase
  endfunction

  function automatic int len_of(input int sel);
    case (sel)
      0: return H;
      1: return H;
      2: return QD;
      3: return KVD;
      4: return KVD;
      5: return QD;
      6: return KVD;
      7: return QD;
      8: return QD;
      9: return H;
      10: return H;
      11: return I;
      12: return I;
      13: return I;
      default: return H;
    endcase
  endfunction

  function automatic int tol_of(input int sel);
    case (sel)
      0: return 0;      // x
      1: return 8;      // h (norm)
      2: return 2;      // qraw (scale/resid)
      3: return 2;      // kraw
      4: return 2;      // vraw
      5: return 4000;   // q (norm+rope)
      6: return 4000;   // k (norm+rope)
      7: return 0;      // attention INT48
      8: return 0;      // ctx (exact shift of attention)
      9: return 2;      // o_proj
      10: return 8;     // hffn (norm)
      11: return 2;     // gate
      12: return 2;     // up
      13: return 8;     // swiglu
      default: return 0; // y (cosine gate also applies)
    endcase
  endfunction

  // -------------------------------------------------------------------------
  // checks
  // -------------------------------------------------------------------------
  task automatic check_stage(input int p, input int sel, input int n, input int tol,
                             input string nm, input logic signed [47:0] ev [0:NMAX-1]);
    int i, maxabs, mism;
    longint diff;
    real a, b, dotp, na, nb, cv;
    logic signed [47:0] got;
    begin
      maxabs = 0;
      mism = 0;
      dotp = 0.0;
      na = 0.0;
      nb = 0.0;
      for (i = 0; i < n; i++) begin
        dbg_sel = sel[3:0];
        dbg_addr = i[DBG_W-1:0];
        #1;
        got = dbg_data;
        diff = longint'(got) - longint'(ev[i]);
        if (diff != 0) begin
          mism++;
          if (mism <= 6)
            $display("STGMIS p=%0d %s i=%0d got=%0d exp=%0d", p, nm, i, got, ev[i]);
        end
        if (diff < 0) diff = -diff;
        if (diff > maxabs) maxabs = int'(diff);
        a = real'(got);
        b = real'(ev[i]);
        dotp += a * b;
        na += a * a;
        nb += b * b;
      end
      if (na > 0.0 && nb > 0.0) cv = dotp / $sqrt(na * nb);
      else cv = 1.0;
      last_cos = cv;
      if (maxabs > tol) stage_ok = 0;
      if ((nm == "y") && (cv < 0.999)) stage_ok = 0;
      if (nm == "y" && cv < min_y_cos) min_y_cos = cv;
      total_checked += n;
      $fdisplay(fd, "STAGE %0d %s %0d %0d %0d %0.9f %0d %0d",
                p, nm, n, maxabs, mism, cv, tol,
                (maxabs <= tol && !((nm == "y") && (cv < 0.999))) ? 1 : 0);
    end
  endtask

  task automatic check_dots(input int p, input int sel, input string nm);
    int n, ng, o, g, maxabs, mism, total;
    longint diff;
    logic signed [47:0] got;
    begin
      $readmemh({vecdir, "/pos", (p == 0) ? "0" : "1", ".", nm, ".dots.hex"}, dtmp);
      n = n_out_of(sel);
      ng = ng_of(sel);
      maxabs = 0;
      mism = 0;
      total = 0;
      for (o = 0; o < n; o++) begin
        for (g = 0; g < ng; g++) begin
          got = dut.u_sr.dot_mem[o*GMAX + g];
          diff = longint'(got) - longint'(dtmp[o*GMAX + g]);
          if (diff != 0) begin
            mism++;
            if (mism <= 6)
              $display("DOTMIS p=%0d %s o=%0d g=%0d got=%0d exp=%0d",
                       p, nm, o, g, got, dtmp[o*GMAX + g]);
          end
          if (diff < 0) diff = -diff;
          if (diff > maxabs) maxabs = int'(diff);
          total++;
        end
      end
      if (mism != 0) dots_ok = 0;
      total_checked += total;
      $fdisplay(fd, "GEMV %0d %s %0d %0d %0d %0d",
                p, nm, total, maxabs, mism, (mism == 0) ? 1 : 0);
    end
  endtask

  // dot capture: pulses once per finished projection, while dot_mem is stable
  always @(posedge clk) begin
    if (rst_n && dbg_dots_valid) begin
      case (dbg_dots_sel)
        0: check_dots(cur_pos, 0, "q");
        1: check_dots(cur_pos, 1, "k");
        2: check_dots(cur_pos, 2, "v");
        3: check_dots(cur_pos, 3, "o");
        4: check_dots(cur_pos, 4, "gate");
        5: check_dots(cur_pos, 5, "up");
        default: check_dots(cur_pos, 6, "down");
      endcase
    end
  end

  // -------------------------------------------------------------------------
  // load one stage's expected vector and check it
  // -------------------------------------------------------------------------
  task automatic load_and_check(input int p, input int sel, input string nm);
    int i, n;
    begin
      n = len_of(sel);
      if (sel == 7) begin
        $readmemh({vecdir, "/pos", (p == 0) ? "0" : "1", ".", nm, ".hex"}, etmp);
      end else begin
        $readmemh({vecdir, "/pos", (p == 0) ? "0" : "1", ".", nm, ".hex"}, e32);
        for (i = 0; i < n; i++) etmp[i] = {{16{e32[i][31]}}, e32[i]};
      end
      check_stage(p, sel, n, tol_of(sel), nm, etmp);
    end
  endtask

  // -------------------------------------------------------------------------
  // stimulus
  // -------------------------------------------------------------------------
  int i, p;
  int cyc;
  initial begin
    if (!$value$plusargs("VECDIR=%s", vecdir)) vecdir = "../vectors";
    fd = $fopen("tb_report.txt", "w");
    if (fd == 0) begin
      $display("INTEGRATED_FAIL cannot open tb_report.txt");
      $finish;
    end

    sname[0] = "x";    sname[1] = "h";     sname[2] = "qraw";
    sname[3] = "kraw"; sname[4] = "vraw";  sname[5] = "q";
    sname[6] = "k";    sname[7] = "attn";  sname[8] = "ctx";
    sname[9] = "oproj"; sname[10] = "hffn"; sname[11] = "gate";
    sname[12] = "up";  sname[13] = "swiglu"; sname[14] = "y";

    $readmemh({vecdir, "/q.w.hex"}, w0);
    $readmemh({vecdir, "/k.w.hex"}, w1);
    $readmemh({vecdir, "/v.w.hex"}, w2);
    $readmemh({vecdir, "/o.w.hex"}, w3);
    $readmemh({vecdir, "/gate.w.hex"}, w4);
    $readmemh({vecdir, "/up.w.hex"}, w5);
    $readmemh({vecdir, "/down.w.hex"}, w6);
    $readmemh({vecdir, "/q.scale.hex"}, sc0);
    $readmemh({vecdir, "/k.scale.hex"}, sc1);
    $readmemh({vecdir, "/v.scale.hex"}, sc2);
    $readmemh({vecdir, "/o.scale.hex"}, sc3);
    $readmemh({vecdir, "/gate.scale.hex"}, sc4);
    $readmemh({vecdir, "/up.scale.hex"}, sc5);
    $readmemh({vecdir, "/down.scale.hex"}, sc6);
    $readmemh({vecdir, "/wshift.hex"}, wsh);
    $readmemh({vecdir, "/rsqrt_lut.hex"}, rlut);
    $readmemh({vecdir, "/silu_lut.hex"}, slut);
    $readmemh({vecdir, "/attn_norm.w.hex"}, anorm);
    $readmemh({vecdir, "/ffn_norm.w.hex"}, fnorm);
    $readmemh({vecdir, "/q_norm.w.hex"}, qnorm);
    $readmemh({vecdir, "/k_norm.w.hex"}, knorm);
    $readmemh({vecdir, "/x0.hex"}, x0);

    rst_n = 1'b0;
    repeat (5) @(negedge clk);
    rst_n = 1'b1;
    repeat (2) @(negedge clk);

    // LUTs
    for (i = 0; i < 1536; i++) begin
      rsqrt_we = 1'b1; rsqrt_addr = i[10:0]; rsqrt_data = rlut[i];
      @(negedge clk);
    end
    rsqrt_we = 1'b0;
    for (i = 0; i < 4097; i++) begin
      silu_we = 1'b1; silu_addr = i[12:0]; silu_data = slut[i];
      @(negedge clk);
    end
    silu_we = 1'b0;

    // norm weights
    for (i = 0; i < H; i++) begin
      an_w_we = 1'b1; an_w_addr = i[6:0]; an_w_data = anorm[i];
      @(negedge clk);
    end
    an_w_we = 1'b0;
    for (i = 0; i < H; i++) begin
      fn_w_we = 1'b1; fn_w_addr = i[6:0]; fn_w_data = fnorm[i];
      @(negedge clk);
    end
    fn_w_we = 1'b0;
    for (i = 0; i < D; i++) begin
      qn_w_we = 1'b1; qn_w_addr = i[6:0]; qn_w_data = qnorm[i];
      @(negedge clk);
    end
    qn_w_we = 1'b0;
    for (i = 0; i < D; i++) begin
      kn_w_we = 1'b1; kn_w_addr = i[6:0]; kn_w_data = knorm[i];
      @(negedge clk);
    end
    kn_w_we = 1'b0;

    // initial x
    for (i = 0; i < H; i++) begin
      x_init_we = 1'b1; x_init_addr = i[6:0]; x_init_data = x0[i];
      @(negedge clk);
    end
    x_init_we = 1'b0;

    for (p = 0; p < 2; p++) begin
      cur_pos = p;
      // per-position RoPE tables
      $readmemh({vecdir, "/cos", (p == 0) ? "0" : "1", ".hex"}, cosv);
      $readmemh({vecdir, "/sin", (p == 0) ? "0" : "1", ".hex"}, sinv);
      for (i = 0; i < 64; i++) begin
        cos_we = 1'b1; cos_addr = i[5:0]; cos_data = cosv[i]; @(negedge clk);
        sin_we = 1'b1; sin_addr = i[5:0]; sin_data = sinv[i]; @(negedge clk);
      end
      cos_we = 1'b0; sin_we = 1'b0;

      // x check before the run (pos1 x is pos0 y, carried inside the top)
      load_and_check(p, 0, "x");

      // align the start pulse to the negative edge so the next posedge samples it
      @(negedge clk);
      pos = p[7:0];
      done_seen = 1'b0;
      $display("TB_START pos=%0d cyc=%0d", p, cyc);
      start = 1'b1;
      repeat (4) @(negedge clk);
      start = 1'b0;
      $display("TB_START_DEASSERT pos=%0d cyc=%0d", p, cyc);
      @(negedge clk);
      while (!done_seen) @(negedge clk);
      $display("TB_DONE_SEEN pos=%0d cyc=%0d done_seen=%b", p, cyc, done_seen);
      @(negedge clk);

      // all stage vectors
      for (i = 1; i < 15; i++) load_and_check(p, i, sname[i]);
    end

    $fdisplay(fd, "CYCLES %0d", cyc);
    $fdisplay(fd, "RESULT %0d %0d %0.9f",
              (stage_ok && dots_ok) ? 1 : 0, total_checked, min_y_cos);
    $fclose(fd);

    if (stage_ok && dots_ok && (min_y_cos >= 0.999))
      $display("INTEGRATED_PASS checked=%0d cos=%0.6f", total_checked, min_y_cos);
    else
      $display("INTEGRATED_FAIL checked=%0d cos=%0.6f stages_ok=%0d dots_ok=%0d",
               total_checked, min_y_cos, stage_ok, dots_ok);
    $finish;
  end

  // done is a one-cycle pulse: latch it so the TB cannot miss it
  always @(posedge clk) begin
    if (done) done_seen <= 1'b1;
  end

  // cycle counter / watchdog (one compact trace, then stop hard)
  initial cyc = 0;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc > 2000000) begin
      $display("INTEGRATED_FAIL watchdog cycles=%0d state=%0d pos=%0d done_seen=%b",
               cyc, dut.state, dut.cur_pos, done_seen);
      $finish;
    end
  end

endmodule
