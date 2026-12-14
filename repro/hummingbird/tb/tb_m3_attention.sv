`timescale 1ns/1ps

// M3: one real Qwen3-8B W4 layer's KV head 0, two KV positions.
// case0: valid_len=1 (token 0 only), case1: valid_len=2 (tokens 0 and 1).
module tb_m3_attention;
  localparam int CTX = 2;
  localparam int DIM = 128;
  localparam int GROUPS = 4;
  localparam int ACT_W = 24;
  localparam int OUT_W = 48;
  localparam int ADDR_W = $clog2(CTX);
  localparam [4:0] SCORE_SHIFT = 18;

  logic clk = 0;
  logic rst_n = 0;
  logic start = 0;
  logic [1:0] valid_len = 0;
  logic [GROUPS*DIM*ACT_W-1:0] q;
  logic kv_we;
  logic [ADDR_W-1:0] kv_addr;
  logic [DIM*8-1:0] kv_wdata;
  logic v_load_req, v_load_done = 0;
  logic busy, done;
  logic [GROUPS*DIM*OUT_W-1:0] head_out;
  logic k_resident, v_resident;

  logic k_we = 0;
  logic [ADDR_W-1:0] k_addr = 0;
  logic [DIM*8-1:0] k_wdata = 0;
  logic v_we = 0;
  logic [ADDR_W-1:0] v_addr = 0;
  logic [DIM*8-1:0] v_wdata = 0;

  logic [ACT_W-1:0] q0_arr [0:GROUPS*DIM-1];
  logic [ACT_W-1:0] q1_arr [0:GROUPS*DIM-1];
  logic [DIM*8-1:0] k0_arr [0:CTX-1];
  logic [DIM*8-1:0] k1_arr [0:CTX-1];
  logic [DIM*8-1:0] v0_arr [0:CTX-1];
  logic [DIM*8-1:0] v1_arr [0:CTX-1];
  logic [OUT_W-1:0] exp0_arr [0:GROUPS*DIM-1];
  logic [OUT_W-1:0] exp1_arr [0:GROUPS*DIM-1];

  logic [DIM*8-1:0] v_sel [0:CTX-1];
  logic [OUT_W-1:0] exp_sel [0:GROUPS*DIM-1];

  int mismatches = 0;
  int checked = 0;
  int case_mismatches = 0;
  bit done_seen = 0;
  int v_state = 0;
  int v_idx = 0;
  logic signed [OUT_W-1:0] actual, expected;

  assign kv_we = k_we | v_we;
  assign kv_addr = v_we ? v_addr : k_addr;
  assign kv_wdata = v_we ? v_wdata : k_wdata;

  always #5 clk = ~clk;

  hb_attention_head #(
    .CTX(CTX), .DIM(DIM), .GROUPS(GROUPS), .ACT_W(ACT_W), .OUT_W(OUT_W)
  ) dut (
    .clk(clk), .rst_n(rst_n), .start(start), .score_shift(SCORE_SHIFT[4:0]),
    .valid_len(valid_len), .q(q),
    .kv_we(kv_we), .kv_addr(kv_addr), .kv_wdata(kv_wdata),
    .v_load_req(v_load_req), .v_load_done(v_load_done),
    .busy(busy), .done(done), .head_out(head_out),
    .k_resident(k_resident), .v_resident(v_resident)
  );

  // V load handshake: write all CTX V vectors after the DUT releases K.
  always_ff @(posedge clk) begin
    if (!rst_n) begin
      v_state <= 0;
      v_idx <= 0;
      v_load_done <= 0;
      v_we <= 0;
      v_addr <= 0;
      v_wdata <= 0;
    end else begin
      v_load_done <= 0;
      unique case (v_state)
        0: begin
          if (v_load_req) begin
            v_we <= 1'b1;
            v_addr <= '0;
            v_wdata <= v_sel[0];
            v_idx <= 0;
            v_state <= 1;
          end
        end
        1: begin
          if (v_idx == CTX - 1) begin
            v_we <= 1'b0;
            v_state <= 2;
          end else begin
            v_idx <= v_idx + 1;
            v_addr <= v_idx + 1;
            v_wdata <= v_sel[v_idx + 1];
          end
        end
        2: begin
          v_load_done <= 1'b1;
          v_state <= 3;
        end
        default: v_state <= 3;
      endcase
    end
  end

  task automatic run_case(input int id, input int vlen);
    for (int i = 0; i < GROUPS * DIM; i++) begin
      q[i*ACT_W +: ACT_W] = (id == 0) ? q0_arr[i] : q1_arr[i];
      exp_sel[i] = (id == 0) ? exp0_arr[i] : exp1_arr[i];
    end
    for (int i = 0; i < CTX; i++) begin
      v_sel[i] = (id == 0) ? v0_arr[i] : v1_arr[i];
    end

    rst_n = 0;
    start = 0;
    valid_len = vlen[1:0];
    repeat (3) @(negedge clk);
    rst_n = 1;
    repeat (2) @(negedge clk);

    for (int i = 0; i < CTX; i++) begin
      k_we = 1'b1;
      k_addr = i;
      k_wdata = (id == 0) ? k0_arr[i] : k1_arr[i];
      @(negedge clk);
    end
    k_we = 1'b0;

    start = 1'b1;
    @(negedge clk);
    start = 1'b0;

    wait (done);
    done_seen = 1;
    @(negedge clk);

    case_mismatches = 0;
    for (int g = 0; g < GROUPS; g++) begin
      for (int d = 0; d < DIM; d++) begin
        actual = $signed(head_out[(g*DIM + d)*OUT_W +: OUT_W]);
        expected = $signed(exp_sel[g*DIM + d]);
        checked++;
        if (actual !== expected) begin
          if (case_mismatches < 8) begin
            $display("M3_MISMATCH case=%0d g=%0d d=%0d actual=%0d expected=%0d",
                     id, g, d, actual, expected);
          end
          case_mismatches++;
          mismatches++;
        end
      end
    end
    if (case_mismatches == 0) begin
      $display("M3_CASE%0d_PASS checked=%0d valid_len=%0d", id, GROUPS*DIM, vlen);
    end else begin
      $display("M3_CASE%0d_FAIL mismatches=%0d valid_len=%0d",
               id, case_mismatches, vlen);
    end
  endtask

  initial begin
    $readmemh("m3_case0_q.hex", q0_arr);
    $readmemh("m3_case1_q.hex", q1_arr);
    $readmemh("m3_case0_k.hex", k0_arr);
    $readmemh("m3_case1_k.hex", k1_arr);
    $readmemh("m3_case0_v.hex", v0_arr);
    $readmemh("m3_case1_v.hex", v1_arr);
    $readmemh("m3_case0_expected.hex", exp0_arr);
    $readmemh("m3_case1_expected.hex", exp1_arr);

    run_case(0, 1);
    run_case(1, 2);

    if (mismatches == 0) begin
      $display("M3_ATTN_PASS checked=%0d", checked);
    end else begin
      $display("M3_ATTN_FAIL checked=%0d mismatches=%0d", checked, mismatches);
    end
    $finish;
  end

  initial begin
    #2_000_000;
    if (!done_seen) begin
      $display("M3_ATTN_TIMEOUT busy=%0d state=%0d", busy, dut.state);
      $fatal(1);
    end
  end

endmodule
