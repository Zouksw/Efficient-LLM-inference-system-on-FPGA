`timescale 1ns/1ps

module tb_attention;
  localparam int CTX = 64;
  localparam int DIM = 128;
  localparam int GROUPS = 4;
  localparam int ACT_W = 24;
  localparam int OUT_W = 48;
  localparam int ADDR_W = $clog2(CTX);

  logic clk = 0;
  logic rst_n = 0;
  logic start = 0;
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

  logic [ACT_W-1:0] q_arr [0:GROUPS*DIM-1];
  logic [DIM*8-1:0] k_arr [0:CTX-1];
  logic [DIM*8-1:0] v_arr [0:CTX-1];
  logic [OUT_W-1:0] exp_arr [0:GROUPS*DIM-1];

  int mismatches = 0;
  int checked = 0;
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
    .clk(clk), .rst_n(rst_n), .start(start), .score_shift(5'd0),
    .valid_len(CTX[6:0]), .q(q),
    .kv_we(kv_we), .kv_addr(kv_addr), .kv_wdata(kv_wdata),
    .v_load_req(v_load_req), .v_load_done(v_load_done),
    .busy(busy), .done(done), .head_out(head_out),
    .k_resident(k_resident), .v_resident(v_resident)
  );

  // V load handshake: write the V vectors only after the DUT releases K.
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
            v_wdata <= v_arr[0];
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
            v_wdata <= v_arr[v_idx + 1];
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

  initial begin
    $readmemh("tb_attention_q.hex", q_arr);
    $readmemh("tb_attention_k.hex", k_arr);
    $readmemh("tb_attention_v.hex", v_arr);
    $readmemh("tb_attention_expected.hex", exp_arr);

    for (int i = 0; i < GROUPS * DIM; i++) begin
      q[i*ACT_W +: ACT_W] = q_arr[i];
    end

    repeat (4) @(negedge clk);
    rst_n = 1;
    repeat (2) @(negedge clk);

    // Host preloads K.
    for (int i = 0; i < CTX; i++) begin
      k_we = 1'b1;
      k_addr = i;
      k_wdata = k_arr[i];
      @(negedge clk);
    end
    k_we = 1'b0;

    start = 1'b1;
    @(negedge clk);
    start = 1'b0;

    wait (done);
    done_seen = 1;
    @(negedge clk);

    for (int g = 0; g < GROUPS; g++) begin
      for (int d = 0; d < DIM; d++) begin
        actual = $signed(head_out[(g*DIM + d)*OUT_W +: OUT_W]);
        expected = $signed(exp_arr[g*DIM + d]);
        checked++;
        if (actual !== expected) begin
          if (mismatches < 10) begin
            $display("MISMATCH g=%0d d=%0d actual=%0d expected=%0d", g, d, actual, expected);
          end
          mismatches++;
        end
      end
    end

    if (mismatches == 0) begin
      $display("ATTN_PASS checked=%0d", checked);
    end else begin
      $display("ATTN_FAIL checked=%0d mismatches=%0d", checked, mismatches);
    end
    $finish;
  end

  initial begin
    #2_000_000;
    if (!done_seen) begin
      $display("ATTN_TIMEOUT busy=%0d state=%0d", busy, dut.state);
      $fatal(1);
    end
  end

endmodule
