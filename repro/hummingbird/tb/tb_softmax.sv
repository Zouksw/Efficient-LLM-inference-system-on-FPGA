`timescale 1ns/1ps

module tb_softmax;
  localparam int CTX = 64;
  localparam int GROUPS = 4;
  localparam int P_ADDR_W = $clog2(GROUPS * CTX);

  logic clk = 0;
  logic rst_n = 0;
  logic start = 0;
  logic [$clog2(CTX+1)-1:0] valid_len = CTX;
  logic [31:0] p_base = 0;
  logic score_we = 0;
  logic [$clog2(CTX)-1:0] score_addr = 0;
  logic signed [47:0] score_din = 0;
  logic busy, done;
  logic p_re = 0;
  logic [P_ADDR_W-1:0] p_raddr = 0;
  logic [15:0] p_rdata;

  logic [47:0] score_arr [0:GROUPS*CTX-1];
  logic [15:0] exp_arr [0:GROUPS*CTX-1];

  int mismatches = 0;
  int checked = 0;
  bit finished = 0;
  logic [15:0] expected;

  always #5 clk = ~clk;

  hb_softmax #(.CTX(CTX), .GROUPS(GROUPS), .SCORE_W(48), .P_W(16)) dut (
    .clk(clk), .rst_n(rst_n), .start(start), .valid_len(valid_len), .p_base(p_base),
    .score_we(score_we), .score_addr(score_addr), .score_din(score_din),
    .busy(busy), .done(done),
    .p_re(p_re), .p_raddr(p_raddr), .p_rdata(p_rdata)
  );

  initial begin
    $readmemh("tb_softmax_scores.hex", score_arr);
    $readmemh("tb_softmax_expected.hex", exp_arr);

    repeat (4) @(negedge clk);
    rst_n = 1;
    repeat (2) @(negedge clk);

    for (int g = 0; g < GROUPS; g++) begin
      for (int i = 0; i < CTX; i++) begin
        score_we = 1'b1;
        score_addr = i;
        score_din = $signed(score_arr[g*CTX + i]);
        @(negedge clk);
      end
      score_we = 1'b0;
      p_base = g * CTX;
      start = 1'b1;
      @(negedge clk);
      start = 1'b0;
      wait (done);
      @(negedge clk);
      for (int i = 0; i < CTX; i++) begin
        p_raddr = g * CTX + i;
        p_re = 1'b1;
        @(negedge clk);
        p_re = 1'b0;
        @(negedge clk);
        expected = exp_arr[g*CTX + i];
        checked++;
        if (p_rdata !== expected) begin
          if (mismatches < 10) begin
            $display("SOFTMAX MISMATCH g=%0d i=%0d actual=%0d expected=%0d", g, i, p_rdata, expected);
          end
          mismatches++;
        end
      end
    end

    if (mismatches == 0) begin
      $display("SOFTMAX_PASS checked=%0d", checked);
    end else begin
      $display("SOFTMAX_FAIL checked=%0d mismatches=%0d", checked, mismatches);
    end
    finished = 1;
    $finish;
  end

  initial begin
    #1_000_000;
    if (!finished) begin
      $display("SOFTMAX_TIMEOUT busy=%0d state=%0d", busy, dut.state);
      $fatal(1);
    end
  end

endmodule
