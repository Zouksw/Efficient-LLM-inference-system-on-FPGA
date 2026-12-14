`timescale 1ns/1ps
// ---------------------------------------------------------------------------
// hb_ddr_model -- simulation-only four-port AXI4 read slave (SPEC.md sec. 3).
//
// 1 MiB backing array, 16-byte beats, one outstanding AR per port.  Address
// decode follows the paper's illustrative map:
//   Row[31:16] | Bank[16:14] | Col[14:7] | BG[7:6] | Col[6:3] | Byte[3:0]
//
// Statistics (cleared by stats_clear / rst_n):
//   stat_beats    : total R beats returned
//   stat_changes  : sum over ports of (row,bank) changes between that port's
//                   consecutive beats; the first beat of a port never counts
//   stat_commands : completed ARID groups (all four ports delivered >= 1 beat)
//   stat_shared   : completed groups whose four ports' first beats all carry
//                   the same (row,bank)
//
// The DDR model does not need to be synthesizable; `mem` is a plain array.
// ---------------------------------------------------------------------------
module hb_ddr_model #(
  parameter int ADDR_W    = 32,
  parameter int MEM_BYTES = 1 << 20
)(
  input  logic             clk,
  input  logic             rst_n,
  input  logic [3:0]       s_arvalid,
  output logic [3:0]       s_arready,
  input  logic [4*ADDR_W-1:0] s_araddr,
  input  logic [4*8-1:0]   s_arlen,
  input  logic [4*3-1:0]   s_arsize,
  input  logic [4*2-1:0]   s_arburst,
  input  logic [4*8-1:0]   s_arid,
  output logic [3:0]       s_rvalid,
  input  logic [3:0]       s_rready,
  output logic [4*128-1:0] s_rdata,
  output logic [3:0]       s_rlast,
  input  logic             stats_clear,
  output logic [31:0]      stat_beats,
  output logic [31:0]      stat_changes,
  output logic [31:0]      stat_commands,
  output logic [31:0]      stat_shared
);

  localparam int NWORDS = MEM_BYTES / 16;      // 16-byte words
  localparam int IDXW   = $clog2(NWORDS);      // word-index width

  logic [127:0] mem [0:NWORDS-1];

  // Deterministic payload: a function of the word index only.
  initial begin
    for (int i = 0; i < NWORDS; i++) begin
      mem[i] = {32'hA5A5_0000 ^ i[31:0], i[31:0] * 32'd4, ~i[31:0], i[31:0]};
    end
  end

  logic        busy   [4];
  logic [31:0] raddr  [4];
  logic [7:0]  rlen   [4];
  logic [7:0]  rid    [4];
  logic [7:0]  rbeat  [4];

  // per-port beat history for stat_changes
  logic        p_any      [4];
  logic [18:0] p_prev_key [4];

  // per-port record of the group whose first beat the port has produced
  logic        g_started [4];
  logic [7:0]  g_id      [4];
  logic [18:0] g_key     [4];

  always_comb begin
    for (int p = 0; p < 4; p++) begin
      logic [31:0] baddr;
      baddr = raddr[p] + ({24'd0, rbeat[p]} << 4);
      s_arready[p] = ~busy[p];
      s_rvalid[p]  = busy[p];
      s_rlast[p]   = busy[p] && (rbeat[p] == rlen[p]);
      s_rdata[p*128 +: 128] = mem[baddr[IDXW+3:4]];
    end
  end

  // -------------------------------------------------------------------------
  // AR capture / R beat sequencing
  // -------------------------------------------------------------------------
  always_ff @(posedge clk) begin
    if (!rst_n) begin
      for (int p = 0; p < 4; p++) begin
        busy[p]  <= 1'b0;
        raddr[p] <= '0;
        rlen[p]  <= '0;
        rid[p]   <= '0;
        rbeat[p] <= '0;
      end
    end else begin
      for (int p = 0; p < 4; p++) begin
        if (s_arvalid[p] && s_arready[p]) begin
          busy[p]  <= 1'b1;
          raddr[p] <= s_araddr[p*ADDR_W +: ADDR_W];
          rlen[p]  <= s_arlen[p*8 +: 8];
          rid[p]   <= s_arid[p*8 +: 8];
          rbeat[p] <= '0;
        end else if (busy[p] && s_rready[p]) begin
          if (rbeat[p] == rlen[p]) busy[p] <= 1'b0;
          else                     rbeat[p] <= rbeat[p] + 8'd1;
        end
      end
    end
  end

  // -------------------------------------------------------------------------
  // Statistics
  // -------------------------------------------------------------------------
  always_ff @(posedge clk) begin : stats_update
    logic [3:0]  fb;               // first beat of a burst this cycle
    logic [31:0] baddr;
    logic [18:0] key;
    logic [31:0] nbeats, nchg, ncmd, nshared;
    logic [7:0]  eid [4];          // unique ARIDs with a first beat
    logic [18:0] eff_key [4];
    logic [7:0]  eff_id  [4];
    logic        eff_seen[4];
    int          nid, p, q, k;
    logic        all_m, same_m, found;

    if (!rst_n) begin
      stat_beats    <= '0;
      stat_changes  <= '0;
      stat_commands <= '0;
      stat_shared   <= '0;
      for (p = 0; p < 4; p++) begin
        p_any[p]      <= 1'b0;
        p_prev_key[p] <= '0;
        g_started[p]  <= 1'b0;
        g_id[p]       <= '0;
        g_key[p]      <= '0;
      end
    end else if (stats_clear) begin
      stat_beats    <= '0;
      stat_changes  <= '0;
      stat_commands <= '0;
      stat_shared   <= '0;
      for (p = 0; p < 4; p++) begin
        p_any[p]     <= 1'b0;
        g_started[p] <= 1'b0;
      end
    end else begin
      fb     = 4'b0;
      nbeats = '0;
      nchg   = '0;
      ncmd   = '0;
      nshared = '0;
      baddr  = '0;
      key    = '0;

      for (p = 0; p < 4; p++) begin
        eff_seen[p] = g_started[p];
        eff_id[p]   = g_id[p];
        eff_key[p]  = g_key[p];
      end

      for (p = 0; p < 4; p++) begin
        if (busy[p] && s_rready[p]) begin
          baddr  = raddr[p] + ({24'd0, rbeat[p]} << 4);
          key    = {baddr[31:16], baddr[16:14]};
          nbeats = nbeats + 32'd1;
          if (p_any[p] && (key != p_prev_key[p])) nchg = nchg + 32'd1;
          p_any[p]      <= 1'b1;
          p_prev_key[p] <= key;
          if (rbeat[p] == 8'd0) begin
            fb[p]        = 1'b1;
            eff_seen[p]  = 1'b1;
            eff_id[p]    = rid[p];
            eff_key[p]   = key;
            g_started[p] <= 1'b1;
            g_id[p]      <= rid[p];
            g_key[p]     <= key;
          end
        end
      end

      nid = 0;
      for (p = 0; p < 4; p++) begin
        if (fb[p]) begin
          found = 1'b0;
          for (k = 0; k < nid; k++) begin
            if (eid[k] == rid[p]) found = 1'b1;
          end
          if (!found) begin
            eid[nid] = rid[p];
            nid      = nid + 1;
          end
        end
      end

      for (k = 0; k < nid; k++) begin
        all_m  = 1'b1;
        same_m = 1'b1;
        for (q = 0; q < 4; q++) begin
          if (!eff_seen[q] || (eff_id[q] != eid[k])) all_m = 1'b0;
          else if (eff_key[q] != eff_key[0])        same_m = 1'b0;
        end
        if (all_m) begin
          ncmd = ncmd + 32'd1;
          if (same_m) nshared = nshared + 32'd1;
        end
      end

      stat_beats    <= stat_beats    + nbeats;
      stat_changes  <= stat_changes  + nchg;
      stat_commands <= stat_commands + ncmd;
      stat_shared   <= stat_shared   + nshared;
    end
  end

endmodule
