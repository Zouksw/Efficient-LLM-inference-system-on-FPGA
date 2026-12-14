`timescale 1ns/1ps
// ---------------------------------------------------------------------------
// hb_axi4_reader -- wraps hb_cmd_split and drives four AXI4 read masters
// (SPEC.md sec. 2).  One outstanding AR per port; ARID = cmd_seq.
//   m_arvalid  = cmd_valid && no beat outstanding on that port
//   cmd_ready  = m_arready && no beat outstanding on that port
//   m_rready   = out_ready, out_* follows the R channel
// `done` stays high after every issued beat has returned with rlast until the
// next `start`.
// ---------------------------------------------------------------------------
module hb_axi4_reader (
  input  logic             clk,
  input  logic             rst_n,
  input  logic             start,
  input  logic [31:0]      base_addr,
  input  logic [31:0]      total_bytes,
  input  logic [31:0]      btt_bytes,
  input  logic [31:0]      port_stride,
  input  logic             naive,
  output logic             busy,
  output logic             done,
  output logic [3:0]       m_arvalid,
  input  logic [3:0]       m_arready,
  output logic [4*32-1:0]  m_araddr,
  output logic [4*8-1:0]   m_arlen,
  output logic [4*3-1:0]   m_arsize,
  output logic [4*2-1:0]   m_arburst,
  output logic [4*8-1:0]   m_arid,
  input  logic [3:0]       m_rvalid,
  output logic [3:0]       m_rready,
  input  logic [4*128-1:0] m_rdata,
  input  logic [3:0]       m_rlast,
  output logic [3:0]       out_valid,
  input  logic [3:0]       out_ready,
  output logic [4*128-1:0] out_data,
  output logic [3:0]       out_last
);

  logic            split_busy;
  logic            split_done;
  logic [3:0]      cmd_valid;
  logic [3:0]      cmd_ready;
  logic [4*32-1:0] cmd_addr;
  logic [4*8-1:0]  cmd_len;
  logic [4*3-1:0]  cmd_size;
  logic [4*2-1:0]  cmd_burst;
  logic [4*8-1:0]  cmd_seq;

  hb_cmd_split #(.ADDR_W(32)) u_split (
    .clk         (clk),
    .rst_n       (rst_n),
    .start       (start),
    .base_addr   (base_addr),
    .total_bytes (total_bytes),
    .btt_bytes   (btt_bytes),
    .port_stride (port_stride),
    .naive       (naive),
    .busy        (split_busy),
    .done        (split_done),
    .cmd_valid   (cmd_valid),
    .cmd_ready   (cmd_ready),
    .cmd_addr    (cmd_addr),
    .cmd_len     (cmd_len),
    .cmd_size    (cmd_size),
    .cmd_burst   (cmd_burst),
    .cmd_seq     (cmd_seq)
  );

  // Beats still owed by each port (ARLEN+1 loaded at AR handshake).
  logic [4*9-1:0] beats_left;
  logic [3:0]     port_idle;
  logic           started;
  logic           done_r;

  always_comb begin
    for (int p = 0; p < 4; p++) begin
      port_idle[p] = (beats_left[p*9 +: 9] == 9'd0);
      m_arvalid[p] = cmd_valid[p] && port_idle[p];
      cmd_ready[p] = m_arready[p] && port_idle[p];
      m_araddr[p*32 +: 32] = cmd_addr[p*32 +: 32];
      m_arlen[p*8 +: 8]    = cmd_len[p*8 +: 8];
      m_arsize[p*3 +: 3]   = cmd_size[p*3 +: 3];
      m_arburst[p*2 +: 2]  = cmd_burst[p*2 +: 2];
      m_arid[p*8 +: 8]     = cmd_seq[p*8 +: 8];

      m_rready[p]          = out_ready[p];
      out_valid[p]         = m_rvalid[p];
      out_data[p*128 +: 128] = m_rdata[p*128 +: 128];
      out_last[p]          = m_rlast[p];
    end
  end

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      beats_left <= '0;
    end else begin
      for (int p = 0; p < 4; p++) begin
        logic ar_hs;
        logic r_hs;
        ar_hs = m_arvalid[p] && m_arready[p];
        r_hs  = m_rvalid[p] && m_rready[p];
        if (ar_hs) begin
          beats_left[p*9 +: 9] <= {1'b0, m_arlen[p*8 +: 8]} + 9'd1;
        end else if (r_hs) begin
          beats_left[p*9 +: 9] <= beats_left[p*9 +: 9] - 9'd1;
        end
      end
    end
  end

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      started <= 1'b0;
      done_r  <= 1'b0;
    end else if (start) begin
      started <= 1'b1;
      done_r  <= 1'b0;
    end else if (started && (split_done || !split_busy) && (beats_left == '0)) begin
      done_r  <= 1'b1;
    end
  end

  assign busy = started && !done_r;
  assign done = done_r;

endmodule
