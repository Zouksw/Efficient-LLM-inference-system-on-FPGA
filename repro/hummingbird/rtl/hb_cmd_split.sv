`timescale 1ns/1ps
// ---------------------------------------------------------------------------
// hb_cmd_split -- column-aligned four-port command generator (SPEC.md sec. 1).
//
// One command covers 4 * (btt_bytes/4) bytes of the matrix, so the number of
// command groups is ceil(total_bytes / btt_bytes) in both modes.  That keeps
// the aligned and naive sweeps over the same matrix ("over a 1 MiB matrix" in
// SPEC.md sec. 1) and matches addr_model.py, where naive only walks the first
// quarter with the base pointer because the ports sit at p*port_stride.  The
// ceiling matters for the 12/20/24 KiB BTTs, which do not divide 1 MiB.
//
//   aligned: stride = btt/4, base += btt
//   naive  : stride = port_stride, base += btt/4
//
// Each port slice is split into bursts of at most 4096 B (256 beats x 16 B).
// All four ports of one burst group carry the same cmd_seq; the sequence
// advances after all four handshakes.
// ---------------------------------------------------------------------------
module hb_cmd_split #(
  parameter int ADDR_W = 32
)(
  input  logic              clk,
  input  logic              rst_n,
  input  logic              start,
  input  logic [ADDR_W-1:0] base_addr,
  input  logic [31:0]       total_bytes,
  input  logic [31:0]       btt_bytes,
  input  logic [31:0]       port_stride,
  input  logic              naive,
  output logic              busy,
  output logic              done,
  output logic [3:0]        cmd_valid,
  input  logic [3:0]        cmd_ready,
  output logic [4*ADDR_W-1:0] cmd_addr,
  output logic [4*8-1:0]      cmd_len,
  output logic [4*3-1:0]      cmd_size,
  output logic [4*2-1:0]      cmd_burst,
  output logic [4*8-1:0]      cmd_seq
);

  localparam int BURST_BYTES = 4096;

  logic        active;
  logic [31:0] per_port;    // bytes per port per command
  logic [31:0] stride;      // port stride
  logic [31:0] advance;     // command base advance per group
  logic [31:0] n_groups;    // number of command groups
  logic [31:0] g_idx;
  logic [15:0] b_idx;
  logic [15:0] n_bursts;    // bursts per port slice
  logic [31:0] cur_base;
  logic [7:0]  seq_r;
  logic [3:0]  valid_r;

  logic [31:0] burst_off;
  logic [31:0] slice_rem;
  logic [31:0] bytes_this;
  logic [8:0]  beats_this;
  logic [7:0]  len_this;

  assign busy       = active;
  assign burst_off  = {20'd0, b_idx[11:0]} << 12;         // b_idx * 4096
  assign slice_rem  = per_port - burst_off;
  assign bytes_this = (slice_rem > BURST_BYTES) ? BURST_BYTES : slice_rem;
  assign beats_this = bytes_this >> 4;                    // 1 .. 256
  assign len_this   = beats_this[7:0] - 8'd1;             // 256 -> 8'hFF

  always_comb begin
    cmd_valid = valid_r;
    for (int p = 0; p < 4; p++) begin
      cmd_addr [p*ADDR_W +: ADDR_W] = cur_base + p*stride + burst_off;
      cmd_len  [p*8 +: 8]           = len_this;
      cmd_size [p*3 +: 3]           = 3'd4;               // 16 B
      cmd_burst[p*2 +: 2]           = 2'b01;              // INCR
      cmd_seq  [p*8 +: 8]           = seq_r;
    end
  end

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      active   <= 1'b0;
      done     <= 1'b0;
      valid_r  <= 4'b0;
      seq_r    <= '0;
      per_port <= '0;
      stride   <= '0;
      advance  <= '0;
      n_groups <= '0;
      g_idx    <= '0;
      b_idx    <= '0;
      n_bursts <= '0;
      cur_base <= '0;
    end else begin
      done <= 1'b0;
      if (!active) begin
        if (start) begin
          per_port <= btt_bytes >> 2;
          stride   <= naive ? port_stride : (btt_bytes >> 2);
          advance  <= naive ? (btt_bytes >> 2) : btt_bytes;
          n_bursts <= ((btt_bytes >> 2) + 32'd4095) >> 12;
          // ceil(total/btt): the 1 MiB sweep must cover the whole matrix even
          // for BTT values that do not divide it (12 KiB, 20 KiB, 24 KiB).
          n_groups <= (total_bytes + btt_bytes - 32'd1) / btt_bytes;
          cur_base <= base_addr;
          g_idx    <= '0;
          b_idx    <= '0;
          seq_r    <= '0;
          valid_r  <= 4'b1111;
          active   <= 1'b1;
        end
      end else if (&(valid_r & cmd_ready)) begin
        // all four ports of this burst group handshook in this cycle
        seq_r   <= seq_r + 8'd1;
        valid_r <= 4'b1111;
        if ((b_idx + 16'd1) >= n_bursts) begin
          b_idx <= '0;
          if ((g_idx + 32'd1) >= n_groups) begin
            active  <= 1'b0;
            valid_r <= 4'b0;
            done    <= 1'b1;
          end else begin
            g_idx    <= g_idx + 32'd1;
            cur_base <= cur_base + advance;
          end
        end else begin
          b_idx <= b_idx + 16'd1;
        end
      end else begin
        // drop the ports that handshook, keep the rest of the group
        valid_r <= valid_r & ~cmd_ready;
      end
    end
  end

`ifndef SYNTHESIS
  always @(posedge clk) begin
    if (rst_n && start && !active) begin
      if (btt_bytes == 0 || btt_bytes[5:0] != 0)
        $error("hb_cmd_split: btt_bytes=%0d must be a nonzero multiple of 64",
               btt_bytes);
      if (total_bytes == 0 || total_bytes[5:0] != 0)
        $error("hb_cmd_split: total_bytes=%0d must be a nonzero multiple of 64",
               total_bytes);
      if (naive && port_stride[5:0] != 0)
        $error("hb_cmd_split: port_stride=%0d must be a multiple of 64",
               port_stride);
    end
  end
`endif

endmodule
