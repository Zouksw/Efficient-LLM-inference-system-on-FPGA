# Integrated layer-0 RTL top — interface and evidence

`hb_layer0_top.sv` is ONE synthesizable top for a single Hummingbird decoder
layer, one position per run. It instantiates the real existing blocks and owns
every activation buffer, the KV staging RAM, the dot bank and the stage
sequencer. Between stages the PS supplies no math: it only streams weights,
per-(output,group) weight scales, norm weights, RoPE/LUT tables, a per-projection
`W` shift and the initial `x`.

Status: **L2 xsim only** (not board, not synthesized). Reduced geometry is fully
verified against `golden_layer.py`; the full 4096/12288 geometry is parameter
support only and was **not** run (see §7).

## 1. Geometry and parameters

Default (reduced) geometry used by the TB:

| parameter | value | meaning |
|---|---|---|
| H | 128 | hidden |
| QH / KVH / D | 4 / 2 / 128 | GQA query heads, KV heads, head dim |
| GQA | 2 | QH/KVH |
| I | 256 | FFN intermediate |
| CTX | 2 | KV positions |
| GROUP | 128 | W4 group size |
| q_dim / kv_dim | 512 / 256 | QH*D / KVH*D |
| GMAX | 4 | max groups per projection (`max(H,q_dim,I)/128`) |
| NMAX | 512 | max output width (`max(H,q_dim,kv_dim,I)`) |

All of the above are module parameters; `GMAX`, `NMAX`, `MAXK`, address widths
and `q_dim`/`kv_dim` are derived parameters. Full Qwen3-8B layer-0 would be
H=4096, QH=32, KVH=8, D=128, I=12288, CTX=2 (or more), GMAX=96, NMAX=12288.

## 2. Ports

Clock/reset/control:
- `clk`, `rst_n` (active-low synchronous), `start` (1-cycle request), `pos[7:0]`
  (position index; `valid_len = pos+1`), `busy`, `done` (1-cycle pulse).

PS write ports (all synchronous, sampled at `posedge clk`):
- `x_init_we/addr/data[AWH-1:0]` — initial x, Q16.16, written while idle.
- `an_w_*`, `fn_w_*` — attention/FFN RMSNorm weights (Q16.16, H entries).
- `qn_w_*`, `kn_w_*` — per-head q/k RMSNorm weights (Q16.16, D entries).
- `rsqrt_*` — 1536-entry rsqrt LUT (broadcast to the attn/ffn norm cores and
  the norm_rope core).
- `silu_*` — 4097-entry SiLU LUT (to `hb_swiglu`).
- `cos_*`, `sin_*` — 64-entry RoPE tables for the current position (written
  before `start`; the TB rewrites them between positions).

Weight stream (one 128-lane INT8 beat per cycle):
- `wgt_sel[2:0]` ∈ {q,k,v,o,gate,up,down}
- `wgt_idx[31:0]` = `hb_gemv.beat_idx`; beat order is group → output block → k,
  lane 0 in `wgt_data[7:0]` (identical to `host/m3_gemv_oproj.write_gemv_streams`).
- `wgt_req` (from `hb_gemv.w_req`), `wgt_valid`, `wgt_data[1023:0]`.

Scale stream:
- `sc_sel[2:0]` = current projection, `sc_addr` = `o*GMAX+g`,
  `sc_data[31:0]` = signed `round(weight_scale * 2^W)` (`W` is supplied in
  `wshift` per projection; zero for groups ≥ ng). The top streams the whole
  `N*GMAX` region for the current projection.
- `wshift[7*8-1:0]` — per-projection `W`.

Monitor (testbench only; synthesizable extra outputs):
- `dbg_sel[3:0]`, `dbg_addr`, `dbg_data[47:0]` — 15 stage vectors:
  0 x, 1 h, 2 qraw, 3 kraw, 4 vraw, 5 q(norm+RoPE), 6 k(norm+RoPE),
  7 attention INT48, 8 ctx (dequantised), 9 o_proj, 10 hffn, 11 gate, 12 up,
  13 swiglu, 14 y. Values are sign-extended to 48 bits.
- `dbg_dots_valid`, `dbg_dots_sel` — 1-cycle pulse after a projection's dots
  have all been copied; the TB reads `u_sr.dot_mem[o*GMAX+g]` at that pulse.

## 3. Stage map (internal FSM)

```
S_IDLE
  -> RMSNorm(attn)  [hb_rmsnorm, N=H]                 -> h
  -> INT24 quantise h                                 -> act_ram, e_h
  -> q GEMV -> scale/resid                            -> qraw
  -> k GEMV -> scale/resid                            -> kraw
  -> v GEMV -> scale/resid                            -> vraw, kv_raw_v
  -> q heads: hb_norm_rope (q RMSNorm + RoPE)         -> q, q_bus (INT24)
  -> k heads: hb_norm_rope, then INT8 K quant         -> k, kstage
  -> INT8 V quant (running max over cached positions) -> vstage
  -> hb_attention_layer (K/V service + head capture)   -> attn_int, ctx
  -> INT24 quantise ctx                               -> act_ram, e_ctx
  -> o GEMV -> scale/resid (+ x residual)             -> x1
  -> RMSNorm(ffn) [hb_rmsnorm, N=H]                    -> hffn
  -> INT24 quantise hffn                              -> act_ram, e_ffn
  -> gate GEMV -> scale/resid                          -> gate
  -> up GEMV -> scale/resid                            -> up
  -> hb_swiglu (stream I values)                       -> swiglu
  -> INT24 quantise swiglu                            -> act_ram, e_sw
  -> down GEMV -> scale/resid (+ x1 residual)          -> y
  -> x_buf <= y_buf; done
```

One `hb_gemv`, one `hb_norm_rope`, one `hb_scale_resid` (N=NMAX, G=GMAX), one
`hb_swiglu`, one `hb_attention_layer`, and two `hb_rmsnorm` instances are shared
by all stages. `hb_gemv`'s `y_valid` (128 outputs × one group) is snapshotted
and copied into the shared scale/resid dot bank at `o*GMAX+g`.

K/V handshake: the top owns `kstage/vstage[KVH][CTX][1024]` and services
`k_load_req`/`v_load_req` by writing the CTX rows into `hb_attention_layer`'s
`kv_we` port and pulsing `k_load_done`/`v_load_done`. `head_valid` captures the
`GQA*D` outputs into `attn_int` and the dequantised `ctx_buf`, then pulses
`head_ack`.

## 4. Fixed-point boundary

- Every SPU vector is Q16.16 (INT32). GEMV activations are INT24; weights are
  signed W4 (values −7..7) in INT8 lanes; dots are INT48.
- **Activation scale is a power of two**, derived inside the top:
  `bl = bit_length(max|x|)`, `e = 39 - bl`, `sx = 2^-e`,
  `x_q24 = x << (23-bl)` (or `>> (bl-23)`), exact and overflow-free.
  The PS does not see intermediate activations, so this replaces the host's
  `max/INT24_MAX` scale. Golden uses the identical rule.
- **Weight scale**: the PS streams `scq = round(weight_scale * 2^W)` with
  `W = choose_shift(weight_scale, 1.0)`. The top composes
  `E = W + e` and passes `E` to `hb_scale_resid`, so
  `scale_q = weight_scale * sx * 2^E` algebraically. `scq` for groups ≥ ng is
  zero.
- **K/V INT8**: per KV head, a power-of-two scale from the running max over all
  cached positions (`bl = bit_length(max)`, `sv = bl-7`, `q = x >> (bl-7)`
  clamped to ±127, `ctx_q16 = attn_int << sv`). Recomputing the max each
  position and re-quantising all cached rows keeps old rows consistent. The
  attention score shift is `clamp(23-bl + 20, 0, 31)`.
- RoPE is NeoX rotate-half, cos/sin Q16.16, identical to `hb_norm_rope`.

## 5. Integration fixes that matter

These are inside the new top only (no existing block was modified):

1. `hb_scale_resid` always multiplies **all GMAX groups**. For projections with
   `ng < GMAX`, unwritten `dot_mem` entries were X and `X*0 = X`. The top streams
   zeros over the whole `N*GMAX` dot region (`S_PJ_ZERODOT`) before each GEMV.
2. `hb_gemv` clears its VPU AXPY accumulator between output blocks but **not**
   after its final block. Reusing one instance for seven projections therefore
   added the previous tensor's last block. The top holds the GEMV core in reset
   during `S_PJ_ZERODOT`, which zeroes `yacc` before every projection.
3. The K/V running max must read the raw K/V values, not the generic activation
   mux (a dedicated `kvq_*` path).
4. The dot writer uses combinational `dot_we = wcopy`, so lane 127 is written on
   the last copy cycle (an earlier registered version dropped it).

## 6. Running (Vivado xsim 2026.1)

```powershell
& 'F:\FPGA\repro\hummingbird\rtl\integrated\run_integrated.ps1'
```

The script regenerates the golden vectors with
`uv run --frozen --no-sync --project hls4ml python golden_layer.py --out
build/repro/hummingbird/integrated/vectors`, compiles the 17 files with
`-d HB_SIM_BEHAV`, elaborates `tb_layer0_top`, runs `xelab`/`xsim` in
`build/repro/hummingbird/integrated/sim`, and finalises
`build/repro/hummingbird/integrated/integrated.json`.

The TB default plusarg is `VECDIR=../vectors`; do not pass a `..` value through
`-testplusarg` on this host (xsim's argument parser rejects it). Run with the
default and `cd` into `sim`.

## 7. Evidence (2026-12-03, reduced geometry)

Clean build, exit codes: `xvlog 0`, `xelab 0`, `xsim 0`, finalizer `0`.

```
GEMV q/k/v/o/gate/up/down: all dots exact (0 mismatches)
STAGE x,h,qraw,kraw,vraw,q,k,attn,ctx,oproj,hffn,gate,up,swiglu,y:
  max_abs = 0, cosine = 1.000000 for pos0 and pos1
CYCLES 161871
RESULT 1 13056 1.000000000
INTEGRATED_PASS checked=13056 cos=1.000000
```

Total checked scalars: 13,056 (all 15 stages × both positions + 2×2304 dots).
No tolerance is being used to hide a mismatch: every stage is bit-exact, and
the TB prints the first mismatch (`STGMIS`/`DOTMIS`) if any appears.

`integrated.json` contains the per-stage `max_abs`, `mismatches`, `cosine`,
tolerance and pass flags, the GEMV dot checks, cycles, and the overall pass.

## 8. What is not verified

- **Not full real-layer geometry.** The stretch goal (same top at
  H=4096/QH=32/KVH=8/I=12288 with real weights from
  `build/repro/hummingbird/m2/layer0`) was not run. The parameters are in
  place, but the shared `hb_scale_resid` then processes NMAX*GMAX = 1.18M
  entries per projection, which is impractical in this xsim run; and the real
  weight packing path is not wired into the TB.
- **No synthesis** of this top yet (LUT/DSP/URAM/Timing unknown). The
  instanced blocks have their own earlier synthesis evidence in
  `rtl/SPEC.md`, not an integrated result.
- **No board run.** This is L2 simulation only.
- The reduced test uses deterministic random W4 weights (`std=0.08`), not the
  Qwen3 checkpoint.
