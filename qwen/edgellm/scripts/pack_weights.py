#!/usr/bin/env python3
"""Pack Qwen3-8B (Q2_K GGUF) weights into the EdgeLLM DataPath DDR images.

Layout is re-derived from the RTL configuration sources and asserted against the
values they print:

  qwen/edgellm/scala/src/main/scala/cfgGen/LLaMA2_7B_MMAP_Align.scala
  qwen/edgellm/scala/src/main/scala/cfgGen/GenMemCmdLen.scala
  qwen/edgellm/scala/src/main/scala/cfgGen/Qwen3_8B.scala
  qwen/edgellm/scala/src/main/scala/busdemux/DenseCase.scala
  qwen/edgellm/scala/src/main/scala/busdemux/SparseCase.scala
  qwen/edgellm/scala/src/main/scala/convert/Int4Int8FP16Conv.scala
  qwen/edgellm/scala/src/main/scala/util/Fp16ScaleDown.scala
  qwen/edgellm/scala/src/main/scala/top/EdgeLLMInst.scala

Byte order inside a region follows the upstream packer
``build/tmp/repos/llama-fpga/python/model2bin.py``
(``pack_weight_scale_zero_fast`` / ``sparse_pack`` / ``pack_uint4_array``), and the
DenseCase beat order (Z, S, 32*D, S, 32*D, S, 32*D, S, 32*D).

Per-core geometry (numOfCore = 2) is a column split, not an out-row split:

  attnO / mlpDenseG / lgDenseHead  all out rows x this core's 2048 in-columns
      (GenCfg.scala:45,48,53 pass ``dim / bankLen / numOfCore`` as firstDim and the
      full ``dim``/``mlpDim``/``vocabSize`` as secondDim; model2bin.py
      ``SplitDotFromAWQ``/``LMHeadFromModel`` reshape ``[out_dim, num_core, -1]``
      and pack ``[:, core_id, :]``),
  attnQ / attnK / attnV            half the heads x all 4096 in-columns
      (``AttnQKVFromAWQ``, rotated by ``allgather_roll``),
  mlpDenseU (up_proj)              all 12288 out rows x 2048 in-columns, 1088 B/row
      (``SplitSparseDotFromAWQ``),
  mlpDenseD (down_proj)            all 12288 in-columns x this core's 2048 out
      columns, 1088 B/row (``SplitSparseAxpy`` quantises the transposed weight,
      so a record is one input column over half the output; the Scala sizes the
      region as ``splitSparseAxpy`` x mlpDim).

Requantisation: uniform asymmetric unsigned int4 over 128-element groups.  The
scale/zero/saturate recipe is model2bin.py's ``pseudo_quantize_tensor_*``:

    scale = clamp(max - min, min=1e-5) / 15
    zero  = clamp(round(-min / scale), 0, 15)
    q     = clamp(round(x / scale) + zero, 0, 15)

The stored fp16 scale is ``s * 64``: the RTL converts ``(q - z)`` with
``fp16int5d4`` (4 fractional bits -> 2^-4, see EdgeLLMInst:
``deQuant_int4_conv_func = util.fp16int5d4.from``) and then applies
``Fp16ScaleDown.vec(..., 2)`` (2^-2), i.e. it evaluates ``(q - z) / 64 * s_fp16``.

Run:
  uv run --no-project --with gguf python qwen/edgellm/scripts/pack_weights.py
"""

from __future__ import annotations

import argparse
import json
import sys
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

import gguf
import numpy as np
from gguf.quants import dequantize

# ---------------------------------------------------------------------------
# RTL constants (cfgGen/Qwen3_8B.scala, top/EdgeLLMInst.scala)
# ---------------------------------------------------------------------------
DIM = 4096
MLP_DIM = 12288
LAYER = 36
HEAD = 32
HEAD_KV = 8
HEAD_DIM = DIM // HEAD  # 128
VOCAB = 151936
NUM_CORE = 2
PAGE_SIZE = 8192
BUS_WIDTH = 512
MAX_TOKEN = 1024
BANK_LEN = BUS_WIDTH // 4  # 128 == quantisation group size
GROUP = 128

# DenseCase (busdemux/DenseCase.scala): one 64-B zero beat, then 4 groups of
# (1 x 64-B scale beat + 32 data beats of 64 B) = 8512 B per super block.  The case
# module only classifies beats; the number of dot rows packed into a super block
# follows the row width, because a super block always carries 128 quant groups:
#   head split  (attnQ/K/V): 128 rows/kernel of 4096 in-cols -> 32 groups/row,
#                            4 rows per super block, 2128 B per row;
#   column split (attnO/mlpDenseG/lgDenseHead): 2048 in-cols per core -> 16
#                            groups/row, 8 rows per super block, 1064 B per row.
DENSE_SB = 8512
DENSE_GROUPS_PER_SB = 128
DENSE_SCALE_BEAT = 64  # 32 fp16 scales
DENSE_DATA_SEG = 2048  # 4096 nibbles
DENSE_SEGMENTS = 4
DENSE_SPLIT_COLS = DIM // NUM_CORE  # 2048 in-columns per core
DENSE_SPLIT_ROW = (
    DENSE_SPLIT_COLS // 2
    + (DENSE_SPLIT_COLS // GROUP) * 2
    + (DENSE_SPLIT_COLS // GROUP) // 2
)  # 1064 B
# SparseCase: 1 misc beat (25 x 20 bit packs, 16 used) + 16 data beats of 64 B,
# i.e. one record = 1088 B covering 2048 elements = DIM / numOfCore.
SPARSE_ROW = 1088
SPARSE_PACKS = BUS_WIDTH // 20  # 25
SPARSE_PACK_BITS = 20
SPARSE_PACKS_USED = (DIM // NUM_CORE) // GROUP  # 16 used, 16..24 zero padded
SPARSE_OUT_PER_ROW = DIM // NUM_CORE  # 2048 elements per sparse record

SCALE_FP16_MUL = 64.0  # RTL dequantises (q - z)/64

CHUNK_ROWS = 256  # rows per streaming quantum (multiple of 4)


def die(msg: str) -> None:
    print(f"QWEN_PACK_FAIL: {msg}", file=sys.stderr)
    raise SystemExit(2)


# ---------------------------------------------------------------------------
# Layout: mirror of cfgGen/LLaMA2_7B_MMAP_Align.scala
# ---------------------------------------------------------------------------
def round_to_page(x: int) -> int:
    return (x + PAGE_SIZE - 1) // PAGE_SIZE * PAGE_SIZE


def ln_scale_len(dim: int, cores: int) -> int:
    return dim // cores * 16 // 8


def ln_scale_full_len(dim: int) -> int:
    return dim * 16 // 8


def attn_dot_len(head_dim: int, in_dim: int) -> int:
    """GenMemCmdLen.attnDot"""
    weight_bytes = head_dim * in_dim * 4 // 8
    scale_bytes = head_dim * in_dim // BANK_LEN * 16 // 8
    zero_bytes = head_dim * in_dim // BANK_LEN * 4 // 8
    return weight_bytes + scale_bytes + zero_bytes


def split_dot_len(out_dim: int, in_dim: int, cores: int) -> int:
    """GenMemCmdLen.splitDot"""
    weight_bytes = out_dim * in_dim // cores * 4 // 8
    scale_bytes = out_dim * in_dim // cores // BANK_LEN * 16 // 8
    zero_bytes = out_dim * in_dim // cores // BANK_LEN * 4 // 8
    return weight_bytes + scale_bytes + zero_bytes


def split_sparse_len(split_dim: int) -> int:
    """GenMemCmdLen.splitSparseDot / splitSparseAxpy (identical arithmetic)"""
    num_pack_per_row = split_dim // BANK_LEN
    pack_per_beat = BUS_WIDTH // 20
    num_beat = (num_pack_per_row + pack_per_beat - 1) // pack_per_beat
    weight_bytes = split_dim * 4 // 8
    pack_bytes = num_beat * BUS_WIDTH // 8
    return weight_bytes + pack_bytes


def token_in_len(dim: int, cores: int) -> int:
    """GenMemCmdLen.tokenIn"""
    return dim // cores * 16 // 8


@dataclass(frozen=True)
class Layout:
    after_tokenizer: int
    attn_ln_scale: int
    attn_ln_scale_len: int
    attn_q_norm: int
    attn_k_norm: int
    norm_len: int
    attn_qkv: int
    attn_q_len: int  # one Q head payload
    attn_q_alloc: int  # one Q head slot (page padded)
    attn_kv: int
    attn_kv_len: int  # one KV head slot
    attn_k_cache: int
    attn_v_cache: int
    attn_k_sz: int
    attn_v_sz: int
    kv_cache_len: int
    kv_sz_len: int
    attn_o: int
    attn_o_len: int
    mlp_ln_scale: int
    mlp_ln_scale_len: int
    mlp_dense_g: int
    mlp_dense_g_len: int
    mlp_dense_u: int
    mlp_dense_u_len: int
    mlp_dense_u_total: int
    mlp_dense_d: int
    mlp_dense_d_len: int
    mlp_dense_d_total: int
    dense_layer_len: int
    lg_dense_ln_scale: int
    lg_dense_ln_scale_len: int
    lg_dense_head: int
    lg_dense_head_len: int
    dense_total_mem: int


def build_layout() -> Layout:
    attn_ln_scale = 0
    attn_ln_scale_len = ln_scale_full_len(DIM)

    attn_q_norm = attn_ln_scale + round_to_page(attn_ln_scale_len)
    norm_len = DIM // HEAD * 2  # 128 fp16
    attn_k_norm = attn_q_norm + round_to_page(norm_len)

    attn_q_len = attn_dot_len(HEAD_DIM, DIM)  # one Q head, full 4096 in cols
    attn_k_len = attn_dot_len(HEAD_DIM, DIM)
    attn_v_len = attn_dot_len(HEAD_DIM, DIM)
    attn_q_alloc = round_to_page(attn_q_len)

    attn_k_cache_rel = round_to_page(attn_k_len) + round_to_page(attn_v_len)
    kv_cache_len = HEAD_DIM * MAX_TOKEN  # 131072
    attn_v_cache_rel = attn_k_cache_rel + round_to_page(kv_cache_len)
    kv_sz_len = 4 * MAX_TOKEN  # 4096
    attn_k_sz_rel = attn_v_cache_rel + round_to_page(kv_cache_len)
    attn_v_sz_rel = attn_k_sz_rel + kv_sz_len
    attn_kv_len = attn_v_sz_rel + kv_sz_len  # 827392

    attn_qkv = attn_k_norm + round_to_page(norm_len)
    attn_kv = attn_qkv + attn_q_alloc * HEAD // NUM_CORE

    attn_o = attn_kv + round_to_page(attn_kv_len) * HEAD_KV // NUM_CORE
    attn_o_len = split_dot_len(DIM, DIM, NUM_CORE)

    mlp_ln_scale = attn_o + round_to_page(attn_o_len)
    mlp_ln_scale_len = ln_scale_len(DIM, NUM_CORE)

    mlp_dense_g = mlp_ln_scale + round_to_page(mlp_ln_scale_len)
    mlp_dense_g_len = split_dot_len(MLP_DIM, DIM, NUM_CORE)

    mlp_dense_u = mlp_dense_g + round_to_page(mlp_dense_g_len)
    mlp_dense_u_len = split_sparse_len(DIM // NUM_CORE)  # one sparse row
    mlp_dense_u_total = mlp_dense_u_len * MLP_DIM

    mlp_dense_d = mlp_dense_u + round_to_page(mlp_dense_u_total)
    mlp_dense_d_len = split_sparse_len(DIM // NUM_CORE)
    mlp_dense_d_total = mlp_dense_d_len * MLP_DIM

    dense_layer_len = mlp_dense_d + round_to_page(mlp_dense_d_total)

    after_tokenizer = token_in_len(DIM, NUM_CORE)
    lg_dense_ln_scale = after_tokenizer + dense_layer_len * LAYER
    lg_dense_ln_scale_len = ln_scale_len(DIM, NUM_CORE)
    lg_dense_head = lg_dense_ln_scale + round_to_page(lg_dense_ln_scale_len)
    lg_dense_head_len = split_dot_len(VOCAB, DIM, NUM_CORE)
    dense_total_mem = lg_dense_head + round_to_page(lg_dense_head_len)

    lay = Layout(
        after_tokenizer=after_tokenizer,
        attn_ln_scale=attn_ln_scale,
        attn_ln_scale_len=attn_ln_scale_len,
        attn_q_norm=attn_q_norm,
        attn_k_norm=attn_k_norm,
        norm_len=norm_len,
        attn_qkv=attn_qkv,
        attn_q_len=attn_q_len,
        attn_q_alloc=attn_q_alloc,
        attn_kv=attn_kv,
        attn_kv_len=attn_kv_len,
        attn_k_cache=attn_k_cache_rel,
        attn_v_cache=attn_v_cache_rel,
        attn_k_sz=attn_k_sz_rel,
        attn_v_sz=attn_v_sz_rel,
        kv_cache_len=kv_cache_len,
        kv_sz_len=kv_sz_len,
        attn_o=attn_o,
        attn_o_len=attn_o_len,
        mlp_ln_scale=mlp_ln_scale,
        mlp_ln_scale_len=mlp_ln_scale_len,
        mlp_dense_g=mlp_dense_g,
        mlp_dense_g_len=mlp_dense_g_len,
        mlp_dense_u=mlp_dense_u,
        mlp_dense_u_len=mlp_dense_u_len,
        mlp_dense_u_total=mlp_dense_u_total,
        mlp_dense_d=mlp_dense_d,
        mlp_dense_d_len=mlp_dense_d_len,
        mlp_dense_d_total=mlp_dense_d_total,
        dense_layer_len=dense_layer_len,
        lg_dense_ln_scale=lg_dense_ln_scale,
        lg_dense_ln_scale_len=lg_dense_ln_scale_len,
        lg_dense_head=lg_dense_head,
        lg_dense_head_len=lg_dense_head_len,
        dense_total_mem=dense_total_mem,
    )
    check_layout(lay)
    return lay


def check_layout(lay: Layout) -> None:
    """Assert the derivation against the arithmetic printed by the Scala model."""
    expected = {
        "after_tokenizer": 4096,
        "attn_ln_scale": 0x0000,
        "attn_ln_scale_len": 8192,
        "attn_q_norm": 0x2000,
        "attn_k_norm": 0x4000,
        "norm_len": 256,
        "attn_qkv": 0x6000,
        "attn_q_len": 272_384,
        "attn_q_alloc": 278_528,
        "attn_kv": 0x446000,
        "attn_kv_len": 827_392,
        "attn_k_cache": 0x88000,
        "attn_v_cache": 0xA8000,
        "attn_k_sz": 0xC8000,
        "attn_v_sz": 0xC9000,
        "kv_cache_len": 131_072,
        "kv_sz_len": 4096,
        "attn_o": 0x76E000,
        "attn_o_len": 4_358_144,
        "mlp_ln_scale": 0xB96000,
        "mlp_ln_scale_len": 4096,
        "mlp_dense_g": 0xB98000,
        "mlp_dense_g_len": 13_074_432,
        "mlp_dense_u": 0x1810000,
        "mlp_dense_u_len": SPARSE_ROW,
        "mlp_dense_u_total": 13_369_344,
        "mlp_dense_d": 0x24D0000,
        "mlp_dense_d_len": SPARSE_ROW,
        "mlp_dense_d_total": 13_369_344,
        "dense_layer_len": 51_970_048,
        "lg_dense_ln_scale": 0x6F841000,
        "lg_dense_ln_scale_len": 4096,
        "lg_dense_head": 0x6F843000,
        "lg_dense_head_len": 161_659_904,
        "dense_total_mem": 2_032_594_944,
    }
    for key, want in expected.items():
        got = getattr(lay, key)
        if got != want:
            die(f"layout mismatch {key}: derived {got} != expected {want}")

    # dense / sparse payload granularity
    for name, length in (
        ("attnQ_per_head", lay.attn_q_len),
        ("attnK_per_head", lay.attn_q_len),
        ("attnV_per_head", lay.attn_q_len),
        ("attnO", lay.attn_o_len),
        ("mlpDenseG", lay.mlp_dense_g_len),
        ("lgDenseHead", lay.lg_dense_head_len),
    ):
        if length % DENSE_SB:
            die(f"dense payload {name}={length} is not a multiple of {DENSE_SB}")
    # column-split dense regions: ALL out rows x this core's 2048 in-columns
    for name, rows, length in (
        ("attnO", DIM, lay.attn_o_len),
        ("mlpDenseG", MLP_DIM, lay.mlp_dense_g_len),
        ("lgDenseHead", VOCAB, lay.lg_dense_head_len),
    ):
        if length != rows * DENSE_SPLIT_ROW:
            die(f"dense payload {name}={length} != {rows} rows x {DENSE_SPLIT_ROW} B")
        if rows % (DENSE_GROUPS_PER_SB // (DENSE_SPLIT_COLS // GROUP)):
            die(f"dense payload {name}: {rows} rows do not tile 8-row super blocks")
    for name, length in (
        ("mlpDenseU", lay.mlp_dense_u_total),
        ("mlpDenseD", lay.mlp_dense_d_total),
    ):
        if length % SPARSE_ROW:
            die(f"sparse payload {name}={length} is not a multiple of {SPARSE_ROW}")
    if lay.attn_kv_len % 64 or lay.mlp_dense_u_len != SPARSE_ROW:
        die("unexpected KV / sparse row geometry")
    if SPARSE_PACKS_USED != 16 or SPARSE_PACKS != 25:
        die("unexpected sparse pack geometry")

    # region tiling: every layer-relative region must tile denseLayer_len exactly
    layer_ends = (
        (lay.attn_ln_scale, lay.attn_ln_scale_len),
        (lay.attn_q_norm, lay.norm_len),
        (lay.attn_k_norm, lay.norm_len),
        (lay.attn_qkv, lay.attn_q_alloc * HEAD // NUM_CORE),
        (lay.attn_kv, lay.attn_kv_len * HEAD_KV // NUM_CORE),
        (lay.attn_o, lay.attn_o_len),
        (lay.mlp_ln_scale, lay.mlp_ln_scale_len),
        (lay.mlp_dense_g, lay.mlp_dense_g_len),
        (lay.mlp_dense_u, lay.mlp_dense_u_total),
        (lay.mlp_dense_d, lay.mlp_dense_d_total),
    )
    pos = 0
    for off, length in layer_ends:
        if off < pos:
            die(f"layer regions overlap at 0x{off:x}")
        pos = off + length
    if pos != lay.dense_layer_len:
        die(f"layer regions end at {pos} != denseLayer_len {lay.dense_layer_len}")

    if lay.lg_dense_head + round_to_page(lay.lg_dense_head_len) != lay.dense_total_mem:
        die("denseTotalMem does not match lgDenseHead tail")
    if (
        lay.lg_dense_ln_scale + round_to_page(lay.lg_dense_ln_scale_len)
        != lay.lg_dense_head
    ):
        die("lgDenseLnScale does not abut lgDenseHead")


# ---------------------------------------------------------------------------
# Quantiser
# ---------------------------------------------------------------------------
FLUSHED_SCALE_COUNT = 0
MAX_SCALE_SEEN = 0.0


def quantize_groups(x: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Asymmetric unsigned int4 over the last axis (128 elements per group).

    Returns (q uint8 [..., 128], zero uint8 [...], scale float32 [...]).
    """
    if x.shape[-1] != GROUP:
        die(f"group size {x.shape[-1]} != {GROUP}")
    gmax = x.max(axis=-1)
    gmin = x.min(axis=-1)
    span = np.maximum(gmax - gmin, np.float32(1e-5)).astype(np.float32)
    scale = (span / np.float32(15.0)).astype(np.float32)
    zero = np.clip(-np.round(gmin / scale), 0, 15).astype(np.uint8)
    q = np.rint(x / scale[..., None]) + zero[..., None].astype(np.float32)
    np.clip(q, 0, 15, out=q)
    return q.astype(np.uint8), zero, scale


def scaled_fp16(scale: np.ndarray) -> np.ndarray:
    """fp16(scale * 64), with overflow / flush-to-zero accounting."""
    global FLUSHED_SCALE_COUNT, MAX_SCALE_SEEN
    v = (scale.astype(np.float32) * np.float32(SCALE_FP16_MUL)).astype(np.float32)
    if not np.all(np.isfinite(v)):
        die("non-finite requantisation scale")
    MAX_SCALE_SEEN = max(MAX_SCALE_SEEN, float(v.max()))
    with np.errstate(over="ignore", under="ignore"):
        s16 = v.astype(np.float16)
    if not np.all(np.isfinite(s16)):
        die(f"fp16 overflow storing scale*{SCALE_FP16_MUL:g} (max {float(v.max()):g})")
    FLUSHED_SCALE_COUNT += int(np.count_nonzero((s16 == 0) & (scale > 0)))
    return s16


def pack_pairs(a: np.ndarray) -> np.ndarray:
    """[..., 2n] nibbles -> [..., n] bytes, even index in the low nibble."""
    b = a.reshape(*a.shape[:-1], -1, 2)
    return (b[..., 0] | (b[..., 1] << 4)).astype(np.uint8)


# ---------------------------------------------------------------------------
# Dense super blocks (8512 B) and sparse rows (1088 B)
# ---------------------------------------------------------------------------
def pack_misc(packs: np.ndarray) -> np.ndarray:
    """[n, 25] uint64 20-bit packs -> [n, 64] little-endian bytes."""
    n = packs.shape[0]
    words = np.zeros((n, 8), dtype="<u8")
    for k in range(SPARSE_PACKS):
        bit = SPARSE_PACK_BITS * k
        w, sh = bit >> 6, bit & 63
        v = packs[:, k]
        words[:, w] |= v << np.uint64(sh)
        if sh > 64 - SPARSE_PACK_BITS:
            words[:, w + 1] |= v >> np.uint64(64 - sh)
    return words.view(np.uint8).reshape(n, 64)


def sparse_packs(s16: np.ndarray, z: np.ndarray, groups: int) -> np.ndarray:
    """[n, groups] fp16 scale + zero -> [n, 25] 20-bit packs {scale[19:4], zero[3:0]}."""
    n = s16.shape[0]
    packs = np.zeros((n, SPARSE_PACKS), dtype=np.uint64)
    packs[:, :groups] = (
        s16.view(np.uint16).astype(np.uint64) << np.uint64(4)
    ) | z.astype(np.uint64)
    return packs


def pack_dense_block(x: np.ndarray) -> tuple[bytes, np.ndarray, np.ndarray, np.ndarray]:
    """x: float32 [N*rows_per_sb, in_cols] -> bytes N*8512, plus (q, z, scale).

    One super block holds 128 quantisation groups, laid out exactly like
    model2bin.py's ``pack_weight_scale_zero_fast``:
      64 B  zeros of the block's 128 groups (nibbles)
      4 x (64 B scales = 32 fp16 of the next 2 dot rows, 2048 B data = 4096
           nibbles of those same rows)
    so a 4096-column row occupies a whole group of 32 beats (1 row per segment)
    and a 2048-column row occupies 16 beats (2 rows per segment).
    """
    rows, in_cols = x.shape
    if in_cols % GROUP or rows < 1:
        die(f"dense block row width {in_cols} is not a multiple of {GROUP}")
    gpr = in_cols // GROUP  # groups per row
    if DENSE_GROUPS_PER_SB % gpr:
        die(f"{gpr} groups per row do not tile a {DENSE_GROUPS_PER_SB}-group block")
    rps = DENSE_GROUPS_PER_SB // gpr  # rows per super block
    if rows % rps:
        die(f"dense block needs a multiple of {rps} rows, got {rows}")

    nb = rows // rps
    g = x.reshape(nb, rps, gpr, GROUP)
    q, z, scale = quantize_groups(g)  # [nb,rps,gpr,128] / [nb,rps,gpr] / [nb,rps,gpr]
    s16 = scaled_fp16(scale)
    data = pack_pairs(q.reshape(nb, rps, in_cols))  # [nb,rps,in_cols/2]
    sbytes = s16.view(np.uint8).reshape(nb, rps, 2 * gpr)
    zbytes = pack_pairs(z.reshape(nb, rps * gpr))  # [nb,64]

    rows_per_seg = DENSE_DATA_SEG * 2 // in_cols
    rows_per_sbeat = DENSE_SCALE_BEAT // (2 * gpr)
    if rows_per_seg != rows_per_sbeat or rows_per_seg * DENSE_SEGMENTS != rps:
        die(f"inconsistent dense block geometry for {in_cols} columns")

    out = np.empty((nb, DENSE_SB), dtype=np.uint8)
    out[:, 0:DENSE_SCALE_BEAT] = zbytes
    for k in range(DENSE_SEGMENTS):
        so = DENSE_SCALE_BEAT + k * (DENSE_SCALE_BEAT + DENSE_DATA_SEG)
        r0 = k * rows_per_seg
        out[:, so : so + DENSE_SCALE_BEAT] = sbytes[:, r0 : r0 + rows_per_seg].reshape(
            nb, DENSE_SCALE_BEAT
        )
        out[:, so + DENSE_SCALE_BEAT : so + DENSE_SCALE_BEAT + DENSE_DATA_SEG] = data[
            :, r0 : r0 + rows_per_seg
        ].reshape(nb, DENSE_DATA_SEG)
    return out.tobytes(), q, z, scale


def pack_sparse_rows(x: np.ndarray) -> tuple[bytes, np.ndarray, np.ndarray, np.ndarray]:
    """x: float32 [n, 2048] (core-local half row) -> bytes n*1088 + references."""
    n, cols = x.shape
    if cols != DIM // NUM_CORE:
        die(f"sparse row needs {DIM // NUM_CORE} elements, got {cols}")
    groups = cols // GROUP
    if groups != SPARSE_PACKS_USED:
        die(f"sparse row group count {groups} != {SPARSE_PACKS_USED}")
    q, z, scale = quantize_groups(x.reshape(n, groups, GROUP))
    s16 = scaled_fp16(scale)

    data = pack_pairs(q.reshape(n, cols))  # [n,1024]
    out = np.empty((n, SPARSE_ROW), dtype=np.uint8)
    out[:, :64] = pack_misc(sparse_packs(s16, z, groups))
    out[:, 64:] = data
    return out.tobytes(), q, z, scale


# ---------------------------------------------------------------------------
# GGUF access (row / block-granular, never loads a whole tensor twice)
# ---------------------------------------------------------------------------
class Gguf:
    def __init__(self, path: Path):
        self.path = path
        self.reader = gguf.GGUFReader(str(path))
        self.by_name = {t.name: t for t in self.reader.tensors}

    def field(self, name: str) -> Any:
        f = self.reader.fields.get(name)
        return None if f is None else f.contents()

    def shape(self, name: str) -> tuple[int, int]:
        """(out_rows, in_cols) for a 2-D tensor, from ggml's (in, out) order."""
        t = self.by_name[name]
        if len(t.shape) == 1:
            return 1, int(t.shape[0])
        return int(t.shape[1]), int(t.shape[0])

    def vector(self, name: str) -> np.ndarray:
        t = self.by_name[name]
        data = np.asarray(dequantize(t.data, t.tensor_type), dtype=np.float32).reshape(
            -1
        )
        return data

    def rows(
        self,
        name: str,
        r0: int,
        r1: int,
        in0: int | None = None,
        in1: int | None = None,
    ) -> np.ndarray:
        """Dequantise rows [r0, r1) and (optionally) in-cols [in0, in1)."""
        t = self.by_name[name]
        out_rows, in_cols = self.shape(name)
        if not (0 <= r0 < r1 <= out_rows):
            die(f"{name}: row range {r0}:{r1} outside {out_rows}")
        row_bytes = t.data.nbytes // out_rows
        block = t.data.reshape(out_rows, row_bytes)[r0:r1]
        if in0 is not None:
            if in1 is None:
                die("in0 without in1")
            if not (0 <= in0 < in1 <= in_cols):
                die(f"{name}: in range {in0}:{in1} outside {in_cols}")
            bs, ts = gguf.GGML_QUANT_SIZES[t.tensor_type]
            if in0 % bs or in1 % bs:
                die(f"{name}: in range {in0}:{in1} is not {bs}-aligned")
            block = block[:, in0 // bs * ts : in1 // bs * ts]
            cols = in1 - in0
        else:
            cols = in_cols
        arr = np.ascontiguousarray(block)
        if t.tensor_type in (
            gguf.GGMLQuantizationType.F32,
            gguf.GGMLQuantizationType.F16,
        ):
            f = dequantize(arr, t.tensor_type)
            out = np.asarray(f, dtype=np.float32).reshape(r1 - r0, cols)
        else:
            out = dequantize(arr, t.tensor_type)
            out = np.asarray(out, dtype=np.float32).reshape(r1 - r0, cols)
        if not np.all(np.isfinite(out)):
            die(f"{name}: dequantised rows {r0}:{r1} contain non-finite values")
        return out


# ---------------------------------------------------------------------------
# Region bookkeeping
# ---------------------------------------------------------------------------
@dataclass
class Region:
    name: str
    core: int
    offset: int
    length: int
    kind: str
    source: str | None
    elements: int = 0
    groups: int = 0
    rows: int = 0
    superblocks: int = 0
    pad: int = 0
    extra: dict = field(default_factory=dict)

    def manifest(self) -> dict:
        d = {
            "region": self.name,
            "offset": self.offset,
            "length": self.length,
            "kind": self.kind,
            "source_tensor": self.source,
        }
        if self.rows:
            d["rows"] = self.rows
        if self.superblocks:
            d["super_blocks"] = self.superblocks
        if self.groups:
            d["groups"] = self.groups
        if self.elements:
            d["elements"] = self.elements
        if self.pad:
            d["pad_bytes"] = self.pad
        if self.extra:
            d.update(self.extra)
        return d


class ImageWriter:
    def __init__(self, path: Path, total: int, core: int):
        self.path = path
        self.core = core
        self.total = total
        self.f = open(path, "wb")  # noqa: SIM115 - owned by ImageWriter.close()
        self.f.truncate(total)
        self.regions: list[Region] = []
        self.written: list[tuple[int, int, str]] = []

    def _write(self, region: Region, chunks) -> None:
        if region.offset + region.length > self.total:
            die(f"{region.name}: region runs past the image end")
        if isinstance(chunks, (bytes, bytearray, memoryview)):
            chunks = (bytes(chunks),)
        self.f.seek(region.offset)
        total = 0
        for payload in chunks:
            self.f.write(payload)
            total += len(payload)
        if total != region.length:
            die(f"{region.name}: payload {total} != region length {region.length}")
        self.regions.append(region)
        self.written.append((region.offset, region.length, region.name))
        extra = ""
        if region.superblocks:
            extra = f" sbs={region.superblocks}"
        elif region.rows:
            extra = f" rows={region.rows}"
        src = region.source or "-"
        print(
            f"core{self.core} {region.name:34s} off=0x{region.offset:08x} "
            f"len={region.length:9d}{extra} src={src}",
            flush=True,
        )

    def zeros(self, name: str, offset: int, length: int, why: str) -> None:
        reg = Region(
            name=name,
            core=self.core,
            offset=offset,
            length=length,
            kind="zero",
            source=None,
            pad=length,
            extra={"note": why},
        )
        self._write(reg, bytes(length))

    def close(self) -> None:
        self.f.flush()
        self.f.close()

    def check_tiling(self) -> None:
        spans = sorted(self.written)
        pos = 0
        for off, length, name in spans:
            if off != pos:
                die(
                    f"core{self.core}: gap/overlap before {name}: "
                    f"expected 0x{pos:X} got 0x{off:X}"
                )
            pos = off + length
        if pos != self.total:
            die(f"core{self.core}: image ends at {pos} != {self.total}")


# ---------------------------------------------------------------------------
# Packing driver
# ---------------------------------------------------------------------------
@dataclass
class DenseRef:
    region: str
    core: int
    offset: int
    tensor: str
    row0: int
    roll_groups: int
    superblocks: int
    in0: int = 0
    in_cols: int = DIM

    @property
    def rows_per_sb(self) -> int:
        return DENSE_GROUPS_PER_SB // (self.in_cols // GROUP)


@dataclass
class SparseRef:
    region: str
    core: int
    offset: int
    tensor: str
    kind: str  # 'dot' (row = out index, cols = in half) | 'axpy' (row = in index, cols = out half)
    base0: int  # tensor row or column base of the core's half
    rows: int


@dataclass
class Op:
    """One region of the core image, validated before writing."""

    kind: str
    name: str
    offset: int
    length: int
    args: dict = field(default_factory=dict)


def check_plan(ops: list[Op], total: int, core: int) -> None:
    """Every byte of the image must be covered exactly once, in order."""
    pos = 0
    for op in sorted(ops, key=lambda o: o.offset):
        if op.offset != pos:
            where = "gap" if op.offset > pos else "overlap"
            die(
                f"core{core} plan {where} before {op.name}: expected 0x{pos:X} "
                f"got 0x{op.offset:X}"
            )
        if op.length <= 0:
            die(f"core{core} plan {op.name}: non-positive length {op.length}")
        pos = op.offset + op.length
    if pos != total:
        die(f"core{core} plan ends at {pos} != {total}")


class Packer:
    def __init__(self, gguf_path: Path, out_dir: Path):
        self.g = Gguf(gguf_path)
        self.out_dir = out_dir
        self.lay = build_layout()
        self.dense_refs: list[DenseRef] = []
        self.sparse_refs: list[SparseRef] = []
        self.manifest: dict = {}
        self._check_config()

    # -- config / tensor validation ---------------------------------------
    def _check_config(self) -> None:
        want = {
            "qwen3.block_count": LAYER,
            "qwen3.embedding_length": DIM,
            "qwen3.feed_forward_length": MLP_DIM,
            "qwen3.attention.head_count": HEAD,
            "qwen3.attention.head_count_kv": HEAD_KV,
            "qwen3.attention.key_length": HEAD_DIM,
            "qwen3.attention.value_length": HEAD_DIM,
        }
        for key, value in want.items():
            got = self.g.field(key)
            if got is None or int(got) != value:
                die(f"GGUF {key}={got} != {value}")
        arch = self.g.field("general.architecture")
        if arch != "qwen3":
            die(f"unexpected architecture {arch}")

        for layer in range(LAYER):
            expect = {
                f"blk.{layer}.attn_q.weight": (DIM, DIM),
                f"blk.{layer}.attn_k.weight": (HEAD_KV * HEAD_DIM, DIM),
                f"blk.{layer}.attn_v.weight": (HEAD_KV * HEAD_DIM, DIM),
                f"blk.{layer}.attn_output.weight": (DIM, DIM),
                f"blk.{layer}.ffn_gate.weight": (MLP_DIM, DIM),
                f"blk.{layer}.ffn_up.weight": (MLP_DIM, DIM),
                f"blk.{layer}.ffn_down.weight": (DIM, MLP_DIM),
            }
            for name, shape in expect.items():
                if name not in self.g.by_name:
                    die(f"missing tensor {name}")
                if self.g.shape(name) != shape:
                    die(f"{name}: shape {self.g.shape(name)} != {shape}")
            for name, n in (
                (f"blk.{layer}.attn_norm.weight", DIM),
                (f"blk.{layer}.ffn_norm.weight", DIM),
                (f"blk.{layer}.attn_q_norm.weight", HEAD_DIM),
                (f"blk.{layer}.attn_k_norm.weight", HEAD_DIM),
            ):
                if name not in self.g.by_name:
                    die(f"missing tensor {name}")
                if self.g.shape(name) != (1, n):
                    die(f"{name}: not a {n}-element vector")
        if self.g.shape("output.weight") != (VOCAB, DIM):
            die(
                f"output.weight shape {self.g.shape('output.weight')} != {(VOCAB, DIM)}"
            )
        if self.g.shape("output_norm.weight") != (1, DIM):
            die("output_norm.weight is not a 4096-element vector")

    # -- region emitters ---------------------------------------------------
    def dense(
        self,
        w: ImageWriter,
        name: str,
        offset: int,
        tensor: str,
        row0: int,
        rows: int,
        roll_groups: int,
        in0: int = 0,
        in_cols: int = DIM,
    ) -> None:
        """rows x (in0, in0+in_cols) of `tensor` as 8512-B super blocks."""
        gpr = in_cols // GROUP
        rps = DENSE_GROUPS_PER_SB // gpr
        if rows % rps:
            die(f"{name}: {rows} rows do not tile {rps}-row super blocks")
        length = rows // rps * DENSE_SB
        reg = Region(
            name=name,
            core=w.core,
            offset=offset,
            length=length,
            kind="dense",
            source=tensor,
            elements=rows * in_cols,
            groups=rows * gpr,
            rows=rows,
            superblocks=rows // rps,
            extra={
                "source_rows": [row0, row0 + rows],
                "source_columns": [in0, in0 + in_cols],
                **({"roll_groups": roll_groups} if roll_groups else {}),
            },
        )
        chunks: list[bytes] = []
        done = 0
        while done < rows:
            n = min(CHUNK_ROWS, rows - done)
            x = self.g.rows(tensor, row0 + done, row0 + done + n, in0, in0 + in_cols)
            if roll_groups:
                x = np.roll(x.reshape(n, gpr, GROUP), -roll_groups, axis=1).reshape(
                    n, in_cols
                )
            chunks.append(pack_dense_block(x)[0])
            done += n
        w._write(reg, chunks)
        self.dense_refs.append(
            DenseRef(
                name,
                w.core,
                offset,
                tensor,
                row0,
                roll_groups,
                reg.superblocks,
                in0,
                in_cols,
            )
        )

    def dense_split_out(
        self, w: ImageWriter, name: str, offset: int, tensor: str
    ) -> None:
        """attnO / mlpDenseG / lgDenseHead: ALL out rows, this core's in-columns.

        GenCfg.scala:45,48,53 hand the engine ``dim / bankLen / numOfCore`` inner
        beats and the full out dimension as the row count, and the outputs are the
        all-reduced sum of both cores' partial dots (top/DataPath.scala:643,675).
        """
        rows, in_cols = self.g.shape(tensor)
        if in_cols != DIM:
            die(f"{name}: {tensor} in-dim {in_cols} != {DIM}")
        in0 = w.core * DENSE_SPLIT_COLS
        self.dense(
            w, name, offset, tensor, 0, rows, 0, in0=in0, in_cols=DENSE_SPLIT_COLS
        )

    def sparse_dot(self, w: ImageWriter, name: str, offset: int, tensor: str) -> None:
        """mlpDenseU: all out rows, core-local half of the in columns.

        Ground truth: model2bin.py ``SplitSparseDotFromAWQ.pack_core_bytes`` packs
        ``w_uint8[l, core_id, :]`` (out rows x this core's in-columns) and the RTL
        SparseCase tag map (Qwen3_8B.axiSparseDotBusTagMap) consumes exactly
        ``ceil(16/25)=1`` misc beat + ``16`` data beats (64 B) = 1088 B per record.
        """
        rows = self.g.shape(tensor)[0]
        in0 = w.core * (DIM // NUM_CORE)
        reg = Region(
            name=name,
            core=w.core,
            offset=offset,
            length=rows * SPARSE_ROW,
            kind="sparse_dot",
            source=tensor,
            elements=rows * (DIM // NUM_CORE),
            groups=rows * SPARSE_PACKS_USED,
            rows=rows,
            extra={"in_columns": [in0, in0 + DIM // NUM_CORE]},
        )
        chunks: list[bytes] = []
        done = 0
        while done < rows:
            n = min(CHUNK_ROWS, rows - done)
            x = self.g.rows(tensor, done, done + n, in0, in0 + DIM // NUM_CORE)
            chunks.append(pack_sparse_rows(x)[0])
            done += n
        w._write(reg, chunks)
        self.sparse_refs.append(
            SparseRef(name, w.core, offset, tensor, "dot", in0, rows)
        )

    def sparse_axpy(self, w: ImageWriter, name: str, offset: int, tensor: str) -> None:
        """mlpDenseD: all in rows, core-local half of the out columns.

        Ground truth: model2bin.py ``SplitSparseAxpy`` quantises ``w.T`` (groups run
        along the out dimension) into ``[in_dim, num_core, 2048]`` and writes
        ``in_dim`` records of 1088 B; the Scala sizes the region as
        ``splitSparseAxpy(dim, ...) * mlpDim`` (LLaMA2_7B_MMAP_Align.scala:112).
        Qwen3.axiSparseAxpyBusTagMap gives 1 misc + 16 data beats per record, i.e.
        2048 out elements, so the region is 12288 in-columns x this core's out half.
        (The 2176-B record in the 1-core LLaMA2 image is the same formula with
        numOfCore = 1: 2 misc + 32 data beats.)
        """
        _out_rows, in_cols = self.g.shape(tensor)
        base = w.core * (DIM // NUM_CORE)
        groups = (DIM // NUM_CORE) // GROUP
        buf = np.zeros((in_cols, SPARSE_ROW), dtype=np.uint8)
        packs = np.zeros((in_cols, SPARSE_PACKS), dtype=np.uint64)
        for gi in range(groups):
            r0 = base + gi * GROUP
            x = self.g.rows(tensor, r0, r0 + GROUP)  # [128 out, in_cols]
            q, z, scale = quantize_groups(np.ascontiguousarray(x.T))  # [in_cols, 128]
            s16 = scaled_fp16(scale)
            buf[:, 64 + gi * (GROUP // 2) : 64 + (gi + 1) * (GROUP // 2)] = pack_pairs(
                q
            )
            packs[:, gi] = (
                s16.view(np.uint16).astype(np.uint64) << np.uint64(4)
            ) | z.astype(np.uint64)
        buf[:, :64] = pack_misc(packs)
        reg = Region(
            name=name,
            core=w.core,
            offset=offset,
            length=in_cols * SPARSE_ROW,
            kind="sparse_axpy",
            source=tensor,
            elements=in_cols * (DIM // NUM_CORE),
            groups=in_cols * SPARSE_PACKS_USED,
            rows=in_cols,
            extra={"out_columns": [base, base + DIM // NUM_CORE]},
        )
        w._write(reg, buf.tobytes())
        self.sparse_refs.append(
            SparseRef(name, w.core, offset, tensor, "axpy", base, in_cols)
        )

    def fp16_vector(
        self,
        w: ImageWriter,
        name: str,
        offset: int,
        values: np.ndarray,
        tensor: str,
        roll: int = 0,
        note: str = "",
    ) -> None:
        v = np.roll(values, -roll) if roll else values
        s16 = v.astype(np.float16)
        if not np.all(np.isfinite(s16)):
            die(f"{name}: fp16 overflow in the norm scale vector")
        reg = Region(
            name=name,
            core=w.core,
            offset=offset,
            length=v.size * 2,
            kind="ln_scale_fp16",
            source=tensor,
            elements=int(v.size),
            groups=int(v.size) // GROUP,
            extra={"roll_elements": roll, **({"note": note} if note else {})},
        )
        w._write(reg, s16.tobytes())

    # -- one core ----------------------------------------------------------
    def build_plan(self, core: int) -> list[Op]:
        """Region list for one core; validated for exact tiling before any write."""
        lay = self.lay
        ops: list[Op] = []

        def add(kind: str, name: str, off: int, length: int, **args) -> None:
            ops.append(Op(kind, name, off, length, args))

        def zero(name: str, off: int, length: int, why: str) -> None:
            add("zero", name, off, length, why=why)

        q_heads = HEAD // NUM_CORE
        kv_heads = HEAD_KV // NUM_CORE
        roll_groups = core * (DIM // NUM_CORE) // GROUP
        q_pad = lay.attn_q_alloc - lay.attn_q_len
        norm_pad = round_to_page(lay.norm_len) - lay.norm_len

        zero("tokenIn", 0, lay.after_tokenizer, "PS token staging, filled at run time")

        for layer in range(LAYER):
            base = lay.after_tokenizer + layer * lay.dense_layer_len
            tag = f"l{layer:02d}"
            pre = f"blk.{layer}."

            add(
                "ln_full",
                f"{tag}.attnLnScale",
                base + lay.attn_ln_scale,
                lay.attn_ln_scale_len,
                tensor=pre + "attn_norm.weight",
                roll=core * (DIM // NUM_CORE),
                note="full dim, rotated by -core*2048",
            )
            add(
                "ln_half",
                f"{tag}.mlpLnScale",
                base + lay.mlp_ln_scale,
                lay.mlp_ln_scale_len,
                tensor=pre + "ffn_norm.weight",
                note="plain half [core*2048:(core+1)*2048]",
            )
            zero(
                f"{tag}.mlpLnPad",
                base + lay.mlp_ln_scale + lay.mlp_ln_scale_len,
                round_to_page(lay.mlp_ln_scale_len) - lay.mlp_ln_scale_len,
                "page align mlpLnScale",
            )
            for label, off, tname in (
                ("attnQNormW", lay.attn_q_norm, pre + "attn_q_norm.weight"),
                ("attnKNormW", lay.attn_k_norm, pre + "attn_k_norm.weight"),
            ):
                add(
                    "qk_norm",
                    f"{tag}.{label}",
                    base + off,
                    HEAD_DIM * 2,
                    tensor=tname,
                    note="plain order, identical for both cores",
                )
                zero(
                    f"{tag}.{label}.pad",
                    base + off + lay.norm_len,
                    norm_pad,
                    "page align QK-norm",
                )

            for h in range(q_heads):
                glob = core * q_heads + h
                off = base + lay.attn_qkv + h * lay.attn_q_alloc
                add(
                    "dense",
                    f"{tag}.attnQ.h{h:02d}",
                    off,
                    lay.attn_q_len,
                    tensor=pre + "attn_q.weight",
                    row0=glob * HEAD_DIM,
                    rows=HEAD_DIM,
                    roll=roll_groups,
                )
                zero(
                    f"{tag}.attnQ.h{h:02d}.pad",
                    off + lay.attn_q_len,
                    q_pad,
                    "page pad after Q head payload",
                )

            for j in range(kv_heads):
                glob = core * kv_heads + j
                off = base + lay.attn_kv + j * lay.attn_kv_len
                v_off = off + round_to_page(lay.attn_q_len)
                add(
                    "dense",
                    f"{tag}.attnK.k{j}",
                    off,
                    lay.attn_q_len,
                    tensor=pre + "attn_k.weight",
                    row0=glob * HEAD_DIM,
                    rows=HEAD_DIM,
                    roll=roll_groups,
                )
                zero(
                    f"{tag}.attnK.k{j}.pad",
                    off + lay.attn_q_len,
                    q_pad,
                    "page pad after K payload",
                )
                add(
                    "dense",
                    f"{tag}.attnV.k{j}",
                    v_off,
                    lay.attn_q_len,
                    tensor=pre + "attn_v.weight",
                    row0=glob * HEAD_DIM,
                    rows=HEAD_DIM,
                    roll=roll_groups,
                )
                zero(
                    f"{tag}.attnV.k{j}.pad",
                    v_off + lay.attn_q_len,
                    q_pad,
                    "page pad after V payload",
                )
                zero(
                    f"{tag}.attnK.k{j}.cache",
                    off + lay.attn_k_cache,
                    lay.kv_cache_len,
                    "KV cache, written by the datapath",
                )
                zero(
                    f"{tag}.attnV.k{j}.cache",
                    off + lay.attn_v_cache,
                    lay.kv_cache_len,
                    "KV cache, written by the datapath",
                )
                zero(
                    f"{tag}.attnK.k{j}.sz",
                    off + lay.attn_k_sz,
                    lay.kv_sz_len,
                    "K scale/zero, written by the datapath",
                )
                zero(
                    f"{tag}.attnV.k{j}.sz",
                    off + lay.attn_v_sz,
                    lay.kv_sz_len,
                    "V scale/zero, written by the datapath",
                )

            add(
                "dense_split",
                f"{tag}.attnO",
                base + lay.attn_o,
                lay.attn_o_len,
                tensor=pre + "attn_output.weight",
            )
            add(
                "dense_split",
                f"{tag}.mlpDenseG",
                base + lay.mlp_dense_g,
                lay.mlp_dense_g_len,
                tensor=pre + "ffn_gate.weight",
            )
            add(
                "sparse_dot",
                f"{tag}.mlpDenseU",
                base + lay.mlp_dense_u,
                lay.mlp_dense_u_total,
                tensor=pre + "ffn_up.weight",
            )
            add(
                "sparse_axpy",
                f"{tag}.mlpDenseD",
                base + lay.mlp_dense_d,
                lay.mlp_dense_d_total,
                tensor=pre + "ffn_down.weight",
            )

        add(
            "ln_half",
            "lgDenseLnScale",
            lay.lg_dense_ln_scale,
            lay.lg_dense_ln_scale_len,
            tensor="output_norm.weight",
            note="plain half [core*2048:(core+1)*2048]",
        )
        zero(
            "lgDenseLnPad",
            lay.lg_dense_ln_scale + lay.lg_dense_ln_scale_len,
            round_to_page(lay.lg_dense_ln_scale_len) - lay.lg_dense_ln_scale_len,
            "page align lgDenseLnScale",
        )
        add(
            "dense_split",
            "lgDenseHead",
            lay.lg_dense_head,
            lay.lg_dense_head_len,
            tensor="output.weight",
        )
        zero(
            "lgDenseHeadPad",
            lay.lg_dense_head + lay.lg_dense_head_len,
            lay.dense_total_mem - lay.lg_dense_head - lay.lg_dense_head_len,
            "page tail pad after lgDenseHead",
        )
        return ops

    def qk_norm(
        self,
        w: ImageWriter,
        name: str,
        offset: int,
        length: int,
        tensor: str,
        note: str,
    ) -> None:
        vec = self.g.vector(tensor)
        if vec.size * 2 != length:
            die(f"{tensor}: {vec.size} elements != {length // 2}")
        s16 = vec.astype(np.float16)
        if not np.all(np.isfinite(s16)):
            die(f"{tensor}: fp16 overflow")
        reg = Region(
            name=name,
            core=w.core,
            offset=offset,
            length=length,
            kind="qk_norm_fp16",
            source=tensor,
            elements=int(vec.size),
            extra={"note": note},
        )
        w._write(reg, s16.tobytes())

    def run_plan(self, w: ImageWriter, ops: list[Op]) -> None:
        half = DIM // NUM_CORE
        for op in ops:
            args = op.args
            if op.kind == "zero":
                w.zeros(op.name, op.offset, op.length, args["why"])
            elif op.kind == "dense":
                self.dense(
                    w,
                    op.name,
                    op.offset,
                    args["tensor"],
                    args["row0"],
                    args["rows"],
                    args["roll"],
                )
            elif op.kind == "dense_split":
                self.dense_split_out(w, op.name, op.offset, args["tensor"])
            elif op.kind in ("ln_full", "ln_half"):
                vec = self.g.vector(args["tensor"])
                want = op.length // 2 if op.kind == "ln_full" else half * NUM_CORE
                if vec.size != want:
                    die(f"{args['tensor']}: {vec.size} elements != {want}")
                if op.kind == "ln_half":
                    vec = vec[w.core * half : (w.core + 1) * half]
                self.fp16_vector(
                    w,
                    op.name,
                    op.offset,
                    vec,
                    args["tensor"],
                    roll=args.get("roll", 0),
                    note=args["note"],
                )
            elif op.kind == "qk_norm":
                self.qk_norm(
                    w, op.name, op.offset, op.length, args["tensor"], args["note"]
                )
            elif op.kind == "sparse_dot":
                self.sparse_dot(w, op.name, op.offset, args["tensor"])
            elif op.kind == "sparse_axpy":
                self.sparse_axpy(w, op.name, op.offset, args["tensor"])
            else:
                die(f"unknown plan op {op.kind}")

    def collect_refs(self, core: int) -> None:
        """Region map for validation, derived from the plan (no writing)."""
        for op in self.build_plan(core):
            a = op.args
            half_cols = core * (DIM // NUM_CORE)
            if op.kind == "dense":
                self.dense_refs.append(
                    DenseRef(
                        op.name,
                        core,
                        op.offset,
                        a["tensor"],
                        a["row0"],
                        a["roll"],
                        op.length // DENSE_SB,
                        a.get("in0", 0),
                        a.get("in_cols", DIM),
                    )
                )
            elif op.kind == "dense_split":
                in_cols = self.g.shape(a["tensor"])[1]
                if in_cols != DIM:
                    die(f"{op.name}: in-dim {in_cols} != {DIM}")
                self.dense_refs.append(
                    DenseRef(
                        op.name,
                        core,
                        op.offset,
                        a["tensor"],
                        0,
                        0,
                        op.length // DENSE_SB,
                        core * DENSE_SPLIT_COLS,
                        DENSE_SPLIT_COLS,
                    )
                )
            elif op.kind in ("sparse_dot", "sparse_axpy"):
                self.sparse_refs.append(
                    SparseRef(
                        op.name,
                        core,
                        op.offset,
                        a["tensor"],
                        "dot" if op.kind == "sparse_dot" else "axpy",
                        half_cols,
                        op.length // SPARSE_ROW,
                    )
                )

    def pack_core(self, core: int) -> Path:
        lay = self.lay
        path = self.out_dir / f"qwen_core{core}.bin"
        ops = self.build_plan(core)
        check_plan(ops, lay.dense_total_mem, core)
        w = ImageWriter(path, lay.dense_total_mem, core)
        self.run_plan(w, ops)
        w.close()
        w.check_tiling()
        size = path.stat().st_size
        if size != lay.dense_total_mem:
            die(f"{path.name}: size {size} != {lay.dense_total_mem}")
        self.manifest[f"core{core}"] = {
            "core": core,
            "base_address": core * lay.dense_total_mem,
            "file": path.name,
            "size": size,
            "regions": [r.manifest() for r in w.regions],
        }
        return path


# ---------------------------------------------------------------------------
# Independent decoders + round trip validation
# ---------------------------------------------------------------------------
def decode_dense(
    buf: bytes, rows_per_sb: int, groups_per_row: int
) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Inverse of pack_dense_block / DenseCase beat order (Z, S, 32*D x 4)."""
    a = np.frombuffer(buf, dtype=np.uint8)
    if a.size != DENSE_SB:
        die("dense super block is not 8512 B")
    if rows_per_sb * groups_per_row != DENSE_GROUPS_PER_SB:
        die(f"dense block {rows_per_sb}x{groups_per_row} != 128 groups")
    rows_per_seg = rows_per_sb // DENSE_SEGMENTS
    z = np.empty((rows_per_sb, groups_per_row), dtype=np.uint8)
    q = np.empty((rows_per_sb, groups_per_row * GROUP), dtype=np.uint8)
    s = np.empty((rows_per_sb, groups_per_row), dtype=np.float16)
    zb = a[0:DENSE_SCALE_BEAT]
    inter = np.empty(2 * zb.size, dtype=np.uint8)
    inter[0::2] = zb & 0x0F
    inter[1::2] = zb >> 4
    z[:] = inter.reshape(rows_per_sb, groups_per_row)
    for k in range(DENSE_SEGMENTS):
        so = DENSE_SCALE_BEAT + k * (DENSE_SCALE_BEAT + DENSE_DATA_SEG)
        s[k * rows_per_seg : (k + 1) * rows_per_seg] = np.frombuffer(
            a[so : so + DENSE_SCALE_BEAT].tobytes(), dtype="<f2"
        ).reshape(rows_per_seg, groups_per_row)
        d = a[so + DENSE_SCALE_BEAT : so + DENSE_SCALE_BEAT + DENSE_DATA_SEG]
        db = d.reshape(rows_per_seg, -1)
        row = q[k * rows_per_seg : (k + 1) * rows_per_seg].reshape(rows_per_seg, -1)
        row[:, 0::2] = db & 0x0F
        row[:, 1::2] = db >> 4
    return q, z, s


def decode_sparse(buf: bytes) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    a = np.frombuffer(buf, dtype=np.uint8)
    if a.size != SPARSE_ROW:
        die("sparse row is not 1088 B")
    words = np.frombuffer(a[:64].tobytes(), dtype="<u8")
    total = 0
    for w_i, w in enumerate(words):
        total |= int(w) << (64 * w_i)
    packs = np.empty(SPARSE_PACKS, dtype=np.uint64)
    for k in range(SPARSE_PACKS):
        packs[k] = (total >> (SPARSE_PACK_BITS * k)) & ((1 << SPARSE_PACK_BITS) - 1)
    if np.count_nonzero(packs[SPARSE_PACKS_USED:]):
        die("sparse packs 16..24 are not zero padded")
    z = (packs & 0xF).astype(np.uint8)
    s = (packs >> np.uint64(4)).astype(np.uint16).view(np.float16)
    d = a[64:]
    q = np.empty((SPARSE_PACKS_USED, GROUP), dtype=np.uint8)
    q[:, 0::2] = d.reshape(-1, 64) & 0x0F
    q[:, 1::2] = d.reshape(-1, 64) >> 4
    return q, z[:SPARSE_PACKS_USED], s[:SPARSE_PACKS_USED]


def validate_roundtrip(
    packer: Packer, rng: np.random.Generator, dense_samples: int, sparse_samples: int
) -> dict:
    files = {c: (packer.out_dir / f"qwen_core{c}.bin") for c in range(NUM_CORE)}
    report = {
        "dense": 0,
        "sparse": 0,
        "max_dense_err": 0.0,
        "max_sparse_err": 0.0,
        "scales_checked": 0,
    }

    def check_scales(name: str, s16: np.ndarray, scale_true: np.ndarray) -> None:
        decoded = s16.astype(np.float32) / np.float32(SCALE_FP16_MUL)
        tol = np.maximum(np.abs(scale_true) * np.float32(2**-10), np.float32(6e-8))
        bad = np.abs(decoded - scale_true) > tol
        if np.any(bad):
            die(f"{name}: {int(bad.sum())} stored scales do not decode to s_true/64")
        report["scales_checked"] += int(decoded.size)

    picks = rng.choice(len(packer.dense_refs), size=dense_samples, replace=False)
    for pick in picks:
        ref: DenseRef = packer.dense_refs[pick]
        rps = ref.rows_per_sb
        gpr = ref.in_cols // GROUP
        sb = int(rng.integers(ref.superblocks))
        off = ref.offset + sb * DENSE_SB
        with open(files[ref.core], "rb") as f:
            f.seek(off)
            buf = f.read(DENSE_SB)
        q_d, z_d, s_d = decode_dense(buf, rps, gpr)
        rows = ref.row0 + sb * rps
        x = packer.g.rows(ref.tensor, rows, rows + rps, ref.in0, ref.in0 + ref.in_cols)
        if ref.roll_groups:
            x = np.roll(x.reshape(rps, gpr, GROUP), -ref.roll_groups, axis=1).reshape(
                rps, ref.in_cols
            )
        xg = x.reshape(rps, gpr, GROUP)
        q_r, z_r, s_r = quantize_groups(xg)
        q_d = q_d.reshape(rps, gpr, GROUP)
        if (
            s_r.shape != s_d.shape
            or not np.array_equal(q_d, q_r)
            or not np.array_equal(z_d, z_r)
        ):
            die(f"{ref.region} core{ref.core} sb{sb}: dense payload mismatch")
        check_scales(ref.region, s_d, s_r)
        decoded = (q_d.astype(np.float32) - z_d[..., None].astype(np.float32)) * (
            s_d.astype(np.float32) / np.float32(SCALE_FP16_MUL)
        )[..., None]
        ref_val = (q_r.astype(np.float32) - z_r[..., None].astype(np.float32)) * s_r[
            ..., None
        ]
        scale_err = np.abs(s_d.astype(np.float32) / np.float32(SCALE_FP16_MUL) - s_r)
        tol = np.abs(xg - ref_val) + 15.0 * scale_err[..., None] + np.float32(1e-30)
        err = np.abs(decoded - xg)
        if np.any(err > tol):
            die(
                f"{ref.region} core{ref.core} sb{sb}: decoded value outside bound "
                f"(max err {float(err.max()):.3e}, bound {float(tol.max()):.3e})"
            )
        report["dense"] += 1
        report["max_dense_err"] = max(report["max_dense_err"], float(err.max()))

    picks = rng.choice(len(packer.sparse_refs), size=sparse_samples, replace=False)
    axpy_cache: dict[tuple[str, int], np.ndarray] = {}
    for pick in picks:
        ref = packer.sparse_refs[pick]
        row = int(rng.integers(ref.rows))
        off = ref.offset + row * SPARSE_ROW
        with open(files[ref.core], "rb") as f:
            f.seek(off)
            buf = f.read(SPARSE_ROW)
        q_d, z_d, s_d = decode_sparse(buf)
        if ref.kind == "dot":
            x = packer.g.rows(
                ref.tensor, row, row + 1, ref.base0, ref.base0 + DIM // NUM_CORE
            )
        else:
            key = (ref.tensor, ref.base0)
            arr = axpy_cache.get(key)
            if arr is None:
                full = packer.g.rows(ref.tensor, ref.base0, ref.base0 + DIM // NUM_CORE)
                arr = np.ascontiguousarray(full.T)  # [in rows, core out half]
                axpy_cache.clear()
                axpy_cache[key] = arr
            x = arr[row : row + 1]
        q_r, z_r, s_r = quantize_groups(x.reshape(SPARSE_PACKS_USED, GROUP))
        if not np.array_equal(q_d, q_r) or not np.array_equal(z_d, z_r):
            die(f"{ref.region} core{ref.core} row{row}: sparse payload mismatch")
        check_scales(ref.region, s_d, s_r)
        decoded = (q_d.astype(np.float32) - z_d[..., None].astype(np.float32)) * (
            s_d.astype(np.float32) / np.float32(SCALE_FP16_MUL)
        )[..., None]
        xg = x.reshape(SPARSE_PACKS_USED, GROUP)
        ref_val = (q_r.astype(np.float32) - z_r[..., None].astype(np.float32)) * s_r[
            ..., None
        ]
        scale_err = np.abs(s_d.astype(np.float32) / np.float32(SCALE_FP16_MUL) - s_r)
        tol = np.abs(xg - ref_val) + 15.0 * scale_err[..., None] + np.float32(1e-30)
        err = np.abs(decoded - xg)
        if np.any(err > tol):
            die(
                f"{ref.region} core{ref.core} row{row}: decoded value outside bound "
                f"(max err {float(err.max()):.3e}, bound {float(tol.max()):.3e})"
            )
        report["sparse"] += 1
        report["max_sparse_err"] = max(report["max_sparse_err"], float(err.max()))
    return report


# ---------------------------------------------------------------------------
def main() -> int:
    root = Path(__file__).resolve().parents[3]
    default_gguf = root / "build/sd_candidate/pl/Qwen3-8B-Q2_K.gguf"
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--gguf", type=Path, default=default_gguf)
    ap.add_argument("--out-dir", type=Path, default=root / "build/qwen3-8b/pack")
    ap.add_argument("--seed", type=int, default=20261210)
    ap.add_argument("--dense-samples", type=int, default=12)
    ap.add_argument("--sparse-samples", type=int, default=12)
    ap.add_argument(
        "--verify-only",
        action="store_true",
        help="re-validate existing images, do not rewrite them",
    )
    args = ap.parse_args()

    if sys.byteorder != "little":
        die("nibble packing assumes a little-endian host")
    if not args.gguf.is_file():
        die(f"GGUF not found: {args.gguf}")
    args.out_dir.mkdir(parents=True, exist_ok=True)

    packer = Packer(args.gguf, args.out_dir)
    lay = packer.lay
    print(
        f"layout denseTotalMem={lay.dense_total_mem} denseLayer_len={lay.dense_layer_len} "
        f"afterTokenizer={lay.after_tokenizer} cores={NUM_CORE}",
        flush=True,
    )
    if args.verify_only:
        for core in range(NUM_CORE):
            path = args.out_dir / f"qwen_core{core}.bin"
            size = path.stat().st_size
            if size != lay.dense_total_mem:
                die(f"{path.name}: size {size} != {lay.dense_total_mem}")
            packer.collect_refs(core)
    else:
        for core in range(NUM_CORE):
            packer.pack_core(core)
        # the emitters' bookkeeping must agree with the plan-derived map
        written = (list(packer.dense_refs), list(packer.sparse_refs))
        packer.dense_refs.clear()
        packer.sparse_refs.clear()
        for core in range(NUM_CORE):
            packer.collect_refs(core)
        if written != (packer.dense_refs, packer.sparse_refs):
            die("plan-derived region map disagrees with the written regions")

    rng = np.random.default_rng(args.seed)
    report = validate_roundtrip(packer, rng, args.dense_samples, args.sparse_samples)

    manifest = {
        "generator": "qwen/edgellm/scripts/pack_weights.py",
        "gguf": {
            "path": str(args.gguf),
            "size": args.gguf.stat().st_size,
        },
        "config": {
            "arch": "qwen3",
            "dim": DIM,
            "mlp_dim": MLP_DIM,
            "layers": LAYER,
            "head": HEAD,
            "head_kv": HEAD_KV,
            "head_dim": HEAD_DIM,
            "vocab_size": VOCAB,
            "num_core": NUM_CORE,
            "page_size": PAGE_SIZE,
            "bus_width": BUS_WIDTH,
            "max_token": MAX_TOKEN,
        },
        "layout": {
            "dense_total_mem": lay.dense_total_mem,
            "dense_layer_len": lay.dense_layer_len,
            "after_tokenizer": lay.after_tokenizer,
            "core_base": [c * lay.dense_total_mem for c in range(NUM_CORE)],
            "layer_offsets": {
                "attnLnScale": lay.attn_ln_scale,
                "attnQNormW": lay.attn_q_norm,
                "attnKNormW": lay.attn_k_norm,
                "attnQKV": lay.attn_qkv,
                "attnKV": lay.attn_kv,
                "attnO": lay.attn_o,
                "mlpLnScale": lay.mlp_ln_scale,
                "mlpDenseG": lay.mlp_dense_g,
                "mlpDenseU": lay.mlp_dense_u,
                "mlpDenseD": lay.mlp_dense_d,
            },
            "global_offsets": {
                "lgDenseLnScale": lay.lg_dense_ln_scale,
                "lgDenseHead": lay.lg_dense_head,
            },
            "attn_q_head_alloc": lay.attn_q_alloc,
            "attn_kv_head_alloc": lay.attn_kv_len,
        },
        "packing": {
            "dense_superblock_bytes": DENSE_SB,
            "dense_superblock_groups": DENSE_GROUPS_PER_SB,
            "dense_rows_per_superblock": {
                "head_split": DENSE_GROUPS_PER_SB // (DIM // GROUP),
                "column_split": DENSE_GROUPS_PER_SB // (DENSE_SPLIT_COLS // GROUP),
            },
            "dense_row_bytes": {
                "head_split": DIM // 2 + (DIM // GROUP) * 2 + (DIM // GROUP) // 2,
                "column_split": DENSE_SPLIT_ROW,
            },
            "sparse_row_bytes": SPARSE_ROW,
            "sparse_row_elements": SPARSE_OUT_PER_ROW,
            "group_elements": GROUP,
            "split_axis": "in-dimension (column split): every core holds all out rows",
            "quant": "uniform asymmetric unsigned int4 per 128-element group",
            "scale_recipe": "model2bin.py pseudo_quantize_tensor_*: "
            "s=(max-min,min=1e-5)/15, z=clamp(round(-min/s),0,15), "
            "q=clamp(round(x/s)+z,0,15)",
            "stored_scale": "fp16(s*64), RTL dequantises (q-z)/64",
        },
        "cores": [packer.manifest[f"core{c}"] for c in range(NUM_CORE)]
        if not args.verify_only
        else [],
        "validation": report,
    }
    manifest_path = args.out_dir / "pack_manifest.json"
    if args.verify_only and manifest_path.is_file():
        # keep the manifest written by the packing run, only refresh validation
        existing = json.loads(manifest_path.read_text(encoding="utf-8"))
        existing["validation"] = report
        manifest = existing
    manifest_path.write_text(json.dumps(manifest, indent=1) + "\n", encoding="utf-8")

    for core in range(NUM_CORE):
        p = args.out_dir / f"qwen_core{core}.bin"
        size = p.stat().st_size
        if size != lay.dense_total_mem:
            die(f"{p.name}: final size {size} != {lay.dense_total_mem}")

    if FLUSHED_SCALE_COUNT:
        print(
            f"note: {FLUSHED_SCALE_COUNT} group scales flushed to fp16 zero", flush=True
        )
    print(
        f"manifest={manifest_path} dense_samples={report['dense']} "
        f"sparse_samples={report['sparse']} scales={report['scales_checked']} "
        f"max_err_dense={report['max_dense_err']:.3e} "
        f"max_err_sparse={report['max_sparse_err']:.3e} "
        f"max_scale_x64={MAX_SCALE_SEEN:.6g}",
        flush=True,
    )
    print(f"QWEN_PACK_OK cores={NUM_CORE} bytes={lay.dense_total_mem} each", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
