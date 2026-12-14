# Hummingbird PL control plane — interface contract

Scope: the **control plane only** for the 36-layer x 2-token Hummingbird
prototype.  It schedules job descriptors, prefetches tiles with a two-buffer
AXI4 read master, publishes KV append records and attention read windows, and
aggregates job/event interrupts.  There is no compute datapath, no numerical
result, no mapped synthesis/power/timing run, and no board result in this lane.

Target part is the project part `xczu9eg-ffvb1156-2-e`; the simulator is
Vivado xsim 2026.1.  All modules are synthesizable SystemVerilog.  Testbenches
are simulation-only.

Conventions: `posedge clk`, active-low synchronous `rst_n`, 16-byte AXI beats.
Addresses are byte addresses in one 32-bit DDR window.

## 1. Files

| File | Role |
| --- | --- |
| `hb_pl_pkg.sv` | DDR map, per-layer tensor offsets, `kv_cache.py` address functions, scheduler byte/flag tables |
| `hb_dma_reader.sv` | descriptor-driven AXI4 read master, two ping-pong buffers |
| `hb_irq_ctrl.sv` | job/event counters, level IRQ, W1C, enable/mask |
| `hb_token_loop.sv` | 36 x 2 event walker, 12 descriptors/event, 8 KV records/event, window |
| `hb_pl_top.sv` | loop -> descriptor FIFO -> DMA -> completion queue -> IRQ |
| `tb/tb_axi_slave.sv` | deterministic AXI4 read slave for the testbenches |
| `tb/tb_dma.sv`, `tb/tb_irq.sv`, `tb/tb_token_loop.sv`, `tb/tb_pl_top.sv` | acceptance tests |
| `run_pl.ps1` | xvlog / xelab / xsim and report writer |

## 2. DDR map

The full 2-token walk fits below `2^32`, so descriptor and AXI addresses stay
32 bits.  Sizes are byte counts; the map is packed with 64-byte alignment
between regions.

| Region | Base | Size | End |
| --- | ---: | ---: | ---: |
| layer weights | 0 | 3,581,411,328 | 3,581,411,328 |
| K cache | 3,581,411,328 | 150,994,944 | 3,732,406,272 |
| V cache | 3,732,406,272 | 150,994,944 | 3,883,401,216 |
| K scales (fp32) | 3,883,401,216 | 4,718,592 | 3,888,119,808 |
| V scales (fp32) | 3,888,119,808 | 4,718,592 | 3,892,838,400 |
| activation scratch | 3,892,838,400 | 262,144 | 3,893,100,544 |

`3,893,100,544 < 2^32`.  The weights are 36 layers of 99,483,648 B.  The
per-layer tensor offsets are the w4 byte sizes used by `baremetal/`:

| Tensor | Offset in layer | Bytes |
| --- | ---: | ---: |
| attn_q | 0 | 8,650,752 |
| attn_k | 8,650,752 | 2,162,688 |
| attn_v | 10,813,440 | 2,162,688 |
| attn_output | 12,976,128 | 8,650,752 |
| ffn_gate | 21,626,880 | 25,952,256 |
| ffn_up | 47,579,136 | 25,952,256 |
| ffn_down | 73,531,392 | 25,952,256 |

The sum is 99,483,648 B.  Activation offsets are defined in `hb_pl_pkg.sv`;
they are a 256 KiB scratch area, not a second weight array.

## 3. Job descriptor

`hb_token_loop` emits a 128-bit descriptor.  `hb_pl_top` stores exactly these
bits in its FIFO.

```text
[3:0]     op
[9:4]     layer          (0..35)
[10]      token          (0..1, also the context position)
[42:11]   src            byte address
[74:43]   dst            byte address
[106:75]  bytes          scheduler byte budget (32-bit)
[114:107] flags
[127:115] tile           bytes to prefetch into the DMA buffer (13-bit)
```

`tile = min(bytes, TILE_BYTES)` and `TILE_BYTES <= BUF_BYTES`, a multiple of
16.  `bytes` is the scheduler budget; `tile` is only the control-plane
prefetch.  The rest of a large GEMV stream is datapath work and is **not**
modeled here.  The testbenches use `TILE_BYTES=64` so 864 descriptors move
3456 beats instead of gigabytes.

### Event and op order

One event is one `(token, layer)`.  Tokens are outer, layers inner, exactly as
`scheduler.cpp`: 72 events.  Each event emits 12 descriptors in enum order:

| # | Op | bytes | flags | src | dst |
| ---: | --- | ---: | ---: | --- | --- |
| 0 | RmsnormAttn | 16,384 | 0x31 | ACT.x | ACT.xn |
| 1 | QkvGemv | 99,483,648 | 0x12 | layer w + attn_q | ACT.q |
| 2 | QkNormRope | 20,480 | 0x31 | ACT.q | ACT.k |
| 3 | Attention | 4,325,376 | 0x14 | K window base | ACT.ctx |
| 4 | OprojGemv | 8,388,608 | 0x12 | layer w + attn_output | ACT.x |
| 5 | OprojScaleResid | 16,384 | 0x31 | ACT.ctx | ACT.x |
| 6 | RmsnormFfn | 16,384 | 0x31 | ACT.x | ACT.xn |
| 7 | GateUpGemv | 50,331,648 | 0x12 | layer w + ffn_gate | ACT.gate |
| 8 | GateUpScaleResid | 49,152 | 0x31 | ACT.gate | ACT.up |
| 9 | SwiGlu | 49,152 | 0x31 | ACT.gate | ACT.gate |
| 10 | DownGemv | 25,165,824 | 0x12 | layer w + ffn_down | ACT.down |
| 11 | DownScaleResid | 16,384 | 0x31 | ACT.down | ACT.x |

Byte counts are copied from `scheduler.cpp` (`kHidden`, `kLayerWeightBytes`,
etc.).  The attention `bytes` field is the scheduler's per-token budget
placeholder; the live read window is on the `win_*` port, not in the budget.

The KV append phase is issued after the first three descriptors
(RmsnormAttn, QkvGemv, QkNormRope) and before the Attention descriptor is
generated.  Descriptors 0..2 are drained from the two-entry descriptor ring
before the append handshake, so attention cannot be issued ahead of the append
record.  Intra-event compute completion is still modeled only by
`compute_done` at the top.

## 4. KV layout and read window

`baremetal/kv_cache.py` stores `k/v[layer, kv_head, pos, head_dim]` in C order,
plus one fp32 scale per `(layer, kv_head, pos)`.  With `index =
(layer*8 + head)*4096 + pos`:

```text
k_addr  = K_BASE  + index*128
v_addr  = V_BASE  + index*128
ks_addr = KS_BASE + index*4
vs_addr = VS_BASE + index*4
```

At `(layer=35, head=7, pos=4095)` the last K byte is `K_BASE + 150,994,943`
and the last scale byte is `KS_BASE + 4,718,591`.  The TB checks all 36*8
`pos=4095` entries and the head/layer strides (`524,288` and `4,194,304` for
K/V; `16,384` and `131,072` for scales), so a full `ctx=4096` cache cannot
alias.

At each event `hb_token_loop` presents eight parallel append records:
`kv_valid[7:0]`, `kv_ready`, `kv_we[7:0]`, `kv_layer`, `kv_pos`, and
`kv_{k,v,ks,vs}_addr[8*32-1:0]`.  `kv_len_bytes=128`, `kv_scale_bytes=4`.
A record is written on `kv_we[b]` (valid and ready).

The attention read window for the same event is:

```text
win_base_k  = K_BASE  + layer*4,194,304
win_base_v  = V_BASE  + layer*4,194,304
win_ks_base = KS_BASE + layer*131,072
win_vs_base = VS_BASE + layer*131,072
win_heads   = 8
win_head_stride       = 524,288   (4096*128)
win_scale_head_stride = 16,384    (4096*4)
win_positions         = pos + 1
win_len_bytes         = (pos+1)*128
win_scale_len_bytes   = (pos+1)*4
```

All four windows are checked against their regions, including the
`pos=4095` geometry.  The TB also checks that every one of the 576 appended
addresses is unique and inside its region.

## 5. `hb_dma_reader`

```systemverilog
module hb_dma_reader #(ADDR_W=32, BUF_BYTES=4096) (
  input  clk, rst_n,
  input  desc_valid, output desc_ready,
  input  [31:0] desc_src, desc_bytes,
  input  desc_buf,                       // 0 or 1
  output [1:0] buf_ready, buf_free,
  input  [1:0] buf_release,
  input  buf_rsel,
  input  [$clog2(BUF_BYTES/16)-1:0] buf_raddr,
  output [127:0] buf_rdata,          // 1-cycle read latency
  output irq, busy, done, done_buf,
  output [31:0] err_flags,
  output m_arvalid, input m_arready,
  output [31:0] m_araddr, output [7:0] m_arlen,
  output [2:0] m_arsize, output [1:0] m_arburst,
  input m_rvalid, output m_rready,
  input [127:0] m_rdata, input m_rlast
);
```

- One outstanding AR, INCR, 16-byte beats, `ARLEN = beats-1` (1..256).
- `buf_free[b] = !buf_ready[b] && !loading[b]`.  `desc_ready` is high only
  when the selected destination buffer is free, so a full or in-flight buffer
  is never overwritten.
- `buf_ready[b]` is set on the last accepted R beat and stays set until
  `buf_release[b]`.  Releasing a non-ready buffer raises `err_flags[2]` and is
  ignored.
- `buf_rsel`/`buf_raddr` -> registered `buf_rdata` is the consumer read port.
  It is a real RAM read so the buffers are not optimized away; `buf_rdata` is
  valid one cycle after the address.
- `irq` and `done` are one-cycle pulses per accepted descriptor; `done_buf` is
  its buffer.  Errored descriptors still pulse `irq`/`done` so software can
  count completions.
- `err_flags[0]`: length is zero, not a multiple of 16, or larger than
  `BUF_BYTES`.  `err_flags[1]`: R channel ended early or did not assert
  `rlast`.  Flags are sticky until reset.
- `BUF_BYTES` must be a multiple of 16 and at most 4096.

Overlap: after buffer A is full and unreleased, a descriptor for buffer B is
accepted and transfers while A is still held.  `tb_dma` checks B's data, then
rechecks A byte-for-byte, and only then releases A.

## 6. `hb_irq_ctrl`

```systemverilog
module hb_irq_ctrl (
  input clk, rst_n, job_done, event_done,
  input irq_enable, irq_mask_job, irq_mask_event,
  input w1c_job, w1c_event,
  output irq,
  output [31:0] job_count, event_count,
  output job_pending, event_pending
);
```

`job_done` and `event_done` are one-cycle pulses and increment independent
32-bit counters.  `irq` is level-sensitive:

```text
irq = irq_enable && ((job_count!=0 && !irq_mask_job) ||
                     (event_count!=0 && !irq_mask_event))
```

A W1C clears its source counter.  If a pulse lands in the same cycle as its
W1C, the counter reloads to 1, so the completion is not lost.  `tb_irq`
checks 72 event rising edges with the job source masked, 864 job pulses,
masked/disabled cases, three events before one clear, and the same-cycle
pulse/W1C case.

## 7. `hb_token_loop`

```systemverilog
module hb_token_loop #(LAYERS=36, TOKENS=2, TILE_BYTES=4096) (
  input clk, rst_n, start, event_done,
  output event_ready, busy, done, token_done,
  output job_valid, input job_ready,
  output [3:0] job_op, output [5:0] job_layer, output job_token,
  output [31:0] job_src, job_dst, job_bytes,
  output [7:0] job_flags, output [12:0] job_tile,
  output [9:0] job_index, output job_last,
  output [6:0] event_index, output event_valid,
  ... KV append and win_* ports as above ...
);
```

- `start` begins event 0.  Each event emits 12 descriptors, then pauses for
  the KV append after descriptor 2, then emits 3..11.
- A two-entry descriptor ring is filled ahead of the output.  `tb_token_loop`
  proves there is no `job_valid` bubble while a contiguous run is draining.
- `event_ready` is high only in `S_WAIT`.  The producer must pulse
  `event_done` there; pulses elsewhere are ignored.  `hb_pl_top` holds its
  completion pending until `event_ready`, so the handshake cannot be dropped.
- `token_done` pulses once after layer 35 of each token (2 pulses).  `done`
  pulses once after the second token.
- `job_index` is 0..863 in emission order; `job_last` marks index 11 of each
  event.
- `TILE_BYTES` must be a nonzero multiple of 16 and at most 4096.

## 8. `hb_pl_top`

```systemverilog
module hb_pl_top #(TILE_BYTES=4096, BUF_BYTES=4096, FIFO_DEPTH=4) (
  input clk, rst_n, start,
  output busy, done, token_done,
  output compute_req, compute_buf, input compute_done,
  output irq,
  input irq_enable, irq_mask_job, irq_mask_event,
  input w1c_job, w1c_event,
  output [31:0] irq_job_count, irq_event_count,
  input  buf_rsel, input [BUF_AW-1:0] buf_raddr, output [127:0] buf_rdata,
  ... AXI4 read master, KV append, win_*, events_done, jobs_done, dma_err ...
);
```

Data path: loop -> 128-bit descriptor FIFO -> DMA reader -> two-entry
completed-buffer queue -> compute model.  The DMA chooses buffer 0 whenever it
is free, otherwise buffer 1.  A completed buffer is pushed to the queue; the
top asserts `compute_req` with `compute_buf`, the TB drives `compute_done`,
and the top then pulses `buf_release` for that buffer.  The other buffer can
be loading during compute, which is the overlap checked in `tb_pl_top`.
`buf_rsel`, `buf_raddr`, and the registered `buf_rdata` expose the ping-pong
read port through the top so the buffers have a real consumer port.

The 12th completed job of an event sets `event_pending`; the top pulses
`event_done` to the loop only when `event_ready` is high.  That same pulse
increments `events_done` and the event IRQ counter.  `jobs_done` counts
compute completions (864).  `dma_err` exposes the DMA error flags, a
completed-queue overflow (bit 3), and a failed-descriptor flag (bit 4).

Constraints: the descriptor `tile` must be a valid DMA length and
`TILE_BYTES <= BUF_BYTES`.  Descriptor errors are counted and flagged, but
the top does not implement an abort/recovery sequence for a failed tile; the
token loop always emits valid tiles in this prototype.

## 9. Testbench acceptance

`run_pl.ps1` compiles all sources and runs four snapshots:

| Snapshot | PASS line |
| --- | --- |
| `tb_dma` | `TB_DMA_PASS checks=58 descriptors=14 overlap=1 integrity=1` |
| `tb_irq` | `TB_IRQ_PASS events=72 job_pulses=864 irq_edges=72 checks=380` |
| `tb_token_loop` | `TB_TOKEN_LOOP_PASS events=72 jobs=864 kv=576 checks=17787` |
| `tb_pl_top` | `TB_PL_TOP_PASS events=72 jobs=864 kv=576 irq=72 checks=10512` |

The top test checks 864 descriptors and 3456 payload words (4 beats each),
864 compute completions, 576 KV head records, 72 event IRQs, 72 rising IRQ
edges with the job source masked, 2 `token_done`, one `done`, and no
accepted descriptor targeting a ready buffer.

`build/repro/hummingbird/pl/pl_report.json` records the counts and PASS flags;
the script prints `PL_PASS events=72 jobs=864 kv=576 irq=72` only when all
four snapshots return 0 and their PASS lines match.

Run:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File F:\FPGA\repro\hummingbird\rtl\pl\run_pl.ps1
```

## 10. Boundary and unverified items

- **Not a datapath.**  No GEMV, attention, softmax, norm, RoPE, or KV write
  data path is implemented.  `compute_done` and the AXI slave payload are
  testbench models.
- **RTL elaboration only.**  `synth_design -rtl -top hb_pl_top` completed
  with 0 errors and printed `PL_RTL_ELAB_PASS` (see
  `build/repro/hummingbird/pl/synth_check.log`), but this lane has not run a
  mapped synthesis, timing, area, or power analysis.  `-d HB_SIM_BEHAV` is
  not used.
- **No board result.**  Nothing here was measured on the ZCU102.
- **Tile prefetch only.**  A descriptor's `tile` bytes are moved into the
  ping-pong buffer.  Streaming the remaining bytes of a 99 MB GEMV is outside
  this control plane.
- **No PS/PL ABI integration.**  The descriptor layout is documented here and
  in `hb_pl_pkg.sv`; `baremetal/pl_abi.h` is unchanged.  A future host driver
  must pack the same 128-bit record.
- **Error recovery.**  Length/protocol errors are flagged and counted;
  aborting an event or resynchronizing the walker is not implemented.
- **Inter-event dependency only.**  The top enforces "next event after
  `event_done`".  Intra-event compute ordering is the datapath's job; the
  control plane only orders descriptors and the KV append record.
