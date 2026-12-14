# Hummingbird 8B host-driven decode scope (phase 2A)

Status: phase 2A host path M0–M2 is done; M3 now covers all 8 KV heads of one
real layer, the layer's q/k/v + o_proj + FFN GEMV run on `hb_gemv`, and M3d adds
RTL blocks for RMSNorm, q/k norm + RoPE, SiLU and scale + residual (2026-11-29).
M3e now reruns the whole layer-0 with the RTL SPU activations: RTL RMSNorm h,
q/k/v GEMV, RTL norm+RoPE, RTL attention, o_proj GEMV, RTL scale+residual,
RTL RMSNorm ffn, gate/up GEMV, RTL scale+residual, RTL SiLU, RTL SwiGLU,
down GEMV and RTL scale+residual.  Attention is 8192/8192 bit-exact, every
scale+residual block is 0 LSB, SwiGLU is 4/2 LSB, and the layer cosine is
0.999964 / 0.999032.  This is still a block-composed co-sim, not a single RTL
top.  The SPU blocks are synthesised on ZU9EG (0 errors) but miss 3.333 ns:
WNS -0.214 (rmsnorm), -0.997 (norm+RoPE), -1.831 (SiLU), -2.330 (SwiGLU),
-4.230 (scale+residual G=32); only attention/GEMV meet 300 MHz.  A Python/numpy
36-layer dataflow skeleton runs 2 tokens with INT8 KV and matches the W4
reference top1 2/2; an independent C++17 path also passes (`CPP36_PASS`,
cosine 0.999999/0.999503).  Neither is deployed RTL or bare metal.  The
36-layer RTL token loop remains host-side; there is no board measurement.
This document fixes the assumptions the paper
leaves unstated, defines the on-disk GPTQ-like format and the token-loop API,
and records what the current L2 prototype does and does not prove.

## 1. Target and fixed assumptions

Model: Qwen3-8B (`tools/qwen3_8b_facts.json`) because the repo mainline is
Qwen3-8B. Paper numbers are LLaMA3-8B; both have 4096 hidden, GQA group 4,
head_dim 128, 32 q heads, 8 KV heads. Qwen3 adds per-head q_norm/k_norm.

| Item | Value |
|---|---|
| layers | 36 |
| hidden | 4096 |
| q heads / KV heads / head_dim | 32 / 8 / 128 |
| intermediate | 12288 |
| vocab | 151936 |
| context | 4096 (paper), 40960 native |
| RoPE | theta 1e6, rotate_half (NeoX), positions 0.. |
| norms | RMSNorm, eps 1e-6; q_norm/k_norm per head before RoPE |
| activation | SiLU/SwiGLU |
| embeddings | FP16, 1244.7 MB, not tied |
| lm_head | INT4 W4, **host/PS** in phase 2A (paper silent) |

## 2. Weight format (the paper does not specify one)

This is the harness contract, not a claim about the paper's internal format.

- Symmetric signed INT4, two's complement, values `[-7, 7]` (15 levels; `-8`
  is reserved/unused to keep quantize/dequantize exactly symmetric).
- Group size **128 along the input (K) dimension**; one FP16 scale per group;
  no zero point, no bias.
- Scale: `scale = max(abs(w_group)) / 7`; `q = clip(round(w/scale), -7, 7)`;
  dequant `w_hat = q * scale`.
- Nibble order: element `2i` is the low nibble, `2i+1` the high nibble of byte
  `i`; each row is padded with zero nibbles to a multiple of 128.
- Tensor record: `{name, shape [N,K], q_offset, q_bytes, scale_offset,
  scale_bytes, group=128, axis=1}`. A JSON index maps names to files/offsets.
- Activations: INT24 symmetric per row, `sx = max(abs(x))/8388607`; the VPU
  accumulates raw `int24 * int4` into INT48; dequant is
  `dot * sx * sw` after the group dot. This is the RTL contract.
- KV cache: INT8 symmetric per token per KV head, one FP32/FP16 scale per
  `(layer, kv_head, token)`; 72 KiB/token, 288 MiB at 4096 context.
- Embedding lookup is FP16; lm_head input is the final RMSNorm output quantized
  to INT24 with one row scale.

Consequences: this is **RTN W4**, not paper GPTQ calibration. WNLI/accuracy
numbers from the paper are not reproduced. A later calibration step can replace
the scales without changing the file layout.

## 3. Token loop (batch 1, decode)

For each token at position `p`:

1. `x = embed[token]` (FP16).
2. For each of 36 layers:
   - `h = rmsnorm(x)`;
   - `qkv = W4 GEMV(h)` (q 4096, k 1024, v 1024);
   - per-head `q_norm`/`k_norm`, then RoPE(q,k,p);
   - append k,v to INT8 KV cache;
   - for each of 32 q heads, attend to its KV head (group 4), softmax over
     `p+1` positions, AXPY with V;
   - `o = W4 GEMV(attn)`, `x += o`;
   - `h = rmsnorm(x)`;
   - `gate/up = W4 GEMV(h)`, `act = silu(gate) * up`;
   - `down = W4 GEMV(act)`, `x += down`.
3. `h = rmsnorm(x)`, `logits = W4 GEMV(h)` (151936), argmax/sample on host.

Prefill, batching, tensor parallel, and SD streaming are out of phase 2A.

## 4. Memory and traffic budget (Qwen3-8B)

| Item | Bytes |
|---|---:|
| non-embedding W4 | 3472.9 MB |
| non-embedding scales (FP16, group 128) | 108.5 MB |
| lm_head W4 | 311.2 MB |
| lm_head scales | 9.7 MB |
| embedding FP16 (on SD/host) | 1244.7 MB |
| per-step W4 only (non-embed + lm_head) | 3784.1 MB |
| per-step W4 + scales | 3902.3 MB |
| INT8 KV at 4096 | 288 MiB |
| total resident (W4 + scales + KV) | 4009.5 MiB |
| 4 GB budget headroom | ~86.5 MiB |

At the repo's 17.06 GB/s and 93% efficiency, 3784.1 MB/token is ~4.2 tok/s;
including scales (3902.3 MB/token) it is ~4.07 tok/s. This is an estimate, not
a board measurement. Paper Table V uses 19.2 GB/s, which would be ~4.58 tok/s
under the same efficiency.

## 5. Harness API

`repro/hummingbird/host/hb_format.py`:
- `HBConfig`, `qwen3_8b()`, `tiny()`;
- `quantize_w4`, `dequant_w4`, `pack_w4`, `unpack_w4`;
- `W4Tensor.linear(x)` implementing the INT24×INT4 INT48 VPU contract;
- `memory_plan(cfg)` and `--plan` CLI.

`repro/hummingbird/host/hb_decode.py`:
- `HBTinyModel.decode(token, pos)` with KV cache, GQA, RoPE, RMSNorm, SwiGLU;
- all projections go through `W4Tensor.linear`, so the integer VPU semantics are
  exercised even though the reference is NumPy;
- `--plan` prints the 8B budget; `--tiny` runs two deterministic decode steps.

`repro/hummingbird/host/test_host.py`:
- pack/unpack roundtrip, quantize error bound, W4 linear vs dequantized matmul,
  tiny decode shape/determinism, 8B plan sanity.

## 6. M2 evidence (2026-11-28)

Command (on-the-fly W4 from the real Q8_0 GGUF, Q8 reference in the same run):

```powershell
uv run --frozen --no-sync --project F:\FPGA\hls4ml python repro\hummingbird\host\hb_full_gguf.py `
  --layers 36 --tokens 151643,151644 --ctx 8 `
  --out build\repro\hummingbird\m2\logits_gguf_2tok.npz
```

Two tokens, one persistent `KVCache`, `kv_len=2` at the end:

| pos | W4 top-1 / checksum | Q8 top-1 / checksum | cosine | top-5 overlap | max abs |
|---:|---|---|---:|---:|---:|
| 0 | 33975 / 237164.2081 | 33975 / 185559.9619 | 0.975534 | 3 | 2.716 |
| 1 | 198 / 274381.2770 | 5267 / 24397.4264 | 0.556309 | 1 | 17.508 |

W4 position-1 top-5: `198 17.7902, 3263 17.7065, 8805 17.1657, 1 17.0730, 334 16.7477`.
Q8 position-1 top-5: `5267 21.7166, 11319 19.6385, 30 19.1545, 4894 18.7489, 198 18.2444`.
Wall time: W4 441.079 s, Q8 87.972 s (`total_seconds=529.283`), all logits finite.

**Depth control.** The same two-token sequence at fewer layers, position 1:

| layers | W4 top-1 | Q8 top-1 | cosine | top-5 overlap | mean abs |
|---:|---:|---:|---:|---:|---:|
| 1 | 111181 | 113742 | 0.981434 | 4 | 0.4910 |
| 4 | 58274 | 107762 | 0.959035 | 4 | 0.6520 |
| 36 | 198 | 5267 | 0.556309 | 1 | 2.3786 |

The 1-layer run takes W4 40.145 s / Q8 8.536 s; the 4-layer run takes 94.900 s
/ 15.758 s. RoPE positions, GQA, cache append and the per-position read path are
correct at 1 and 4 layers. Divergence grows with depth, so the 36-layer
position-1 collapse is RTN W4 error accumulating across layers, not a KV-cache
bug.

**Interpretation.** This M2 run proves the host dataflow: real 36-layer Qwen3-8B
weights, W4 g128 packing, per-position KV reuse, final norm and chunked lm_head
produce finite logits. It does **not** reproduce the paper's accuracy: the paper
uses GPTQ calibration, while this harness uses RTN; at position 1 the RTN error
changes the top-1 token. No 4.8 tok/s or accuracy claim follows.

`hb_full.py` already stores one logit vector per position, so `--ref` reports
per-position top-5/checksum/compare. `hb_full_gguf.py` patches only the layer
loader; no pre-packed 36-layer directory is required.

## 7. M3 evidence: real-layer attention co-sim (2026-11-28)

M3 now covers **all 8 KV heads and 32 query heads** (4,096 outputs per position)
of real layer 0, for two positions. The q/k/v, o_proj and FFN GEMVs now run on
`hb_gemv` (M3b/M3c below); the host still performs per-head q/k RMSNorm, RoPE,
SiLU, per-group scale application, residual adds and layers 1–35. The q/k/v
path uses the same INT24 activation × INT4 weight integer contract, so this is
still not a full-layer RTL claim.

All-head contract:

| Item | Value |
|---|---|
| q | INT24, one global scale 524288 (q max ≈11.4, no saturation) |
| K | INT8, per-KV-head scale; `shift_h = floor(log2(Q·√128·126/kmax_h))` |
| V | INT8, per-KV-head scale `126/max|v_h|` |
| score | `(q·K) >>> shift_h`; shift cancels `Q_SCALE*K_SCALE` |
| output | `(p·V) >>> 16`, then `/V_SCALE_h` for the float comparison |
| case 0 | `valid_len=1`, padded zero K/V slot |
| case 1 | `valid_len=2`, K/V from positions 0 and 1 |

Measured shifts are `[22,22,22,23,22,23,23,22]`, K scales
`[0.7071,0.7071,0.7071,1.4142,0.7071,1.4142,1.4142,0.7071]`, and V scales
`[1316.16,1777.94,1016.82,1470.50,1439.29,2800.56,1638.94,1987.43]`.

Commands:

```powershell
# head-0 regression
pwsh -NoProfile -File repro\hummingbird\rtl\run_m3.ps1
# all 8 KV heads, 4,096 outputs per position
pwsh -NoProfile -File repro\hummingbird\rtl\run_m3_layer.ps1
# feed the RTL dump through o_proj + residual + FFN
uv run --frozen --no-sync --project F:\FPGA\hls4ml `
  python repro\hummingbird\host\m3_layer_cosim.py --dir build\repro\hummingbird\m3
```

Evidence:

```text
M3_LAYER_PASS checked=8192
```

Head-0 regression remains `M3_CASE0_PASS checked=512`,
`M3_CASE1_PASS checked=512`, `M3_ATTN_PASS checked=1024`.

All-head `m3_all_meta.json`: case 0 `rtl_vs_true_float` max_abs 0.001466,
cosine 0.999870; case 1 max_abs 0.052459, cosine 0.905039. The case-1 attention
gap is INT8 K cancellation (for head 0 position 1, float q·k is -14.233 while
the quantized/dequantized dot is -25.572, with Σ|q·k|≈173.6), not an RTL
mismatch. The earlier host o_proj + FFN run (`m3_layer_cosim.json`) gave
case 0 max_abs 0.012698 / cosine 0.999965 and case 1 max_abs 0.267758 /
cosine 0.999031; M3b below replaces those projections with RTL GEMV and
reproduces the same numbers. Do not quote the case-1 attention cosine as layer
accuracy.

RTL changes needed for this test:

- `hb_attention_head` has `valid_len` and a runtime 5-bit `score_shift` (it was
  a compile-time parameter in the head-0 test); invalid KV slots are masked out
  of the softmax rather than fed as a finite negative score.
- `hb_softmax` has `valid_len` and writes zero probability beyond it, so the
  normalizer only covers live positions.
- The masked score is registered with its address (`score_din_q`). Deriving it
  combinationally from `t` corrupted the previous slot when `t` advanced.
- `hb_attention_layer` time-multiplexes one `hb_attention_head` across the 8 KV
  heads, selects each head's four q vectors and shift, reloads K for every head
  (V overwrites the shared banks), and handshakes `head_valid/head_ack`.

Post-change ZU9EG 300 MHz synthesis of `hb_attention_head` still meets timing:
WNS +0.192 ns, 131 DSP48E2, 40,611 LUT, 49,358 FF, 134 Block RAM tiles
(124 RAMB36 + 20 RAMB18). Standalone `hb_softmax` after the `valid_len` change
also meets 300 MHz (WNS +0.192 ns, 3 DSP, 623 LUT, 494 FF, 14 BRAM). The
8-head `hb_attention_layer` wrapper also meets 300 MHz: WNS +0.192 ns, 131 DSP,
65,309 LUT, 49,369 FF, 134 BRAM; the extra LUTs are the per-head q/score-shift
mux and K/V handshake, not a second attention core.

### M3b: o_proj + FFN GEMV on `hb_gemv` (2026-11-29)

`hb_gemv` wraps the same 128-lane VPU in AXPY mode: one beat computes
`s * W[:, k]` for 128 output channels, and 128 beats accumulate one group's
integer dots.  The existing group-128 W4 weights are unchanged; the host/SPU
applies `scale[o,g]*sx` and sums the 32 (or 96) groups, exactly as
`W4Tensor.linear` does.  This is the paper's "weights as AXPY operands" path,
not a new quantization format.

Evidence (all 48-bit dots compared with the Python integer reference):

| Projection | Shape | Dots per case | Mismatches | Layer cosine (case0/case1) |
|---|---|---:|---:|---:|
| o_proj | 4096×4096 | 131,072 | 0 | 0.999965 / 0.999031 |
| ffn_gate | 12288×4096 | 393,216 | 0 | same |
| ffn_up | 12288×4096 | 393,216 | 0 | same |
| ffn_down | 4096×12288 | 393,216 | 0 | same |

Across two cases that is **2,621,440 group dots, 0 mismatches**.  The o_proj
run used the unisim DSP48E2 chain; the FFN run used the cycle-accurate
`HB_SIM_BEHAV` model (`tb_vpu` DOT/AXPY and the o_proj 262,144 dots are
bit-identical between the two models).  The FFN layer output matches the host
o_proj + host FFN result exactly (case0 max_abs 0.012698 / cosine 0.999965;
case1 max_abs 0.267758 / cosine 0.999031).

Boundary: RMSNorm, RoPE, softmax scheduling, SiLU, per-group scale multiply,
residual adds and the 36-layer token loop are still host-side.  This proves the
layer's GEMV datapath, not a full layer/model RTL implementation, and there is
still no board/tok/s evidence.  `hb_gemv` itself meets 300 MHz on ZU9EG
(WNS +1.742 ns; 128 DSP, 6,250 LUT, 24,765 FF, 0 BRAM).

Commands:

```powershell
uv run --frozen --no-sync --project F:\FPGA\hls4ml `
  python repro\hummingbird\host\m3_gemv_oproj.py --behav
uv run --frozen --no-sync --project F:\FPGA\hls4ml `
  python repro\hummingbird\host\m3_gemv_ffn.py --behav
```

### M3c: q/k/v GEMV on `hb_gemv` (2026-11-29)

`attn_q` (4096×4096), `attn_k` and `attn_v` (1024×4096 each) are concatenated
along the output dimension into one 6144×4096 W4 tensor.  One GEMV stream per
position therefore produces q, k and v together: 48 output blocks × 32 groups
= 196,608 beats per case.  The host still applies q/k RMSNorm, RoPE, per-head
K/V scales and the final INT24/INT8 quantization; the 48-bit group dots are
from RTL.

| Check | case0 | case1 |
|---|---:|---:|
| GEMV dots / mismatches | 196,608 / 0 | 196,608 / 0 |
| raw q/k/v vs host `linear` | max_abs 0, cos 1.0 | max_abs 0, cos 1.0 |
| final q/k/v vs `pre_attn` | max_abs 0, cos 1.0 | max_abs 0, cos 1.0 |
| INT q/k/v vs old `m3` vectors | 0 / 0 / 0 | 0 / 0 / 0 |
| attention expected | 4096 / 4096 | 4096 / 4096 |
| attention vs old RTL dump | 0 mismatches | 0 mismatches |

The two cases add **393,216 q/k/v group dots, 0 mismatches**; with M3b, the
seven layer-0 projections total **3,014,656 group dots, 0 mismatches**.  The
attention RTL still prints `M3_LAYER_PASS checked=8192`, and the layer cosines
remain 0.999965 / 0.999031.  q/k/v used the `HB_SIM_BEHAV` model (validated
bit-identical to unisim on `tb_vpu` and the o_proj 262,144 dots); synthesis
still uses unisim.  q/k/v reuse `hb_gemv`, so no new synthesis was needed; its
300 MHz resource/timing numbers are unchanged.

Boundary: M3d adds RTL blocks for RMSNorm, q/k norm + RoPE, SiLU and
scale + residual; M3e below reruns the whole layer-0 with these RTL
activations.  SwiGLU multiply, orchestration and the 36-layer token loop
remain host-side.  No board/tok/s data.

Commands:

```powershell
uv run --frozen --no-sync --project F:\FPGA\hls4ml `
  python repro\hummingbird\host\m3_gemv_qkv.py --behav
uv run --frozen --no-sync --project F:\FPGA\hls4ml `
  python repro\hummingbird\host\m3_layer_cosim.py --dir build\repro\hummingbird\m3_qkv
uv run --frozen --no-sync --project F:\FPGA\hls4ml `
  python repro\hummingbird\host\m3_gemv_oproj.py --dir build\repro\hummingbird\m3_qkv --gemv-dir build\repro\hummingbird\gemv_qkv --behav
uv run --frozen --no-sync --project F:\FPGA\hls4ml `
  python repro\hummingbird\host\m3_gemv_ffn.py --dir build\repro\hummingbird\m3_qkv --gemv-dir build\repro\hummingbird\gemv_qkv --behav
```

### M3d: SPU blocks on real layer-0 data (2026-11-29)

Q16.16 RTL blocks, all checked in xsim against the float/host pipeline:

| Block | RTL | Real-data evidence |
|---|---|---|
| RMSNorm | `hb_rmsnorm.sv` | 4096 points × 4 cases; max ≤5 LSB Q16.16, cosine 1.0 |
| q/k norm + RoPE | `hb_norm_rope.sv` | 32 q + 8 k heads × 2 positions; q ≤160 LSB, k ≤3838 LSB, cosine 1.0 |
| SiLU | `hb_silu.sv` | 12,288 points × 2 cases; max 2 LSB, cosine 1.0 |
| scale + residual | `hb_scale_resid.sv` | o_proj 4096×32 and down 4096×96; max 1/2 LSB, cosine 1.0 |

`hb_scale_resid` keeps the g128 format: the host supplies a per-(o,g)
`scale_q = round(weight_scale * sx * 2^E)` and global `E`; the RTL computes
`(sum dot*scale_q) >>> (E-16) + residual_q16`. E was 49 for o_proj and 42/44
for down.

`m3_spu_layer.py` composes the RTL o_proj/down scale/residual dumps with the
existing RTL attention/GEMV path; the layer cosine remains 0.999965 /
0.999031 (max_abs 0.012665 / 0.267774). Boundary: q/k/v and gate/up GEMV were
not rerun with the RTL SPU activations. The SPU blocks are synthesised but
miss 3.333 ns (WNS -0.214 to -4.230 ns). This is block-level RTL plus a
composed layer check, not a single
integrated RTL layer, and there is no board/tok/s data.

Commands:

```powershell
uv run --frozen --no-sync --project F:\FPGA\hls4ml python repro\hummingbird\host\spu_rmsnorm.py
uv run --frozen --no-sync --project F:\FPGA\hls4ml python repro\hummingbird\host\spu_norm_rope.py
uv run --frozen --no-sync --project F:\FPGA\hls4ml python repro\hummingbird\host\spu_silu.py
uv run --frozen --no-sync --project F:\FPGA\hls4ml python repro\hummingbird\host\spu_scale_resid.py
uv run --frozen --no-sync --project F:\FPGA\hls4ml python repro\hummingbird\host\m3_spu_layer.py
```

### M3e: full layer-0 with RTL SPU activations (2026-11-29)

`m3_spu_full.py` replaces the host activations with the RTL SPU outputs for
the whole layer-0 path:

```text
RTL RMSNorm h -> hb_gemv q/k/v -> RTL q/k norm+RoPE -> RTL attention
-> hb_gemv o_proj -> RTL scale+residual -> RTL RMSNorm ffn
-> hb_gemv gate/up -> RTL scale+residual -> RTL SiLU -> RTL SwiGLU
-> hb_gemv down -> RTL scale+residual
```

| Check | case0 | case1 |
|---|---:|---:|
| q/k/v GEMV dots / mismatches | 196,608 / 0 | 196,608 / 0 |
| attention expected | 4096 / 4096, 0 mismatches | 4096 / 4096, 0 mismatches |
| o_proj scale+residual | 0 LSB | 0 LSB |
| gate / up scale+residual | 0 / 0 LSB | 0 / 0 LSB |
| down scale+residual | 0 LSB | 0 LSB |
| SwiGLU vs host | 4 LSB, cos 1.0 | 2 LSB, cos 1.0 |
| layer cosine | 0.999964 | 0.999032 |
| layer max_abs | 0.013977 | 0.267647 |

The INT q/k/v vectors differ from the old host vectors by 4089/4088 q,
1/0 k and 23/25 v LSBs because the GEMV input is now the RTL RMSNorm h; the
attention expected values were rebuilt from those new q/k/v and the RTL still
passes 8192/8192.  `hb_swiglu.sv` now performs the `silu(gate)*up` multiply in
RTL; the layer has no host activation math, only orchestration.

Boundary: this is a block-composed end-to-end co-sim, not one RTL top; no SPU
or layer synthesis was run; the 36-layer token loop and KV-cache scheduling
are below.  No board/tok/s data.

### Baremetal 36-layer dataflow skeleton (2026-11-29)

`repro/hummingbird/baremetal/` adds an executable Python/numpy model of the
36-layer decode loop with an INT8 KV cache:

- `Int8KVCache`: `[layer, kv_head, pos, dim]` int8 K/V plus per-position FP32
  scales; 4096-context capacity 311,427,072 B (288 MiB).
- `token_loop.py`: 36 layers per token, layer manifest, KV append/read and
  per-layer events; reuses the W4 dequant and RMSNorm/RoPE/SiLU/softmax.
- `dataflow.py`: per-token weights 3,581,411,328 B (3.335 GiB), KV
  311,427,072 B, double-buffered peak 510,484,480 B (0.475 GiB); fits 4 GiB;
  17.06 GB/s bandwidth-only estimate 4.0578 tok/s (estimate, not measured).
- `run_decode.py`: 2 tokens x 36 layers in 203.386 s; logits finite; vs the
  W4 reference top1 2/2, top5 5/5, cosine 0.999998 / 0.983172, max_abs
  0.030876 / 2.711906.
- `pl_abi.h` + `scheduler.cpp`: C++17 PS->PL job ABI and scheduler skeleton;
  72 layer events / 864 jobs for 2 tokens x 36 layers, byte-budget check;
  `g++ -std=c++17` compile and run exit 0. It emits the plan only.

Boundary: this is a host Python/numpy dataflow model plus a C++ control
skeleton, not deployed RTL or a bare-metal program; no PL execution, DMA
driver, board measurement or tok/s. It proves the 36-layer loop, INT8 KV
capacity/reads, 4 GiB residency and the job-plan shape, not hardware
performance.

## 8. Milestones and acceptance

| Milestone | Deliverable | Acceptance | Status |
|---|---|---|---|
| M0 | format + planner + tiny harness | tests pass; 8B plan fits 4 GB | done 2026-11-28 |
| M1 | packed real Qwen3-8B tensor pack | one tensor roundtrip; size within 1% | done 2026-11-28 |
| M2 | CPU reference token loop on packed weights | 2+ tokens, per-position finite logits, `kv_len` grows | done 2026-11-28 |
| M3 | RTL/host co-sim per layer | VPU/attention transactions match M2 | 2026-11-29: all 8 KV heads, 2 positions, 8192/8192 bit-exact; q/k/v + o_proj + FFN GEMV on RTL, 3,014,656/3,014,656 dots bit-exact; M3e full layer-0 with RTL SPU activations, attention 8192/8192, layer cosine 0.999964/0.999032; M3f RTL SwiGLU 4/2 LSB, layer unchanged |
| H36 | 36-layer INT8-KV dataflow model | 2 tokens, 36 layers, finite logits, match reference | done 2026-11-29: 203.386 s, top1 2/2, top5 5/5, cosine 0.999998/0.983172; Python/numpy, not deployed |
| M4 | board driver + SD streaming | tokens/s on ZCU102 | blocked, no board |

Phase 2A now has M0–M2 done and M3 covering all 8 KV heads, the q/k/v and
post-attention o_proj/FFN GEMV, M3d block-level RTL for norms/RoPE/SiLU/
scale+residual, M3e a full layer-0 co-sim using the RTL SPU activations
(attention 8192/8192, layer cosine 0.999964/0.999032), and M3f RTL SwiGLU
(4/2 LSB, layer unchanged).  H36 adds a 36-layer INT8-KV Python/numpy
dataflow model (2 tokens, top1 2/2), not deployed RTL/bare metal.  The full
36-layer RTL token loop and board driver remain undone; no 4.8 tok/s or
paper-level accuracy follows.

## 9. Decisions and remaining blockers

1. **Scope:** this pass now includes M3f RTL SwiGLU and H36 a 36-layer
   INT8-KV Python/numpy dataflow model; the latter is not deployed RTL/bare
   metal. The full 36-layer RTL token loop, PS/PL scheduling and DMA driver
   remain unscheduled; M4 needs the board. No performance claim is made.
2. **lm_head:** kept on host/PS and chunked; no PL lm_head.
3. **Quantization:** RTN W4 g128 with FP16 scales. GPTQ calibration is available
   as a project dependency but has no calibration data in this repo; not attempted.
4. **Tensor parallel:** out of scope. The current RTL is one attention head and
   one core; Megatron-style all-reduce is not implemented.
5. **Board:** unreachable. No SD streaming, XRT driver, or tok/s measurement.
