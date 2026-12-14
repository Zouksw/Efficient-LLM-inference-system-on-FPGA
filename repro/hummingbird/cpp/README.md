# Hummingbird 8B: standalone C++17 decode loop

This directory is a **host-side** numerical execution path for the 36-layer
Qwen3-8B Hummingbird W4 / INT8-KV decode model. It reads the same W4 tensors as
the Python host and bare-metal models, runs the two-token decode loop in plain
C++17, and compares its logits against one real
`repro/hummingbird/baremetal/token_loop.run_decode` call.

Boundary: **host C++ only.** It is not an RTL model, not a board driver, and
says nothing about ZCU102 throughput. All timings below are host wall time.

## Files

| File | Purpose |
| --- | --- |
| `export_model.py` | Exports layers, lm_head, embeddings and norms to the raw format; runs the Python reference once. |
| `hb_cpp.cpp` | Standalone C++17 token loop: RMSNorm, per-head RMSNorm, NeoX RoPE, GQA, softmax, SwiGLU, W4 GEMV with INT24 activations, INT8 KV, W4 lm_head. |
| `run.ps1` | Export (unless `-SkipExport`), build, run. |
| `README.md` | This file. |

Build output and exported data live under `build/repro/hummingbird/cpp/`:

```
build/repro/hummingbird/cpp/
  hb_cpp.exe
  cpp36.json
  data/
    format.json
    layer00.bin .. layer35.bin
    lm_head.bin
    embed_tokens.bin
    final_norm.f32
    python_ref.npz
    python_ref.json
    python_ref_logits.bin      # same logits, raw float32 for the C++ comparator
```

## Build and run

From `F:\FPGA` (PowerShell):

```powershell
# One shot: export (~4 GiB, minutes), compile, run, write cpp36.json
.\repro\hummingbird\cpp\run.ps1

# Reuse an existing export
.\repro\hummingbird\cpp\run.ps1 -SkipExport

# Only the C++ half, after a previous export
g++ -std=c++17 -O3 -march=native -o build\repro\hummingbird\cpp\hb_cpp.exe `
  repro\hummingbird\cpp\hb_cpp.cpp -lpsapi
build\repro\hummingbird\cpp\hb_cpp.exe `
  --data build\repro\hummingbird\cpp\data `
  --tokens 151643,151644 --layers 36 --ctx 8 `
  --out build\repro\hummingbird\cpp\cpp36.json
```

Export only (Python must go through `uv` on this host):

```powershell
uv run --frozen --no-sync --project F:\FPGA\hls4ml python `
  repro\hummingbird\cpp\export_model.py
```

`export_model.py` supports `--reuse-layers` (skip layer files whose size already
matches), `--skip-lm`, and `--skip-ref`.

## Numerical contract

`hb_cpp.cpp` reproduces `W4Tensor.linear` from `host/hb_format.py`:

1. Quantize the activation vector with one symmetric scale,
   `sx = max|x| / (2^23 - 1)`, `xq = clip(rint(x/sx), +-(2^23-1))` (round to
   nearest, ties to even).
2. For each group of 128 inputs, compute an exact `int64` dot of `xq` with the
   signed INT4 weights.
3. Multiply each group dot by its fp16 scale in fp32, accumulate the 32 groups
   in fp32, then multiply by `sx`.

The Python bare-metal reference (`token_loop.run_decode`) dequantizes the same
W4 weights to FP32 and uses FP32 matmuls, so C++ and Python differ only by the
INT24 activation quantization and fp32 accumulation order. They are expected to
agree far more closely than the 0.983 Python-vs-Q8_0-GGUF figure.

Attention, norms, RoPE, softmax and SwiGLU stay FP32; the KV cache is INT8 with
one fp32 scale per `(layer, kv_head, pos)`, dequantized when read.

## Raw format

All integers are little-endian. `format.json` records the same description.

### Layer file `layerNN.bin`

```
char   magic[8]        = "HBW4L01\0"
u32    version         = 1
u32    ntensors        = 7
i32    hidden
i32    head_dim
i32    q_heads
i32    kv_heads
u32    reserved

repeated 7 times, in this order:
  attn_q, attn_k, attn_v, attn_output, ffn_gate, ffn_up, ffn_down
  i32  n          output rows
  i32  k          input columns (original)
  i32  kp         padded input columns (multiple of 128)
  i32  group      = 128
  u64  qbytes     n * kp / 2
  u64  sbytes     n * (kp / 128) * 2
  u8   q[qbytes]  packed signed INT4; low nibble = even k, high nibble = odd k
  u8   scales[sbytes]  fp16, row-major [n, kp/128]

fp32 attn_norm[hidden]
fp32 ffn_norm[hidden]
fp32 attn_q_norm[head_dim]
fp32 attn_k_norm[head_dim]
```

### `lm_head.bin`

```
char magic[8] = "HBW4LM1\0"
u32  version, u32 n=151936, u32 k=4096, u32 kp=4096, u32 group=128
u64  qbytes, u64 sbytes
u8   q[qbytes], then u8 scales[sbytes]   # same W4 g128 layout as a layer tensor
```

The lm_head is `output.weight` quantized once with
`W4Tensor.from_float(row_chunk, 128)` in 2048-row chunks (quantization is
per row, so chunking is exact).

### `embed_tokens.bin`

```
char magic[8] = "HBW4EMB\0"
u32  count = 2, u32 hidden = 4096
i32  token[count]              # 151643, 151644
f32  row[count * hidden]       # Q8_0-decoded embedding rows
```

`final_norm.f32` is the raw fp32 `output_norm.weight`.

## Output

`cpp36.json` contains:

- `seconds`, `token_seconds`, `setup_seconds`, `layers`, `tokens`, `ctx`;
- `kv_len`, `kv_bytes` (allocated here at `ctx`), `kv_bytes_ctx4096`
  (same formula as `Int8KVCache` at the model's 4096 context);
- `logits_finite`, `peak_rss_mib`;
- per position: `top1`, `ref_top1`, `top1_match`, `top5`, `ref_top5`,
  `cosine`, `max_abs`, `mean_abs` against `python_ref_logits.bin`;
- `status`.

`CPP36_PASS` is printed (and exit code 0 returned) only when the run is
36 layers x 2 tokens, all logits are finite, both positions' top-1 match the
Python bare-metal reference, and `cosine[pos 0] >= 0.9999`.

## Results

Run recorded on this host (Windows, 32 hardware threads, data already
exported):

| item | value |
| --- | --- |
| build | `g++ -std=c++17 -O3 -march=native`, exit 0 |
| run | 36 layers x 2 tokens, `ctx=8`, 32 threads |
| C++ loop time | 12.66 s (pos0 4.72 s, pos1 7.94 s); setup ~1.1 s |
| peak RSS | 411.3 MiB (streams one 95 MiB layer; lm_head 306 MiB resident) |
| export | 3.64 GiB, 710 s including the Python reference (504 s) |
| logits finite | yes |
| top-1 pos0 / pos1 | 33975 / 198, both match Python |
| cosine pos0 | 0.999999129 ≥ 0.9999 |
| cosine pos1 | 0.999502710 |
| max_abs pos0 / pos1 | 0.01738 / 0.54678 |
| mean_abs pos0 / pos1 | 0.002668 / 0.08528 |
| acceptance | `CPP36_PASS`, exit 0 |

Per-layer hidden-state norms agree with the Python events to <= 1.5e-5 relative
on pos0 and reach 8.3e-3 relative on pos1 at layer 35 (starting at 1.6e-7).
The pos1 gap is amplification of fp32/INT24 ordering noise through a model
whose residual stream grows from norm ~14 to ~1033, not a layout difference:
KV INT8 bytes and RoPE frequencies were checked to be identical to the Python
side. `--debug` prints the per-layer norm for reproducing that comparison.

The KV cache here is allocated for `ctx=8`; the 311,427,072-byte figure in
`build/repro/hummingbird/baremetal/full36.json` is the same cache sized for the
model's native 4096 context and is reported separately as `kv_bytes_ctx4096`.

Not verified here: board/RTL throughput, and any KV length beyond `ctx=8`.

