"""Independent structural + semantic check of the packed Qwen3-8B DDR images.

Deliberately does not import pack_weights.py: it re-reads the manifest, re-derives
the whole memory map from the RTL arithmetic, and compares image content against a
fresh dequantisation + requantisation of the source GGUF.

Per-core geometry being checked (numOfCore = 2, busWidth = 512, group = 128):

  attnO / mlpDenseG / lgDenseHead   all out rows, this core's 2048 in-columns,
      1064 B per row, 8 rows per 8512-B super block (1 shared 64-B zero beat with
      128 nibbles, 4 scale beats of 32 fp16 = 2 rows each, 8 x 16 data beats);
  mlpDenseU                         12288 out rows x this core's 2048 in-columns,
      1088 B per row (1 misc beat with 16 x 20-bit {scale, zero} packs + 1024 B);
  mlpDenseD                         12288 in-columns x this core's 2048 out
      columns, 1088 B per row (same record layout);
  attnQ / attnK / attnV            half the heads x all 4096 in-columns, rotated.

Every region offset and length is asserted against a table derived here from
cfgGen/GenMemCmdLen.scala + cfgGen/LLaMA2_7B_MMAP_Align.scala; a silent
size-preserving change of the packing order cannot pass the content checks.

Usage:
  uv run --no-project --with gguf python qwen/edgellm/scripts/verify_pack_image.py
"""

import json
import mmap
import re
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[3]
PACK = ROOT / "build" / "qwen3-8b" / "pack"

DIM = 4096
MLP_DIM = 12288
VOCAB = 151936
LAYER = 36
NUM_CORE = 2
BUS_WIDTH = 512
GROUP = 128
PAGE = 8192
MAX_TOKEN = 1024
CORE_BYTES = 2032594944

DENSE_SB = 8512
DENSE_GROUPS_PER_SB = 128
SCALE_BEAT = 64
DATA_SEG = 2048
SEGMENTS = 4
SPLIT_COLS = DIM // NUM_CORE  # 2048
HEAD_DIM = 128
HEAD = 32
HEAD_KV = 8
DENSE_ROW_BYTES = DIM // 2 + (DIM // GROUP) * 2 + (DIM // GROUP) // 2  # 2128
SPLIT_ROW_BYTES = (
    SPLIT_COLS // 2 + (SPLIT_COLS // GROUP) * 2 + (SPLIT_COLS // GROUP) // 2
)  # 1064
SPARSE_ROW = 1088
SPARSE_PACKS = BUS_WIDTH // 20  # 25
SPARSE_PACK_BITS = 20
SPARSE_GROUPS = SPLIT_COLS // GROUP  # 16
SCALE_FP16_MUL = 64.0

fails = []


def check(cond, msg):
    if not cond:
        fails.append(msg)
        print(f"FAIL {msg}")
    return cond


# ---------------------------------------------------------------------------
# Memory map, re-derived from GenMemCmdLen.scala / LLaMA2_7B_MMAP_Align.scala
# ---------------------------------------------------------------------------
def round_page(x):
    return (x + PAGE - 1) // PAGE * PAGE


def attn_dot_len(head_dim, in_dim):
    return (
        head_dim * in_dim * 4 // 8
        + head_dim * in_dim // GROUP * 2
        + head_dim * in_dim // GROUP // 2
    )


def split_dot_len(out_dim, in_dim):
    return (
        out_dim * in_dim // NUM_CORE * 4 // 8
        + out_dim * in_dim // NUM_CORE // GROUP * 2
        + out_dim * in_dim // NUM_CORE // GROUP // 2
    )


def split_sparse_len():
    """GenMemCmdLen.splitSparseDot / splitSparseAxpy for one record."""
    return SPLIT_COLS * 4 // 8 + 64


ATTN_Q_LEN = attn_dot_len(HEAD_DIM, DIM)
KV_CACHE = HEAD_DIM * MAX_TOKEN
KV_SZ = 4 * MAX_TOKEN
ATTN_KV_LEN = 2 * round_page(ATTN_Q_LEN) + 2 * round_page(KV_CACHE) + 2 * KV_SZ
DENSE_O_LEN = split_dot_len(DIM, DIM)
DENSE_G_LEN = split_dot_len(MLP_DIM, DIM)
DENSE_LG_LEN = split_dot_len(VOCAB, DIM)
SPARSE_TOTAL = split_sparse_len() * MLP_DIM


def layer_offsets():
    o = {}
    o["attnLnScale"] = 0
    o["attnQNormW"] = round_page(DIM * 2)
    o["attnKNormW"] = o["attnQNormW"] + round_page(HEAD_DIM * 2)
    o["attnQKV"] = o["attnKNormW"] + round_page(HEAD_DIM * 2)
    o["attnKV"] = o["attnQKV"] + round_page(ATTN_Q_LEN) * HEAD // NUM_CORE
    o["attnO"] = o["attnKV"] + round_page(ATTN_KV_LEN) * HEAD_KV // NUM_CORE
    o["mlpLnScale"] = o["attnO"] + round_page(DENSE_O_LEN)
    o["mlpDenseG"] = o["mlpLnScale"] + round_page(SPLIT_COLS * 2)
    o["mlpDenseU"] = o["mlpDenseG"] + round_page(DENSE_G_LEN)
    o["mlpDenseD"] = o["mlpDenseU"] + round_page(SPARSE_TOTAL)
    return o


REGION_LEN = {
    r"tokenIn": SPLIT_COLS * 2,
    r"attnLnScale": DIM * 2,
    r"attnQNormW": HEAD_DIM * 2,
    r"attnQNormW\.pad": round_page(HEAD_DIM * 2) - HEAD_DIM * 2,
    r"attnKNormW": HEAD_DIM * 2,
    r"attnKNormW\.pad": round_page(HEAD_DIM * 2) - HEAD_DIM * 2,
    r"attnQ\.h\d\d": ATTN_Q_LEN,
    r"attnQ\.h\d\d\.pad": round_page(ATTN_Q_LEN) - ATTN_Q_LEN,
    r"attnK\.k\d": ATTN_Q_LEN,
    r"attnK\.k\d\.pad": round_page(ATTN_Q_LEN) - ATTN_Q_LEN,
    r"attnK\.k\d\.cache": KV_CACHE,
    r"attnK\.k\d\.sz": KV_SZ,
    r"attnV\.k\d": ATTN_Q_LEN,
    r"attnV\.k\d\.pad": round_page(ATTN_Q_LEN) - ATTN_Q_LEN,
    r"attnV\.k\d\.cache": KV_CACHE,
    r"attnV\.k\d\.sz": KV_SZ,
    r"attnO": DENSE_O_LEN,
    r"mlpLnScale": SPLIT_COLS * 2,
    r"mlpLnPad": round_page(SPLIT_COLS * 2) - SPLIT_COLS * 2,
    r"mlpDenseG": DENSE_G_LEN,
    r"mlpDenseU": SPARSE_TOTAL,
    r"mlpDenseD": SPARSE_TOTAL,
    r"lgDenseLnScale": SPLIT_COLS * 2,
    r"lgDenseLnPad": round_page(SPLIT_COLS * 2) - SPLIT_COLS * 2,
    r"lgDenseHead": DENSE_LG_LEN,
    r"lgDenseHeadPad": round_page(DENSE_LG_LEN) - DENSE_LG_LEN,
}


def expected_region_len(name):
    tail = re.sub(r"^l\d\d\.", "", name)
    hits = [v for pat, v in REGION_LEN.items() if re.fullmatch(pat, tail)]
    return hits[0] if len(hits) == 1 else None


def load_regions(manifest, core):
    entry = next(c for c in manifest["cores"] if c["core"] == core)
    return entry, sorted(entry["regions"], key=lambda r: r["offset"])


def check_tiling(core, regions):
    pos = 0
    for r in regions:
        if not check(
            r["offset"] == pos,
            f"core{core} {r['region']} offset {r['offset']} != {pos}",
        ):
            return
        pos = r["offset"] + r["length"]
    check(pos == CORE_BYTES, f"core{core} tiling ends at {pos}, expected {CORE_BYTES}")


def check_lengths(core, regions):
    """Every region length must equal the RTL-derived value (hard fail)."""
    seen = {}
    for r in regions:
        want = expected_region_len(r["region"])
        if not check(
            want is not None, f"core{core} {r['region']}: unknown region name"
        ):
            continue
        check(
            r["length"] == want,
            f"core{core} {r['region']} length {r['length']} != {want}",
        )
        key = re.sub(r"^l\d\d\.", "", r["region"])
        key = re.sub(r"\.h\d\d", ".hNN", re.sub(r"\.k\d", ".kNN", key))
        seen[key] = seen.get(key, 0) + 1
    return seen


def check_manifest_layout(manifest):
    lay = layer_offsets()
    got = manifest["layout"]
    check(got["after_tokenizer"] == SPLIT_COLS * 2, "afterTokenizer offset changed")
    check(
        got["dense_layer_len"] == lay["mlpDenseD"] + round_page(SPARSE_TOTAL),
        "denseLayer_len changed",
    )
    for key, value in lay.items():
        check(
            got["layer_offsets"][key] == value,
            f"manifest layer offset {key} {got['layer_offsets'][key]} != {value}",
        )
    lg_ln = SPLIT_COLS * 2 + got["dense_layer_len"] * LAYER
    lg_head = lg_ln + round_page(SPLIT_COLS * 2)
    check(
        got["global_offsets"]["lgDenseLnScale"] == lg_ln,
        "lgDenseLnScale offset changed",
    )
    check(got["global_offsets"]["lgDenseHead"] == lg_head, "lgDenseHead offset changed")
    check(lg_head + round_page(DENSE_LG_LEN) == CORE_BYTES, "denseTotalMem changed")
    check(got["attn_q_head_alloc"] == round_page(ATTN_Q_LEN), "Q head alloc changed")
    check(got["attn_kv_head_alloc"] == ATTN_KV_LEN, "KV head alloc changed")
    check(manifest["packing"]["dense_superblock_bytes"] == DENSE_SB, "super block size")
    check(manifest["packing"]["sparse_row_bytes"] == SPARSE_ROW, "sparse row size")
    # the per-row geometry itself: rows * bytes/row must equal the region length
    check(DENSE_O_LEN == DIM * SPLIT_ROW_BYTES, "attnO row geometry")
    check(DENSE_G_LEN == MLP_DIM * SPLIT_ROW_BYTES, "mlpDenseG row geometry")
    check(DENSE_LG_LEN == VOCAB * SPLIT_ROW_BYTES, "lgDenseHead row geometry")
    check(SPLIT_ROW_BYTES == 1064 and DENSE_ROW_BYTES == 2128, "row byte constants")
    check(
        ATTN_KV_LEN == 827392 and ATTN_Q_LEN == HEAD_DIM * DENSE_ROW_BYTES, "attn dots"
    )


# ---------------------------------------------------------------------------
# GGUF access, quantiser, record decoders
# ---------------------------------------------------------------------------
class Gguf:
    def __init__(self, path):
        import gguf

        self.gguf = gguf
        self.reader = gguf.GGUFReader(str(path))
        self.by_name = {t.name: t for t in self.reader.tensors}

    def shape(self, name):
        t = self.by_name[name]
        if len(t.shape) == 2:
            return int(t.shape[1]), int(t.shape[0])
        return 1, int(t.shape[0])

    def rows(self, name, r0, r1, c0=None, c1=None):
        """Dequantise rows [r0, r1) and, if given, columns [c0, c1)."""
        t = self.by_name[name]
        out_rows, in_cols = self.shape(name)
        row_bytes = t.data.nbytes // out_rows
        block = t.data.reshape(out_rows, row_bytes)[r0:r1]
        cols = in_cols
        if c0 is not None:
            bs, ts = self.gguf.GGML_QUANT_SIZES[t.tensor_type]
            if c0 % bs or c1 % bs:
                raise SystemExit(f"{name}: columns {c0}:{c1} not {bs}-aligned")
            block = block[:, c0 // bs * ts : c1 // bs * ts]
            cols = c1 - c0
        arr = np.ascontiguousarray(block)
        deq = self.gguf.quants.dequantize(arr, t.tensor_type)
        return np.asarray(deq, dtype=np.float32).reshape(r1 - r0, cols)

    def vector(self, name):
        t = self.by_name[name]
        deq = self.gguf.quants.dequantize(t.data, t.tensor_type)
        return np.asarray(deq, dtype=np.float32).reshape(-1)


def quantize(x):
    """model2bin.py pseudo_quantize_tensor_dot, vectorised: (q, z, fp16(s*64))."""
    gmax = x.max(axis=-1)
    gmin = x.min(axis=-1)
    span = np.maximum(gmax - gmin, np.float32(1e-5)).astype(np.float32)
    s = (span / np.float32(15.0)).astype(np.float32)
    z = np.clip(-np.round(gmin / s), 0, 15).astype(np.uint8)
    q = np.rint(x / s[..., None]) + z[..., None].astype(np.float32)
    np.clip(q, 0, 15, out=q)
    return q.astype(np.uint8), z, (s * np.float32(SCALE_FP16_MUL)).astype(np.float16)


def nibbles(b):
    a = np.frombuffer(b, dtype=np.uint8) if isinstance(b, (bytes, bytearray)) else b
    out = np.empty(2 * a.size, dtype=np.uint8)
    out[0::2] = a & 0x0F
    out[1::2] = a >> 4
    return out


def decode_dense_row(buf, row_in_sb, rows_per_sb, groups_per_row):
    """(q, z, s) of one row inside an 8512-B super block."""
    rows_per_seg = rows_per_sb // SEGMENTS
    z_all = nibbles(buf[0:SCALE_BEAT]).reshape(rows_per_sb, groups_per_row)
    seg = row_in_sb // rows_per_seg
    row_in_seg = row_in_sb % rows_per_seg
    so = SCALE_BEAT + seg * (SCALE_BEAT + DATA_SEG)
    sb = so + row_in_seg * 2 * groups_per_row
    scale = np.frombuffer(buf[sb : sb + 2 * groups_per_row], dtype="<f2").copy()
    per_row = groups_per_row * GROUP // 2
    db = so + SCALE_BEAT + row_in_seg * per_row
    data = buf[db : db + per_row]
    return nibbles(data), z_all[row_in_sb], scale


def decode_dense_row_legacy(buf, row_in_sb):
    """The old out-row split reading: 4 rows x 32 groups of 4096 in-columns."""
    z_all = nibbles(buf[0:SCALE_BEAT]).reshape(4, DIM // GROUP)
    so = SCALE_BEAT + row_in_sb * (SCALE_BEAT + DATA_SEG)
    scale = np.frombuffer(buf[so : so + SCALE_BEAT], dtype="<f2").copy()
    data = buf[so + SCALE_BEAT : so + SCALE_BEAT + DATA_SEG]
    return nibbles(data), z_all[row_in_sb], scale


def decode_sparse_row(buf, name=""):
    """1088-B record: 64-B misc beat with 16 x 20-bit packs, then 1024 B nibbles."""
    check(len(buf) == SPARSE_ROW, f"{name}: sparse record is not {SPARSE_ROW} B")
    word = 0
    for i, w in enumerate(np.frombuffer(buf[:SCALE_BEAT], dtype="<u8")):
        word |= int(w) << (64 * i)
    packs = np.array(
        [
            (word >> (SPARSE_PACK_BITS * k)) & ((1 << SPARSE_PACK_BITS) - 1)
            for k in range(SPARSE_PACKS)
        ],
        dtype=np.uint64,
    )
    check(
        not packs[SPARSE_GROUPS:].any(), f"{name}: misc beat unused packs are not zero"
    )
    z = (packs[:SPARSE_GROUPS] & np.uint64(0xF)).astype(np.uint8)
    s = (packs[:SPARSE_GROUPS] >> np.uint64(4)).astype(np.uint16).view(np.float16)
    return nibbles(buf[SCALE_BEAT:]).reshape(SPARSE_GROUPS, GROUP), z, s


def decode_vals(q, z, s):
    scale = s.astype(np.float32) / np.float32(SCALE_FP16_MUL)
    return (q.astype(np.float32) - z[..., None].astype(np.float32)) * scale[..., None]


def read_at(img, region, rel_off, length):
    return img[region["offset"] + rel_off : region["offset"] + rel_off + length]


def region_named(regions, suffix):
    hits = [r for r in regions if r["region"].endswith(suffix)]
    check(
        len(hits) == 1, f"expected exactly one region ending {suffix}, got {len(hits)}"
    )
    return hits[0]


def fp16_bits(arr):
    return np.asarray(arr, dtype=np.float32).astype(np.float16).view(np.uint16)


# ---------------------------------------------------------------------------
DENSE_CASES = [
    ("l00.attnO", "blk.0.attn_output.weight"),
    ("l00.mlpDenseG", "blk.0.ffn_gate.weight"),
    ("lgDenseHead", "output.weight"),
]
SPARSE_CASES = [
    ("l00.mlpDenseU", "blk.0.ffn_up.weight", "dot"),
    ("l00.mlpDenseD", "blk.0.ffn_down.weight", "axpy"),
]


def dense_row_report(g, img, region, core, tensor, row):
    rows_per_sb = DENSE_GROUPS_PER_SB // (SPLIT_COLS // GROUP)  # 8
    gpr = SPLIT_COLS // GROUP  # 16
    sb, row_in_sb = divmod(row, rows_per_sb)
    buf = read_at(img, region, sb * DENSE_SB, DENSE_SB)
    q_i, z_i, s_i = decode_dense_row(buf, row_in_sb, rows_per_sb, gpr)
    c0 = core * SPLIT_COLS
    x = g.rows(tensor, row, row + 1, c0, c0 + SPLIT_COLS).reshape(gpr, GROUP)
    q_g, z_g, s_g = quantize(x)
    exact = (
        np.array_equal(q_i.reshape(gpr, GROUP), q_g)
        and np.array_equal(z_i, z_g)
        and np.array_equal(s_i, s_g)
    )
    check(exact, f"core{core} {region['region']} row{row}: payload mismatch vs GGUF")
    img_vals = decode_vals(q_i.reshape(gpr, GROUP), z_i, s_i)
    delta = float(np.abs(img_vals - decode_vals(q_g, z_g, s_g)).max())
    quant_err = float(np.abs(img_vals - x).max())
    check(delta == 0.0, f"core{core} {region['region']} row{row}: delta {delta} != 0")
    print(
        f"  {region['region']:16s} core{core} row{row:6d} cols[{c0},{c0 + SPLIT_COLS}) "
        f"max|delta| = {delta:.6g}  (int4 |img-GGUF|max={quant_err:.3e})"
    )
    return delta


def sparse_row_report(g, img, region, core, tensor, way, row):
    buf = read_at(img, region, row * SPARSE_ROW, SPARSE_ROW)
    q_i, z_i, s_i = decode_sparse_row(buf, region["region"])
    c0 = core * SPLIT_COLS
    if way == "dot":
        x = g.rows(tensor, row, row + 1, c0, c0 + SPLIT_COLS).reshape(
            SPARSE_GROUPS, GROUP
        )
        label = f"out row {row:6d} in[{c0},{c0 + SPLIT_COLS})"
    else:
        # down_proj: record `row` is in-column `row` over this core's out columns
        blk = row // 256 * 256
        x = np.concatenate(
            [
                g.rows(tensor, c0 + i * GROUP, c0 + (i + 1) * GROUP, blk, blk + 256)[
                    :, row - blk
                ]
                for i in range(SPARSE_GROUPS)
            ]
        ).reshape(SPARSE_GROUPS, GROUP)
        label = f"in col {row:6d} out[{c0},{c0 + SPLIT_COLS})"
    q_g, z_g, s_g = quantize(x)
    exact = (
        np.array_equal(q_i, q_g)
        and np.array_equal(z_i, z_g)
        and np.array_equal(s_i, s_g)
    )
    check(exact, f"core{core} {region['region']} row{row}: payload mismatch vs GGUF")
    delta = float(np.abs(decode_vals(q_i, z_i, s_i) - decode_vals(q_g, z_g, s_g)).max())
    check(delta == 0.0, f"core{core} {region['region']} row{row}: delta {delta} != 0")
    print(f"  {region['region']:16s} core{core} {label} max|delta| = {delta:.6g}")
    return delta


def main():
    manifest = json.loads((PACK / "pack_manifest.json").read_text())
    gguf_path = Path(manifest["gguf"]["path"])
    check(gguf_path.is_file(), f"GGUF missing: {gguf_path}")
    check_manifest_layout(manifest)

    g = Gguf(gguf_path)
    images = {}
    handles = []
    counts = {}
    for core in (0, 1):
        entry, regions = load_regions(manifest, core)
        img_path = PACK / Path(entry["file"]).name
        check(img_path.stat().st_size == CORE_BYTES, f"core{core} file size")
        check_tiling(core, regions)
        for key, n in check_lengths(core, regions).items():
            counts.setdefault(key, set()).add(n)
        f = open(img_path, "rb")
        handles.append(f)
        images[core] = mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ)
        print(f"core{core}: {len(regions)} regions, offsets+lengths ok, size ok")

    for key, ns in sorted(counts.items()):
        check(len(ns) == 1, f"region class {key} has inconsistent counts {ns}")
    for key, want in (
        ("attnQ.hNN", LAYER * HEAD // NUM_CORE),
        ("attnK.kNN", LAYER * HEAD_KV // NUM_CORE),
        ("attnV.kNN", LAYER * HEAD_KV // NUM_CORE),
        ("attnO", LAYER),
        ("mlpDenseG", LAYER),
        ("mlpDenseU", LAYER),
        ("mlpDenseD", LAYER),
    ):
        check(
            counts.get(key) == {want},
            f"region class {key} count {counts.get(key)} != {want}",
        )

    # --- fp16 regions (converted, not quantised: bit exact) ----------------
    for suffix, tensor, mode in (
        ("l00.attnLnScale", "blk.0.attn_norm.weight", "roll"),
        ("l00.mlpLnScale", "blk.0.ffn_norm.weight", "half"),
        ("lgDenseLnScale", "output_norm.weight", "half"),
        ("l00.attnQNormW", "blk.0.attn_q_norm.weight", "plain"),
        ("l00.attnKNormW", "blk.0.attn_k_norm.weight", "plain"),
    ):
        ref = fp16_bits(g.vector(tensor))
        for core in (0, 1):
            _, regions = load_regions(manifest, core)
            r = region_named(regions, suffix)
            got = np.frombuffer(
                read_at(images[core], r, 0, r["length"]), dtype="<u2"
            ).copy()
            if mode == "roll":
                want = np.roll(ref, -core * SPLIT_COLS)
            elif mode == "half":
                want = ref[core * SPLIT_COLS : (core + 1) * SPLIT_COLS]
            else:
                want = ref
            check(np.array_equal(got, want), f"core{core} {suffix} fp16 mismatch")
        print(f"{suffix}: fp16 bit-exact on both cores (n={ref.size})")

    # --- dense: all out rows x this core's in-column half ------------------
    print("dense regions (all out rows, this core's 2048 in-columns):")
    rows_to_check = [0, 1, 7, 8, 9, 255, 1000, 4095, 4096]
    for suffix, tensor in DENSE_CASES:
        n_rows = g.shape(tensor)[0]
        for core in (0, 1):
            _, regions = load_regions(manifest, core)
            r = region_named(regions, suffix)
            check(
                r["length"] == n_rows * SPLIT_ROW_BYTES,
                f"{suffix} core{core}: {r['length']} != {n_rows} x {SPLIT_ROW_BYTES}",
            )
            for row in rows_to_check:
                if row < n_rows:
                    dense_row_report(g, images[core], r, core, tensor, row)

    # --- prove the old out-row split reading no longer describes the bytes --
    print("old out-row-split reading of the same super block (must mismatch):")
    _, regions = load_regions(manifest, 0)
    r = region_named(regions, "l00.attnO")
    for row_in_sb in (0, 1):
        buf = read_at(images[0], r, 0, DENSE_SB)
        q_new, z_new, s_new = decode_dense_row(buf, row_in_sb, 8, 16)
        err_new = float(
            np.abs(
                decode_vals(q_new.reshape(16, GROUP), z_new, s_new)
                - g.rows(
                    "blk.0.attn_output.weight", row_in_sb, row_in_sb + 1, 0, SPLIT_COLS
                ).reshape(16, GROUP)
            ).max()
        )
        q_old, z_old, s_old = decode_dense_row_legacy(buf, row_in_sb)
        x_old = g.rows(
            "blk.0.attn_output.weight", row_in_sb, row_in_sb + 1, 0, DIM
        ).reshape(DIM // GROUP, GROUP)
        q_ref, z_ref, s_ref = quantize(x_old)
        err_old = float(
            np.abs(
                decode_vals(q_old.reshape(DIM // GROUP, GROUP), z_old, s_old) - x_old
            ).max()
        )
        bad = int(np.count_nonzero(q_old.reshape(DIM // GROUP, GROUP) != q_ref))
        check(
            err_old > 20.0 * err_new,
            f"legacy reading row {row_in_sb} not distinguishable "
            f"(err_old {err_old}, err_new {err_new})",
        )
        print(
            f"  l00.attnO core0 sb0 as 4x4096 row {row_in_sb}: "
            f"|img-GGUF|max = {err_old:.4e} ({bad}/{DIM} nibbles differ) "
            f"vs {err_new:.4e} when read as 8x2048"
        )

    # --- sparse records ----------------------------------------------------
    print("sparse records (12288 records x 1088 B):")
    for suffix, tensor, way in SPARSE_CASES:
        for core in (0, 1):
            _, regions = load_regions(manifest, core)
            r = region_named(regions, suffix)
            check(
                r["length"] == MLP_DIM * SPARSE_ROW,
                f"{suffix} core{core}: {r['length']} != {MLP_DIM} x {SPARSE_ROW}",
            )
            for row in (0, 1, 4096, MLP_DIM - 1):
                sparse_row_report(g, images[core], r, core, tensor, way, row)

    for mm in images.values():
        mm.close()
    for f in handles:
        f.close()

    if fails:
        print(f"VERIFY_PACK_FAIL n={len(fails)}")
        return 1
    print("VERIFY_PACK_OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
