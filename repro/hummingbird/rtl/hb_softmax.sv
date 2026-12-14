// Hummingbird integer softmax: max, exp LUT + linear interpolation, sum,
// reciprocal, normalize.  Two scratch arrays: CTX x 48 scores and one packed
// CTX x (GROUPS*16) probability array.
//
// The BRAM -> exp-LUT -> accumulator path is pipelined into SUB/IDX/LUT/
// INTERP/WRITE stages, and normalization into CALC/MUL/WRITE, so no stage
// contains a BRAM output plus a full 48-bit datapath.
`timescale 1ns/1ps

module hb_softmax #(
  parameter int CTX = 4096,
  parameter int GROUPS = 4,
  parameter int SCORE_W = 48,
  parameter int P_W = 16
) (
  input  logic clk,
  input  logic rst_n,
  input  logic start,
  input  logic [$clog2(CTX+1)-1:0] valid_len,
  input  logic [31:0] p_base,
  input  logic score_we,
  input  logic [$clog2(CTX)-1:0] score_addr,
  input  logic signed [SCORE_W-1:0] score_din,
  output logic busy,
  output logic done,
  input  logic p_re,
  input  logic [$clog2(GROUPS*CTX)-1:0] p_raddr,
  output logic [P_W-1:0] p_rdata
);

  import hb_exp_lut_pkg::*;

  localparam int ADDR_W = $clog2(CTX);
  localparam int GROUP_W = (GROUPS > 1) ? $clog2(GROUPS) : 1;
  localparam int WORD_W = GROUPS * P_W;
  localparam logic signed [SCORE_W-1:0] SCORE_MIN = {1'b1, {(SCORE_W - 1) {1'b0}}};

  typedef enum logic [4:0] {
    S_IDLE,
    S_MAX_RD, S_MAX_WAIT, S_MAX_CMP,
    S_EXP_RD, S_EXP_SUB, S_EXP_IDX, S_EXP_LUT, S_EXP_INTERP, S_EXP_WRITE,
    S_DIV_SETUP, S_DIV,
    S_NRM_SETUP, S_NRM_RD, S_NRM_CALC, S_NRM_MUL, S_NRM_WRITE,
    S_FINISH
  } state_t;

  state_t state;

`ifdef HB_URAM
  (* ram_style = "ultra" *)
`else
  (* ram_style = "block" *)
`endif
  logic signed [SCORE_W-1:0] score_mem [0:CTX-1];

`ifdef HB_URAM
  (* ram_style = "ultra" *)
`else
  (* ram_style = "block" *)
`endif
  logic [WORD_W-1:0] prob_mem [0:CTX-1];

  logic [ADDR_W-1:0] addr;
  logic [GROUP_W-1:0] p_grp_q;
  logic signed [SCORE_W-1:0] score_rd;
  logic signed [SCORE_W-1:0] max_q;
  logic signed [SCORE_W-1:0] max_cmp_q;
  logic [31:0] sum_q;

  logic signed [SCORE_W-1:0] diff_raw_q;
  logic [12:0] diff_q;
  logic [8:0] idx_q;
  logic [3:0] frac_q;
  logic [ADDR_W-1:0] exp_addr_q;
  logic [15:0] lut_a_q, lut_b_q;
  logic [P_W-1:0] exp_q_r;

  logic [ADDR_W-1:0] nrm_addr;
  logic [GROUP_W-1:0] nrm_grp_q;
  logic [ADDR_W-1:0] nrm_addr_q;
  logic [WORD_W-1:0] nrm_word_q;
  logic [P_W-1:0] nrm_data_q;
  logic [P_W-1:0] p_val_q;
  logic [63:0] prod_q;

  logic fsm_prob_re;
  logic [ADDR_W-1:0] fsm_prob_addr;
  logic prob_re;
  logic [ADDR_W-1:0] prob_raddr;
  logic [WORD_W-1:0] prob_word_rd;

  logic prob_we;
  logic [ADDR_W-1:0] prob_waddr;
  logic [WORD_W-1:0] prob_wdata;

  logic [40:0] dend, rem, quot, recip;
  logic [5:0] div_cnt;
  logic [40:0] rem_shift, rem_next;
  logic ge;

  // External score write port.
  always_ff @(posedge clk) begin
    if (score_we) begin
      score_mem[score_addr] <= score_din;
    end
  end

  // FSM score read: state-decoded so BRAM output is registered immediately.
  always_ff @(posedge clk) begin
    if (state == S_MAX_RD || state == S_EXP_RD) begin
      score_rd <= score_mem[addr];
    end
  end

  // Single probability read port.
  assign fsm_prob_re   = (state == S_EXP_RD) || (state == S_NRM_RD);
  assign fsm_prob_addr = (state == S_EXP_RD) ? addr : nrm_addr;
  assign prob_re       = fsm_prob_re | p_re;
  assign prob_raddr    = fsm_prob_re ? fsm_prob_addr : p_raddr[ADDR_W-1:0];

  always_ff @(posedge clk) begin
    if (prob_re) begin
      prob_word_rd <= prob_mem[prob_raddr];
    end
  end

  logic [GROUP_W-1:0] p_grp;
  assign p_grp = (GROUPS > 1) ? p_raddr[ADDR_W +: GROUP_W] : '0;
  assign p_rdata = prob_word_rd[p_grp*P_W +: P_W];

  // Full-word write port; merging the active group happens before the write.
  // Slots beyond valid_len are written as zero probability.
  logic [P_W-1:0] exp_val;
  logic [WORD_W-1:0] exp_word;
  logic [WORD_W-1:0] nrm_word;
  assign exp_val = (exp_addr_q < valid_len) ? exp_q_r : '0;
  always_comb begin
    exp_word = prob_word_rd;
    exp_word[p_grp_q*P_W +: P_W] = exp_val;
  end
  always_comb begin
    nrm_word = nrm_word_q;
    nrm_word[nrm_grp_q*P_W +: P_W] = p_val_q;
  end

  always_ff @(posedge clk) begin
    if (prob_we) begin
      prob_mem[prob_waddr] <= prob_wdata;
    end
  end

  always_comb begin
    rem_shift = {rem[39:0], dend[40]};
    ge = (rem_shift >= {9'b0, sum_q});
    rem_next = ge ? (rem_shift - {9'b0, sum_q}) : rem_shift;
  end

  // Clamp max-score and decode the LUT index; all inputs are registered.
  logic signed [SCORE_W-1:0] diff_tmp;
  logic [12:0] diff_tmp13;
  always_comb begin
    diff_tmp = diff_raw_q;
    if (diff_tmp < 0) begin
      diff_tmp13 = 13'd0;
    end else if (diff_tmp > 48'sd4096) begin
      diff_tmp13 = 13'd4096;
    end else begin
      diff_tmp13 = diff_tmp[12:0];
    end
  end

  // Clamp the tail index so the LUT read never goes out of range.
  logic [8:0] idx_next;
  assign idx_next = (idx_q == 9'd256) ? idx_q : (idx_q + 9'd1);

  // LUT interpolation from registered endpoints and fraction.
  logic signed [31:0] delta32;
  logic signed [32:0] interp;
  always_comb begin
    delta32 = $signed({1'b0, lut_b_q}) - $signed({1'b0, lut_a_q});
    interp = $signed({1'b0, lut_a_q}) + ((delta32 * $signed({28'b0, frac_q})) >>> 4);
  end

  // Normalization multiply from the registered probability lane.
  always_comb begin
    prod_q = nrm_data_q * recip;
  end

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      state <= S_IDLE;
      busy <= 1'b0;
      done <= 1'b0;
      addr <= '0;
      p_grp_q <= '0;
      max_q <= SCORE_MIN;
      max_cmp_q <= SCORE_MIN;
      sum_q <= '0;
      diff_raw_q <= '0;
      diff_q <= '0;
      idx_q <= '0;
      frac_q <= '0;
      exp_addr_q <= '0;
      lut_a_q <= '0;
      lut_b_q <= '0;
      exp_q_r <= '0;
      nrm_addr <= '0;
      nrm_grp_q <= '0;
      nrm_addr_q <= '0;
      nrm_word_q <= '0;
      nrm_data_q <= '0;
      p_val_q <= '0;
      prob_we <= 1'b0;
      prob_waddr <= '0;
      prob_wdata <= '0;
      dend <= '0;
      rem <= '0;
      quot <= '0;
      recip <= '0;
      div_cnt <= '0;
    end else begin
      done <= 1'b0;
      prob_we <= 1'b0;

      unique case (state)
        S_IDLE: begin
          busy <= 1'b0;
          if (start) begin
            busy <= 1'b1;
            p_grp_q <= (GROUPS > 1) ? p_base[ADDR_W +: GROUP_W] : '0;
            addr <= '0;
            max_q <= SCORE_MIN;
            max_cmp_q <= SCORE_MIN;
            state <= S_MAX_RD;
          end
        end

        S_MAX_RD: begin
          state <= S_MAX_WAIT;
        end

        S_MAX_WAIT: begin
          // Register the BRAM output before the 48-bit compare.
          max_cmp_q <= score_rd;
          state <= S_MAX_CMP;
        end

        S_MAX_CMP: begin
          if ((addr < valid_len) && (max_cmp_q > max_q)) begin
            max_q <= max_cmp_q;
          end
          if (addr == ADDR_W'(CTX - 1)) begin
            addr <= '0;
            sum_q <= '0;
            state <= S_EXP_RD;
          end else begin
            addr <= addr + 1'b1;
            state <= S_MAX_RD;
          end
        end

        S_EXP_RD: begin
          state <= S_EXP_SUB;
        end

        S_EXP_SUB: begin
          diff_raw_q <= max_q - score_rd;
          state <= S_EXP_IDX;
        end

        S_EXP_IDX: begin
          diff_q <= diff_tmp13;
          idx_q <= diff_tmp13[12:4];
          frac_q <= diff_tmp13[3:0];
          exp_addr_q <= addr;
          state <= S_EXP_LUT;
        end

        S_EXP_LUT: begin
          lut_a_q <= HB_EXP_LUT[idx_q];
          lut_b_q <= HB_EXP_LUT[idx_next];
          state <= S_EXP_INTERP;
        end

        S_EXP_INTERP: begin
          exp_q_r <= interp[15:0];
          state <= S_EXP_WRITE;
        end

        S_EXP_WRITE: begin
          prob_we <= 1'b1;
          prob_waddr <= exp_addr_q;
          prob_wdata <= exp_word;
          sum_q <= sum_q + {16'b0, exp_val};
          if (exp_addr_q == ADDR_W'(CTX - 1)) begin
            state <= S_DIV_SETUP;
          end else begin
            addr <= exp_addr_q + 1'b1;
            state <= S_EXP_RD;
          end
        end

        S_DIV_SETUP: begin
          dend <= 41'h100_0000_0000;
          rem <= '0;
          quot <= '0;
          div_cnt <= '0;
          state <= S_DIV;
        end

        S_DIV: begin
          dend <= {dend[39:0], 1'b0};
          rem <= rem_next;
          quot <= {quot[39:0], ge};
          if (div_cnt == 6'd40) begin
            recip <= {quot[39:0], ge};
            nrm_addr <= '0;
            state <= S_NRM_SETUP;
          end else begin
            div_cnt <= div_cnt + 1'b1;
          end
        end

        S_NRM_SETUP: begin
          nrm_grp_q <= p_grp_q;
          state <= S_NRM_RD;
        end

        S_NRM_RD: begin
          state <= S_NRM_CALC;
        end

        S_NRM_CALC: begin
          nrm_word_q <= prob_word_rd;
          nrm_data_q <= prob_word_rd[nrm_grp_q*P_W +: P_W];
          nrm_addr_q <= nrm_addr;
          state <= S_NRM_MUL;
        end

        S_NRM_MUL: begin
          p_val_q <= (prod_q[63:24] > 64'd65535) ? 16'hFFFF : prod_q[39:24];
          state <= S_NRM_WRITE;
        end

        S_NRM_WRITE: begin
          prob_we <= 1'b1;
          prob_waddr <= nrm_addr_q;
          prob_wdata <= nrm_word;
          if (nrm_addr_q == ADDR_W'(CTX - 1)) begin
            state <= S_FINISH;
          end else begin
            nrm_addr <= nrm_addr_q + 1'b1;
            state <= S_NRM_RD;
          end
        end

        S_FINISH: begin
          done <= 1'b1;
          busy <= 1'b0;
          state <= S_IDLE;
        end

        default: state <= S_IDLE;
      endcase
    end
  end

endmodule
