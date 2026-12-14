`timescale 1ns/1ps
// ---------------------------------------------------------------------------
// hb_pl_pkg -- control-plane constants for the Hummingbird PL prototype.
//
// The 32-bit DDR map packs the whole 2-token walk into one 4 GiB window:
//
//   weights      [0x0000_0000, 0xD57E_0000)  36 * 99,483,648 B
//   K cache      [0xD57E_0000, ...)         36*8*4096*128 B
//   V cache      ...                        same size
//   K scales     ...                        36*8*4096*4 B
//   V scales     ...                        same size
//   activation   ...                        256 KiB scratch
//
// high address = 3,893,100,544 < 2^32.  The layout mirrors kv_cache.py:
//   k/v[layer, kv_head, pos, head_dim] int8, float32 scale per (layer,head,pos)
// and uses the full ctx=4096 stride, so (layer,head,pos=4095) ends exactly at
// the end of its region.
// ---------------------------------------------------------------------------
package hb_pl_pkg;

  localparam int HB_PL_LAYERS     = 36;
  localparam int HB_PL_TOKENS     = 2;
  localparam int HB_PL_KV_HEADS   = 8;
  localparam int HB_PL_Q_HEADS    = 32;
  localparam int HB_PL_HEAD_DIM   = 128;
  localparam int HB_PL_CTX        = 4096;
  localparam int HB_PL_HIDDEN     = 4096;
  localparam int HB_PL_KV_DIM     = 1024;
  localparam int HB_PL_INTER      = 12288;
  localparam int HB_PL_JOBS_PER_EVENT = 12;
  localparam int HB_PL_EVENTS     = HB_PL_LAYERS * HB_PL_TOKENS;      // 72
  localparam int HB_PL_JOBS       = HB_PL_EVENTS * HB_PL_JOBS_PER_EVENT; // 864
  localparam int HB_PL_KV_RECORDS = HB_PL_EVENTS * HB_PL_KV_HEADS;    // 576

  // Op codes, same enumeration order as baremetal/pl_abi.h and scheduler.cpp.
  localparam int HB_PL_OP_RMSNORM_ATTN      = 0;
  localparam int HB_PL_OP_QKV_GEMV          = 1;
  localparam int HB_PL_OP_QK_NORM_ROPE      = 2;
  localparam int HB_PL_OP_ATTENTION         = 3;
  localparam int HB_PL_OP_OPROJ_GEMV        = 4;
  localparam int HB_PL_OP_OPROJ_SCALE_RESID = 5;
  localparam int HB_PL_OP_RMSNORM_FFN       = 6;
  localparam int HB_PL_OP_GATEUP_GEMV       = 7;
  localparam int HB_PL_OP_GATEUP_SCALE_RESID= 8;
  localparam int HB_PL_OP_SWIGLU            = 9;
  localparam int HB_PL_OP_DOWN_GEMV         = 10;
  localparam int HB_PL_OP_DOWN_SCALE_RESID  = 11;

  // Job flag bits.
  localparam logic [7:0] HB_PL_FLAG_ACT    = 8'h01;
  localparam logic [7:0] HB_PL_FLAG_WEIGHT = 8'h02;
  localparam logic [7:0] HB_PL_FLAG_KV     = 8'h04;
  localparam logic [7:0] HB_PL_FLAG_READ   = 8'h10;
  localparam logic [7:0] HB_PL_FLAG_WRITE  = 8'h20;

  // ---- weights ------------------------------------------------------------
  localparam logic [63:0] HB_PL_LAYER_W_BYTES = 64'd99_483_648;
  localparam logic [63:0] HB_PL_W_BYTES       = 64'd3_581_411_328; // 36 layers

  // Per-layer tensor offsets inside one 99,483,648 B layer (w4 byte sizes).
  localparam logic [63:0] HB_PL_ATT_Q_OFF    = 64'd0;
  localparam logic [63:0] HB_PL_ATT_K_OFF    = 64'd8_650_752;
  localparam logic [63:0] HB_PL_ATT_V_OFF    = 64'd10_813_440;
  localparam logic [63:0] HB_PL_ATT_OUT_OFF  = 64'd12_976_128;
  localparam logic [63:0] HB_PL_FFN_GATE_OFF = 64'd21_626_880;
  localparam logic [63:0] HB_PL_FFN_UP_OFF   = 64'd47_579_136;
  localparam logic [63:0] HB_PL_FFN_DOWN_OFF = 64'd73_531_392;

  // ---- INT8 KV cache (kv_cache.py) ---------------------------------------
  localparam logic [63:0] HB_PL_K_BYTES      = 64'd150_994_944;
  localparam logic [63:0] HB_PL_V_BYTES      = 64'd150_994_944;
  localparam logic [63:0] HB_PL_SCALE_BYTES  = 64'd4_718_592;
  localparam logic [63:0] HB_PL_KV_BYTES     = 64'd311_427_072;

  localparam logic [63:0] HB_PL_KV_BASE      = HB_PL_W_BYTES;
  localparam logic [63:0] HB_PL_K_BASE       = HB_PL_KV_BASE;
  localparam logic [63:0] HB_PL_V_BASE       = HB_PL_K_BASE + HB_PL_K_BYTES;
  localparam logic [63:0] HB_PL_KS_BASE      = HB_PL_V_BASE + HB_PL_V_BYTES;
  localparam logic [63:0] HB_PL_VS_BASE      = HB_PL_KS_BASE + HB_PL_SCALE_BYTES;

  localparam logic [63:0] HB_PL_KV_HEAD_STRIDE    = 64'd524_288; // 4096*128
  localparam logic [63:0] HB_PL_KV_LAYER_STRIDE   = 64'd4_194_304; // 8*4096*128
  localparam logic [63:0] HB_PL_SCALE_HEAD_STRIDE = 64'd16_384;  // 4096*4
  localparam logic [63:0] HB_PL_SCALE_LAYER_STRIDE= 64'd131_072; // 8*4096*4

  // ---- activation scratch -------------------------------------------------
  localparam logic [63:0] HB_PL_ACT_BASE  = 64'd3_892_838_400;
  localparam logic [63:0] HB_PL_ACT_BYTES = 64'd262_144;
  localparam logic [63:0] HB_PL_DDR_BYTES = HB_PL_ACT_BASE + HB_PL_ACT_BYTES;

  localparam logic [63:0] HB_PL_ACT_X_OFF    = 64'd0;
  localparam logic [63:0] HB_PL_ACT_XN_OFF   = 64'd16_384;
  localparam logic [63:0] HB_PL_ACT_Q_OFF    = 64'd32_768;
  localparam logic [63:0] HB_PL_ACT_K_OFF    = 64'd49_152;
  localparam logic [63:0] HB_PL_ACT_V_OFF    = 64'd53_248;
  localparam logic [63:0] HB_PL_ACT_CTX_OFF  = 64'd57_344;
  localparam logic [63:0] HB_PL_ACT_GATE_OFF = 64'd73_728;
  localparam logic [63:0] HB_PL_ACT_UP_OFF   = 64'd122_880;
  localparam logic [63:0] HB_PL_ACT_DOWN_OFF = 64'd172_032;
  localparam logic [63:0] HB_PL_ACT_OUT_OFF  = 64'd188_416;

  // ---- address helpers ----------------------------------------------------
  function automatic logic [63:0] hb_pl_w_base(input int layer);
    hb_pl_w_base = layer * HB_PL_LAYER_W_BYTES;
  endfunction

  // Element index (layer, head, pos) in the C-order [L][H][CTX][DIM] array.
  function automatic logic [63:0] hb_pl_kv_index(input int layer,
                                                 input int head,
                                                 input int pos);
    logic [63:0] t;
    t = layer * HB_PL_KV_HEADS + head;
    t = t * HB_PL_CTX + pos;
    hb_pl_kv_index = t;
  endfunction

  function automatic logic [63:0] hb_pl_k_addr(input int layer,
                                               input int head,
                                               input int pos);
    hb_pl_k_addr = HB_PL_K_BASE + hb_pl_kv_index(layer, head, pos) * HB_PL_HEAD_DIM;
  endfunction

  function automatic logic [63:0] hb_pl_v_addr(input int layer,
                                               input int head,
                                               input int pos);
    hb_pl_v_addr = HB_PL_V_BASE + hb_pl_kv_index(layer, head, pos) * HB_PL_HEAD_DIM;
  endfunction

  function automatic logic [63:0] hb_pl_ks_addr(input int layer,
                                                input int head,
                                                input int pos);
    hb_pl_ks_addr = HB_PL_KS_BASE + hb_pl_kv_index(layer, head, pos) * 4;
  endfunction

  function automatic logic [63:0] hb_pl_vs_addr(input int layer,
                                                input int head,
                                                input int pos);
    hb_pl_vs_addr = HB_PL_VS_BASE + hb_pl_kv_index(layer, head, pos) * 4;
  endfunction

  // ---- scheduler tables (must match baremetal/scheduler.cpp) --------------
  function automatic logic [31:0] hb_pl_job_bytes(input int op);
    case (op)
      HB_PL_OP_RMSNORM_ATTN:       hb_pl_job_bytes = 32'd16_384;
      HB_PL_OP_QKV_GEMV:           hb_pl_job_bytes = 32'd99_483_648;
      HB_PL_OP_QK_NORM_ROPE:       hb_pl_job_bytes = 32'd20_480;
      HB_PL_OP_ATTENTION:          hb_pl_job_bytes = 32'd4_325_376;
      HB_PL_OP_OPROJ_GEMV:         hb_pl_job_bytes = 32'd8_388_608;
      HB_PL_OP_OPROJ_SCALE_RESID:  hb_pl_job_bytes = 32'd16_384;
      HB_PL_OP_RMSNORM_FFN:        hb_pl_job_bytes = 32'd16_384;
      HB_PL_OP_GATEUP_GEMV:        hb_pl_job_bytes = 32'd50_331_648;
      HB_PL_OP_GATEUP_SCALE_RESID: hb_pl_job_bytes = 32'd49_152;
      HB_PL_OP_SWIGLU:             hb_pl_job_bytes = 32'd49_152;
      HB_PL_OP_DOWN_GEMV:          hb_pl_job_bytes = 32'd25_165_824;
      HB_PL_OP_DOWN_SCALE_RESID:   hb_pl_job_bytes = 32'd16_384;
      default:                     hb_pl_job_bytes = 32'd0;
    endcase
  endfunction

  function automatic logic [7:0] hb_pl_job_flags(input int op);
    case (op)
      HB_PL_OP_QKV_GEMV,
      HB_PL_OP_OPROJ_GEMV,
      HB_PL_OP_GATEUP_GEMV,
      HB_PL_OP_DOWN_GEMV:          hb_pl_job_flags = HB_PL_FLAG_WEIGHT | HB_PL_FLAG_READ;
      HB_PL_OP_ATTENTION:          hb_pl_job_flags = HB_PL_FLAG_KV | HB_PL_FLAG_READ;
      default:                     hb_pl_job_flags = HB_PL_FLAG_ACT |
                                                     HB_PL_FLAG_READ |
                                                     HB_PL_FLAG_WRITE;
    endcase
  endfunction

  function automatic logic [31:0] hb_pl_job_src(input int op, input int layer);
    logic [63:0] a;
    case (op)
      HB_PL_OP_RMSNORM_ATTN:       a = HB_PL_ACT_BASE + HB_PL_ACT_X_OFF;
      HB_PL_OP_QKV_GEMV:           a = hb_pl_w_base(layer) + HB_PL_ATT_Q_OFF;
      HB_PL_OP_QK_NORM_ROPE:       a = HB_PL_ACT_BASE + HB_PL_ACT_Q_OFF;
      HB_PL_OP_ATTENTION:          a = hb_pl_k_addr(layer, 0, 0);
      HB_PL_OP_OPROJ_GEMV:         a = hb_pl_w_base(layer) + HB_PL_ATT_OUT_OFF;
      HB_PL_OP_OPROJ_SCALE_RESID:  a = HB_PL_ACT_BASE + HB_PL_ACT_CTX_OFF;
      HB_PL_OP_RMSNORM_FFN:        a = HB_PL_ACT_BASE + HB_PL_ACT_X_OFF;
      HB_PL_OP_GATEUP_GEMV:        a = hb_pl_w_base(layer) + HB_PL_FFN_GATE_OFF;
      HB_PL_OP_GATEUP_SCALE_RESID: a = HB_PL_ACT_BASE + HB_PL_ACT_GATE_OFF;
      HB_PL_OP_SWIGLU:             a = HB_PL_ACT_BASE + HB_PL_ACT_GATE_OFF;
      HB_PL_OP_DOWN_GEMV:          a = hb_pl_w_base(layer) + HB_PL_FFN_DOWN_OFF;
      HB_PL_OP_DOWN_SCALE_RESID:   a = HB_PL_ACT_BASE + HB_PL_ACT_DOWN_OFF;
      default:                     a = 64'd0;
    endcase
    hb_pl_job_src = a[31:0];
  endfunction

  function automatic logic [31:0] hb_pl_job_dst(input int op);
    logic [63:0] a;
    case (op)
      HB_PL_OP_RMSNORM_ATTN:       a = HB_PL_ACT_BASE + HB_PL_ACT_XN_OFF;
      HB_PL_OP_QKV_GEMV:           a = HB_PL_ACT_BASE + HB_PL_ACT_Q_OFF;
      HB_PL_OP_QK_NORM_ROPE:       a = HB_PL_ACT_BASE + HB_PL_ACT_K_OFF;
      HB_PL_OP_ATTENTION:          a = HB_PL_ACT_BASE + HB_PL_ACT_CTX_OFF;
      HB_PL_OP_OPROJ_GEMV:         a = HB_PL_ACT_BASE + HB_PL_ACT_X_OFF;
      HB_PL_OP_OPROJ_SCALE_RESID:  a = HB_PL_ACT_BASE + HB_PL_ACT_X_OFF;
      HB_PL_OP_RMSNORM_FFN:        a = HB_PL_ACT_BASE + HB_PL_ACT_XN_OFF;
      HB_PL_OP_GATEUP_GEMV:        a = HB_PL_ACT_BASE + HB_PL_ACT_GATE_OFF;
      HB_PL_OP_GATEUP_SCALE_RESID: a = HB_PL_ACT_BASE + HB_PL_ACT_UP_OFF;
      HB_PL_OP_SWIGLU:             a = HB_PL_ACT_BASE + HB_PL_ACT_GATE_OFF;
      HB_PL_OP_DOWN_GEMV:          a = HB_PL_ACT_BASE + HB_PL_ACT_DOWN_OFF;
      HB_PL_OP_DOWN_SCALE_RESID:   a = HB_PL_ACT_BASE + HB_PL_ACT_X_OFF;
      default:                     a = 64'd0;
    endcase
    // dst is layer independent in this prototype
    hb_pl_job_dst = a[31:0];
  endfunction

endpackage
