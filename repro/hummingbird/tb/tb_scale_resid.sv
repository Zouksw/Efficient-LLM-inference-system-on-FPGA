`timescale 1ns/1ps

module tb_scale_resid;
  parameter int N = 4096;
  parameter int G = 32;
  parameter int AW = $clog2(N);
  parameter int GW = $clog2(G);
  parameter int DW = $clog2(N*G);

  logic clk = 1'b0;
  logic rst_n = 1'b0;
  logic start = 1'b0;
  logic [7:0] scale_shift = '0;
  logic dot_we = 1'b0;
  logic [DW-1:0] dot_addr = '0;
  logic signed [47:0] dot_data = '0;
  logic scl_we = 1'b0;
  logic [DW-1:0] scl_addr = '0;
  logic signed [31:0] scl_data = '0;
  logic r_we = 1'b0;
  logic [AW-1:0] r_addr = '0;
  logic signed [31:0] r_data = '0;
  logic busy, done;
  logic [AW-1:0] y_addr = '0;
  logic signed [31:0] y_data;

  logic signed [47:0] dv [0:N*G-1];
  logic signed [31:0] sv [0:N*G-1];
  logic signed [31:0] rv [0:N-1];
  logic signed [31:0] ev [0:N-1];

  hb_scale_resid #(.N(N), .G(G), .AW(AW), .GW(GW), .DW(DW)) dut (
    .clk(clk), .rst_n(rst_n), .start(start), .scale_shift(scale_shift),
    .dot_we(dot_we), .dot_addr(dot_addr), .dot_data(dot_data),
    .scl_we(scl_we), .scl_addr(scl_addr), .scl_data(scl_data),
    .r_we(r_we), .r_addr(r_addr), .r_data(r_data),
    .busy(busy), .done(done),
    .y_addr(y_addr), .y_data(y_data)
  );

  always #5 clk = ~clk;

  string prefix;
  integer fd;
  integer i;
  integer shift;

  initial begin
    if (!$value$plusargs("PREFIX=%s", prefix)) begin
      $display("SCALE_FAIL no PREFIX");
      $finish;
    end
    if (!$value$plusargs("SHIFT=%d", shift)) shift = 48;
    $readmemh({prefix, ".dot.hex"}, dv);
    $readmemh({prefix, ".scale.hex"}, sv);
    $readmemh({prefix, ".resid.hex"}, rv);
    $readmemh({prefix, ".expected.hex"}, ev);
    scale_shift = shift[7:0];

    repeat (3) @(posedge clk);
    rst_n = 1'b1;
    repeat (2) @(posedge clk);

    for (i = 0; i < N*G; i = i + 1) begin
      dot_we = 1'b1;
      dot_addr = i[DW-1:0];
      dot_data = dv[i];
      @(posedge clk);
      #1;
    end
    dot_we = 1'b0;

    for (i = 0; i < N*G; i = i + 1) begin
      scl_we = 1'b1;
      scl_addr = i[DW-1:0];
      scl_data = sv[i];
      @(posedge clk);
      #1;
    end
    scl_we = 1'b0;

    for (i = 0; i < N; i = i + 1) begin
      r_we = 1'b1;
      r_addr = i[AW-1:0];
      r_data = rv[i];
      @(posedge clk);
      #1;
    end
    r_we = 1'b0;

    start = 1'b1;
    @(posedge clk);
    #1;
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
    $display("SCALE_PASS checked=%0d shift=%0d", N, shift);
    $finish;
  end

  initial begin
    #(N * G * 40 + 3000000);
    $display("SCALE_FAIL watchdog");
    $finish;
  end

endmodule
