`timescale 1ns/1ps
// ---------------------------------------------------------------------------
// hb_dma_reader -- descriptor-driven AXI4 read master with two buffers.
//
// A descriptor is {src byte address, byte count, destination buffer 0/1}.
// Each buffer is BUF_BYTES of 128-bit words.  A buffer is only writable while
// it is free (neither full nor loading), so an in-flight or unreleased buffer
// can never be overwritten.  `buf_ready[b]` is set when the last beat lands
// and stays set until `buf_release[b]`; a release of a non-ready buffer is an
// error and is ignored.  One `irq` pulse is emitted per accepted descriptor,
// including descriptors rejected for a bad length.
//
// AXI4: one outstanding AR, INCR, 16-byte beats, ARLEN = beats-1 (1..256).
// `done_buf` names the buffer finished by the most recent `irq`.
// ---------------------------------------------------------------------------
module hb_dma_reader #(
  parameter int ADDR_W    = 32,
  parameter int BUF_BYTES = 4096
)(
  input  logic             clk,
  input  logic             rst_n,
  input  logic             desc_valid,
  output logic             desc_ready,
  input  logic [31:0]      desc_src,
  input  logic [31:0]      desc_bytes,
  input  logic             desc_buf,
  output logic [1:0]       buf_ready,
  input  logic [1:0]       buf_release,
  output logic [1:0]       buf_free,
  // consumer read port (1-cycle latency), buffer selected by buf_rsel
  input  logic             buf_rsel,
  input  logic [($clog2(BUF_BYTES/16))-1:0] buf_raddr,
  output logic [127:0]     buf_rdata,
  output logic             irq,
  output logic             busy,
  output logic             done,
  output logic             done_buf,
  output logic [31:0]      err_flags,
  // AXI4 read master
  output logic             m_arvalid,
  input  logic             m_arready,
  output logic [31:0]      m_araddr,
  output logic [7:0]       m_arlen,
  output logic [2:0]       m_arsize,
  output logic [1:0]       m_arburst,
  input  logic             m_rvalid,
  output logic             m_rready,
  input  logic [127:0]     m_rdata,
  input  logic             m_rlast
);

  localparam int DEPTH = BUF_BYTES / 16;
  localparam int AW    = (DEPTH <= 1) ? 1 : $clog2(DEPTH);

  typedef enum logic [2:0] {
    S_IDLE,
    S_AR,
    S_R
  } state_t;

  state_t      state;
  logic [31:0] src_r;
  logic [8:0]  nbeats_r;
  logic [8:0]  beat_r;
  logic        buf_r;
  logic [1:0]  ready_r;
  logic [1:0]  load_r;
  logic        err_len_r;
  logic        err_proto_r;
  logic        err_rel_r;

  // Flat 2 x BUF_BYTES storage: index {buffer, word}.  Written by the AXI R
  // channel, read by the consumer port below; TBs also inspect it directly.
  (* ram_style = "block" *)
  logic [127:0] mem [0:2*DEPTH-1];

  always_ff @(posedge clk) begin
    buf_rdata <= mem[{buf_rsel, buf_raddr}];
  end

  // -------------------------------------------------------------------------
  // Handshake / status
  // -------------------------------------------------------------------------
  assign buf_free    = ~ready_r & ~load_r;
  assign desc_ready  = (state == S_IDLE) && buf_free[desc_buf];
  assign m_arvalid   = (state == S_AR);
  assign m_araddr    = src_r;
  assign m_arlen     = nbeats_r[7:0] - 8'd1;   // 256 beats -> 8'hFF
  assign m_arsize    = 3'd4;                   // 16 bytes
  assign m_arburst   = 2'b01;                  // INCR
  assign m_rready    = (state == S_R);
  assign buf_ready   = ready_r;
  assign busy        = (state != S_IDLE);
  assign err_flags   = {29'd0, err_rel_r, err_proto_r, err_len_r};

  // -------------------------------------------------------------------------
  // Control
  // -------------------------------------------------------------------------
  always_ff @(posedge clk) begin
    if (!rst_n) begin
      state       <= S_IDLE;
      src_r       <= '0;
      nbeats_r    <= '0;
      beat_r      <= '0;
      buf_r       <= 1'b0;
      ready_r     <= 2'b00;
      load_r      <= 2'b00;
      irq         <= 1'b0;
      done        <= 1'b0;
      done_buf    <= 1'b0;
      err_len_r   <= 1'b0;
      err_proto_r <= 1'b0;
      err_rel_r   <= 1'b0;
    end else begin
      irq  <= 1'b0;
      done <= 1'b0;

      // Buffer release.  Only a full buffer may be released.
      for (int b = 0; b < 2; b++) begin
        if (buf_release[b]) begin
          if (ready_r[b]) begin
            ready_r[b] <= 1'b0;
          end else begin
            err_rel_r <= 1'b1;
          end
        end
      end

      case (state)
        // -------------------------------------------------------------------
        S_IDLE: begin
          if (desc_valid && desc_ready) begin
            if ((desc_bytes == 32'd0) ||
                (desc_bytes[3:0] != 4'd0) ||
                (desc_bytes > BUF_BYTES)) begin
              err_len_r <= 1'b1;
              irq       <= 1'b1;
              done      <= 1'b1;
              done_buf  <= desc_buf;
            end else begin
              src_r          <= desc_src;
              nbeats_r       <= desc_bytes[12:4];
              beat_r         <= 9'd0;
              buf_r          <= desc_buf;
              load_r[desc_buf] <= 1'b1;
              state          <= S_AR;
            end
          end
        end
        // -------------------------------------------------------------------
        S_AR: begin
          if (m_arready) begin
            state <= S_R;
          end
        end
        // -------------------------------------------------------------------
        S_R: begin
          if (m_rvalid) begin
            mem[{buf_r, beat_r[AW-1:0]}] <= m_rdata;
            if (m_rlast) begin
              if (beat_r == (nbeats_r - 9'd1)) begin
                ready_r[buf_r]  <= 1'b1;
                load_r[buf_r]   <= 1'b0;
              end else begin
                err_proto_r    <= 1'b1;
                load_r[buf_r]  <= 1'b0;
              end
              irq      <= 1'b1;
              done     <= 1'b1;
              done_buf <= buf_r;
              state    <= S_IDLE;
            end else if (beat_r == (nbeats_r - 9'd1)) begin
              // The slave removed rlast early: retire the descriptor as error.
              err_proto_r   <= 1'b1;
              load_r[buf_r] <= 1'b0;
              irq           <= 1'b1;
              done          <= 1'b1;
              done_buf      <= buf_r;
              state         <= S_IDLE;
            end else begin
              beat_r <= beat_r + 9'd1;
            end
          end
        end
        default: state <= S_IDLE;
      endcase
    end
  end

`ifndef SYNTHESIS
  initial begin
    if (BUF_BYTES > 4096 || (BUF_BYTES % 16) != 0) begin
      $error("hb_dma_reader: BUF_BYTES=%0d must be a multiple of 16 and <= 4096",
             BUF_BYTES);
    end
    if ((DEPTH & (DEPTH - 1)) != 0) begin
      $error("hb_dma_reader: BUF_BYTES/16 must be a power of two");
    end
  end
`endif

endmodule
