// hb_layer0_top.sv
//
// ONE integrated, synthesizable top for a single Hummingbird decoder layer
// (one position per run).  It instantiates the real existing blocks and owns
// all activation buffers, KV staging and stage sequencing; the PS only
// supplies weights, per-(output,group) weight scales, norm weights, RoPE/LUT
// tables, control shifts and the initial x.  No host math happens between
// stages.
//
// Stage order (mirrors host/m3_spu_full.py):
//   RMSNorm(attn) -> q/k/v GEMV -> per-head q/k RMSNorm+RoPE -> attention
//   -> o_proj GEMV -> scale+resid -> RMSNorm(ffn) -> gate/up GEMV -> scale
//   -> SwiGLU -> down GEMV -> scale+resid.
//
// Reduced geometry (defaults): H=128 QH=4 KVH=2 D=128 I=256 CTX=2 GROUP=128.
// The full 4096/12288 layer is the same module with larger parameters.
//
// Fixed-point boundary:
//   * Q16.16 for every SPU vector.
//   * Activations are quantised to INT24 with a power-of-two scale sx=2^-e,
//     e = 39 - bitlen(max|x|)  =>  xq24 = x << (23-bitlen).
//   * The PS supplies scq = round(weight_scale * 2^W).  The top composes the
//     hb_scale_resid shift as E = W + e, algebraically weight_scale*sx*2^E.
//   * K/V are INT8 with a per-KV-head power-of-two scale derived from the
//     running max over cached positions; appending never changes old rows.
//
// Weight beat order is exactly hb_gemv's: group -> output block -> k, lane 0
// in the low 8 bits (host/m3_gemv_oproj.write_gemv_streams).
`timescale 1ns / 1ps

module hb_layer0_top #(
  parameter int H     = 128,
  parameter int QH    = 4,
  parameter int KVH   = 2,
  parameter int D     = 128,
  parameter int I     = 256,
  parameter int CTX   = 2,
  parameter int GROUP = 128,

  // derived geometry (declared as parameters so ports can use them)
  parameter int LANES  = 128,
  parameter int QD     = QH * D,
  parameter int KVD    = KVH * D,
  parameter int GQA    = QH / KVH,
  parameter int NG_QKV = H / GROUP,
  parameter int NG_O   = QD / GROUP,
  parameter int NG_GU  = H / GROUP,
  parameter int NG_DWN = I / GROUP,
  parameter int GMAX   = (NG_O > NG_DWN)
                         ? ((NG_O > NG_QKV) ? NG_O : NG_QKV)
                         : ((NG_DWN > NG_QKV) ? NG_DWN : NG_QKV),
  parameter int NMAX   = (QD > KVD)
                         ? ((QD > I) ? ((QD > H) ? QD : H) : ((I > H) ? I : H))
                         : ((KVD > I) ? ((KVD > H) ? KVD : H) : ((I > H) ? I : H)),
  parameter int MAXK   = NMAX,
  parameter int AW_H   = (H > 1) ? $clog2(H) : 1,
  parameter int AW_D   = (D > 1) ? $clog2(D) : 1,
  parameter int AW_S   = ((NMAX*GMAX) > 1) ? $clog2(NMAX*GMAX) : 1,
  parameter int AW_N   = (NMAX > 1) ? $clog2(NMAX) : 1,
  parameter int GW     = (GMAX > 1) ? $clog2(GMAX) : 1,
  parameter int DW     = AW_S,
  parameter int DBG_W  = (NMAX > 1) ? $clog2(NMAX) : 1,
  parameter int CTXW   = (CTX > 1) ? $clog2(CTX) : 1,
  parameter int VLW    = $clog2(CTX + 1),
  parameter int KVHW   = (KVH > 1) ? $clog2(KVH) : 1
)(
  input  logic clk,
  input  logic rst_n,
  input  logic start,
  input  logic [7:0] pos,
  output logic busy,
  output logic done,

  // initial x (Q16.16), written while idle before a run
  input  logic                    x_init_we,
  input  logic [AW_H-1:0]         x_init_addr,
  input  logic signed [31:0]      x_init_data,

  // RMSNorm weights / LUTs (Q16.16)
  input  logic                    an_w_we,
  input  logic [AW_H-1:0]         an_w_addr,
  input  logic signed [31:0]      an_w_data,
  input  logic                    fn_w_we,
  input  logic [AW_H-1:0]         fn_w_addr,
  input  logic signed [31:0]      fn_w_data,
  input  logic                    qn_w_we,
  input  logic [AW_D-1:0]         qn_w_addr,
  input  logic signed [31:0]      qn_w_data,
  input  logic                    kn_w_we,
  input  logic [AW_D-1:0]         kn_w_addr,
  input  logic signed [31:0]      kn_w_data,
  input  logic                    rsqrt_we,
  input  logic [10:0]             rsqrt_addr,
  input  logic signed [31:0]      rsqrt_data,
  input  logic                    silu_we,
  input  logic [12:0]             silu_addr,
  input  logic signed [31:0]      silu_data,
  input  logic                    cos_we,
  input  logic [5:0]              cos_addr,
  input  logic signed [31:0]      cos_data,
  input  logic                    sin_we,
  input  logic [5:0]              sin_addr,
  input  logic signed [31:0]      sin_data,

  // GEMV weight stream (PS supplies 128 INT8 lanes per beat)
  output logic [2:0]              wgt_sel,
  output logic [31:0]             wgt_idx,
  output logic                    wgt_req,
  input  logic                    wgt_valid,
  input  logic [LANES*8-1:0]      wgt_data,

  // per-(output,group) weight-scale stream (scq = round(weight_scale*2^W))
  output logic [2:0]              sc_sel,
  output logic [AW_S-1:0]         sc_addr,
  input  logic signed [31:0]      sc_data,
  input  logic [7*8-1:0]          wshift,

  // debug read port for the testbench
  input  logic [3:0]              dbg_sel,
  input  logic [DBG_W-1:0]        dbg_addr,
  output logic signed [47:0]      dbg_data,
  output logic                    dbg_dots_valid,
  output logic [2:0]              dbg_dots_sel
);

  localparam int KPER = 128;

  localparam logic [2:0] SEL_Q = 3'd0, SEL_K = 3'd1, SEL_V = 3'd2,
                         SEL_O = 3'd3, SEL_GATE = 3'd4, SEL_UP = 3'd5,
                         SEL_DOWN = 3'd6;

  localparam logic [2:0] DST_QRAW = 3'd0, DST_KRAW = 3'd1, DST_VRAW = 3'd2,
                         DST_X1 = 3'd3, DST_GATE = 3'd4, DST_UP = 3'd5,
                         DST_Y = 3'd6;

  localparam logic [2:0] NX_K = 3'd0, NX_V = 3'd1, NX_NRQ = 3'd2,
                         NX_NRK = 3'd3, NX_NFFN = 3'd4, NX_U = 3'd5,
                         NX_SW = 3'd6, NX_FIN = 3'd7;

  localparam logic [1:0] SRC_H = 2'd0, SRC_CTX = 2'd1, SRC_HFFN = 2'd2,
                         SRC_SW = 2'd3;
  localparam logic [1:0] QN_Q = 2'd0, QN_O = 2'd1, QN_G = 2'd2, QN_D = 2'd3;
  localparam logic [1:0] RES_NONE = 2'd0, RES_X = 2'd1, RES_X1 = 2'd2;

  // state enum (S_PJ_ZERODOT clears the shared dot memory before each GEMV)

  // -------------------------------------------------------------------------
  // stage buffers (allocated to NMAX so debug indexing is always in range)
  // -------------------------------------------------------------------------
  logic signed [31:0] x_buf    [0:NMAX-1];
  logic signed [31:0] h_buf    [0:NMAX-1];
  logic signed [31:0] qraw_buf [0:NMAX-1];
  logic signed [31:0] kraw_buf [0:NMAX-1];
  logic signed [31:0] vraw_buf [0:NMAX-1];
  logic signed [31:0] q_buf    [0:NMAX-1];
  logic signed [31:0] k_buf    [0:NMAX-1];
  logic signed [31:0] ctx_buf  [0:NMAX-1];
  logic signed [31:0] x1_buf   [0:NMAX-1];
  logic signed [31:0] hffn_buf [0:NMAX-1];
  logic signed [31:0] gate_buf [0:NMAX-1];
  logic signed [31:0] up_buf   [0:NMAX-1];
  logic signed [31:0] swig_buf [0:NMAX-1];
  logic signed [31:0] y_buf    [0:NMAX-1];
  logic signed [47:0] attn_int [0:NMAX-1];

  logic signed [23:0] act_ram  [0:NMAX-1];

  logic signed [31:0] qnorm_mem [0:D-1];
  logic signed [31:0] knorm_mem [0:D-1];

  logic signed [31:0] kv_raw_k [0:KVH-1][0:CTX-1][0:D-1];
  logic signed [31:0] kv_raw_v [0:KVH-1][0:CTX-1][0:D-1];
  logic [D*8-1:0]     kstage   [0:KVH-1][0:CTX-1];
  logic [D*8-1:0]     vstage   [0:KVH-1][0:CTX-1];
  logic signed [5:0]  sv_shift [0:KVH-1];
  logic [4:0]         ssh_v    [0:KVH-1];

  logic [QH*D*24-1:0] q_bus;
  logic [KVH*5-1:0]   attn_score_shift;

  // -------------------------------------------------------------------------
  // control
  // -------------------------------------------------------------------------
  typedef enum logic [5:0] {
    S_IDLE,
    S_NA_WR, S_NA_START, S_NA_WAIT, S_NA_RD, S_NA_RDW, S_NA_RDC,
    S_QA_MAX, S_QA_QNT,
    S_PJ_SETUP, S_PJ_ZERODOT, S_PJ_GSTART, S_PJ_GWAIT, S_PJ_SCL, S_PJ_RES,
    S_PJ_SRSTART, S_PJ_SRWAIT, S_PJ_SRRD, S_PJ_SRRDW, S_PJ_SRRDC, S_PJ_FIN,
    S_Q_BEGIN, S_K_BEGIN, S_V_BEGIN, S_O_BEGIN, S_G_BEGIN, S_U_BEGIN, S_D_BEGIN,
    S_NRQ_BEGIN, S_NRK_BEGIN,
    S_NR_WRX, S_NR_WRW, S_NR_START, S_NR_WAIT, S_NR_RD, S_NR_RDW, S_NR_RDC,
    S_KVQK_BEGIN, S_KVQV_BEGIN, S_KVQ_MAX, S_KVQ_QNT,
    S_AT_BEGIN, S_AT_START, S_AT_RUN,
    S_NF_WR, S_NF_START, S_NF_WAIT, S_NF_RD, S_NF_RDW, S_NF_RDC,
    S_SW_BEGIN, S_SW_STREAM, S_SW_WAIT,
    S_FIN_COPY, S_FIN_DONE
  } state_t;

  state_t state;
  logic [7:0] cur_pos, valid_len;
  logic [7:0] e_h, e_ctx, e_ffn, e_sw;
  logic [7:0] sr_shift_reg;

  logic [15:0] job_n_out, job_nblocks;
  logic [7:0]  job_ng;
  logic [2:0]  job_sel, job_dst, job_next;
  logic [1:0]  job_resid;
  logic [7:0]  job_E;

  int na_i, nf_i, rd_i, sc_o, res_i, nr_i, nr_head, sw_i, sw_out_cnt;
  int kvq_i, kvq_head, fin_i;
  int zc_o, zc_g;
  int na_raddr, nf_raddr, nr_raddr;
  logic [7:0] sc_g_r;

  logic [1:0]  qa_src, qa_next;
  int          qa_i, qa_len;
  logic [31:0] qa_max, qa_abs, qa_mx;
  logic [5:0]  qa_kk;
  logic signed [5:0] qa_shift;
  logic [7:0]  qa_e;
  logic signed [31:0] qa_data;
  // dedicated K/V running-max path (must not reuse the activation mux)
  logic [31:0] kvq_raw, kvq_abs, kvq_mx;
  logic [5:0]  kvq_bl;
  logic [7:0]  kvq_rv;

  // GEMV
  logic gemv_start, gemv_done_seen;
  logic gemv_rst_n;
  logic [31:0] gemv_beat_idx;
  logic [23:0] gemv_s;
  logic [$clog2(MAXK)-1:0] gemv_x_idx;
  logic gemv_w_req, gemv_w_valid, gemv_y_valid, gemv_busy, gemv_done;
  logic [LANES*8-1:0]  gemv_w;
  logic [LANES*48-1:0] gemv_y;

  // dot writer
  logic [LANES*48-1:0] y_snap;
  logic [15:0] snap_ob;
  logic [7:0]  snap_g;
  logic        pend, wcopy;
  logic [6:0]  wlane;
  logic        dot_we;
  logic [AW_S-1:0] dot_addr;
  logic signed [47:0] dot_data;
  int ob_cnt, g_cnt;

  // norm_rope
  logic nr_is_q, kv_is_v;
  logic nr_x_we, nr_w_we, nr_start;
  logic [AW_D-1:0] nr_x_addr, nr_w_addr, nr_y_addr;
  logic signed [31:0] nr_x_data, nr_w_data, nr_y_data;
  logic nr_busy, nr_done;

  // RMSNorms
  logic na_x_we, na_start;
  logic [AW_H-1:0] na_x_addr, na_y_addr;
  logic signed [31:0] na_x_data, na_y_data;
  logic na_busy, na_done;
  logic nf_x_we, nf_start;
  logic [AW_H-1:0] nf_x_addr, nf_y_addr;
  logic signed [31:0] nf_x_data, nf_y_data;
  logic nf_busy, nf_done;

  // scale/resid
  logic sr_start, sr_dot_we, sr_scl_we, sr_r_we, sr_busy, sr_done;
  logic [AW_S-1:0] sr_dot_addr, sr_scl_addr;
  logic signed [47:0] sr_dot_data;
  logic signed [31:0] sr_scl_data, sr_r_data;
  logic [AW_N-1:0] sr_r_addr, sr_y_addr;
  logic signed [31:0] sr_y_data;
  logic signed [31:0] resid_data;

  // swiglu
  logic swg_in_valid, swg_in_last;
  logic signed [31:0] swg_in_gate, swg_in_up, swg_out_data;
  logic swg_out_valid, swg_out_last;

  // attention
  logic attn_start;
  logic attn_kv_we, attn_k_done, attn_v_done, attn_head_ack;
  logic [CTXW-1:0] attn_kv_addr;
  logic [D*8-1:0] attn_kv_wdata;
  logic attn_k_req, attn_v_req, attn_head_valid, attn_done;
  logic [KVHW-1:0] attn_head_idx;
  logic [GQA*D*48-1:0] attn_head_out;
  logic attn_busy_unused;

  // -------------------------------------------------------------------------
  // helpers
  // -------------------------------------------------------------------------
  function automatic [5:0] blen(input logic [31:0] v);
    logic [5:0] r;
    r = 6'd0;
    for (int i = 31; i >= 0; i--) begin
      if (v[i] && (r == 6'd0)) r = 6'(i + 1);
    end
    return r;
  endfunction

  function automatic logic signed [23:0] q24_shift(
      input logic signed [31:0] v, input int sh);
    logic signed [63:0] t;
    t = (sh >= 0) ? ($signed(v) <<< sh) : ($signed(v) >>> (-sh));
    return t[23:0];
  endfunction

  function automatic logic signed [7:0] q8_shift(
      input logic signed [31:0] v, input int sh);
    logic signed [63:0] t;
    t = (sh >= 0) ? ($signed(v) >>> sh) : ($signed(v) <<< (-sh));
    if (t < -64'sd128) t = -64'sd128;
    if (t >  64'sd127) t =  64'sd127;
    return t[7:0];
  endfunction

  function automatic logic signed [47:0] sh48(
      input logic signed [47:0] v, input int sh);
    if (sh >= 0) return v <<< sh;
    else         return v >>> (-sh);
  endfunction

  assign busy = (state != S_IDLE);
  assign gemv_s = act_ram[gemv_x_idx];
  assign gemv_w_valid = wgt_valid;
  assign gemv_w = wgt_data;
  assign wgt_sel = job_sel;
  assign wgt_idx = gemv_beat_idx;
  assign wgt_req = gemv_w_req;

  assign gemv_start = (state == S_PJ_GSTART);
  assign sr_start   = (state == S_PJ_SRSTART);

  // hb_gemv clears its VPU accumulator between output blocks but not after the
  // final block, so reusing one instance across the seven projections would
  // accumulate the previous tensor's last block.  Hold the core in reset while
  // the dot bank is cleared, which zeroes yacc before every projection.
  assign gemv_rst_n = rst_n && (state != S_PJ_ZERODOT);

  assign sc_sel = job_sel;
  assign sc_addr = AW_S'(sc_o * GMAX + int'(sc_g_r));
  assign sr_scl_we = (state == S_PJ_SCL);
  assign sr_scl_addr = sc_addr;
  assign sr_scl_data = sc_data;

  assign sr_r_we = (state == S_PJ_RES);
  assign sr_r_addr = AW_N'(res_i);
  assign sr_r_data = resid_data;
  assign sr_dot_we = dot_we;
  assign sr_dot_addr = dot_addr;
  assign sr_dot_data = dot_data;

  // The dot port is combinational: either the background copy of one GEMV
  // output block, or the all-zero clear that precedes every projection.  The
  // clear matters because hb_scale_resid always multiplies all GMAX groups,
  // and an unwritten (X) dot times a zero scale would make the whole output X.
  assign dot_we = wcopy | (state == S_PJ_ZERODOT);
  assign dot_addr = wcopy
      ? AW_S'((int'(snap_ob) * KPER + int'(wlane)) * GMAX + int'(snap_g))
      : AW_S'(zc_o * GMAX + zc_g);
  assign dot_data = wcopy ? y_snap[wlane * 48 +: 48] : 48'sd0;

  always_comb begin
    if (job_resid == RES_X)       resid_data = x_buf[res_i];
    else if (job_resid == RES_X1) resid_data = x1_buf[res_i];
    else                          resid_data = 32'sd0;
  end

  assign na_x_we = (state == S_NA_WR);
  assign na_x_addr = AW_H'(na_i);
  assign na_x_data = x_buf[na_i];
  assign na_start  = (state == S_NA_START);
  assign na_y_addr = AW_H'(na_raddr);

  assign nf_x_we = (state == S_NF_WR);
  assign nf_x_addr = AW_H'(nf_i);
  assign nf_x_data = x1_buf[nf_i];
  assign nf_start  = (state == S_NF_START);
  assign nf_y_addr = AW_H'(nf_raddr);

  always_comb begin
    if (nr_is_q) nr_x_data = qraw_buf[nr_head * D + nr_i];
    else         nr_x_data = kraw_buf[nr_head * D + nr_i];
  end
  assign nr_x_we = (state == S_NR_WRX);
  assign nr_x_addr = AW_D'(nr_i);
  assign nr_w_we = (state == S_NR_WRW);
  assign nr_w_addr = AW_D'(nr_i);
  assign nr_w_data = nr_is_q ? qnorm_mem[nr_i] : knorm_mem[nr_i];
  assign nr_start = (state == S_NR_START);
  assign nr_y_addr = AW_D'(nr_raddr);

  assign swg_in_valid = (state == S_SW_STREAM);
  assign swg_in_gate = gate_buf[sw_i];
  assign swg_in_up = up_buf[sw_i];
  assign swg_in_last = (state == S_SW_STREAM) && (sw_i == I - 1);

  assign attn_start = (state == S_AT_START);

  always_comb begin
    for (int h = 0; h < KVH; h++) attn_score_shift[h*5 +: 5] = ssh_v[h];
  end

  always_comb begin
    case (qa_src)
      SRC_H:    qa_data = h_buf[qa_i];
      SRC_CTX:  qa_data = ctx_buf[qa_i];
      SRC_HFFN: qa_data = hffn_buf[qa_i];
      default:  qa_data = swig_buf[qa_i];
    endcase
    qa_abs = qa_data[31] ? (~qa_data + 32'd1) : qa_data;
    qa_mx  = (qa_abs > qa_max) ? qa_abs : qa_max;
  end

  always_comb begin
    kvq_raw = kv_is_v ? kv_raw_v[kvq_head][kvq_i / D][kvq_i % D]
                      : kv_raw_k[kvq_head][kvq_i / D][kvq_i % D];
    kvq_abs = kvq_raw[31] ? (~kvq_raw + 32'd1) : kvq_raw;
    kvq_mx  = (kvq_abs > qa_max) ? kvq_abs : qa_max;
    kvq_bl  = (blen(kvq_mx) == 0) ? 6'd1 : blen(kvq_mx);
    kvq_rv  = 8'(23 - int'(kvq_bl));
  end

  // -------------------------------------------------------------------------
  // real blocks
  // -------------------------------------------------------------------------
  hb_rmsnorm #(.N(H), .AW(AW_H), .LOG2N($clog2(H))) u_norm_attn (
    .clk(clk), .rst_n(rst_n), .start(na_start),
    .x_we(na_x_we), .x_addr(na_x_addr), .x_data(na_x_data),
    .w_we(an_w_we), .w_addr(an_w_addr), .w_data(an_w_data),
    .lut_we(rsqrt_we), .lut_addr(rsqrt_addr), .lut_data(rsqrt_data),
    .busy(na_busy), .done(na_done),
    .y_addr(na_y_addr), .y_data(na_y_data)
  );

  hb_rmsnorm #(.N(H), .AW(AW_H), .LOG2N($clog2(H))) u_norm_ffn (
    .clk(clk), .rst_n(rst_n), .start(nf_start),
    .x_we(nf_x_we), .x_addr(nf_x_addr), .x_data(nf_x_data),
    .w_we(fn_w_we), .w_addr(fn_w_addr), .w_data(fn_w_data),
    .lut_we(rsqrt_we), .lut_addr(rsqrt_addr), .lut_data(rsqrt_data),
    .busy(nf_busy), .done(nf_done),
    .y_addr(nf_y_addr), .y_data(nf_y_data)
  );

  hb_gemv #(.LANES(LANES), .MAX_K(MAXK), .OUT_W(48)) u_gemv (
    .clk(clk), .rst_n(gemv_rst_n), .start(gemv_start),
    .n_out(job_n_out), .n_groups(job_ng),
    .x_idx(gemv_x_idx), .s(gemv_s),
    .w_req(gemv_w_req), .w_valid(gemv_w_valid), .w(gemv_w),
    .beat_idx(gemv_beat_idx),
    .y_valid(gemv_y_valid), .y(gemv_y),
    .busy(gemv_busy), .done(gemv_done)
  );

  hb_norm_rope #(.D(D), .AW(AW_D), .HALF(D/2)) u_norm_rope (
    .clk(clk), .rst_n(rst_n), .start(nr_start),
    .x_we(nr_x_we), .x_addr(nr_x_addr), .x_data(nr_x_data),
    .w_we(nr_w_we), .w_addr(nr_w_addr), .w_data(nr_w_data),
    .cos_we(cos_we), .cos_addr(cos_addr), .cos_data(cos_data),
    .sin_we(sin_we), .sin_addr(sin_addr), .sin_data(sin_data),
    .lut_we(rsqrt_we), .lut_addr(rsqrt_addr), .lut_data(rsqrt_data),
    .busy(nr_busy), .done(nr_done),
    .y_addr(nr_y_addr), .y_data(nr_y_data)
  );

  hb_scale_resid #(.N(NMAX), .G(GMAX), .AW(AW_N), .GW(GW), .DW(DW)) u_sr (
    .clk(clk), .rst_n(rst_n), .start(sr_start), .scale_shift(sr_shift_reg),
    .dot_we(sr_dot_we), .dot_addr(sr_dot_addr), .dot_data(sr_dot_data),
    .scl_we(sr_scl_we), .scl_addr(sr_scl_addr), .scl_data(sr_scl_data),
    .r_we(sr_r_we), .r_addr(sr_r_addr), .r_data(sr_r_data),
    .busy(sr_busy), .done(sr_done),
    .y_addr(sr_y_addr), .y_data(sr_y_data)
  );

  hb_swiglu u_swiglu (
    .clk(clk), .rst_n(rst_n),
    .in_valid(swg_in_valid), .in_gate(swg_in_gate), .in_up(swg_in_up),
    .in_last(swg_in_last),
    .out_valid(swg_out_valid), .out_data(swg_out_data), .out_last(swg_out_last),
    .lut_we(silu_we), .lut_addr(silu_addr), .lut_data(silu_data)
  );

  hb_attention_layer #(
    .CTX(CTX), .DIM(D), .GROUPS(GQA), .KV_HEADS(KVH), .Q_HEADS(QH),
    .ACT_W(24), .OUT_W(48)
  ) u_attn (
    .clk(clk), .rst_n(rst_n), .start(attn_start),
    .score_shift(attn_score_shift), .valid_len(VLW'(valid_len)), .q(q_bus),
    .kv_we(attn_kv_we), .kv_addr(attn_kv_addr), .kv_wdata(attn_kv_wdata),
    .k_load_req(attn_k_req), .k_load_done(attn_k_done),
    .v_load_req(attn_v_req), .v_load_done(attn_v_done),
    .head_valid(attn_head_valid), .head_ack(attn_head_ack),
    .head_idx(attn_head_idx), .head_out(attn_head_out),
    .busy(attn_busy_unused), .done(attn_done)
  );

  // -------------------------------------------------------------------------
  // attention KV service (top owns the staging RAM)
  // -------------------------------------------------------------------------
  typedef enum logic [2:0] { KV_IDLE, KV_KW, KV_KD, KV_VW, KV_VD } kvsvc_t;
  kvsvc_t kvst;
  int kvrow;
  always_ff @(posedge clk) begin
    if (!rst_n) begin
      kvst <= KV_IDLE;
      kvrow <= 0;
      attn_kv_we <= 1'b0;
      attn_kv_addr <= '0;
      attn_kv_wdata <= '0;
      attn_k_done <= 1'b0;
      attn_v_done <= 1'b0;
    end else begin
      attn_kv_we <= 1'b0;
      attn_k_done <= 1'b0;
      attn_v_done <= 1'b0;
      case (kvst)
        KV_IDLE: begin
          if (attn_k_req) begin
            kvst <= KV_KW;
            kvrow <= 0;
            attn_kv_we <= 1'b1;
            attn_kv_addr <= '0;
            attn_kv_wdata <= kstage[attn_head_idx][0];
          end else if (attn_v_req) begin
            kvst <= KV_VW;
            kvrow <= 0;
            attn_kv_we <= 1'b1;
            attn_kv_addr <= '0;
            attn_kv_wdata <= vstage[attn_head_idx][0];
          end
        end
        KV_KW: begin
          if (kvrow == CTX - 1) begin
            attn_kv_we <= 1'b0;
            kvst <= KV_KD;
          end else begin
            kvrow <= kvrow + 1;
            attn_kv_we <= 1'b1;
            attn_kv_addr <= CTXW'(kvrow + 1);
            attn_kv_wdata <= kstage[attn_head_idx][kvrow + 1];
          end
        end
        KV_KD: begin
          attn_k_done <= 1'b1;
          kvst <= KV_IDLE;
        end
        KV_VW: begin
          if (kvrow == CTX - 1) begin
            attn_kv_we <= 1'b0;
            kvst <= KV_VD;
          end else begin
            kvrow <= kvrow + 1;
            attn_kv_we <= 1'b1;
            attn_kv_addr <= CTXW'(kvrow + 1);
            attn_kv_wdata <= vstage[attn_head_idx][kvrow + 1];
          end
        end
        KV_VD: begin
          attn_v_done <= 1'b1;
          kvst <= KV_IDLE;
        end
        default: kvst <= KV_IDLE;
      endcase
    end
  end

  // -------------------------------------------------------------------------
  // attention head capture (context is dequantised with the V shift)
  // -------------------------------------------------------------------------
  logic ack_pend;
  always_ff @(posedge clk) begin
    if (!rst_n) begin
      attn_head_ack <= 1'b0;
      ack_pend <= 1'b0;
    end else begin
      if (attn_head_valid && !ack_pend) begin
        for (int g = 0; g < GQA; g++) begin
          for (int i = 0; i < D; i++) begin
            attn_int[(int'(attn_head_idx) * GQA + g) * D + i]
                <= attn_head_out[(g * D + i) * 48 +: 48];
            ctx_buf[(int'(attn_head_idx) * GQA + g) * D + i]
                <= sh48(attn_head_out[(g * D + i) * 48 +: 48],
                        int'(sv_shift[attn_head_idx]));
          end
        end
        attn_head_ack <= 1'b1;
        ack_pend <= 1'b1;
      end else begin
        attn_head_ack <= 1'b0;
        if (ack_pend) ack_pend <= 1'b0;
      end
    end
  end

  // -------------------------------------------------------------------------
  // main sequencer (also owns the background dot writer)
  // -------------------------------------------------------------------------
  always_ff @(posedge clk) begin
    if (!rst_n) begin
      state <= S_IDLE;
      done <= 1'b0;
      cur_pos <= '0;
      valid_len <= '0;
      e_h <= '0; e_ctx <= '0; e_ffn <= '0; e_sw <= '0;
      sr_shift_reg <= '0;
      job_n_out <= '0; job_nblocks <= '0; job_ng <= '0;
      job_sel <= '0; job_dst <= '0; job_next <= '0; job_resid <= '0; job_E <= '0;
      na_i <= 0; nf_i <= 0; rd_i <= 0; sc_o <= 0; res_i <= 0;
      nr_i <= 0; nr_head <= 0; sw_i <= 0; sw_out_cnt <= 0;
      kvq_i <= 0; kvq_head <= 0; fin_i <= 0;
      na_raddr <= 0; nf_raddr <= 0; nr_raddr <= 0;
      qa_src <= SRC_H; qa_next <= QN_Q; qa_i <= 0; qa_len <= 0;
      qa_max <= '0; qa_kk <= '0; qa_shift <= '0; qa_e <= '0;
      gemv_done_seen <= 1'b0;
      ob_cnt <= 0; g_cnt <= 0;
      nr_is_q <= 1'b1; kv_is_v <= 1'b0;
      sc_g_r <= '0;
      dbg_dots_valid <= 1'b0;
      dbg_dots_sel <= '0;
      y_snap <= '0; snap_ob <= '0; snap_g <= '0;
      pend <= 1'b0; wcopy <= 1'b0; wlane <= '0;
      zc_o <= 0; zc_g <= 0;
      q_bus <= '0;
      for (int h = 0; h < KVH; h++) begin
        sv_shift[h] <= '0;
        ssh_v[h] <= '0;
      end
      for (int h = 0; h < KVH; h++)
        for (int t = 0; t < CTX; t++)
          for (int d = 0; d < D; d++) begin
            kv_raw_k[h][t][d] <= '0;
            kv_raw_v[h][t][d] <= '0;
          end
      for (int h = 0; h < KVH; h++)
        for (int t = 0; t < CTX; t++) begin
          kstage[h][t] <= '0;
          vstage[h][t] <= '0;
        end
      for (int i = 0; i < NMAX; i++) act_ram[i] <= '0;
    end else begin
      done <= 1'b0;
      dbg_dots_valid <= 1'b0;

      // PS write ports
      if (x_init_we) x_buf[x_init_addr] <= x_init_data;
      if (qn_w_we) qnorm_mem[qn_w_addr] <= qn_w_data;
      if (kn_w_we) knorm_mem[kn_w_addr] <= kn_w_data;

      // SwiGLU result collection
      if (swg_out_valid) begin
        swig_buf[sw_out_cnt] <= swg_out_data;
        sw_out_cnt <= sw_out_cnt + 1;
      end

      case (state)
        S_IDLE: begin
          if (start) begin
            cur_pos <= pos;
            valid_len <= pos + 8'd1;
            na_i <= 0;
            state <= S_NA_WR;
          end
        end

        // ------------------------- RMSNorm(attn) ----------------------------
        S_NA_WR: begin
          if (na_i == H - 1) begin
            na_i <= 0;
            state <= S_NA_START;
          end else na_i <= na_i + 1;
        end
        S_NA_START: state <= S_NA_WAIT;
        S_NA_WAIT: begin
          if (na_done) begin
            na_raddr <= 0;
            na_i <= 0;
            state <= S_NA_RD;
          end
        end
        S_NA_RD: begin
          na_raddr <= na_i;
          state <= S_NA_RDW;
        end
        S_NA_RDW: state <= S_NA_RDC;
        S_NA_RDC: begin
          h_buf[na_i] <= na_y_data;
          if (na_i == H - 1) begin
            na_i <= 0;
            qa_src <= SRC_H; qa_len <= H; qa_next <= QN_Q;
            qa_max <= '0; qa_i <= 0;
            state <= S_QA_MAX;
          end else begin
            na_i <= na_i + 1;
            state <= S_NA_RD;
          end
        end

        // --------------------- generic INT24 quantiser ----------------------
        S_QA_MAX: begin
          if (qa_i == qa_len - 1) begin
            qa_kk <= (blen(qa_mx) == 0) ? 6'd1 : blen(qa_mx);
            qa_shift <= 6'(23 - ((blen(qa_mx) == 0) ? 1 : int'(blen(qa_mx))));
            qa_e <= 8'(39 - ((blen(qa_mx) == 0) ? 1 : int'(blen(qa_mx))));
            qa_i <= 0;
            state <= S_QA_QNT;
          end else begin
            qa_max <= qa_mx;
            qa_i <= qa_i + 1;
          end
        end
        S_QA_QNT: begin
          act_ram[qa_i] <= q24_shift(qa_data, int'(qa_shift));
          if (qa_i == qa_len - 1) begin
            case (qa_src)
              SRC_H:    e_h <= qa_e;
              SRC_CTX:  e_ctx <= qa_e;
              SRC_HFFN: e_ffn <= qa_e;
              default:  e_sw <= qa_e;
            endcase
            case (qa_next)
              QN_Q: state <= S_Q_BEGIN;
              QN_O: state <= S_O_BEGIN;
              QN_G: state <= S_G_BEGIN;
              default: state <= S_D_BEGIN;
            endcase
          end else begin
            qa_i <= qa_i + 1;
          end
        end

        // --------------------- job begin (constants) ------------------------
        S_Q_BEGIN: begin
          job_sel <= SEL_Q; job_n_out <= 16'(QD); job_ng <= 8'(NG_QKV);
          job_resid <= RES_NONE; job_dst <= DST_QRAW; job_next <= NX_K;
          state <= S_PJ_SETUP;
        end
        S_K_BEGIN: begin
          job_sel <= SEL_K; job_n_out <= 16'(KVD); job_ng <= 8'(NG_QKV);
          job_resid <= RES_NONE; job_dst <= DST_KRAW; job_next <= NX_V;
          state <= S_PJ_SETUP;
        end
        S_V_BEGIN: begin
          job_sel <= SEL_V; job_n_out <= 16'(KVD); job_ng <= 8'(NG_QKV);
          job_resid <= RES_NONE; job_dst <= DST_VRAW; job_next <= NX_NRQ;
          state <= S_PJ_SETUP;
        end
        S_O_BEGIN: begin
          job_sel <= SEL_O; job_n_out <= 16'(H); job_ng <= 8'(NG_O);
          job_resid <= RES_X; job_dst <= DST_X1; job_next <= NX_NFFN;
          state <= S_PJ_SETUP;
        end
        S_G_BEGIN: begin
          job_sel <= SEL_GATE; job_n_out <= 16'(I); job_ng <= 8'(NG_GU);
          job_resid <= RES_NONE; job_dst <= DST_GATE; job_next <= NX_U;
          state <= S_PJ_SETUP;
        end
        S_U_BEGIN: begin
          job_sel <= SEL_UP; job_n_out <= 16'(I); job_ng <= 8'(NG_GU);
          job_resid <= RES_NONE; job_dst <= DST_UP; job_next <= NX_SW;
          state <= S_PJ_SETUP;
        end
        S_D_BEGIN: begin
          job_sel <= SEL_DOWN; job_n_out <= 16'(H); job_ng <= 8'(NG_DWN);
          job_resid <= RES_X1; job_dst <= DST_Y; job_next <= NX_FIN;
          state <= S_PJ_SETUP;
        end

        // --------------------- projection job -------------------------------
        S_PJ_SETUP: begin
          case (job_sel)
            SEL_Q:    job_E <= wshift[0*8 +: 8] + e_h;
            SEL_K:    job_E <= wshift[1*8 +: 8] + e_h;
            SEL_V:    job_E <= wshift[2*8 +: 8] + e_h;
            SEL_O:    job_E <= wshift[3*8 +: 8] + e_ctx;
            SEL_GATE: job_E <= wshift[4*8 +: 8] + e_ffn;
            SEL_UP:   job_E <= wshift[5*8 +: 8] + e_ffn;
            default:  job_E <= wshift[6*8 +: 8] + e_sw;
          endcase
          job_nblocks <= job_n_out >> 7;
          ob_cnt <= 0;
          g_cnt <= 0;
          gemv_done_seen <= 1'b0;
          zc_o <= 0;
          zc_g <= 0;
          state <= S_PJ_ZERODOT;
        end
        S_PJ_ZERODOT: begin
          // clear the whole shared dot region for this job before the GEMV
          if (zc_g == GMAX - 1) begin
            if (zc_o == int'(job_n_out) - 1) begin
              zc_o <= 0;
              zc_g <= 0;
              state <= S_PJ_GSTART;
            end else begin
              zc_o <= zc_o + 1;
              zc_g <= 0;
            end
          end else begin
            zc_g <= zc_g + 1;
          end
        end
        S_PJ_GSTART: begin
          sr_shift_reg <= job_E;
          state <= S_PJ_GWAIT;
        end
        S_PJ_GWAIT: begin
          if (gemv_done) gemv_done_seen <= 1'b1;
          if (gemv_done_seen && !wcopy && !pend) begin
            dbg_dots_valid <= 1'b1;
            dbg_dots_sel <= job_sel;
            sc_o <= 0;
            sc_g_r <= '0;
            state <= S_PJ_SCL;
          end
        end
        S_PJ_SCL: begin
          if (sc_g_r == GMAX - 1) begin
            if (sc_o == int'(job_n_out) - 1) begin
              sc_o <= 0;
              sc_g_r <= '0;
              res_i <= 0;
              state <= S_PJ_RES;
            end else begin
              sc_o <= sc_o + 1;
              sc_g_r <= '0;
            end
          end else begin
            sc_g_r <= sc_g_r + 8'd1;
          end
        end
        S_PJ_RES: begin
          if (res_i == int'(job_n_out) - 1) begin
            res_i <= 0;
            state <= S_PJ_SRSTART;
          end else res_i <= res_i + 1;
        end
        S_PJ_SRSTART: state <= S_PJ_SRWAIT;
        S_PJ_SRWAIT: begin
          if (sr_done) begin
            rd_i <= 0;
            state <= S_PJ_SRRD;
          end
        end
        S_PJ_SRRD: begin
          sr_y_addr <= AW_N'(rd_i);
          state <= S_PJ_SRRDW;
        end
        S_PJ_SRRDW: state <= S_PJ_SRRDC;
        S_PJ_SRRDC: begin
          case (job_dst)
            DST_QRAW: qraw_buf[rd_i] <= sr_y_data;
            DST_KRAW: kraw_buf[rd_i] <= sr_y_data;
            DST_VRAW: begin
              vraw_buf[rd_i] <= sr_y_data;
              kv_raw_v[rd_i / D][cur_pos][rd_i % D] <= sr_y_data;
            end
            DST_X1:   x1_buf[rd_i] <= sr_y_data;
            DST_GATE: gate_buf[rd_i] <= sr_y_data;
            DST_UP:   up_buf[rd_i] <= sr_y_data;
            default:  y_buf[rd_i] <= sr_y_data;
          endcase
          if (rd_i == int'(job_n_out) - 1) begin
            state <= S_PJ_FIN;
          end else begin
            rd_i <= rd_i + 1;
            state <= S_PJ_SRRD;
          end
        end
        S_PJ_FIN: begin
          case (job_next)
            NX_K:    state <= S_K_BEGIN;
            NX_V:    state <= S_V_BEGIN;
            NX_NRQ:  state <= S_NRQ_BEGIN;
            NX_NFFN: state <= S_NF_WR;
            NX_U:    state <= S_U_BEGIN;
            NX_SW:   state <= S_SW_BEGIN;
            default: state <= S_FIN_COPY;
          endcase
        end

        // --------------------- q/k norm+rope --------------------------------
        S_NRQ_BEGIN: begin
          nr_is_q <= 1'b1;
          nr_head <= 0;
          nr_i <= 0;
          state <= S_NR_WRX;
        end
        S_NRK_BEGIN: begin
          nr_is_q <= 1'b0;
          nr_head <= 0;
          nr_i <= 0;
          state <= S_NR_WRX;
        end
        S_NR_WRX: begin
          if (nr_i == D - 1) begin
            nr_i <= 0;
            state <= S_NR_WRW;
          end else nr_i <= nr_i + 1;
        end
        S_NR_WRW: begin
          if (nr_i == D - 1) begin
            nr_i <= 0;
            state <= S_NR_START;
          end else nr_i <= nr_i + 1;
        end
        S_NR_START: state <= S_NR_WAIT;
        S_NR_WAIT: begin
          if (nr_done) begin
            nr_raddr <= 0;
            nr_i <= 0;
            state <= S_NR_RD;
          end
        end
        S_NR_RD: begin
          nr_raddr <= nr_i;
          state <= S_NR_RDW;
        end
        S_NR_RDW: state <= S_NR_RDC;
        S_NR_RDC: begin
          if (nr_is_q) begin
            q_buf[nr_head * D + nr_i] <= nr_y_data;
            q_bus[(nr_head * D + nr_i) * 24 +: 24] <=
                (nr_y_data > 32'sd1048575) ? 24'sh7FFFFF :
                (nr_y_data < -32'sd1048576) ? 24'sh800000 :
                24'(nr_y_data <<< 3);
          end else begin
            k_buf[nr_head * D + nr_i] <= nr_y_data;
            kv_raw_k[nr_head][cur_pos][nr_i] <= nr_y_data;
          end
          if (nr_i == D - 1) begin
            nr_i <= 0;
            if (nr_head == (nr_is_q ? QH : KVH) - 1) begin
              if (nr_is_q) state <= S_NRK_BEGIN;
              else          state <= S_KVQK_BEGIN;
            end else begin
              nr_head <= nr_head + 1;
              state <= S_NR_WRX;
            end
          end else begin
            nr_i <= nr_i + 1;
            state <= S_NR_RD;
          end
        end

        // --------------------- KV INT8 requantisation ------------------------
        S_KVQK_BEGIN: begin
          kv_is_v <= 1'b0;
          kvq_head <= 0;
          kvq_i <= 0;
          qa_max <= '0;
          state <= S_KVQ_MAX;
        end
        S_KVQV_BEGIN: begin
          kv_is_v <= 1'b1;
          kvq_head <= 0;
          kvq_i <= 0;
          qa_max <= '0;
          state <= S_KVQ_MAX;
        end
        S_KVQ_MAX: begin
          if (kvq_i == CTX * D - 1) begin
            qa_kk <= kvq_bl;
            // vq = x * 2^(7-bl): shift right by (bl-7), left by (7-bl)
            qa_shift <= 6'(int'(kvq_bl) - 7);
            if (!kv_is_v) begin
              if ((int'(kvq_rv) + 20) > 31)      ssh_v[kvq_head] <= 5'd31;
              else if ((int'(kvq_rv) + 20) < 0)  ssh_v[kvq_head] <= 5'd0;
              else ssh_v[kvq_head] <= 5'(int'(kvq_rv) + 20);
            end
            kvq_i <= 0;
            state <= S_KVQ_QNT;
          end else begin
            qa_max <= kvq_mx;
            kvq_i <= kvq_i + 1;
          end
        end
        S_KVQ_QNT: begin
          if (kv_is_v)
            vstage[kvq_head][kvq_i / D][(kvq_i % D) * 8 +: 8]
                <= q8_shift(kv_raw_v[kvq_head][kvq_i / D][kvq_i % D],
                            int'(qa_shift));
          else
            kstage[kvq_head][kvq_i / D][(kvq_i % D) * 8 +: 8]
                <= q8_shift(kv_raw_k[kvq_head][kvq_i / D][kvq_i % D],
                            int'(qa_shift));
          if (kvq_i == CTX * D - 1) begin
            if (kv_is_v) sv_shift[kvq_head] <= qa_shift;
            kvq_i <= 0;
            if (kvq_head == KVH - 1) begin
              if (kv_is_v) state <= S_AT_BEGIN;
              else         state <= S_KVQV_BEGIN;
            end else begin
              kvq_head <= kvq_head + 1;
              state <= S_KVQ_MAX;
              qa_max <= '0;
            end
          end else begin
            kvq_i <= kvq_i + 1;
          end
        end

        // --------------------- attention ------------------------------------
        S_AT_BEGIN: state <= S_AT_START;
        S_AT_START: state <= S_AT_RUN;
        S_AT_RUN: begin
          if (attn_done) begin
            qa_src <= SRC_CTX; qa_len <= QD; qa_next <= QN_O;
            qa_max <= '0; qa_i <= 0;
            state <= S_QA_MAX;
          end
        end

        // --------------------- RMSNorm(ffn) ---------------------------------
        S_NF_WR: begin
          if (nf_i == H - 1) begin
            nf_i <= 0;
            state <= S_NF_START;
          end else nf_i <= nf_i + 1;
        end
        S_NF_START: state <= S_NF_WAIT;
        S_NF_WAIT: begin
          if (nf_done) begin
            nf_raddr <= 0;
            nf_i <= 0;
            state <= S_NF_RD;
          end
        end
        S_NF_RD: begin
          nf_raddr <= nf_i;
          state <= S_NF_RDW;
        end
        S_NF_RDW: state <= S_NF_RDC;
        S_NF_RDC: begin
          hffn_buf[nf_i] <= nf_y_data;
          if (nf_i == H - 1) begin
            nf_i <= 0;
            qa_src <= SRC_HFFN; qa_len <= H; qa_next <= QN_G;
            qa_max <= '0; qa_i <= 0;
            state <= S_QA_MAX;
          end else begin
            nf_i <= nf_i + 1;
            state <= S_NF_RD;
          end
        end

        // --------------------- SwiGLU ---------------------------------------
        S_SW_BEGIN: begin
          sw_i <= 0;
          sw_out_cnt <= 0;
          state <= S_SW_STREAM;
        end
        S_SW_STREAM: begin
          if (sw_i == I - 1) begin
            sw_i <= 0;
            state <= S_SW_WAIT;
          end else sw_i <= sw_i + 1;
        end
        S_SW_WAIT: begin
          if (sw_out_cnt == I) begin
            qa_src <= SRC_SW; qa_len <= I; qa_next <= QN_D;
            qa_max <= '0; qa_i <= 0;
            state <= S_QA_MAX;
          end
        end

        // --------------------- finish ---------------------------------------
        S_FIN_COPY: begin
          x_buf[fin_i] <= y_buf[fin_i];
          if (fin_i == H - 1) begin
            fin_i <= 0;
            state <= S_FIN_DONE;
          end else fin_i <= fin_i + 1;
        end
        S_FIN_DONE: begin
          done <= 1'b1;
          state <= S_IDLE;
        end

        default: state <= S_IDLE;
      endcase

      // -------------------------------------------------------------------
      // background dot writer (same always block => single driver)
      // -------------------------------------------------------------------
      if (!wcopy) begin
        if (pend) begin
          wcopy <= 1'b1;
          wlane <= '0;
          pend <= 1'b0;
        end else if (gemv_y_valid) begin
          y_snap <= gemv_y;
          snap_ob <= ob_cnt[15:0];
          snap_g <= g_cnt[7:0];
          if (ob_cnt == int'(job_nblocks) - 1) begin
            ob_cnt <= 0;
            g_cnt <= g_cnt + 1;
          end else begin
            ob_cnt <= ob_cnt + 1;
          end
          wcopy <= 1'b1;
          wlane <= '0;
        end
      end else begin
        // dot_we is combinational (wcopy), so the lane-127 write is issued on
        // this edge; wcopy drops afterwards.
        if (wlane == LANES - 1) begin
          wcopy <= 1'b0;
          wlane <= '0;
        end else begin
          wlane <= wlane + 1'b1;
        end
      end
      // synopsys translate_off
      if (rst_n && gemv_y_valid && wcopy && (wlane != LANES - 1))
        $error("hb_layer0_top: y_valid during dot copy");
      // synopsys translate_on
    end
  end

  // -------------------------------------------------------------------------
  // debug mux
  // -------------------------------------------------------------------------
  always_comb begin
    dbg_data = 48'sd0;
    case (dbg_sel)
      4'd0:  dbg_data = 48'(x_buf[dbg_addr]);
      4'd1:  dbg_data = 48'(h_buf[dbg_addr]);
      4'd2:  dbg_data = 48'(qraw_buf[dbg_addr]);
      4'd3:  dbg_data = 48'(kraw_buf[dbg_addr]);
      4'd4:  dbg_data = 48'(vraw_buf[dbg_addr]);
      4'd5:  dbg_data = 48'(q_buf[dbg_addr]);
      4'd6:  dbg_data = 48'(k_buf[dbg_addr]);
      4'd7:  dbg_data = attn_int[dbg_addr];
      4'd8:  dbg_data = 48'(ctx_buf[dbg_addr]);
      4'd9:  dbg_data = 48'(x1_buf[dbg_addr]);
      4'd10: dbg_data = 48'(hffn_buf[dbg_addr]);
      4'd11: dbg_data = 48'(gate_buf[dbg_addr]);
      4'd12: dbg_data = 48'(up_buf[dbg_addr]);
      4'd13: dbg_data = 48'(swig_buf[dbg_addr]);
      4'd14: dbg_data = 48'(y_buf[dbg_addr]);
      default: dbg_data = 48'sd0;
    endcase
  end

  // -------------------------------------------------------------------------
  // parameter sanity
  // -------------------------------------------------------------------------
  // synopsys translate_off
  initial begin
    if (H % GROUP != 0) $error("hb_layer0_top: H must be a multiple of GROUP");
    if (QD % GROUP != 0) $error("hb_layer0_top: q_dim must be a multiple of GROUP");
    if (I % GROUP != 0) $error("hb_layer0_top: I must be a multiple of GROUP");
    if (QH % KVH != 0) $error("hb_layer0_top: QH must be a multiple of KVH");
    if (D != 128) $error("hb_layer0_top: hb_norm_rope is fixed at D=128");
    if (CTX < 2) $error("hb_layer0_top: CTX must be >= 2");
  end
  // synopsys translate_on

endmodule
