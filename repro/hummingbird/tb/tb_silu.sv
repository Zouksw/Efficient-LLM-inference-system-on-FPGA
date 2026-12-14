`timescale 1ns/1ps

module tb_silu;
  parameter int N = 12288;

  logic clk = 1'b0;
  logic rst_n = 1'b0;
  logic in_valid = 1'b0;
  logic signed [31:0] in_data = '0;
  logic in_last = 1'b0;
  logic out_valid;
  logic signed [31:0] out_data;
  logic out_last;
  logic lut_we = 1'b0;
  logic [12:0] lut_addr = '0;
  logic signed [31:0] lut_data = '0;

  logic signed [31:0] xv [0:N-1];
  logic signed [31:0] lv [0:4096];

  hb_silu dut (
    .clk(clk), .rst_n(rst_n),
    .in_valid(in_valid), .in_data(in_data), .in_last(in_last),
    .out_valid(out_valid), .out_data(out_data), .out_last(out_last),
    .lut_we(lut_we), .lut_addr(lut_addr), .lut_data(lut_data)
  );

  always #5 clk = ~clk;

  string prefix;
  integer fd;
  integer i;
  integer count = 0;

  always @(posedge clk) begin
    #1;
    if (out_valid) begin
      $fdisplay(fd, "%08x", out_data);
      count = count + 1;
    end
  end

  initial begin
    if (!$value$plusargs("PREFIX=%s", prefix)) begin
      $display("SILU_FAIL no PREFIX");
      $finish;
    end
    $readmemh({prefix, ".x.hex"}, xv);
    $readmemh({prefix, ".lut.hex"}, lv);

    repeat (3) @(posedge clk);
    rst_n = 1'b1;
    repeat (2) @(posedge clk);

    for (i = 0; i < 4097; i = i + 1) begin
      lut_we = 1'b1;
      lut_addr = i[12:0];
      lut_data = lv[i];
      @(posedge clk);
      #1;
    end
    lut_we = 1'b0;

    fd = $fopen({prefix, ".rtl.hex"}, "w");
    for (i = 0; i < N; i = i + 1) begin
      in_valid = 1'b1;
      in_data = xv[i];
      in_last = (i == N-1);
      @(posedge clk);
      #1;
    end
    in_valid = 1'b0;
    in_last = 1'b0;

    while (count < N) @(posedge clk);
    $fclose(fd);
    $display("SILU_PASS checked=%0d", N);
    $finish;
  end

  initial begin
    #(N * 20 + 300000);
    $display("SILU_FAIL watchdog checked=%0d", count);
    $finish;
  end

endmodule
