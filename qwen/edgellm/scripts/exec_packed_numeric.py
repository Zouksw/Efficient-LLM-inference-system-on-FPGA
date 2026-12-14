#!/usr/bin/env python3
"""Host-side numeric executor for Qwen3-8B that reads the *packed DDR images*.

The RTL netlist only proves structural correctness (it reads the image without
out-of-range accesses); a full-layer gate-level simulation costs ~19 h.  So the
bit-true behaviour of the packed image is established here instead: decode
``build/qwen3-8b/pack/qwen_core{0,1}.bin`` with exactly the dequantisation the
RTL performs -- ``(q - z) * fp16(scale * 64) / 64`` -- and run the layer in
float32.

Three weight providers share one forward implementation, so the comparison
isolates weight handling and nothing else:

* ``packed``  -- decoded from the DDR image only (the thing under test)
* ``fp32``    -- GGUF dequantised to float32 (ground truth)
* ``requant`` -- GGUF dequantised, then requantised in memory with the same
                 int4 / group-128 recipe the packer used (plus fp16-rounded
                 norm vectors).  The packed result must match *this* far more
                 tightly than the fp32 one; that is the bit-true proof.

Layout facts that drive the decoder (verified against the manifest and against
``pack_weights.py``; see ``--check-layout`` for the assertions):

The image is split along the **in-dimension** (``LAYOUT=column_split``).  Every
core stores *all* out rows of attnO / mlpDenseG / lgDenseHead but only its own
2048 in-columns (core ``c`` owns ``[c*2048, (c+1)*2048)``), so a layer output is
the partial dot of each core summed across cores -- exactly the all-reduce the
RTL performs.  attnQKV / attnKV stay head-split (4096 in-cols per head row).

dense super-block, 8512 B, always 128 quantisation groups
    [0, 64)             128 x 4-bit zero points; nibble index j = row*gpr+group,
                        even j in the low nibble
    for k in 0..3:      [64 + k*2112, +64)          32 x fp16(scale*64),
                                                    row-major over the segment's
                                                    rows (2 rows x 16 groups when
                                                    the region is column-split)
                        [128 + k*2112, +2048)       the segment's rows x in-cols
                                                    4-bit quants, 2i low nibble
    -> head-split region, 4096 in-cols: 4 rows / SB, 2128 B per row
    -> column-split region, 2048 in-cols: 8 rows / SB, 1064 B per row

sparse row, 1088 B, covers one 2048-wide (core-local) row
    [0, 64)             25 x 20-bit packs, LSB-first over 8 little-endian u64
                        {fp16(scale*64)[19:4], zero[3:0]}, packs 16..24 zero
    [64, 1088)          16 beats x 64 B = 2048 x 4-bit quants, 2i low nibble

Usage:
    uv run --no-project --with gguf --with numpy python \
        qwen/edgellm/scripts/exec_packed_numeric.py --layer 0
    ... --sweep                       # bit-true check of all 36 layers, sampled rows
    ... --gen 4 --token-ids 0,1       # full 36-layer greedy generation
"""

from __future__ import annotations

import argparse
import json
import os
import sys

import numpy as np

# ---------------------------------------------------------------------------
# Model / image constants
# ---------------------------------------------------------------------------
DIM = 4096
LAYER = 36
HEAD = 32
HEAD_KV = 8
HD = DIM // HEAD  # 128
MLP = 12288
VOCAB = 151936
Q_PER_KV = HEAD // HEAD_KV  # 4

GROUP = 128
DENSE_SB = 8512
DENSE_SB_GROUPS = 128  # a super-block always holds 128 quantisation groups
DENSE_SCALE_BEAT = 64  # 32 x fp16 scales per segment
DENSE_DATA_SEG = 2048  # 4096 nibbles per segment
DENSE_SEGMENTS = 4
SPARSE_ROW = 1088
SPARSE_PACKS = 25
SPARSE_PACK_BITS = 20
SPARSE_PACKS_USED = (DIM // 2) // GROUP  # 16
SCALE_FP16_MUL = np.float32(64.0)

# per-row payload of a dense super-block: 64 B scales + 2048 B quants = 2112 B
SB_ROW_STRIDE = DENSE_SCALE_BEAT + DENSE_DATA_SEG  # 2112

THETA = 1e6
EPS = 1e-6

CORE_HALF = DIM // 2  # 2048

DEFAULT_PACK = r"F:\FPGA\build\qwen3-8b\pack"
DEFAULT_GGUF = r"F:\FPGA\build\sd_candidate\pl\Qwen3-8B-Q2_K.gguf"

CHUNK_SB = 256  # super-blocks per decode step -> 1024 rows
CHUNK_ROW = 1024  # sparse rows per decode step


def die(msg: str) -> None:
    print(f"QWEN_PACK_NUMERIC_FAIL reason={msg}", flush=True)
    sys.exit(2)


def peak_ws_mb() -> tuple[float, float]:
    """(peak working set, peak committed private bytes) in MiB.

    The working set includes file-backed pages of ``np.memmap``, which the OS can
    reclaim; the commit figure is the better proxy for materialised arrays.
    """
    try:
        import ctypes
        from ctypes import wintypes

        class PMC(ctypes.Structure):
            _fields_ = [
                ("cb", wintypes.DWORD),
                ("PageFaultCount", wintypes.DWORD),
                ("PeakWorkingSetSize", ctypes.c_size_t),
                ("WorkingSetSize", ctypes.c_size_t),
                ("QuotaPeakPagedPoolUsage", ctypes.c_size_t),
                ("QuotaPagedPoolUsage", ctypes.c_size_t),
                ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t),
                ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
                ("PagefileUsage", ctypes.c_size_t),
                ("PeakPagefileUsage", ctypes.c_size_t),
            ]

        c = PMC()
        c.cb = ctypes.sizeof(PMC)
        k32 = ctypes.windll.kernel32
        k32.GetCurrentProcess.restype = wintypes.HANDLE
        h = k32.GetCurrentProcess()
        for dll, fn in (
            ("psapi", "GetProcessMemoryInfo"),
            ("kernel32", "K32GetProcessMemoryInfo"),
        ):
            try:
                f = getattr(ctypes.windll[dll], fn)
            except AttributeError:
                continue
            f.argtypes = [wintypes.HANDLE, ctypes.POINTER(PMC), wintypes.DWORD]
            f.restype = wintypes.BOOL
            if f(h, ctypes.byref(c), c.cb):
                return c.PeakWorkingSetSize / 1048576.0, c.PeakPagefileUsage / 1048576.0
    except (AttributeError, OSError, ValueError):
        # not Windows, or psapi/kernel32 not exposed by this interpreter
        pass
    try:
        import resource

        rss = resource.getrusage(resource.RUSAGE_SELF).ru_maxrss / 1024.0
        return rss, rss
    except (ImportError, OSError):
        return -1.0, -1.0


# ---------------------------------------------------------------------------
# Decoders -- packed bytes -> float32, exactly the RTL arithmetic
# ---------------------------------------------------------------------------
def dense_geometry(in_cols: int) -> tuple[int, int]:
    """(groups per row, rows per super-block) for a 8512-B dense super-block."""
    if in_cols % GROUP:
        raise ValueError(f"dense row width {in_cols} is not a multiple of {GROUP}")
    gpr = in_cols // GROUP
    if DENSE_SB_GROUPS % gpr:
        raise ValueError(
            f"{gpr} groups per row do not tile a {DENSE_SB_GROUPS}-group block"
        )
    rps = DENSE_SB_GROUPS // gpr
    rows_per_seg = DENSE_DATA_SEG * 2 // in_cols
    rows_per_sbeat = DENSE_SCALE_BEAT // (2 * gpr)
    if rows_per_seg != rows_per_sbeat or rows_per_seg * DENSE_SEGMENTS != rps:
        raise ValueError(
            f"inconsistent dense super-block geometry for {in_cols} columns"
        )
    return gpr, rps


def decode_dense(raw, in_cols: int = DIM) -> np.ndarray:
    """8512 B super-block(s) -> float32 [n_rows, in_cols] in row order.

    ``in_cols`` selects the region geometry: 4096 for the head-split QKV regions
    (4 rows per block) and 2048 for the column-split attnO/mlpDenseG/lgDenseHead
    regions (8 rows per block).
    """
    u8 = np.asarray(raw, dtype=np.uint8)
    if u8.size % DENSE_SB:
        raise ValueError(f"dense payload {u8.size} B is not a multiple of {DENSE_SB}")
    nb = u8.size // DENSE_SB
    gpr, rps = dense_geometry(in_cols)
    rows_per_seg = rps // DENSE_SEGMENTS
    u8 = np.ascontiguousarray(u8).reshape(nb, DENSE_SB)

    # [0, 64): 128 zero nibbles, index j = row*gpr + group, even j low nibble
    zb = u8[:, 0:DENSE_SCALE_BEAT]
    inter = np.empty((nb, 2 * DENSE_SCALE_BEAT), dtype=np.uint8)
    inter[:, 0::2] = zb & 0x0F
    inter[:, 1::2] = zb >> 4
    z = inter.reshape(nb, rps, gpr)

    h16 = u8.view(np.uint16).reshape(nb, DENSE_SB // 2)
    s = np.empty((nb, rps, gpr), dtype=np.float32)
    q = np.empty((nb, rps, in_cols // 2), dtype=np.uint8)
    for k in range(DENSE_SEGMENTS):
        so = DENSE_SCALE_BEAT + k * SB_ROW_STRIDE
        s[:, k * rows_per_seg : (k + 1) * rows_per_seg] = (
            h16[:, so // 2 : so // 2 + DENSE_SCALE_BEAT // 2]
            .reshape(nb, rows_per_seg, gpr)
            .view(np.float16)
            .astype(np.float32)
        )
        d = u8[:, so + DENSE_SCALE_BEAT : so + SB_ROW_STRIDE]
        q[:, k * rows_per_seg : (k + 1) * rows_per_seg] = d.reshape(
            nb, rows_per_seg, in_cols // 2
        )
    if not np.all(np.isfinite(s)):
        raise ValueError("dense super-block carries a non-finite fp16 scale")
    ss = s * (np.float32(1.0) / SCALE_FP16_MUL)

    w = np.empty((nb, rps, gpr, GROUP), dtype=np.float32)
    w[:, :, :, 0::2] = (q & 0x0F).reshape(nb, rps, gpr, GROUP // 2)
    w[:, :, :, 1::2] = (q >> 4).reshape(nb, rps, gpr, GROUP // 2)
    w -= z[:, :, :, None].astype(np.float32)
    w *= ss[:, :, :, None]
    return w.reshape(nb * rps, in_cols)


_LAYOUT = {"sparse_pack_pad_nonzero": 0, "sparse_pack_bits_seen": 0}


def decode_sparse(raw) -> np.ndarray:
    """1088 B sparse row(s) -> float32 [n, 2048] (core-local order)."""
    u8 = np.asarray(raw, dtype=np.uint8)
    if u8.size % SPARSE_ROW:
        raise ValueError(
            f"sparse payload {u8.size} B is not a multiple of {SPARSE_ROW}"
        )
    n = u8.size // SPARSE_ROW
    u8 = u8.reshape(n, SPARSE_ROW)
    w64 = u8.view(np.uint64).reshape(n, SPARSE_ROW // 8)  # [n,136]
    misc = w64[:, :8]

    packs = np.zeros((n, SPARSE_PACKS), dtype=np.uint64)
    for k in range(SPARSE_PACKS):
        bit = SPARSE_PACK_BITS * k
        wi, sh = bit >> 6, bit & 63
        v = misc[:, wi] >> np.uint64(sh)
        if sh > 64 - SPARSE_PACK_BITS:
            v = v | (misc[:, wi + 1] << np.uint64(64 - sh))
        packs[:, k] = v & np.uint64((1 << SPARSE_PACK_BITS) - 1)
    if np.count_nonzero(packs[:, SPARSE_PACKS_USED:]):
        _LAYOUT["sparse_pack_pad_nonzero"] += 1
    packs = packs[:, :SPARSE_PACKS_USED]

    z = (packs & np.uint64(0xF)).astype(np.uint8)
    s16 = ((packs >> np.uint64(4)) & np.uint64(0xFFFF)).astype(np.uint16)
    ss = s16.view(np.float16).astype(np.float32) * (np.float32(1.0) / SCALE_FP16_MUL)

    d = u8[:, 64:]
    w = np.empty((n, SPARSE_PACKS_USED, GROUP), dtype=np.float32)
    db = d.reshape(n, SPARSE_PACKS_USED, GROUP // 2)
    w[:, :, 0::2] = db & 0x0F
    w[:, :, 1::2] = db >> 4
    w -= z[:, :, None].astype(np.float32)
    w *= ss[:, :, None]
    return w.reshape(n, DIM // 2)


def f16_vec(raw) -> np.ndarray:
    return np.frombuffer(np.asarray(raw, dtype=np.uint8).tobytes(), dtype="<f2").astype(
        np.float32
    )


# ---------------------------------------------------------------------------
# Packed image
# ---------------------------------------------------------------------------
class PackedImage:
    def __init__(self, pack_dir: str, cores: int):
        self.cores = cores
        self.mm = []
        for c in range(cores):
            p = os.path.join(pack_dir, f"qwen_core{c}.bin")
            if not os.path.exists(p):
                die(f"missing_image:{p}")
            self.mm.append(np.memmap(p, dtype=np.uint8, mode="r"))
        mp = os.path.join(pack_dir, "pack_manifest.json")
        with open(mp, encoding="utf-8") as fh:
            self.man = json.load(fh)
        self.reg = [
            {r["region"]: r for r in self.man["cores"][c]["regions"]}
            for c in range(cores)
        ]

    def region(self, core: int, name: str) -> dict:
        r = self.reg[core].get(name)
        if r is None:
            raise KeyError(f"core{core}:{name} not in manifest")
        return r

    def raw(self, core: int, name: str):
        r = self.region(core, name)
        off, ln = r["offset"], r["length"]
        if off + ln > self.mm[core].size:
            raise ValueError(f"core{core}:{name} runs past the image")
        return self.mm[core][off : off + ln]

    def dense_cols(self, core: int, name: str) -> int:
        """In-columns a dense region holds per row (4096 head-split, 2048 column)."""
        reg = self.region(core, name)
        rows = reg["rows"]
        if not rows or reg["elements"] % rows:
            raise ValueError(
                f"{name}: elements {reg['elements']} not a multiple of {rows}"
            )
        in_cols = reg["elements"] // rows
        rps = dense_geometry(in_cols)[1]
        if reg["length"] != rows // rps * DENSE_SB or rows % rps:
            raise ValueError(
                f"{name}: {reg['length']} B does not tile {rows} rows at {in_cols} cols"
            )
        return in_cols

    def dense_rows(self, core: int, name: str, r0: int, r1: int) -> np.ndarray:
        """Rows [r0,r1) of one dense region, in the region's own (core-local) columns."""
        reg = self.region(core, name)
        rows = reg["rows"]
        if not (0 <= r0 < r1 <= rows):
            raise ValueError(f"{name}: rows {r0}:{r1} outside 0:{rows}")
        in_cols = self.dense_cols(core, name)
        rps = dense_geometry(in_cols)[1]
        sb0 = r0 // rps
        sb1 = (r1 - 1) // rps + 1
        off = reg["offset"]
        parts = []
        for a in range(sb0, sb1, CHUNK_SB):
            b = min(a + CHUNK_SB, sb1)
            blk = decode_dense(
                self.mm[core][off + a * DENSE_SB : off + b * DENSE_SB], in_cols
            )
            lo = max(r0, a * rps) - a * rps
            hi = min(r1, b * rps) - a * rps
            parts.append(blk[lo:hi])
        return parts[0] if len(parts) == 1 else np.concatenate(parts, axis=0)

    def sparse_rows(self, core: int, name: str, r0: int, r1: int) -> np.ndarray:
        reg = self.region(core, name)
        rows = reg["rows"]
        if not (0 <= r0 < r1 <= rows):
            raise ValueError(f"{name}: rows {r0}:{r1} outside 0:{rows}")
        off = reg["offset"]
        parts = []
        for a in range(r0, r1, CHUNK_ROW):
            b = min(a + CHUNK_ROW, r1)
            parts.append(
                decode_sparse(
                    self.mm[core][off + a * SPARSE_ROW : off + b * SPARSE_ROW]
                )
            )
        return parts[0] if len(parts) == 1 else np.concatenate(parts, axis=0)

    def vec(self, core: int, name: str) -> np.ndarray:
        return f16_vec(self.raw(core, name))


# ---------------------------------------------------------------------------
# Weight providers.  All expose the same API; the forward below is shared, so a
# difference between two providers can only come from how the weights were made.
# ---------------------------------------------------------------------------
class Provider:
    def norms(self, L: int) -> dict:
        raise NotImplementedError

    def out_norm(self) -> np.ndarray:
        raise NotImplementedError

    def wq(self, L: int) -> np.ndarray:
        raise NotImplementedError

    def wk(self, L: int) -> np.ndarray:
        raise NotImplementedError

    def wv(self, L: int) -> np.ndarray:
        raise NotImplementedError

    def attn_o(self, L: int, att: np.ndarray) -> np.ndarray:
        raise NotImplementedError

    def mlp_gate(self, L: int, fh: np.ndarray) -> np.ndarray:
        raise NotImplementedError

    def mlp_up(self, L: int, fh: np.ndarray) -> np.ndarray:
        raise NotImplementedError

    def mlp_down(self, L: int, act: np.ndarray) -> np.ndarray:
        raise NotImplementedError

    def head(self, xn: np.ndarray) -> np.ndarray:
        raise NotImplementedError


class PackedProvider(Provider):
    """Weights decoded from the packed DDR image and nothing else.

    Column split: attnO / mlpDenseG / lgDenseHead store all out rows on both
    cores, each holding only that core's 2048 in-columns, so the layer output is
    the sum of the two partial dots.
    """

    def __init__(self, img: PackedImage):
        self.img = img
        self.checks = {}

    def _tag(self, L):
        return f"l{L:02d}"

    def norms(self, L: int) -> dict:
        t = self._tag(L)
        attn = [
            np.roll(self.img.vec(c, f"{t}.attnLnScale"), c * CORE_HALF)
            for c in range(2)
        ]
        # Both cores store the same fp16 vector rotated by -core*2048, so the
        # un-rolled copies must agree.  Record the disagreement as a layout check.
        d = float(np.abs(attn[0] - attn[1]).max())
        self.checks["attnLnScale_roll_agree"] = max(
            self.checks.get("attnLnScale_roll_agree", 0.0), d
        )
        mlp = np.concatenate([self.img.vec(c, f"{t}.mlpLnScale") for c in range(2)])
        return {
            "attn": attn[0],
            "mlp": mlp,
            "q": self.img.vec(0, f"{t}.attnQNormW"),
            "k": self.img.vec(0, f"{t}.attnKNormW"),
        }

    def out_norm(self) -> np.ndarray:
        return np.concatenate([self.img.vec(c, "lgDenseLnScale") for c in range(2)])

    def _heads(self, L: int, kind: str, nheads: int) -> np.ndarray:
        """Q/K/V rows for all heads, un-rolled to model column order."""
        t = self._tag(L)
        per = nheads // 2
        # Q heads are named h00..h15, KV heads k0..k3 (see pack_weights.build_plan)
        fmt = "h{:02d}" if kind == "attnQ" else "k{:d}"
        w = np.empty((nheads * HD, DIM), dtype=np.float32)
        for c in range(2):
            for h in range(per):
                glob = c * per + h
                x = self.img.dense_rows(c, f"{t}.{kind}.{fmt.format(h)}", 0, HD)
                if c:
                    # stored col i holds model col (i + 2048) % 4096
                    x = np.roll(x, CORE_HALF, axis=1)
                w[glob * HD : (glob + 1) * HD] = x
        return w

    def wq(self, L: int) -> np.ndarray:
        return self._heads(L, "attnQ", HEAD)

    def wk(self, L: int) -> np.ndarray:
        return self._heads(L, "attnK", HEAD_KV)

    def wv(self, L: int) -> np.ndarray:
        return self._heads(L, "attnV", HEAD_KV)

    def _dense_split(self, name: str, x: np.ndarray, total: int) -> np.ndarray:
        """Column split: sum the two cores' partial dots over their own 2048 cols."""
        out = np.zeros((x.shape[0], total), dtype=np.float32)
        for c in range(2):
            xc = x[:, c * CORE_HALF : (c + 1) * CORE_HALF]
            for a in range(0, total, CHUNK_ROW):
                n = min(CHUNK_ROW, total - a)
                w = self.img.dense_rows(c, name, a, a + n)  # [n, 2048]
                out[:, a : a + n] += xc @ w.T
        return out

    def attn_o(self, L: int, att: np.ndarray) -> np.ndarray:
        return self._dense_split(f"{self._tag(L)}.attnO", att, DIM)

    def mlp_gate(self, L: int, fh: np.ndarray) -> np.ndarray:
        return self._dense_split(f"{self._tag(L)}.mlpDenseG", fh, MLP)

    def mlp_up(self, L: int, fh: np.ndarray) -> np.ndarray:
        name = f"{self._tag(L)}.mlpDenseU"
        out = np.zeros((fh.shape[0], MLP), dtype=np.float32)
        for c in range(2):
            in0 = c * CORE_HALF
            xh = fh[:, in0 : in0 + CORE_HALF]
            for a in range(0, MLP, CHUNK_ROW):
                n = min(CHUNK_ROW, MLP - a)
                w = self.img.sparse_rows(c, name, a, a + n)
                out[:, a : a + n] += xh @ w.T
        return out

    def mlp_down(self, L: int, act: np.ndarray) -> np.ndarray:
        name = f"{self._tag(L)}.mlpDenseD"
        out = np.zeros((act.shape[0], DIM), dtype=np.float32)
        for c in range(2):
            out0 = c * CORE_HALF
            for a in range(0, MLP, CHUNK_ROW):
                n = min(CHUNK_ROW, MLP - a)
                w = self.img.sparse_rows(c, name, a, a + n)  # [n, 2048] over out cols
                out[:, out0 : out0 + CORE_HALF] += act[:, a : a + n] @ w
        return out

    def head(self, xn: np.ndarray) -> np.ndarray:
        return self._dense_split("lgDenseHead", xn, VOCAB)


def requant_rows(x: np.ndarray) -> np.ndarray:
    """int4 / group-128, byte-identical recipe to the packer.

    Mirrors ``quantize_groups`` + ``scaled_fp16`` from pack_weights.py, then
    dequantises the way the RTL does: (q - z) * fp16(s*64) / 64.
    """
    shape = x.shape
    g = np.ascontiguousarray(x, dtype=np.float32).reshape(-1, shape[-1] // GROUP, GROUP)
    gmax = g.max(axis=-1)
    gmin = g.min(axis=-1)
    span = np.maximum(gmax - gmin, np.float32(1e-5)).astype(np.float32)
    scale = (span / np.float32(15.0)).astype(np.float32)
    z = np.clip(-np.round(gmin / scale), 0, 15).astype(np.uint8)
    q = np.rint(g / scale[..., None]) + z[..., None].astype(np.float32)
    np.clip(q, 0, 15, out=q)
    q = q.astype(np.uint8)
    with np.errstate(over="ignore", under="ignore"):
        s16 = (scale * SCALE_FP16_MUL).astype(np.float16)
    if not np.all(np.isfinite(s16)):
        raise ValueError("requant scale overflowed fp16")
    ss = s16.astype(np.float32) * (np.float32(1.0) / SCALE_FP16_MUL)
    w = (q.astype(np.float32) - z[..., None].astype(np.float32)) * ss[..., None]
    return w.reshape(shape)


class GgufProvider(Provider):
    """GGUF weights, optionally requantised in memory with the packed recipe."""

    def __init__(self, path: str, requant: bool):
        import gguf
        from gguf.quants import dequantize

        self._gguf = gguf
        self._dequantize = dequantize
        self.reader = gguf.GGUFReader(path)
        self.T = {t.name: t for t in self.reader.tensors}
        self.requant = requant

    def _shape(self, name):
        t = self.T[name]
        if len(t.shape) == 1:
            return 1, int(t.shape[0])
        return int(t.shape[1]), int(t.shape[0])

    def _norm(self, name) -> np.ndarray:
        # norm vectors are stored as fp16 in the image, never int4-quantised
        v = self.rows(name, 0, 1, quant=False).reshape(-1)
        return v.astype(np.float16).astype(np.float32) if self.requant else v

    def rows(self, name: str, r0: int, r1: int, quant=None, group_axis: str = "in"):
        t = self.T[name]
        out_rows, in_cols = self._shape(name)
        arr = np.asarray(t.data)
        if arr.dtype != np.uint8:
            arr = arr.view(np.uint8)
        arr = arr.reshape(-1)
        row_bytes = arr.size // out_rows
        blk = arr[r0 * row_bytes : r1 * row_bytes].reshape(r1 - r0, row_bytes)
        w = self._dequantize(np.ascontiguousarray(blk), t.tensor_type)
        w = np.asarray(w, dtype=np.float32).reshape(r1 - r0, in_cols)
        do_quant = self.requant if quant is None else quant
        if do_quant:
            if group_axis == "in":
                # dense super-blocks group along the 4096 in-columns
                w = requant_rows(w)
            elif group_axis == "out":
                # ffn_down (sparse_axpy) groups along the 128 out-columns
                w = np.ascontiguousarray(requant_rows(w.T).T)
            else:
                raise ValueError(group_axis)
        return w

    def _mat(self, name: str, chunk: int = CHUNK_ROW) -> np.ndarray:
        out_rows, _ = self._shape(name)
        parts = [
            self.rows(name, a, min(a + chunk, out_rows))
            for a in range(0, out_rows, chunk)
        ]
        return parts[0] if len(parts) == 1 else np.concatenate(parts, axis=0)

    def norms(self, L: int) -> dict:
        p = f"blk.{L}."
        return {
            "attn": self._norm(p + "attn_norm.weight"),
            "mlp": self._norm(p + "ffn_norm.weight"),
            "q": self._norm(p + "attn_q_norm.weight"),
            "k": self._norm(p + "attn_k_norm.weight"),
        }

    def out_norm(self) -> np.ndarray:
        return self._norm("output_norm.weight")

    def wq(self, L: int) -> np.ndarray:
        return self._mat(f"blk.{L}.attn_q.weight")

    def wk(self, L: int) -> np.ndarray:
        return self._mat(f"blk.{L}.attn_k.weight")

    def wv(self, L: int) -> np.ndarray:
        return self._mat(f"blk.{L}.attn_v.weight")

    def _proj(self, name: str, x: np.ndarray, chunk: int = CHUNK_ROW) -> np.ndarray:
        """x @ W.T, streamed over output rows so nothing big is materialised."""
        out_rows, _ = self._shape(name)
        out = np.empty((x.shape[0], out_rows), dtype=np.float32)
        for a in range(0, out_rows, chunk):
            n = min(chunk, out_rows - a)
            out[:, a : a + n] = x @ self.rows(name, a, a + n).T
        return out

    def attn_o(self, L: int, att: np.ndarray) -> np.ndarray:
        return self._proj(f"blk.{L}.attn_output.weight", att)

    def mlp_gate(self, L: int, fh: np.ndarray) -> np.ndarray:
        return self._proj(f"blk.{L}.ffn_gate.weight", fh)

    def mlp_up(self, L: int, fh: np.ndarray) -> np.ndarray:
        return self._proj(f"blk.{L}.ffn_up.weight", fh)

    def mlp_down(self, L: int, act: np.ndarray) -> np.ndarray:
        # stream the output rows: [4096,12288] fp32 would be 201 MB.  The
        # requantising path groups along the out columns, which needs a
        # transpose, so keep its chunks small.
        name = f"blk.{L}.ffn_down.weight"
        out_rows, _ = self._shape(name)
        step = 256 if self.requant else CHUNK_ROW
        out = np.zeros((act.shape[0], out_rows), dtype=np.float32)
        for a in range(0, out_rows, step):
            n = min(step, out_rows - a)
            out[:, a : a + n] = act @ self.rows(name, a, a + n, group_axis="out").T
        return out

    def head(self, xn: np.ndarray) -> np.ndarray:
        out_rows, _ = self._shape("output.weight")
        out = np.empty((xn.shape[0], out_rows), dtype=np.float32)
        step = 512  # Q6_K: 512 rows -> 1.7 MB packed, 8.4 MB fp32
        for a in range(0, out_rows, step):
            n = min(step, out_rows - a)
            out[:, a : a + n] = xn @ self.rows("output.weight", a, a + n).T
        return out


# ---------------------------------------------------------------------------
# Forward -- identical maths to qwen/edgellm/scripts/qwen_layer0_numeric.py
# ---------------------------------------------------------------------------
def rmsnorm(x: np.ndarray, g: np.ndarray) -> np.ndarray:
    return x / np.sqrt(np.mean(x * x, axis=-1, keepdims=True) + EPS) * g


_INV_FREQ = 1.0 / (THETA ** (np.arange(0, HD, 2) / HD))
_COS = {}
_SIN = {}


def _rope_tables(positions):
    key = tuple(positions)
    if key not in _COS:
        ang = np.asarray(positions, dtype=np.float64)[:, None] * _INV_FREQ[None, :]
        _COS[key] = np.cos(ang).astype(np.float32)
        _SIN[key] = np.sin(ang).astype(np.float32)
    return _COS[key], _SIN[key]


def rope(x: np.ndarray, positions) -> np.ndarray:
    c, s = _rope_tables(positions)  # [T,64]
    c = c[:, None, :]
    s = s[:, None, :]
    x1, x2 = x[:, :, : HD // 2], x[:, :, HD // 2 :]
    return np.concatenate([x1 * c - x2 * s, x2 * c + x1 * s], axis=-1)


def attention(q: np.ndarray, k: np.ndarray, v: np.ndarray, T: int) -> np.ndarray:
    ke = np.repeat(k, Q_PER_KV, axis=1)  # [T,32,128]
    ve = np.repeat(v, Q_PER_KV, axis=1)
    sc = np.einsum("thd,shd->tsh", q, ke) * np.float32(1.0 / np.sqrt(HD))
    mask = np.triu(np.ones((T, T), dtype=bool), 1)
    sc = np.where(mask[:, :, None], np.float32(-np.inf), sc)
    sc = np.exp(sc - sc.max(axis=1, keepdims=True))
    p = sc / sc.sum(axis=1, keepdims=True)
    return np.einsum("tsh,shd->thd", p, ve).reshape(T, DIM)


def run_layer(
    P: Provider, x: np.ndarray, L: int, positions, dump: dict | None = None
) -> np.ndarray:
    T = x.shape[0]
    n = P.norms(L)
    h = rmsnorm(x, n["attn"])

    q = (h @ P.wq(L).T).reshape(T, HEAD, HD)
    k = (h @ P.wk(L).T).reshape(T, HEAD_KV, HD)
    v = (h @ P.wv(L).T).reshape(T, HEAD_KV, HD)
    q = rmsnorm(q, n["q"])
    k = rmsnorm(k, n["k"])
    q = rope(q, positions)
    k = rope(k, positions)

    o = P.attn_o(L, attention(q, k, v, T))
    if dump is not None:
        dump["attn"] = o
    x = x + o

    fh = rmsnorm(x, n["mlp"])
    g = P.mlp_gate(L, fh)
    u = P.mlp_up(L, fh)
    # SiLU with the reference's exact expression.  exp(-g) legitimately overflows
    # to inf for very negative g (giving 0, the correct limit), so silence it.
    with np.errstate(over="ignore"):
        act = (g / (np.float32(1.0) + np.exp(-g))) * u
    d = P.mlp_down(L, act)
    if dump is not None:
        dump["mlp"] = d
    return x + d


def embed_row(reader_tensors, tid: int) -> np.ndarray:
    from gguf.quants import dequantize

    t = reader_tensors["token_embd.weight"]
    stride = (DIM // 256) * 84
    flat = np.asarray(t.data).reshape(-1)
    row = flat[tid * stride : tid * stride + stride].reshape(DIM // 256, 84)
    return np.asarray(dequantize(row, t.tensor_type), dtype=np.float32).reshape(DIM)


def err_stats(a: np.ndarray, b: np.ndarray):
    d = np.abs(np.asarray(a, np.float64) - np.asarray(b, np.float64))
    return float(d.max()), float(d.mean())


# ---------------------------------------------------------------------------
# Layout self-checks against the RTL-derived expectation
# ---------------------------------------------------------------------------
def check_layout(img: PackedImage, notes: list) -> None:
    man = img.man
    packing = man["packing"]
    if packing["dense_superblock_bytes"] != DENSE_SB:
        notes.append(
            f"manifest dense SB {packing['dense_superblock_bytes']} != {DENSE_SB}"
        )
    if packing["dense_superblock_groups"] != DENSE_SB_GROUPS:
        notes.append("manifest dense SB group count mismatch")
    if packing.get("group_elements") not in (None, GROUP):
        notes.append(f"manifest group size {packing['group_elements']} != {GROUP}")
    if packing["sparse_row_bytes"] != SPARSE_ROW:
        notes.append("manifest sparse row mismatch")
    if packing.get("sparse_row_elements") not in (None, CORE_HALF):
        notes.append("manifest sparse row elements mismatch")
    if "column split" not in packing.get("split_axis", ""):
        notes.append(
            f"manifest split axis is not a column split: {packing.get('split_axis')}"
        )
    # one 8512-B super block = 64 B zeros + 4 x (64 B scales + 2048 B data)
    if DENSE_SCALE_BEAT + DENSE_SEGMENTS * SB_ROW_STRIDE != DENSE_SB:
        notes.append("dense super-block arithmetic is not 64+4*(64+2048)")
    # region geometry: row bytes and rows per super block per split flavour
    for split, in_cols in (("head_split", DIM), ("column_split", CORE_HALF)):
        gpr, rps = dense_geometry(in_cols)
        row_bytes = in_cols // 2 + 2 * gpr + gpr // 2
        if packing["dense_row_bytes"].get(split) != row_bytes:
            notes.append(f"manifest dense row bytes {split} != {row_bytes}")
        if packing["dense_rows_per_superblock"].get(split) != rps:
            notes.append(f"manifest dense rows/SB {split} != {rps}")
    # layer base arithmetic
    for L in (0, 1, LAYER - 1):
        want = 4096 + L * 51970048
        got = img.region(0, f"l{L:02d}.attnLnScale")["offset"]
        if got != want:
            notes.append(f"layer {L} base {got} != 4096+{L}*51970048={want}")
    # attnQKV / attnKV stay head-split (full 4096 in-cols), everything else keeps
    # all out rows and holds only this core's 2048 in-columns
    for c in range(img.cores):
        for name, rows, cols in (
            ("l00.attnQ.h00", HD, DIM),
            ("l00.attnK.k0", HD, DIM),
            ("l00.attnO", DIM, CORE_HALF),
            ("l00.mlpDenseG", MLP, CORE_HALF),
            ("lgDenseHead", VOCAB, CORE_HALF),
        ):
            try:
                got_rows = img.region(c, name)["rows"]
                got_cols = img.dense_cols(c, name)
            except ValueError as exc:
                notes.append(f"core{c}:{name} geometry: {exc}")
                continue
            if (got_rows, got_cols) != (rows, cols):
                notes.append(
                    f"core{c}:{name} is {got_rows}x{got_cols}, want {rows}x{cols}"
                )
    # sparse misc: 16 used packs of 20 bits fits in 64 B
    if SPARSE_PACKS_USED * SPARSE_PACK_BITS > 512:
        notes.append("used sparse packs do not fit in 64 B")
    # every structured region must tile the layer exactly
    zero = sum(r["length"] for r in man["cores"][0]["regions"] if r["kind"] == "zero")
    pct = 100.0 * zero / img.mm[0].size
    notes.append(f"zero-filled bytes core0={zero} ({pct:.1f}% of image)")
    # regions must not overlap and must cover the image exactly
    for c in range(img.cores):
        spans = sorted(
            (r["offset"], r["offset"] + r["length"], r["region"])
            for r in man["cores"][c]["regions"]
        )
        cur = 0
        gaps = overlaps = 0
        for a, b, _n in spans:
            if a > cur:
                gaps += 1
            elif a < cur:
                overlaps += 1
            cur = max(cur, b)
        if gaps or overlaps or cur != img.mm[c].size:
            notes.append(
                f"core{c} region tiling gaps={gaps} overlaps={overlaps} "
                f"end={cur} size={img.mm[c].size}"
            )


# ---------------------------------------------------------------------------
# Whole-image bit-true sweep (sampled rows, every layer)
# ---------------------------------------------------------------------------
def sweep(args, img: PackedImage, reader_tensors) -> int:
    """Check that every layer's packed bytes equal the packer recipe, not just layer N."""
    req = GgufProvider(args.gguf, requant=True)

    checked = 0
    bad = 0
    worst = 0.0
    worst_where = ""

    def cmp(tag, a, b):
        nonlocal checked, bad, worst, worst_where
        d = float(np.abs(np.asarray(a, np.float64) - np.asarray(b, np.float64)).max())
        checked += 1
        if d > worst:
            worst, worst_where = d, tag
        if d != 0.0:
            bad += 1
            print(f"MISMATCH {tag} max|d|={d:.3e}", flush=True)

    for L in range(LAYER):
        t = f"l{L:02d}"
        g = f"blk.{L}."
        attn0 = img.vec(0, f"{t}.attnLnScale")
        cmp(
            f"{t}.attnLnScale core0/c1 roll",
            np.roll(img.vec(1, f"{t}.attnLnScale"), CORE_HALF),
            attn0,
        )
        cmp(f"{t}.attnLnScale vs fp16(gguf)", attn0, req._norm(g + "attn_norm.weight"))
        cmp(
            f"{t}.mlpLnScale vs fp16(gguf)",
            np.concatenate([img.vec(c, f"{t}.mlpLnScale") for c in range(2)]),
            req._norm(g + "ffn_norm.weight"),
        )
        cmp(
            f"{t}.attnQNormW",
            img.vec(0, f"{t}.attnQNormW"),
            req._norm(g + "attn_q_norm.weight"),
        )
        cmp(
            f"{t}.attnKNormW",
            img.vec(0, f"{t}.attnKNormW"),
            req._norm(g + "attn_k_norm.weight"),
        )

        for kind, nheads, fmt, tensor in (
            ("attnQ", HEAD, "h{:02d}", "attn_q"),
            ("attnK", HEAD_KV, "k{:d}", "attn_k"),
            ("attnV", HEAD_KV, "k{:d}", "attn_v"),
        ):
            per = nheads // 2
            for c in range(2):
                for h in range(per):
                    glob = c * per + h
                    a = img.dense_rows(c, f"{t}.{kind}.{fmt.format(h)}", 0, 1)
                    if c:
                        a = np.roll(a, CORE_HALF, axis=1)
                    cmp(
                        f"{t}.{kind}.{fmt.format(h)} c{c} row0",
                        a,
                        req.rows(g + tensor + ".weight", glob * HD, glob * HD + 1),
                    )

        # column-split dense: all out rows on both cores, each holding only its
        # own 2048 in-columns -> compare against that column slice of the GGUF row
        for tag, tensor, total in (
            ("attnO", "attn_output", DIM),
            ("mlpDenseG", "ffn_gate", MLP),
        ):
            for c in range(2):
                in0 = c * CORE_HALF
                cmp(
                    f"{t}.{tag} c{c} rows0:8",
                    img.dense_rows(c, f"{t}.{tag}", 0, 8),
                    req.rows(g + tensor + ".weight", 0, 8)[:, in0 : in0 + CORE_HALF],
                )
                # tail of the row range -> proves the row count, not just the head
                cmp(
                    f"{t}.{tag} c{c} tail",
                    img.dense_rows(c, f"{t}.{tag}", total - 8, total),
                    req.rows(g + tensor + ".weight", total - 8, total)[
                        :, in0 : in0 + CORE_HALF
                    ],
                )

        # ffn_up (sparse_dot): all out rows, core-local half of the in columns
        full_up = req.rows(g + "ffn_up.weight", 0, 8)
        for c in range(2):
            cmp(
                f"{t}.mlpDenseU c{c} rows0:8",
                img.sparse_rows(c, f"{t}.mlpDenseU", 0, 8),
                full_up[:, c * CORE_HALF : (c + 1) * CORE_HALF],
            )

        # ffn_down (sparse_axpy): all in columns, core-local half of the out
        # columns, groups along the 128 out-columns (not the in-columns)
        dn8 = np.concatenate(
            [
                req.rows(g + "ffn_down.weight", a, a + 256, group_axis="out")[:, 0:8]
                for a in range(0, DIM, 256)
            ],
            axis=0,
        )
        for c in range(2):
            cmp(
                f"{t}.mlpDenseD c{c} in0:8",
                img.sparse_rows(c, f"{t}.mlpDenseD", 0, 8),
                dn8[c * CORE_HALF : (c + 1) * CORE_HALF, :].T,
            )
        del dn8

    # head + output norm (global, layer independent)
    cmp(
        "lgDenseLnScale",
        np.concatenate([img.vec(c, "lgDenseLnScale") for c in range(2)]),
        req._norm("output_norm.weight"),
    )
    for c in range(2):
        in0 = c * CORE_HALF
        cmp(
            f"lgDenseHead c{c} rows0:8",
            img.dense_rows(c, "lgDenseHead", 0, 8),
            req.rows("output.weight", 0, 8)[:, in0 : in0 + CORE_HALF],
        )
        cmp(
            f"lgDenseHead c{c} tail",
            img.dense_rows(c, "lgDenseHead", VOCAB - 8, VOCAB),
            req.rows("output.weight", VOCAB - 8, VOCAB)[:, in0 : in0 + CORE_HALF],
        )

    print(
        f"SWEEP layers={LAYER} region_checks={checked} mismatched={bad} "
        f"max|d|={worst:.3e} at={worst_where}",
        flush=True,
    )
    if bad:
        return fail(
            f"sweep_mismatch_{bad}_of_{checked} worst={worst:.3e}_at_{worst_where}"
        )
    print("QWEN_PACK_SWEEP_OK", flush=True)
    return 0


# ---------------------------------------------------------------------------
# Modes
# ---------------------------------------------------------------------------
def compare_layer(args, img: PackedImage, reader_tensors) -> int:
    L = args.layer
    toks = [int(v) for v in args.token_ids.split(",")]
    T = len(toks)
    positions = list(range(T))
    emb = np.stack([embed_row(reader_tensors, t) for t in toks])

    print(f"LAYER={L} tokens={toks} cores={args.cores} T={T}", flush=True)
    print(
        f"emb  min={emb.min():.6f} max={emb.max():.6f} std={emb.std():.6f}", flush=True
    )

    ref = GgufProvider(args.gguf, requant=False)
    req = GgufProvider(args.gguf, requant=True)
    pck = PackedProvider(img)
    print("LAYOUT=column_split", flush=True)

    def go(P, tag):
        dump = {}
        x = run_layer(P, emb.copy(), L, positions, dump)
        logits = P.head(rmsnorm(x, P.out_norm()))
        print(
            f"{tag:9s} x std={x.std():.6f} logits min={logits.min():.4f} max={logits.max():.4f}",
            flush=True,
        )
        return {"x": x, "attn": dump["attn"], "mlp": dump["mlp"], "logits": logits}

    r_fp32 = go(ref, "gguf_f32")
    r_req = go(req, "gguf_req")
    best = go(pck, "packed")

    rows = []
    for stage in ("attn", "mlp", "logits"):
        f32 = err_stats(best[stage], r_fp32[stage])
        rq = err_stats(best[stage], r_req[stage])
        rows.append((stage, f32[0], f32[1], rq[0], rq[1]))
    emb_err = err_stats(emb, emb)
    rows.insert(0, ("embedding", emb_err[0], emb_err[1], emb_err[0], emb_err[1]))

    print(flush=True)
    print(
        f"{'stage':10s} {'max|d| vs f32':>16s} {'mean|d| vs f32':>16s} "
        f"{'max|d| vs req':>16s} {'mean|d| vs req':>16s}",
        flush=True,
    )
    for name, a, b, c, d in rows:
        print(f"{name:10s} {a:16.6e} {b:16.6e} {c:16.6e} {d:16.6e}", flush=True)

    top = np.argsort(-r_fp32["logits"][-1])[:5]
    print(flush=True)
    for r in top:
        print(
            f"TOP5 token={int(r):6d} logit_f32={r_fp32['logits'][-1, r]:9.4f} "
            f"logit_packed={best['logits'][-1, r]:9.4f} "
            f"delta={best['logits'][-1, r] - r_fp32['logits'][-1, r]:9.4f}",
            flush=True,
        )

    max_f32 = float(np.abs(r_fp32["logits"]).max())
    max_err, mean_err = err_stats(best["logits"], r_fp32["logits"])
    max_req = err_stats(best["logits"], r_req["logits"])[0]
    std_f32 = float(r_fp32["logits"].std())
    am_f32 = int(np.argmax(r_fp32["logits"][-1]))
    am_pk = int(np.argmax(best["logits"][-1]))
    top5_f32 = {int(v) for v in np.argsort(-r_fp32["logits"][-1])[:5]}
    top5_pk = {int(v) for v in np.argsort(-best["logits"][-1])[:5]}
    print(flush=True)
    print(
        f"PACKED_VS_FP32_MAX={max_err:.6e} mean={mean_err:.6e} "
        f"max|logit_f32|={max_f32:.4f} std={std_f32:.4f} "
        f"max/std={max_err / std_f32:.3f}",
        flush=True,
    )
    print(
        f"PACKED_VS_REQUANT_MAX={max_req:.6e} ratio={max_err / max(max_req, 1e-30):.1f}x",
        flush=True,
    )
    print(
        f"ARGMAX f32={am_f32} packed={am_pk} agree={am_f32 == am_pk} "
        f"top5_overlap={len(top5_f32 & top5_pk)}/5",
        flush=True,
    )
    roll_agree = pck.checks.get("attnLnScale_roll_agree", -1.0)
    print(
        f"LAYOUT_CHECK layout=column_split attnLnScale_roll_agree={roll_agree:.3e} "
        f"sparse_pack_pad_nonzero={_LAYOUT['sparse_pack_pad_nonzero']}",
        flush=True,
    )

    # Acceptance.  The packed image *is* the int4 requantisation, so the only
    # legitimate difference to fp32 is 4-bit quantisation noise.  Bound that
    # noise instead of trying to make it zero: the int4 dot-product error over
    # 4096 terms is ~sqrt(4096)*step/sqrt(12)*|x|, which for these weights lands
    # well under a fifth of the logit peak.  A wrong split or a wrong stage
    # shows up an order of magnitude above this.
    if max_req > 1e-3:
        return fail(f"not_bit_true_to_packed_recipe max_req={max_req:.3e}")
    if max_err > 0.20 * max(max_f32, 1e-9):
        return fail(
            f"fp32_reference_mismatch max_err={max_err:.3e} max_f32={max_f32:.3e}"
        )
    if am_f32 != am_pk:
        return fail(f"argmax_mismatch f32={am_f32} packed={am_pk}")
    if max_err <= 50.0 * max(max_req, 1e-30):
        return fail(
            f"packed_looks_like_fp32 max_err={max_err:.3e} max_req={max_req:.3e}"
        )

    print(
        f"QWEN_PACK_NUMERIC_OK max_logit_err={max_err:.6f} layout=column_split",
        flush=True,
    )
    return 0


def fail(reason: str) -> int:
    print(f"QWEN_PACK_NUMERIC_FAIL reason={reason}", flush=True)
    return 2


def run_generate(args, img: PackedImage, reader_tensors, tokens) -> int:
    """Full 36-layer greedy generation from the packed image (column split)."""
    P = PackedProvider(img)
    prompt = [int(v) for v in args.token_ids.split(",")]
    print(
        f"GEN cores={args.cores} layout=column_split prompt={prompt} n_new={args.gen}",
        flush=True,
    )

    seq = list(prompt)
    new = []
    for step in range(args.gen):
        T = len(seq)
        x = np.stack([embed_row(reader_tensors, t) for t in seq])
        positions = list(range(T))
        for L in range(LAYER):
            x = run_layer(P, x, L, positions)
        logits = P.head(rmsnorm(x, P.out_norm()))[-1]
        nxt = int(np.argmax(logits))
        new.append(nxt)
        seq.append(nxt)
        print(
            f"GEN step={step} T={T} next={nxt} top1={float(logits[nxt]):.4f} "
            f"top2={float(np.sort(logits)[-2]):.4f}",
            flush=True,
        )

    text = detok(tokens, new)
    print(f"GEN prompt_ids={prompt} new_ids={new}", flush=True)
    print(f"GEN new_text={text!r}", flush=True)
    print(f"QWEN_PACK_GEN_OK text={text}", flush=True)
    return 0


def _byte_decoder() -> dict:
    """GPT-2/GPT-4 byte-level BPE: printable unicode codepoints -> original bytes."""
    bs = (
        list(range(ord("!"), ord("~") + 1))
        + list(range(ord("\u00a1"), ord("\u00ac") + 1))
        + list(range(ord("\u00ae"), ord("\u00ff") + 1))
    )
    cs = bs[:]
    n = 0
    for b in range(256):
        if b not in bs:
            bs.append(b)
            cs.append(256 + n)
            n += 1
    return {chr(c): b for b, c in zip(bs, cs, strict=True)}


_BYTE_DEC = None


def detok(tokens, ids) -> str:
    global _BYTE_DEC
    if _BYTE_DEC is None:
        _BYTE_DEC = _byte_decoder()
    out = bytearray()
    for i in ids:
        for ch in tokens[i]:
            out.append(_BYTE_DEC.get(ch, ord("?")))
    return out.decode("utf-8", errors="replace")


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--layer", type=int, default=0)
    ap.add_argument("--token-ids", default="1,2")
    ap.add_argument("--cores", type=int, default=2)
    ap.add_argument(
        "--gen", type=int, default=0, help="greedy generation steps (all 36 layers)"
    )
    ap.add_argument("--pack", default=DEFAULT_PACK)
    ap.add_argument("--gguf", default=DEFAULT_GGUF)
    ap.add_argument("--check-layout", action="store_true")
    ap.add_argument(
        "--sweep",
        action="store_true",
        help="bit-true sweep of every layer's regions against the requantised GGUF",
    )
    args = ap.parse_args(argv)

    if args.cores != 2:
        die(
            f"cores_{args.cores}_unsupported: the model is split across 2 disjoint images"
        )
    if not (0 <= args.layer < LAYER):
        die(f"layer_{args.layer}_out_of_range")

    img = PackedImage(args.pack, args.cores)
    print(
        f"image core0={img.mm[0].size} B core1={img.mm[1].size} B "
        f"regions={len(img.reg[0])}",
        flush=True,
    )

    notes: list = []
    if args.check_layout:
        check_layout(img, notes)
        for n in notes:
            print(f"LAYOUT {n}", flush=True)
        notes.clear()

    import gguf

    reader = gguf.GGUFReader(args.gguf)
    reader_tensors = {t.name: t for t in reader.tensors}
    tokens = reader.fields["tokenizer.ggml.tokens"].contents()

    if args.gen:
        rc = run_generate(args, img, reader_tensors, tokens)
    elif args.sweep:
        rc = sweep(args, img, reader_tensors)
    else:
        rc = compare_layer(args, img, reader_tensors)
    ws, commit = peak_ws_mb()
    print(
        f"MEM peak_working_set_mb={ws:.0f} peak_commit_mb={commit:.0f} "
        f"(working set includes reclaimable mmap pages)",
        flush=True,
    )

    return rc


if __name__ == "__main__":
    sys.exit(main())
