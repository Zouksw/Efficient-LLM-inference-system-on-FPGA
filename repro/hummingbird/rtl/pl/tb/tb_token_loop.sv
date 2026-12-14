`timescale 1ns/1ps
// ---------------------------------------------------------------------------
// tb_token_loop -- 36x2 event walk, 12 jobs/event, 8 KV records/event,
// window geometry, descriptor prefetch, and inter-event dependency.
//
// Address expectations are recomputed here from the kv_cache.py layout and
// the per-layer w4 tensor offsets, independently of hb_pl_pkg.
// ---------------------------------------------------------------------------
module tb_token_loop;

  localparam int LAYERS = 36;
  localparam int TOKENS = 2;
  localparam int TILE   = 64;

  localparam logic [63:0] T_W_BYTES      = 64'd3_581_411_328;
  localparam logic [63:0] T_LAYER_W      = 64'd99_483_648;
  localparam logic [63:0] T_K_BASE       = 64'd3_581_411_328;
  localparam logic [63:0] T_V_BASE       = 64'd3_732_406_272;
  localparam logic [63:0] T_KS_BASE      = 64'd3_883_401_216;
  localparam logic [63:0] T_VS_BASE      = 64'd3_888_119_808;
  localparam logic [63:0] T_K_BYTES      = 64'd150_994_944;
  localparam logic [63:0] T_SCALE_BYTES  = 64'd4_718_592;
  localparam logic [63:0] T_ACT_BASE     = 64'd3_892_838_400;
  localparam logic [63:0] T_DDR_END      = 64'd3_893_100_544;

  localparam logic [63:0] T_ATT_Q_OFF    = 64'd0;
  localparam logic [63:0] T_ATT_OUT_OFF  = 64'd12_976_128;
  localparam logic [63:0] T_FFN_GATE_OFF = 64'd21_626_880;
  localparam logic [63:0] T_FFN_DOWN_OFF = 64'd73_531_392;
  localparam logic [63:0] T_ACT_X        = 64'd0;
  localparam logic [63:0] T_ACT_XN       = 64'd16_384;
  localparam logic [63:0] T_ACT_Q        = 64'd32_768;
  localparam logic [63:0] T_ACT_K        = 64'd49_152;
  localparam logic [63:0] T_ACT_CTX      = 64'd57_344;
  localparam logic [63:0] T_ACT_GATE     = 64'd73_728;
  localparam logic [63:0] T_ACT_UP       = 64'd122_880;
  localparam logic [63:0] T_ACT_DOWN     = 64'd172_032;

  logic clk = 1'b0;
  logic rst_n = 1'b0;
  always #5 clk = ~clk;

  logic        start;
  logic        event_done;
  logic        event_ready;
  logic        busy;
  logic        done;
  logic        token_done;
  logic        job_valid;
  logic        job_ready;
  logic [3:0]  job_op;
  logic [5:0]  job_layer;
  logic        job_token;
  logic [31:0] job_src;
  logic [31:0] job_dst;
  logic [31:0] job_bytes;
  logic [7:0]  job_flags;
  logic [12:0] job_tile;
  logic [9:0]  job_index;
  logic        job_last;
  logic [6:0]  event_index;
  logic        event_valid;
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

  hb_token_loop #(
    .LAYERS     (LAYERS),
    .TOKENS     (TOKENS),
    .TILE_BYTES (TILE)
  ) dut (
    .clk            (clk),
    .rst_n          (rst_n),
    .start          (start),
    .event_done     (event_done),
    .event_ready    (event_ready),
    .busy           (busy),
    .done           (done),
    .token_done     (token_done),
    .job_valid      (job_valid),
    .job_ready      (job_ready),
    .job_op         (job_op),
    .job_layer      (job_layer),
    .job_token      (job_token),
    .job_src        (job_src),
    .job_dst        (job_dst),
    .job_bytes      (job_bytes),
    .job_flags      (job_flags),
    .job_tile       (job_tile),
    .job_index      (job_index),
    .job_last       (job_last),
    .event_index    (event_index),
    .event_valid    (event_valid),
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

  int checks = 0;
  int jobs_seen = 0;
  int kv_records = 0;
  int kv_events = 0;
  int token_dones = 0;
  int done_pulses = 0;
  logic started = 1'b0;
  logic [15:0] cyc = 16'd0;

  logic [31:0] seen_k  [0:575];
  logic [31:0] seen_v  [0:575];
  logic [31:0] seen_ks [0:575];
  logic [31:0] seen_vs [0:575];

  assign job_ready = ~(started && ((cyc % 16'd5) == 16'd2));
  assign kv_ready  = 1'b1;

  always @(posedge clk) begin
    if (started) begin
      cyc <= cyc + 16'd1;
      if (token_done) token_dones = token_dones + 1;
      if (done)       done_pulses = done_pulses + 1;
    end
  end

  function automatic logic [63:0] tb_k_addr(input int layer, input int head, input int pos);
    logic [63:0] t;
    t = layer * 8 + head;
    t = t * 4096 + pos;
    tb_k_addr = T_K_BASE + t * 128;
  endfunction

  function automatic logic [63:0] tb_v_addr(input int layer, input int head, input int pos);
    logic [63:0] t;
    t = layer * 8 + head;
    t = t * 4096 + pos;
    tb_v_addr = T_V_BASE + t * 128;
  endfunction

  function automatic logic [63:0] tb_ks_addr(input int layer, input int head, input int pos);
    logic [63:0] t;
    t = layer * 8 + head;
    t = t * 4096 + pos;
    tb_ks_addr = T_KS_BASE + t * 4;
  endfunction

  function automatic logic [63:0] tb_vs_addr(input int layer, input int head, input int pos);
    logic [63:0] t;
    t = layer * 8 + head;
    t = t * 4096 + pos;
    tb_vs_addr = T_VS_BASE + t * 4;
  endfunction

  function automatic logic [63:0] tb_w_base(input int layer);
    tb_w_base = layer * T_LAYER_W;
  endfunction

  function automatic logic [63:0] tb_src(input int op, input int layer);
    logic [63:0] a;
    case (op)
      0:  a = T_ACT_BASE + T_ACT_X;
      1:  a = tb_w_base(layer) + T_ATT_Q_OFF;
      2:  a = T_ACT_BASE + T_ACT_Q;
      3:  a = tb_k_addr(layer, 0, 0);
      4:  a = tb_w_base(layer) + T_ATT_OUT_OFF;
      5:  a = T_ACT_BASE + T_ACT_CTX;
      6:  a = T_ACT_BASE + T_ACT_X;
      7:  a = tb_w_base(layer) + T_FFN_GATE_OFF;
      8:  a = T_ACT_BASE + T_ACT_GATE;
      9:  a = T_ACT_BASE + T_ACT_GATE;
      10: a = tb_w_base(layer) + T_FFN_DOWN_OFF;
      11: a = T_ACT_BASE + T_ACT_DOWN;
      default: a = '0;
    endcase
    tb_src = a;
  endfunction

  function automatic logic [63:0] tb_dst(input int op);
    case (op)
      0:  tb_dst = T_ACT_BASE + T_ACT_XN;
      1:  tb_dst = T_ACT_BASE + T_ACT_Q;
      2:  tb_dst = T_ACT_BASE + T_ACT_K;
      3:  tb_dst = T_ACT_BASE + T_ACT_CTX;
      4:  tb_dst = T_ACT_BASE + T_ACT_X;
      5:  tb_dst = T_ACT_BASE + T_ACT_X;
      6:  tb_dst = T_ACT_BASE + T_ACT_XN;
      7:  tb_dst = T_ACT_BASE + T_ACT_GATE;
      8:  tb_dst = T_ACT_BASE + T_ACT_UP;
      9:  tb_dst = T_ACT_BASE + T_ACT_GATE;
      10: tb_dst = T_ACT_BASE + T_ACT_DOWN;
      11: tb_dst = T_ACT_BASE + T_ACT_X;
      default: tb_dst = '0;
    endcase
  endfunction

  function automatic logic [31:0] tb_bytes(input int op);
    case (op)
      0:  tb_bytes = 32'd16_384;
      1:  tb_bytes = 32'd99_483_648;
      2:  tb_bytes = 32'd20_480;
      3:  tb_bytes = 32'd4_325_376;
      4:  tb_bytes = 32'd8_388_608;
      5:  tb_bytes = 32'd16_384;
      6:  tb_bytes = 32'd16_384;
      7:  tb_bytes = 32'd50_331_648;
      8:  tb_bytes = 32'd49_152;
      9:  tb_bytes = 32'd49_152;
      10: tb_bytes = 32'd25_165_824;
      11: tb_bytes = 32'd16_384;
      default: tb_bytes = 32'd0;
    endcase
  endfunction

  function automatic logic [7:0] tb_flags(input int op);
    case (op)
      1, 4, 7, 10: tb_flags = 8'h12;   // weight | read
      3:           tb_flags = 8'h14;   // kv | read
      default:     tb_flags = 8'h31;   // act | read | write
    endcase
  endfunction

  function automatic bit ovl(input logic [31:0] a, input logic [31:0] b,
                              input int size);
    ovl = (a < (b + size)) && (b < (a + size));
  endfunction

  task automatic fail(input string msg);
    $fatal(1, "TB_TOKEN_LOOP_FAIL: %s", msg);
  endtask

  // -------------------------------------------------------------------------
  // Job / KV / prefetch monitor
  // -------------------------------------------------------------------------
  always @(posedge clk) begin
    if (rst_n && started) begin
      // No descriptor bubble once the prefetch ring has started.
      if ((dut.state == 3'd1) && (dut.gen_job > 4'd0) &&
          ((int'(dut.gen_job) - int'(dut.fifo_cnt)) < 12) &&
          !((dut.gen_job == 4'd3) && (dut.fifo_cnt == 3'd0)) && !job_valid) begin
        fail("descriptor prefetch bubble");
      end

      if (job_valid && job_ready) begin
        begin
          int ji;
          int ev;
          int exp_layer;
          int exp_token;
          int jj;
          ji = job_index;
          ev = ji / 12;
          jj = ji % 12;
          exp_token = ev / LAYERS;
          exp_layer = ev % LAYERS;

          if (ji != jobs_seen) fail($sformatf("job_index %0d expected %0d", ji, jobs_seen));
          if (jj != (ji % 12)) fail("job index/op alignment");
          if (job_op !== jj[3:0]) fail($sformatf("job %0d op=%0d", ji, job_op));
          if (job_layer !== exp_layer[5:0]) fail("job layer mismatch");
          if (job_token !== exp_token[0]) fail("job token mismatch");
          if (job_src !== tb_src(jj, exp_layer)[31:0]) fail($sformatf("job %0d src", ji));
          if (job_dst !== tb_dst(jj)[31:0]) fail($sformatf("job %0d dst", ji));
          if (job_bytes !== tb_bytes(jj)) fail($sformatf("job %0d bytes", ji));
          if (job_flags !== tb_flags(jj)) fail($sformatf("job %0d flags", ji));
          if (job_tile !== TILE[12:0]) fail($sformatf("job %0d tile", ji));
          if (job_last !== (jj == 11)) fail($sformatf("job %0d last", ji));
          if (event_index !== ev[6:0]) fail($sformatf("job %0d event_index", ji));

          if (jj == 0) begin
            if (!win_valid) fail("window not valid at event start");
            if (win_layer !== exp_layer[5:0]) fail("win layer");
            if (win_positions !== (exp_token + 1)) fail("win positions");
            if (win_base_k !== tb_k_addr(exp_layer, 0, 0)[31:0]) fail("win base k");
            if (win_base_v !== tb_v_addr(exp_layer, 0, 0)[31:0]) fail("win base v");
            if (win_ks_base !== tb_ks_addr(exp_layer, 0, 0)[31:0]) fail("win ks");
            if (win_vs_base !== tb_vs_addr(exp_layer, 0, 0)[31:0]) fail("win vs");
            if (win_head_stride !== 32'd524_288) fail("win head stride");
            if (win_scale_head_stride !== 32'd16_384) fail("win scale stride");
            if (win_heads !== 8'd8) fail("win heads");
            if (win_len_bytes !== (exp_token + 1) * 32'd128) fail("win len");
            if (win_scale_len_bytes !== (exp_token + 1) * 32'd4) fail("win scale len");
            if (win_base_k + 32'd7 * win_head_stride + win_len_bytes >
                T_K_BASE + T_K_BYTES) fail("K window past region");
            if (win_base_v + 32'd7 * win_head_stride + win_len_bytes >
                T_V_BASE + T_K_BYTES) fail("V window past region");
            if (win_ks_base + 32'd7 * win_scale_head_stride + win_scale_len_bytes >
                T_KS_BASE + T_SCALE_BYTES) fail("KS window past region");
            if (win_vs_base + 32'd7 * win_scale_head_stride + win_scale_len_bytes >
                T_VS_BASE + T_SCALE_BYTES) fail("VS window past region");
            checks = checks + 15;
          end

          jobs_seen = jobs_seen + 1;
          checks = checks + 13;
        end
      end

      // One KV handshake per event: eight head records in parallel.
      if ((kv_valid == 8'hFF) && kv_ready) begin
        begin
          int kev;
          int klayer;
          int ktoken;
          klayer = kv_events % LAYERS;
          ktoken = kv_events / LAYERS;
          if (jobs_seen != kv_events * 12 + 3)
            fail("KV append not issued after the first three jobs");
          if (kv_layer !== klayer[5:0]) fail("kv layer mismatch");
          if (kv_pos !== ktoken[11:0]) fail("kv pos mismatch");
          if (kv_we !== 8'hFF) fail("kv_we not all heads");
          if (kv_len_bytes !== 16'd128) fail("kv len");
          if (kv_scale_bytes !== 16'd4) fail("kv scale bytes");

          for (int h = 0; h < 8; h++) begin
            logic [31:0] ak, av, aks, avs;
            ak  = kv_k_addr [h*32 +: 32];
            av  = kv_v_addr [h*32 +: 32];
            aks = kv_ks_addr[h*32 +: 32];
            avs = kv_vs_addr[h*32 +: 32];

            if (ak  !== tb_k_addr (klayer, h, ktoken)[31:0])  fail("kv k address");
            if (av  !== tb_v_addr (klayer, h, ktoken)[31:0])  fail("kv v address");
            if (aks !== tb_ks_addr(klayer, h, ktoken)[31:0])  fail("kv ks address");
            if (avs !== tb_vs_addr(klayer, h, ktoken)[31:0])  fail("kv vs address");

            if ((ak < T_K_BASE) || (ak + 128 > T_K_BASE + T_K_BYTES)) fail("kv k range");
            if ((av < T_V_BASE) || (av + 128 > T_V_BASE + T_K_BYTES)) fail("kv v range");
            if ((aks < T_KS_BASE) || (aks + 4 > T_KS_BASE + T_SCALE_BYTES)) fail("kv ks range");
            if ((avs < T_VS_BASE) || (avs + 4 > T_VS_BASE + T_SCALE_BYTES)) fail("kv vs range");

            for (int i = 0; i < kv_records; i++) begin
              if (ovl(ak, seen_k[i], 128))  fail("K address alias");
              if (ovl(av, seen_v[i], 128))  fail("V address alias");
              if (ovl(aks, seen_ks[i], 4))  fail("KS address alias");
              if (ovl(avs, seen_vs[i], 4))  fail("VS address alias");
            end
            seen_k [kv_records] = ak;
            seen_v [kv_records] = av;
            seen_ks[kv_records] = aks;
            seen_vs[kv_records] = avs;
            kv_records = kv_records + 1;
            checks = checks + 9;
          end
          kv_events = kv_events + 1;
          checks = checks + 3;
        end
      end
    end
  end

  // -------------------------------------------------------------------------
  // Event completion driver and final checks
  // -------------------------------------------------------------------------
  initial begin
    start      = 1'b0;
    event_done = 1'b0;

    repeat (5) @(negedge clk);
    rst_n = 1'b1;
    @(negedge clk);
    start = 1'b1;
    started = 1'b1;
    @(posedge clk);
    @(negedge clk);
    start = 1'b0;

    // A completion pulse outside S_WAIT must not advance the walk.
    while (dut.state != 3'd1) @(negedge clk);
    @(negedge clk);
    event_done = 1'b1;
    @(posedge clk);
    @(negedge clk);
    event_done = 1'b0;
    if (dut.ev_index !== 7'd0) fail("event advanced without S_WAIT");
    if (dut.ev_layer !== 6'd0) fail("layer advanced without S_WAIT");
    checks = checks + 2;

    for (int e = 0; e < 72; e++) begin
      while (!event_ready) @(negedge clk);
      @(negedge clk);
      event_done = 1'b1;
      @(posedge clk);
      @(negedge clk);
      event_done = 1'b0;

      if (e < 71) begin
        if (dut.ev_index !== (e + 1)) fail($sformatf("event %0d index", e));
      end
      checks = checks + 1;
    end

    while (!done) @(negedge clk);
    repeat (5) @(negedge clk);

    // ---- full ctx=4096 stride / no-alias checks -------------------------
    for (int layer = 0; layer < 36; layer++) begin
      for (int h = 0; h < 8; h++) begin
        if ((tb_k_addr(layer, h, 4095) + 128) >
            (T_K_BASE + T_K_BYTES)) fail("ctx=4096 K overflow");
        if ((tb_v_addr(layer, h, 4095) + 128) >
            (T_V_BASE + T_K_BYTES)) fail("ctx=4096 V overflow");
        if ((tb_ks_addr(layer, h, 4095) + 4) >
            (T_KS_BASE + T_SCALE_BYTES)) fail("ctx=4096 KS overflow");
        if ((tb_vs_addr(layer, h, 4095) + 4) >
            (T_VS_BASE + T_SCALE_BYTES)) fail("ctx=4096 VS overflow");
        if (h < 7) begin
          if (tb_k_addr(layer, h, 4095) + 128 != tb_k_addr(layer, h + 1, 0))
            fail("K head stride alias");
          if (tb_ks_addr(layer, h, 4095) + 4 != tb_ks_addr(layer, h + 1, 0))
            fail("KS head stride alias");
        end else if (layer < 35) begin
          if (tb_k_addr(layer, h, 4095) + 128 != tb_k_addr(layer + 1, 0, 0))
            fail("K layer stride alias");
        end else begin
          if (tb_k_addr(layer, h, 4095) + 128 != T_K_BASE + T_K_BYTES)
            fail("K region end");
        end
      end
    end

    // Full-ctx attention window for every layer must stay inside its region.
    for (int layer = 0; layer < 36; layer++) begin
      if (tb_k_addr(layer, 0, 0) + 32'd7 * 32'd524_288 + 32'd524_288 >
          T_K_BASE + T_K_BYTES) fail("full-ctx K window");
      if (tb_v_addr(layer, 0, 0) + 32'd7 * 32'd524_288 + 32'd524_288 >
          T_V_BASE + T_K_BYTES) fail("full-ctx V window");
      if (tb_ks_addr(layer, 0, 0) + 32'd7 * 32'd16_384 + 32'd16_384 >
          T_KS_BASE + T_SCALE_BYTES) fail("full-ctx KS window");
      if (tb_vs_addr(layer, 0, 0) + 32'd7 * 32'd16_384 + 32'd16_384 >
          T_VS_BASE + T_SCALE_BYTES) fail("full-ctx VS window");
    end
    checks = checks + 1;

    if (T_DDR_END >= 64'h1_0000_0000) fail("DDR map does not fit 32 bits");
    if (jobs_seen != 864) fail($sformatf("jobs_seen=%0d", jobs_seen));
    if (kv_records != 576) fail($sformatf("kv_records=%0d", kv_records));
    if (kv_events != 72) fail($sformatf("kv_events=%0d", kv_events));
    if (token_dones != 2) fail($sformatf("token_done=%0d", token_dones));
    if (done_pulses != 1) fail($sformatf("done=%0d", done_pulses));
    if (busy !== 1'b0) fail("busy still high at end");
    if (done !== 1'b0) fail("done not a pulse");

    $display("TB_TOKEN_LOOP_PASS events=72 jobs=864 kv=576 checks=%0d", checks);
    $finish;
  end

  initial begin
    #3000000;
    $fatal(1, "TB_TOKEN_LOOP_FAIL: watchdog");
  end

endmodule
