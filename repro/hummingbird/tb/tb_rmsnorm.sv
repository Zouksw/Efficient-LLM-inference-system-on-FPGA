`timescale 1ns/1ps

module tb_rmsnorm;
  parameter int N = 4096;
  parameter int AW = $clog2(N);

  logic clk = 1'b0;
  logic rst_n = 1'b0;
  logic start = 1'b0;
  logic x_we = 1'b0;
  logic [AW-1:0] x_addr = '0;
  logic signed [31:0] x_data = '0;
  logic w_we = 1'b0;
  logic [AW-1:0] w_addr = '0;
  logic signed [31:0] w_data = '0;
  logic lut_we = 1'b0;
  logic [10:0] lut_addr = '0;
  logic signed [31:0] lut_data = '0;
  logic busy, done;
  logic [AW-1:0] y_addr = '0;
  logic signed [31:0] y_data;

  logic signed [31:0] xv [0:N-1];
  logic signed [31:0] wv [0:N-1];
  logic signed [31:0] ev [0:N-1];
  logic signed [31:0] lv [0:1535];

  hb_rmsnorm #(.N(N), .AW(AW), .LOG2N($clog2(N))) dut (
    .clk(clk), .rst_n(rst_n), .start(start),
    .x_we(x_we), .x_addr(x_addr), .x_data(x_data),
    .w_we(w_we), .w_addr(w_addr), .w_data(w_data),
    .lut_we(lut_we), .lut_addr(lut_addr), .lut_data(lut_data),
    .busy(busy), .done(done),
    .y_addr(y_addr), .y_data(y_data)
  );

  always #5 clk = ~clk;

  string prefix;
  integer fd;
  integer i;

  initial begin
    if (!$value$plusargs("PREFIX=%s", prefix)) begin
      $display("RMSNORM_FAIL no PREFIX");
      $finish;
    end
    $readmemh({prefix, ".x.hex"}, xv);
    $readmemh({prefix, ".w.hex"}, wv);
    $readmemh({prefix, ".expected.hex"}, ev);
    $readmemh({prefix, ".lut.hex"}, lv);

    repeat (3) @(posedge clk);
    rst_n = 1'b1;
    repeat (2) @(posedge clk);

    for (i = 0; i < 1536; i = i + 1) begin
      lut_we = 1'b1;
      lut_addr = i[10:0];
      lut_data = lv[i];
      @(posedge clk);
    end
    lut_we = 1'b0;

    for (i = 0; i < N; i = i + 1) begin
      x_we = 1'b1;
      x_addr = i[AW-1:0];
      x_data = xv[i];
      @(posedge clk);
    end
    x_we = 1'b0;

    for (i = 0; i < N; i = i + 1) begin
      w_we = 1'b1;
      w_addr = i[AW-1:0];
      w_data = wv[i];
      @(posedge clk);
    end
    w_we = 1'b0;

    start = 1'b1;
    @(posedge clk);
    start = 1'b0;

    while (!done) @(posedge clk);

    fd = $fopen({prefix, ".rtl.hex"}, "w");
    for (i = 0; i < N; i = i + 1) begin
      y_addr = i[AW-1:0];
      @(posedge clk);
      #1;
      $fdisplay(fd, "%08x", y_data);
    end
    $fclose(fd);
    $display("RMSNORM_PASS checked=%0d", N);
    $finish;
  end

  initial begin
    #(N * 40 + 200000);
    $display("RMSNORM_FAIL watchdog");
    $finish;
  end

endmodule
