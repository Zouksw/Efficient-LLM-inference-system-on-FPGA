`timescale 1ns/1ps
// ---------------------------------------------------------------------------
// tb_mem -- sweeps hb_axi4_reader over a 1 MiB matrix, aligned and naive,
// against hb_ddr_model.  Prints one line per case:
//     MEM,<btt>,<naive>,<beats>,<changes>,<commands>,<shared>
// and MEM_DONE at the end.  Checked by rtl/ref_addr.py.
// ---------------------------------------------------------------------------
module tb_mem;

  localparam logic [31:0] BASE_ADDR   = 32'h1000_0000;
  localparam logic [31:0] TOTAL_BYTES = 32'h0010_0000;   // 1 MiB
  localparam logic [31:0] PORT_STRIDE = 32'h0004_0000;   // 256 KiB

  logic clk   = 1'b0;
  logic rst_n = 1'b0;

  logic        start;
  logic [31:0] base_addr;
  logic [31:0] total_bytes;
  logic [31:0] btt_bytes;
  logic [31:0] port_stride;
  logic        naive;
  logic        busy;
  logic        done;

  logic [3:0]       m_arvalid;
  logic [3:0]       m_arready;
  logic [4*32-1:0]  m_araddr;
  logic [4*8-1:0]   m_arlen;
  logic [4*3-1:0]   m_arsize;
  logic [4*2-1:0]   m_arburst;
  logic [4*8-1:0]   m_arid;
  logic [3:0]       m_rvalid;
  logic [3:0]       m_rready;
  logic [4*128-1:0] m_rdata;
  logic [3:0]       m_rlast;

  logic [3:0]       out_valid;
  logic [3:0]       out_ready;
  logic [4*128-1:0] out_data;
  logic [3:0]       out_last;

  logic        stats_clear;
  logic [31:0] stat_beats;
  logic [31:0] stat_changes;
  logic [31:0] stat_commands;
  logic [31:0] stat_shared;

  int btt_list [12];

  always #5 clk = ~clk;

  hb_axi4_reader u_rd (
    .clk         (clk),
    .rst_n       (rst_n),
    .start       (start),
    .base_addr   (base_addr),
    .total_bytes (total_bytes),
    .btt_bytes   (btt_bytes),
    .port_stride (port_stride),
    .naive       (naive),
    .busy        (busy),
    .done        (done),
    .m_arvalid   (m_arvalid),
    .m_arready   (m_arready),
    .m_araddr    (m_araddr),
    .m_arlen     (m_arlen),
    .m_arsize    (m_arsize),
    .m_arburst   (m_arburst),
    .m_arid      (m_arid),
    .m_rvalid    (m_rvalid),
    .m_rready    (m_rready),
    .m_rdata     (m_rdata),
    .m_rlast     (m_rlast),
    .out_valid   (out_valid),
    .out_ready   (out_ready),
    .out_data    (out_data),
    .out_last    (out_last)
  );

  hb_ddr_model u_ddr (
    .clk           (clk),
    .rst_n         (rst_n),
    .s_arvalid     (m_arvalid),
    .s_arready     (m_arready),
    .s_araddr      (m_araddr),
    .s_arlen       (m_arlen),
    .s_arsize      (m_arsize),
    .s_arburst     (m_arburst),
    .s_arid        (m_arid),
    .s_rvalid      (m_rvalid),
    .s_rready      (m_rready),
    .s_rdata       (m_rdata),
    .s_rlast       (m_rlast),
    .stats_clear   (stats_clear),
    .stat_beats    (stat_beats),
    .stat_changes  (stat_changes),
    .stat_commands (stat_commands),
    .stat_shared   (stat_shared)
  );

  task automatic run_case(input int btt, input bit nv);
    int watchdog;
    while (busy) @(negedge clk);
    @(negedge clk);
    naive       = nv;
    base_addr   = BASE_ADDR;
    total_bytes = TOTAL_BYTES;
    btt_bytes   = btt;
    port_stride = PORT_STRIDE;
    stats_clear = 1'b1;
    start       = 1'b1;
    @(negedge clk);
    start       = 1'b0;
    stats_clear = 1'b0;
    watchdog    = 0;
    while (!done) begin
      @(negedge clk);
      watchdog = watchdog + 1;
      if (watchdog > 4_000_000) begin
        $fatal(1, "MEM timeout btt=%0d naive=%0d", btt, nv);
      end
    end
    @(negedge clk);
    $display("MEM,%0d,%0d,%0d,%0d,%0d,%0d",
             btt, nv, stat_beats, stat_changes, stat_commands, stat_shared);
  endtask

  initial begin
    btt_list[0]  = 1024;
    btt_list[1]  = 2048;
    btt_list[2]  = 4096;
    btt_list[3]  = 8192;
    btt_list[4]  = 12288;
    btt_list[5]  = 16384;
    btt_list[6]  = 20480;
    btt_list[7]  = 24576;
    btt_list[8]  = 32768;
    btt_list[9]  = 65536;
    btt_list[10] = 131072;
    btt_list[11] = 262144;

    start       = 1'b0;
    base_addr   = '0;
    total_bytes = '0;
    btt_bytes   = '0;
    port_stride = '0;
    naive       = 1'b0;
    stats_clear = 1'b0;
    out_ready   = 4'hF;

    rst_n = 1'b0;
    repeat (5) @(negedge clk);
    rst_n = 1'b1;
    repeat (2) @(negedge clk);

    for (int nv = 0; nv < 2; nv++) begin
      for (int i = 0; i < 12; i++) begin
        run_case(btt_list[i], nv[0]);
      end
    end

    $display("MEM_DONE");
    $finish;
  end

endmodule
