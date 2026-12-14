# Hummingbird RTL prototype — interface contract

Scope: synthesizable SystemVerilog implementation of the paper's distinctive
IP blocks (arXiv:2507.03308v2). Not a full LLaMA3-8B stack. Target part
`xczu9eg-ffvb1156-2-e`; simulator is Vivado xsim 2026.1.

Conventions: active-low synchronous reset `rst_n`; all inputs sampled on
`posedge clk`; packed buses put lane `i` at `[i*W +: W]`. 16-byte AXI beats,
32-bit byte addresses. A command's BTT is the whole four-port transfer.

## 1. `hb_cmd_split.sv`

Column-aligned four-port command generator (paper Fig. 9A).

```systemverilog
module hb_cmd_split #(
  parameter int ADDR_W = 32
)(
  input  logic clk, rst_n,
  input  logic start,
  input  logic [ADDR_W-1:0] base_addr,
  input  logic [31:0] total_bytes,
  input  logic [31:0] btt_bytes,
  input  logic [31:0] port_stride,
  input  logic naive,
  output logic busy, done,
  output logic [3:0] cmd_valid,
  input  logic [3:0] cmd_ready,
  output logic [4*ADDR_W-1:0] cmd_addr,
  output logic [4*8-1:0] cmd_len,     // AXI ARLEN = beats-1
  output logic [4*3-1:0] cmd_size,    // 3'd4 = 16 B
  output logic [4*2-1:0] cmd_burst,   // 2'b01 = INCR
  output logic [4*8-1:0] cmd_seq      // increments per 4-port burst group
);
```

Behaviour:

- aligned (`naive=0`): `cmd_bytes=btt_bytes`, per-port bytes `btt_bytes/4`,
  port stride `btt_bytes/4`, command base advances by `btt_bytes`.
- naive (`naive=1`): per-port bytes `btt_bytes/4`, port stride `port_stride`
  (caller passes matrix/4), command base advances by `btt_bytes/4`.
- split each port's slice into bursts of at most 4096 bytes (256 beats × 16 B).
  For burst `b`, port `p`: address = `cmd_base + p*stride + b*4096`.
- all four ports of one burst group carry the same `cmd_seq`; increment after
  all four handshakes. `done` pulses after the last group.
- inputs must be multiples of 64 bytes; assert otherwise in simulation.

Acceptance: `tb/tb_mem.sv` sweeps BTT 1 KiB…256 KiB, aligned and naive, over a
1 MiB matrix; prints `MEM,btt,naive,beats,changes,commands,shared` per case.
`changes` = sum of per-port row/bank transitions; `shared` = groups whose four
ports all start in the same (row,bank). Compare with `rtl/ref_addr.py`.

## 2. `hb_axi4_reader.sv`

Wraps `hb_cmd_split` and drives a four-port AXI4 read master.

```systemverilog
module hb_axi4_reader (
  input  logic clk, rst_n, start,
  input  logic [31:0] base_addr, total_bytes, btt_bytes, port_stride,
  input  logic naive,
  output logic busy, done,
  output logic [3:0] m_arvalid,
  input  logic [3:0] m_arready,
  output logic [4*32-1:0] m_araddr,
  output logic [4*8-1:0] m_arlen,
  output logic [4*3-1:0] m_arsize,
  output logic [4*2-1:0] m_arburst,
  output logic [4*8-1:0] m_arid,
  input  logic [3:0] m_rvalid,
  output logic [3:0] m_rready,
  input  logic [4*128-1:0] m_rdata,
  input  logic [3:0] m_rlast,
  output logic [3:0] out_valid,
  input  logic [3:0] out_ready,
  output logic [4*128-1:0] out_data,
  output logic [3:0] out_last
);
```

One outstanding AR per port; `m_arid` = `cmd_seq`. `m_rready[p] = out_ready[p]`;
`out_*` follows the R channel. `done` after every issued beat and `rlast` has
returned on all four ports.

## 3. `hb_ddr_model.sv` (simulation only)

Four-port AXI4 slave over a 1 MiB array. Decodes the paper's illustrative map:

```text
Row[31:16] | Bank[16:14] | Col[14:7] | BG[7:6] | Col[6:3] | Byte[3:0]
```

Tracks, per port, row/bank transitions between consecutive R beats; groups the
four ports by ARID (= `cmd_seq`), counts a group as shared when all four ports'
first beats have the same (row,bank). Exposes `stat_beats`, `stat_changes`,
`stat_commands`, `stat_shared`; `stats_clear` resets counters. Data payload may
be a deterministic function of address. No synthesis requirement.

## 4. `hb_dsp_mac4.sv`

Four `DSP48E2` primitives in a P-cascade chain.

- DOT mode (`mode=0`): `OPMODE=9'b000_001_101` (`PCIN + A*B`), first PCIN=0,
  `p` = sum of four products.
- AXPY mode (`mode=1`): `OPMODE=9'b000_000_101` (`A*B`), PCIN=0 for each,
  `y[4]` = four independent products.
- `A = sign_extend(a[23:0],30)`, `B = sign_extend(b[7:0],18)`, `C=0`, `D=0`,
  `ALUMODE=0`, `INMODE=0`, all CEs=1, reset from `rst_n`, AREG=BREG=MREG=PREG=1.
- Latency 4 cycles to `p`/`y`.

## 5. `hb_vpu.sv`

128-lane (32 chains × 4) INT24 × INT8/INT4 DOT/AXPY engine.

```systemverilog
module hb_vpu #(
  parameter int LANES=128, CHAIN=4, ACT_W=24, W_W=8, OUT_W=48
)(
  input  logic clk, rst_n,
  input  logic mode,              // 0=DOT, 1=AXPY
  input  logic load_x,            // capture x
  input  logic [LANES*ACT_W-1:0] x,
  input  logic load_s,            // capture s
  input  logic [ACT_W-1:0] s,
  input  logic acc_clear,
  input  logic [1:0] acc_sel,     // DOT ring accumulator select
  input  logic in_valid,
  input  logic [LANES*W_W-1:0] w,
  output logic out_valid,
  output logic [OUT_W-1:0] dot,
  output logic [LANES*OUT_W-1:0] y
);
```

- DOT: 32 chain sums -> 31-add pipelined binary tree (5 stages) -> ring
  accumulator selected by `acc_sel`; `dot = tree_sum + acc[acc_sel]`.
  `out_valid` 10 cycles after `in_valid` (`LAT_DOT=10`).
- AXPY: 128 independent products -> 128 accumulators cleared by `acc_clear`;
  each accepted `w` adds `s*w[i]`; `y` is the cumulative vector.
  `out_valid` 5 cycles after `in_valid` (`LAT_AXPY=5`).
- `x`/`s` are signed INT24; `w` is signed INT8 (INT4 callers sign-extend).
- Exact integer arithmetic; no saturation inside the engine.

Acceptance: `tb/tb_vpu.sv` reads Python-generated vectors and checks 16 DOT
rows and 8 AXPY vectors bit-exactly.

## 6. `hb_kv_buffer.sv`

16 inferred-URAM banks, 4096 × 64 b each = 512 KiB. One 1024-bit K or V vector
per context position.

```systemverilog
module hb_kv_buffer #(
  parameter int CTX=4096, DIM=128
)(
  input  logic clk,
  input  logic kv_sel,            // 0=K, 1=V (phase tag)
  input  logic we,
  input  logic [$clog2(CTX)-1:0] addr,
  input  logic [DIM*8-1:0] wdata,
  input  logic re,
  output logic [DIM*8-1:0] rdata, // 1-cycle read latency
  output logic k_resident, v_resident
);
```

`(* ram_style = "ultra" *)` on each bank. K and V use the same banks; the
controller must never assert both resident tags.

## 7. `hb_softmax.sv`

Softmax scratch: `CTX × 48` scores and one packed `CTX × (GROUPS*P_W)`
probability array (read-modify-write of a full 64-bit word, so BRAM/URAM
inference works). Integer-only exp LUT generated by `golden.py`
(`hb_exp_lut_pkg.sv`).

```systemverilog
module hb_softmax #(
  parameter int CTX=4096, GROUPS=4, SCORE_W=48, P_W=16
)(
  input  logic clk, rst_n, start,
  input  logic [$clog2(CTX+1)-1:0] valid_len, // live KV positions
  input  logic [31:0] p_base,          // group offset in probability memory
  input  logic score_we,
  input  logic [$clog2(CTX)-1:0] score_addr,
  input  logic signed [SCORE_W-1:0] score_din,
  output logic busy, done,
  input  logic p_re,
  input  logic [$clog2(GROUPS*CTX)-1:0] p_raddr,
  output logic [P_W-1:0] p_rdata
);
```

Algorithm (must match `golden.py` bit-exactly):

1. max over live scores `0..valid_len-1`; scores beyond it are ignored.
2. `d = clamp(max-score, 0, 4096)`; `idx=d>>4`, `frac=d&15`;
   `e = lut[idx] + ((lut[idx+1]-lut[idx])*frac >> 4)`; `sum += e`.
   For `idx==256`, the upper LUT endpoint is `lut[256]`.
3. `recip = (1<<40)/sum` (0 if sum==0); `p = (e*recip)>>24`, clamped to 16 b.
4. merge `p` into lane `g` of the packed word at address `i`, for
   `i < valid_len`; lanes beyond `valid_len` are zero and excluded from `sum`.

## 8. `hb_attention_head.sv`

One KV head, GQA group size 4, head_dim 128, CTX positions. K and V share the
16 URAMs; the host loads K, the controller requests V after all four queries'
softmax results are stored.

```systemverilog
module hb_attention_head #(
  parameter int CTX=4096, DIM=128, GROUPS=4, ACT_W=24, OUT_W=48
)(
  input  logic clk, rst_n, start,
  input  logic [4:0] score_shift,
  input  logic [$clog2(CTX+1)-1:0] valid_len,
  input  logic [GROUPS*DIM*ACT_W-1:0] q,
  input  logic kv_we,
  input  logic [$clog2(CTX)-1:0] kv_addr,
  input  logic [DIM*8-1:0] kv_wdata,
  output logic v_load_req,
  input  logic v_load_done,
  output logic busy, done,
  output logic [GROUPS*DIM*OUT_W-1:0] head_out,
  output logic k_resident, v_resident
);
```

Flow: score each query g against K into softmax scratch -> softmax -> store
`p[g*CTX+i]`; after all groups assert `v_load_req`, wait `v_load_done`, switch
to V, AXPY `p*V` per group, `head_out = acc >> 16`. `valid_len` masks padded
KV slots; `score_shift` right-shifts the raw INT48 dot before softmax.

Acceptance: `tb/tb_attention.sv` with CTX=64 compares all 512 outputs with
`golden.py`; `tb/tb_m3_attention.sv` (CTX=2, `score_shift=18`) compares two
real-layer KV positions (`M3_ATTN_PASS checked=1024`); K/V residency never
overlaps.

## 9. `hb_attention_layer.sv`

One real layer's full GQA attention: 8 KV heads × 4 query heads, 128 lanes.
One `hb_attention_head` is time-multiplexed across the eight KV heads; K is
reloaded for every head because V overwrites the shared K/V banks.

```systemverilog
module hb_attention_layer #(
  parameter int CTX=4096, DIM=128, GROUPS=4, KV_HEADS=8, Q_HEADS=32,
  parameter int ACT_W=24, OUT_W=48
)(
  input  logic clk, rst_n, start,
  input  logic [KV_HEADS*5-1:0] score_shift,
  input  logic [$clog2(CTX+1)-1:0] valid_len,
  input  logic [Q_HEADS*DIM*ACT_W-1:0] q,
  input  logic kv_we,
  input  logic [$clog2(CTX)-1:0] kv_addr,
  input  logic [DIM*8-1:0] kv_wdata,
  output logic k_load_req,
  input  logic k_load_done,
  output logic v_load_req,
  input  logic v_load_done,
  output logic head_valid,
  input  logic head_ack,
  output logic [$clog2(KV_HEADS)-1:0] head_idx,
  output logic [GROUPS*DIM*OUT_W-1:0] head_out,
  output logic busy, done
);
```

Flow: `S_IDLE -> S_K` (request K for `head_idx`) -> `S_RUN` (core computes the
four query heads; V request forwarded to the host) -> `S_HEAD` (present 512
outputs until `head_ack`) -> next head. Last ack pulses `done`.

Acceptance: `tb/tb_m3_layer.sv` (CTX=2, all 8 KV heads, two positions) compares
8192 signed 48-bit outputs bit-exactly against `m3_layer_attention.py`
(`M3_LAYER_PASS checked=8192`). `synth_layer.tcl` on xczu9eg at 3.333 ns meets
timing: WNS +0.192 ns, 131 DSP48E2, 65,309 LUT, 49,369 FF, 134 BRAM.

## 10. `hb_gemv.sv`

AXPY-mode GEMV controller around the 128-lane VPU.  One beat supplies one
INT24 activation scalar and 128 INT8 weights; the VPU computes
`y[lane] += s * w[lane]`.  After 128 beats `y[128]` holds one group's integer
dots for 128 output channels; the host/SPU applies `scale[o,g]*sx` and sums
across groups, preserving the group-128 W4 format.

```systemverilog
module hb_gemv #(
  parameter int LANES=128, MAX_K=12288, OUT_W=48
)(
  input  logic clk, rst_n, start,
  input  logic [15:0] n_out,       // multiple of LANES
  input  logic [7:0]  n_groups,    // K / 128
  output logic [$clog2(MAX_K)-1:0] x_idx,
  input  logic [23:0] s,
  output logic w_req,
  input  logic w_valid,
  input  logic [LANES*8-1:0] w,
  output logic [31:0] beat_idx,
  output logic y_valid,
  output logic [LANES*OUT_W-1:0] y,
  output logic busy, done
);
```

Flow: `S_IDLE -> S_PRIME` (load `s` for k=0) `-> S_RUN` (one beat per cycle;
each accepted beat k<127 preloads `s[k+1]`) `-> S_DRAIN` (6 cycles, capture
at E+6) `-> S_CLEAR` (acc_clear) `->` next block.  A block is
128 beats + 8 overhead cycles.  `s` must be valid when `load_s` is high
(`S_PRIME` and the beat before k+1); the module does not own the activation
RAM.  `w` is sampled in the beat cycle; AXPY has no B skew.

Simulation note: `-d HB_SIM_BEHAV` replaces the four-DSP chain with a
cycle-accurate behavioral model (DOT +12, AXPY +2).  It passes `tb_vpu`
(16 DOT + 8 AXPY, back-to-back DOT) and is bit-identical to unisim on the real
o_proj run (262,144 dots).  Synthesis always uses the unisim DSP48E2 path.

Acceptance: `tb/tb_gemv.sv` reads 128-byte weight beats (lane 127 first) and
INT24 activations, and writes every signed 48-bit dot.  `m3_gemv_oproj.py`
compares 131,072 dots per case (0 mismatches); `m3_gemv_ffn.py` compares
393,216 dots for each of gate/up/down (0 mismatches); `m3_gemv_qkv.py` runs the
combined 6144x4096 q/k/v tensor and compares 196,608 dots per case (0
mismatches), with final q/k/v bit-identical to `pre_attn`.  Layer cosine remains
0.999965 / 0.999031 against the float reference.  `synth_gemv.tcl` on xczu9eg
at 3.333 ns meets timing: WNS +1.742 ns, 128 DSP48E2, 6,250 LUT, 24,765 FF,
0 BRAM; critical path `ob_reg[7] -> g_reg[0]/CE`.

## 11. SPU blocks (Q16.16)

Four simulation/synthesis blocks, all checked in xsim on real layer-0 vectors.
They are separate modules; there is no single integrated SPU top yet.

- `hb_rmsnorm.sv` (`N=4096` or `128`): loads x/w and a 1536-entry rsqrt LUT
  (over [1,4)) through write ports; sums `x*x` in Q32.32, normalizes the mean
  to `m*2^e` with even `e`, and outputs `((x*rsqrt)>>16 * w)>>16`.  `y_data` is
  a registered read of `y_mem`; `done` is one cycle.
- `hb_norm_rope.sv` (`D=128`): instantiates `hb_rmsnorm` for one head, then
  reads the normalized halves and applies NeoX rotate-half RoPE with Q16.16
  cos/sin.  One `start` handles one head; the testbench loops 32 q + 8 k heads.
- `hb_silu.sv`: streaming Q16.16 input, 4097-point LUT over [-8,8] with linear
  interpolation; x>8 outputs x, x<-8 outputs 0.  Two-cycle pipeline, `out_valid`.
- `hb_scale_resid.sv`: per output `o` and group `g`, host supplies
  `scale_q = round(weight_scale*sx*2^E)` and global `scale_shift=E`; the block
  computes `(sum_g dot[o,g]*scale_q[o,g]) >>> (E-16) + residual_q16[o]`.
  `G=32` for o_proj and `G=96` for ffn_down.  `acc` is 64-bit; host picks E so
  `scale_q` fits signed 32 bits.
- `hb_swiglu.sv`: streams Q16.16 gate/up; instantiates `hb_silu` for gate,
  delays up by the 3-cycle SiLU latency, and outputs `(silu*up)>>>16` from a
  64-bit product.  `out_valid/out_last` follow the SiLU pipeline.

Acceptance/evidence: `spu_rmsnorm.py` (four 4096-point cases, max 1/1/5/4 LSB),
`spu_norm_rope.py` (two positions, q max 113/160 LSB, k max 3838/1207 LSB),
`spu_silu.py` (2×12,288 points, max 2 LSB), `spu_scale_resid.py` (o_proj and
down, max 1/2 LSB), `spu_swiglu.py` (2×12,288 points, max 5/1 LSB); all
cosine 1.0.  `m3_spu_full.py --rtl-swiglu` reruns the whole layer-0 with the
RTL SPU and SwiGLU: q/k/v GEMV 196,608 dots/case (0 mismatches), attention
8192/8192, every o_proj/gate/up/down scale+residual 0 LSB, SwiGLU 4/2 LSB,
layer cosine 0.999964 / 0.999032.  This is a block-composed co-sim, not one
RTL top; the SPU blocks are not synthesized yet.  `baremetal/` has a separate
Python/numpy 36-layer INT8-KV dataflow model (2 tokens, top1 2/2), not
deployed RTL or bare metal.

## 12. Running

```powershell
# xsim (Vivado 2026.1)
cmd /c "call E:\Vivado\2026.1\Vivado\settings64.bat >nul 2>&1 && cd /d F:\FPGA\repro\hummingbird\rtl && xvlog -sv ... && xelab -debug typical ... -s tb && xsim tb -runall"

# synthesis
cmd /c "call E:\Vivado\2026.1\Vivado\settings64.bat >nul 2>&1 && vivado -mode batch -source synth.tcl"
```

Do not edit files outside your lane. No commits.
