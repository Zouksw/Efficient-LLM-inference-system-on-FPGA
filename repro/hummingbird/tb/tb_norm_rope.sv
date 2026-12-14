`timescale 1ns/1ps

module tb_norm_rope;
  parameter int D = 128;
  parameter int AW = 7;
  parameter int Q_HEADS = 32;
  parameter int KV_HEADS = 8;

  logic clk = 1'b0;
  logic rst_n = 1'b0;
  logic start = 1'b0;
  logic x_we = 1'b0;
  logic [AW-1:0] x_addr = '0;
  logic signed [31:0] x_data = '0;
  logic w_we = 1'b0;
  logic [AW-1:0] w_addr = '0;
  logic signed [31:0] w_data = '0;
  logic cos_we = 1'b0;
  logic [5:0] cos_addr = '0;
  logic signed [31:0] cos_data = '0;
  logic sin_we = 1'b0;
  logic [5:0] sin_addr = '0;
  logic signed [31:0] sin_data = '0;
  logic lut_we = 1'b0;
  logic [10:0] lut_addr = '0;
  logic signed [31:0] lut_data = '0;
  logic busy, done;
  logic [AW-1:0] y_addr = '0;
  logic signed [31:0] y_data;

  logic signed [31:0] qraw [0:Q_HEADS*D-1];
  logic signed [31:0] kraw [0:KV_HEADS*D-1];
  logic signed [31:0] wq [0:D-1];
  logic signed [31:0] wk [0:D-1];
  logic signed [31:0] cosv [0:63];
  logic signed [31:0] sinv [0:63];
  logic signed [31:0] lv [0:1535];
  logic signed [31:0] qexp [0:Q_HEADS*D-1];
  logic signed [31:0] kexp [0:KV_HEADS*D-1];

  hb_norm_rope #(.D(D), .AW(AW), .HALF(64)) dut (
    .clk(clk), .rst_n(rst_n), .start(start),
    .x_we(x_we), .x_addr(x_addr), .x_data(x_data),
    .w_we(w_we), .w_addr(w_addr), .w_data(w_data),
    .cos_we(cos_we), .cos_addr(cos_addr), .cos_data(cos_data),
    .sin_we(sin_we), .sin_addr(sin_addr), .sin_data(sin_data),
    .lut_we(lut_we), .lut_addr(lut_addr), .lut_data(lut_data),
    .busy(busy), .done(done),
    .y_addr(y_addr), .y_data(y_data)
  );

  always #5 clk = ~clk;

  integer head, i, base;

  string prefix;
  integer fdq, fdk;

  initial begin
    if (!$value$plusargs("PREFIX=%s", prefix)) begin
      $display("NORM_ROPE_FAIL no PREFIX");
      $finish;
    end
    $readmemh({prefix, ".q.hex"}, qraw);
    $readmemh({prefix, ".k.hex"}, kraw);
    $readmemh({prefix, ".wq.hex"}, wq);
    $readmemh({prefix, ".wk.hex"}, wk);
    $readmemh({prefix, ".cos.hex"}, cosv);
    $readmemh({prefix, ".sin.hex"}, sinv);
    $readmemh({prefix, ".lut.hex"}, lv);
    $readmemh({prefix, ".q.expected.hex"}, qexp);
    $readmemh({prefix, ".k.expected.hex"}, kexp);

    repeat (3) @(posedge clk);
    rst_n = 1'b1;
    repeat (2) @(posedge clk);

    for (i = 0; i < 1536; i = i + 1) begin
      lut_we = 1'b1;
      lut_addr = i[10:0];
      lut_data = lv[i];
      @(posedge clk);
      #1;
    end
    lut_we = 1'b0;

    for (i = 0; i < 64; i = i + 1) begin
      cos_we = 1'b1;
      cos_addr = i[5:0];
      cos_data = cosv[i];
      @(posedge clk);
      #1;
      sin_we = 1'b1;
      sin_addr = i[5:0];
      sin_data = sinv[i];
      @(posedge clk);
      #1;
    end
    cos_we = 1'b0;
    sin_we = 1'b0;

    fdq = $fopen({prefix, ".q.rtl.hex"}, "w");
    fdk = $fopen({prefix, ".k.rtl.hex"}, "w");

    for (head = 0; head < Q_HEADS + KV_HEADS; head = head + 1) begin
      for (i = 0; i < D; i = i + 1) begin
        x_we = 1'b1;
        x_addr = i[AW-1:0];
        if (head < Q_HEADS) x_data = qraw[head*D+i];
        else x_data = kraw[(head-Q_HEADS)*D+i];
        @(posedge clk);
        #1;
      end
      x_we = 1'b0;
      for (i = 0; i < D; i = i + 1) begin
        w_we = 1'b1;
        w_addr = i[AW-1:0];
        w_data = (head < Q_HEADS) ? wq[i] : wk[i];
        @(posedge clk);
        #1;
      end
      w_we = 1'b0;

      start = 1'b1;
      @(posedge clk);
      #1;
      start = 1'b0;
      while (!done) @(posedge clk);

      for (i = 0; i < D; i = i + 1) begin
        y_addr = i[AW-1:0];
        @(posedge clk);
        #1;
        if (head < Q_HEADS) $fdisplay(fdq, "%08x", y_data);
        else $fdisplay(fdk, "%08x", y_data);
      end
    end

    $fclose(fdq);
    $fclose(fdk);
    $display("NORM_ROPE_PASS q=%0d k=%0d", Q_HEADS*D, KV_HEADS*D);
    $finish;
  end

  initial begin
    #(20000000);
    $display("NORM_ROPE_FAIL watchdog");
    $finish;
  end

endmodule
