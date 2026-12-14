#!/usr/bin/env python3
"""Golden model + vector generator for the integrated Hummingbird layer-0 top.

Reduced (but non-trivial) geometry:
  H=128, QH=4, KVH=2, D=128, I=256, CTX=2, GROUP=128
  q_dim=512, kv_dim=256, GQA=2.

The model mirrors the fixed-point contract of the existing blocks bit for bit
(Q16.16 SPU values, INT24 activations, group-128 W4 weights, INT48 dots) so the
RTL co-simulation can compare every stage exactly.  Deviations from the host
scripts are documented in SPEC.md: activation quantisation uses a power-of-two
scale derived from the activation MSB (sx = 2^-e) instead of max/INT24_MAX,
because in the integrated top the PS does not see intermediate activations.
The per-(output,group) weight scale is still round(weight_scale * 2^W) and the
top composes E = W + e.

Usage:
  golden_layer.py --out build/repro/hummingbird/integrated/vectors
  golden_layer.py --finalize --vec <vec> --sim <sim> --out .../integrated.json
"""

from __future__ import annotations

import argparse
import json
import math
import sys
from pathlib import Path

import numpy as np

Q16 = 65536.0
I32_MIN = -(1 << 31)
I32_MAX = (1 << 31) - 1
INT24_MAX = (1 << 23) - 1
MASK24 = (1 << 24) - 1
MASK48 = (1 << 48) - 1
EPS_Q32 = 4295
LUT_N = 1536

# Projection selectors, mirrored in RTL / TB.
SEL_Q, SEL_K, SEL_V, SEL_O, SEL_GATE, SEL_UP, SEL_DOWN = range(7)
SEL_NAMES = ["q", "k", "v", "o", "gate", "up", "down"]


# ----------------------------------------------------------------------------
# small helpers
# ----------------------------------------------------------------------------
def s32(v: int) -> int:
    v &= 0xFFFFFFFF
    return v - (1 << 32) if v >= (1 << 31) else v


def s24(v: int) -> int:
    v &= MASK24
    return v - (1 << 24) if v >= (1 << 23) else v


def s48(v: int) -> int:
    v &= MASK48
    return v - (1 << 48) if v >= (1 << 47) else v


def q16(x) -> np.ndarray:
    return np.clip(
        np.rint(np.asarray(x, dtype=np.float64) * Q16), I32_MIN, I32_MAX
    ).astype(np.int64)


def write_hex(path: Path, values, width: int) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    mask = (1 << (4 * width)) - 1
    with path.open("w", encoding="ascii") as f:
        for v in np.asarray(values).reshape(-1):
            f.write(f"{int(v) & mask:0{width}x}\n")


def bitlen(v: int) -> int:
    return int(v).bit_length()


def ar_shift(v: int, s: int) -> int:
    """Arithmetic shift used everywhere the RTL uses >>>/<<< by a signed amount."""
    return (v << s) if s >= 0 else (v >> (-s))


def q16_from_int(v: int) -> float:
    return v / Q16


# ----------------------------------------------------------------------------
# LUTs (identical formulas to spu_rmsnorm.py / spu_silu.py)
# ----------------------------------------------------------------------------
def make_rsqrt_lut() -> np.ndarray:
    i = np.arange(LUT_N, dtype=np.float64)
    m = 1.0 + 3.0 * (i + 0.5) / LUT_N
    return np.rint(Q16 / np.sqrt(m)).astype(np.int64)


def make_silu_lut() -> np.ndarray:
    x = np.linspace(-8.0, 8.0, 4097, dtype=np.float64)
    y = x / (1.0 + np.exp(-np.clip(x, -80.0, 80.0)))
    return q16(y)


def make_exp_lut() -> list:
    return [
        max(0, min(65535, int(math.floor(math.exp(-i / 256.0) * 65535.0 + 0.5))))
        for i in range(257)
    ]


EXP_LUT = make_exp_lut()


# ----------------------------------------------------------------------------
# block models
# ----------------------------------------------------------------------------
def rmsnorm_int(x, w, lut, n: int) -> list:
    """hb_rmsnorm, Q16.16 in/out, N-bit mean."""
    log2n = n.bit_length() - 1
    sum_sq = sum(int(v) * int(v) for v in x)
    mean_eps = (sum_sq >> log2n) + EPS_Q32
    k = mean_eps.bit_length() - 1
    er = k - 32
    ee = er if (er % 2 == 0) else (er - 1)
    sh = ee + 16
    m_q16 = mean_eps >> sh if sh >= 0 else mean_eps << (-sh)
    lut_idx = ((m_q16 & 0x3FFFF) - 65536) >> 7
    lut_idx = max(0, min(LUT_N - 1, lut_idx))
    rq = int(lut[lut_idx])
    rsqrt = (rq >> (ee // 2)) if ee >= 0 else (rq << ((-ee) // 2))
    out = []
    for xi, wi in zip(x, w):
        norm_q = (int(xi) * rsqrt) >> 16
        out.append(s32((norm_q * int(wi)) >> 16))
    return out


def norm_rope_int(x, w, cos, sin, lut, d: int) -> list:
    """hb_norm_rope: head RMSNorm then NeoX rotate-half RoPE."""
    norm = rmsnorm_int(x, w, lut, d)
    half = d // 2
    out = [0] * d
    for i in range(half):
        y1 = norm[i]
        y2 = norm[i + half]
        c = int(cos[i])
        s = int(sin[i])
        out[i] = s32((y1 * c - y2 * s) >> 16)
        out[i + half] = s32((y2 * c + y1 * s) >> 16)
    return out


def softmax_int(scores) -> list:
    """Exact hb_softmax integer contract (golden.softmax)."""
    mx = max(scores) if scores else 0
    exps = []
    for s in scores:
        d = mx - int(s)
        if d < 0:
            d = 0
        if d > 4096:
            d = 4096
        idx = d >> 4
        frac = d & 15
        a = EXP_LUT[idx]
        b = EXP_LUT[idx + 1] if idx + 1 < len(EXP_LUT) else a
        exps.append(a + (((b - a) * frac) >> 4))
    total = sum(exps)
    recip = (1 << 40) // total if total else 0
    return [min(65535, (e * recip) >> 24) for e in exps]


def quant_act(x, n: int):
    """Power-of-two INT24 activation quantiser used by the integrated top."""
    mx = 0
    for i in range(n):
        a = abs(int(x[i]))
        if a > mx:
            mx = a
    kk = bitlen(mx)
    if kk == 0:
        kk = 1
    sg = 23 - kk
    q = [s24(int(x[i]) << sg) if sg >= 0 else s24(int(x[i]) >> (-sg)) for i in range(n)]
    return q, 39 - kk


def quant_kv(raw_slots, d: int):
    """Power-of-two INT8 K/V quantiser + ctx dequant shift, running max."""
    mx = 0
    for slot in raw_slots:
        for v in slot:
            a = abs(int(v))
            if a > mx:
                mx = a
    bl = bitlen(mx)
    if bl == 0:
        bl = 1
    rv = 23 - bl
    sv = bl - 7
    qslots = []
    for slot in raw_slots:
        row = []
        for v in slot:
            t = (int(v) << (-sv)) if sv < 0 else (int(v) >> sv)
            row.append(max(-128, min(127, t)))
        qslots.append(row)
    score_shift = max(0, min(31, rv + 20))  # only used for K
    return qslots, rv, sv, score_shift


def gemv_dots(qw, xq, ng: int, n_out: int) -> list:
    kp = ng * 128
    dots = [[0] * ng for _ in range(n_out)]
    for o in range(n_out):
        row = qw[o]
        for g in range(ng):
            base = g * 128
            acc = 0
            for k in range(128):
                acc += int(row[base + k]) * int(xq[base + k])
            dots[o][g] = acc
    return dots


def scale_resid_int(dots, scq, resid, e_shift: int, n_out: int, ng: int) -> list:
    out = []
    sh = e_shift - 16
    for o in range(n_out):
        acc = 0
        for g in range(ng):
            acc += int(dots[o][g]) * int(scq[o][g])
        v = (acc >> sh) if sh >= 0 else (acc << (-sh))
        out.append(s32(v + int(resid[o])))
    return out


def silu_int(x: int, lut) -> int:
    lim = 8 << 16
    if x >= lim:
        return x
    if x <= -lim:
        return 0
    u = x + lim
    idx = u >> 8
    frac = u & 255
    l0 = int(lut[idx])
    l1 = int(lut[idx + 1])
    return s32(l0 + (((l1 - l0) * frac) >> 8))


def swiglu_int(gate: int, up: int, lut) -> int:
    return s32((silu_int(gate, lut) * int(up)) >> 16)


# ----------------------------------------------------------------------------
# weight generation / packing
# ----------------------------------------------------------------------------
def quantize_w4(w: np.ndarray, group: int = 128):
    w = np.asarray(w, dtype=np.float32)
    n, k = w.shape
    pad = (-k) % group
    if pad:
        w = np.pad(w, ((0, 0), (0, pad)))
    kp = k + pad
    wg = w.reshape(n, kp // group, group)
    scale = np.max(np.abs(wg), axis=2) / 7.0
    scale = np.where(scale == 0.0, 1.0, scale)
    q = np.clip(np.rint(wg / scale[..., None]), -7, 7).astype(np.int8)
    return q.reshape(n, kp), scale.astype(np.float16)


def choose_shift(scales: np.ndarray):
    """spu_scale_resid.choose_shift with sx=1 (the sx shift is composed in RTL)."""
    combined = np.abs(scales.astype(np.float64))
    maxc = float(combined.max()) if combined.size else 0.0
    if maxc == 0.0:
        e = 48
    else:
        e = int(np.floor(np.log2((1 << 20) / maxc)))
    e = max(16, min(60, e))
    for _ in range(32):
        sq = np.rint(scales.astype(np.float64) * (2.0**e)).astype(np.int64)
        if int(np.max(np.abs(sq))) <= I32_MAX:
            return e, sq
        e -= 1
    raise SystemExit("cannot fit weight scale into signed 32 bits")


def write_weight_stream(path: Path, qw, ng: int, n_out: int) -> None:
    """Beat order g -> ob -> k, lane 127 first in the hex string."""
    nblocks = n_out // 128
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="ascii") as f:
        for g in range(ng):
            for ob in range(nblocks):
                block = qw[ob * 128 : (ob + 1) * 128, g * 128 : (g + 1) * 128]
                stream = block.T  # [128 k, 128 lanes]
                f.write(
                    "\n".join(
                        row[::-1].astype(np.uint8).tobytes().hex() for row in stream
                    )
                    + "\n"
                )


def write_scale_stream(path: Path, scq, n_out: int, ng: int, gmax: int) -> None:
    vals = np.zeros((n_out, gmax), dtype=np.int64)
    for o in range(n_out):
        for g in range(ng):
            vals[o, g] = scq[o][g]
    write_hex(path, vals.reshape(-1), 8)


def write_dots(path: Path, dots, n_out: int, ng: int, gmax: int) -> None:
    vals = np.zeros((n_out, gmax), dtype=np.int64)
    for o in range(n_out):
        for g in range(ng):
            vals[o, g] = dots[o][g]
    write_hex(path, vals.reshape(-1), 12)


# ----------------------------------------------------------------------------
# layer model
# ----------------------------------------------------------------------------
class Layer:
    def __init__(self, seed: int = 20261203, std: float = 0.08):
        self.h = 128
        self.qh = 4
        self.kvh = 2
        self.d = 128
        self.i = 256
        self.ctx = 2
        self.group = 128
        self.qd = self.qh * self.d
        self.kvd = self.kvh * self.d
        self.gqa = self.qh // self.kvh
        self.ng_qkv = self.h // self.group
        self.ng_o = self.qd // self.group
        self.ng_gu = self.h // self.group
        self.ng_down = self.i // self.group
        self.gmax = max(self.ng_qkv, self.ng_o, self.ng_gu, self.ng_down)
        self.nmax = max(self.qd, self.kvd, self.h, self.i)
        self.maxk = max(self.h, self.qd, self.i)
        self.rope_theta = 1.0e6
        self.seed = seed

        rng = np.random.default_rng(seed)

        def mk(n, k):
            w = rng.normal(0.0, std, (n, k)).astype(np.float32)
            return quantize_w4(w, self.group)

        self.w = {}
        for name, (n, k) in (
            ("q", (self.qd, self.h)),
            ("k", (self.kvd, self.h)),
            ("v", (self.kvd, self.h)),
            ("o", (self.h, self.qd)),
            ("gate", (self.i, self.h)),
            ("up", (self.i, self.h)),
            ("down", (self.h, self.i)),
        ):
            self.w[name] = mk(n, k)

        self.ng = {
            "q": self.ng_qkv,
            "k": self.ng_qkv,
            "v": self.ng_qkv,
            "o": self.ng_o,
            "gate": self.ng_gu,
            "up": self.ng_gu,
            "down": self.ng_down,
        }
        self.n_out = {
            "q": self.qd,
            "k": self.kvd,
            "v": self.kvd,
            "o": self.h,
            "gate": self.i,
            "up": self.i,
            "down": self.h,
        }

        self.wshift = {}
        self.scq = {}
        for name in SEL_NAMES:
            qw, scales = self.w[name]
            wshift, scq = choose_shift(scales)
            self.wshift[name] = int(wshift)
            self.scq[name] = scq

        self.attn_norm = 1.0 + 0.01 * rng.normal(size=self.h)
        self.ffn_norm = 1.0 + 0.01 * rng.normal(size=self.h)
        self.q_norm = 1.0 + 0.01 * rng.normal(size=self.d)
        self.k_norm = 1.0 + 0.01 * rng.normal(size=self.d)

        self.rsqrt_lut = make_rsqrt_lut()
        self.silu_lut = make_silu_lut()

        self.cos = {}
        self.sin = {}
        half = self.d // 2
        inv = self.rope_theta ** (-np.arange(half, dtype=np.float64) / half)
        for p in range(self.ctx):
            ang = p * inv
            self.cos[p] = q16(np.cos(ang))
            self.sin[p] = q16(np.sin(ang))

        self.x0 = q16(rng.standard_normal(self.h))

        # KV raw cache (Q16.16) retained across positions; caches as python lists.
        self.kraw_slots = [
            [[0] * self.d for _ in range(self.ctx)] for _ in range(self.kvh)
        ]
        self.vraw_slots = [
            [[0] * self.d for _ in range(self.ctx)] for _ in range(self.kvh)
        ]
        self.kv_shift = [0] * self.kvh
        self.score_shift = [0] * self.kvh

    def fmt(self, arr):
        return [s32(int(v)) for v in arr]

    def run_position(self, p: int, x_in) -> dict:
        H, D, I = self.h, self.d, self.i
        qd, kvd, gqa = self.qd, self.kvd, self.gqa
        qh, kvh = self.qh, self.kvh
        valid_len = p + 1
        st = {"pos": p}

        x = self.fmt(x_in)
        st["x"] = list(x)

        # --- attention RMSNorm -------------------------------------------------
        h = rmsnorm_int(x, q16(self.attn_norm), self.rsqrt_lut, H)
        st["h"] = list(h)
        hq, e_h = quant_act(h, H)

        # --- q/k/v GEMV + scale_resid -----------------------------------------
        raw = {}
        for name in ("q", "k", "v"):
            qw, _ = self.w[name]
            ng = self.ng[name]
            n_out = self.n_out[name]
            dots = gemv_dots(qw, hq, ng, n_out)
            e_shift = self.wshift[name] + e_h
            raw[name] = scale_resid_int(
                dots, self.scq[name], [0] * n_out, e_shift, n_out, ng
            )
            st[f"dots_{name}"] = dots
            st[f"E_{name}"] = e_shift
            st[f"e_{name}_act"] = e_h
        st["qraw"] = list(raw["q"])
        st["kraw"] = list(raw["k"])
        st["vraw"] = list(raw["v"])

        # --- q/k per-head RMSNorm + RoPE --------------------------------------
        cos = [int(v) for v in self.cos[p]]
        sin = [int(v) for v in self.sin[p]]
        qn = q16(self.q_norm)
        kn = q16(self.k_norm)
        q_out = []
        for hd in range(qh):
            q_out.extend(
                norm_rope_int(
                    raw["q"][hd * D : (hd + 1) * D], qn, cos, sin, self.rsqrt_lut, D
                )
            )
        k_out = []
        for hd in range(kvh):
            k_out.extend(
                norm_rope_int(
                    raw["k"][hd * D : (hd + 1) * D], kn, cos, sin, self.rsqrt_lut, D
                )
            )
        st["q"] = list(q_out)
        st["k"] = list(k_out)
        st["v"] = list(raw["v"])

        # --- KV cache append + running-max INT8 quantisation ------------------
        for hd in range(kvh):
            self.kraw_slots[hd][p] = k_out[hd * D : (hd + 1) * D]
            self.vraw_slots[hd][p] = raw["v"][hd * D : (hd + 1) * D]
        kq_rows = []
        vq_rows = []
        for hd in range(kvh):
            kq, _rv, _sv, sshift = quant_kv(self.kraw_slots[hd], D)
            vq, _rvv, sv, _ = quant_kv(self.vraw_slots[hd], D)
            kq_rows.append(kq)
            vq_rows.append(vq)
            self.kv_shift[hd] = sv
            self.score_shift[hd] = sshift
        st["kv_shift"] = list(self.kv_shift)
        st["score_shift"] = list(self.score_shift)

        # --- attention ---------------------------------------------------------
        qi = []
        for head in range(qh):
            qi.append(
                [
                    max(-(1 << 23), min(INT24_MAX, int(v) * 8))
                    for v in q_out[head * D : (head + 1) * D]
                ]
            )
        attn = [[0] * D for _ in range(qh)]
        ctx = [[0] * D for _ in range(qh)]
        for hd in range(kvh):
            sshift = self.score_shift[hd]
            sv = self.kv_shift[hd]
            for g in range(gqa):
                qhead = hd * gqa + g
                scores = []
                for t in range(valid_len):
                    acc = 0
                    for dd in range(D):
                        acc += int(kq_rows[hd][t][dd]) * int(qi[qhead][dd])
                    scores.append(acc >> sshift)
                probs = softmax_int(scores)
                for dd in range(D):
                    acc = 0
                    for t in range(valid_len):
                        acc += int(probs[t]) * int(vq_rows[hd][t][dd])
                    attn[qhead][dd] = acc >> 16
                    ctx[qhead][dd] = s32(ar_shift(attn[qhead][dd], sv))
        st["attn"] = [v for row in attn for v in row]
        st["ctx"] = [v for row in ctx for v in row]

        # --- o_proj ------------------------------------------------------------
        ctx_q, e_ctx = quant_act(st["ctx"], qd)
        qw, _ = self.w["o"]
        dots_o = gemv_dots(qw, ctx_q, self.ng_o, H)
        e_shift = self.wshift["o"] + e_ctx
        x1 = scale_resid_int(dots_o, self.scq["o"], x, e_shift, H, self.ng_o)
        st["dots_o"] = dots_o
        st["E_o"] = e_shift
        st["e_o_act"] = e_ctx
        st["oproj"] = list(x1)
        st["ctx_q"] = list(ctx_q)

        # --- FFN RMSNorm ------------------------------------------------------
        hffn = rmsnorm_int(x1, q16(self.ffn_norm), self.rsqrt_lut, H)
        st["hffn"] = list(hffn)
        hfq, e_ffn = quant_act(hffn, H)
        st["hffn_q"] = list(hfq)

        # --- gate / up --------------------------------------------------------
        gu = {}
        for name in ("gate", "up"):
            qw, _ = self.w[name]
            dots = gemv_dots(qw, hfq, self.ng_gu, I)
            e_shift = self.wshift[name] + e_ffn
            gu[name] = scale_resid_int(
                dots, self.scq[name], [0] * I, e_shift, I, self.ng_gu
            )
            st[f"dots_{name}"] = dots
            st[f"E_{name}"] = e_shift
            st[f"e_{name}_act"] = e_ffn
        st["gate"] = list(gu["gate"])
        st["up"] = list(gu["up"])

        # --- SwiGLU -----------------------------------------------------------
        sw = [swiglu_int(g, u, self.silu_lut) for g, u in zip(gu["gate"], gu["up"])]
        st["swiglu"] = list(sw)
        swq, e_sw = quant_act(sw, I)
        st["swiglu_q"] = list(swq)
        st["e_sw_act"] = e_sw

        # --- down -------------------------------------------------------------
        qw, _ = self.w["down"]
        dots_d = gemv_dots(qw, swq, self.ng_down, H)
        e_shift = self.wshift["down"] + e_sw
        y = scale_resid_int(dots_d, self.scq["down"], x1, e_shift, H, self.ng_down)
        st["dots_down"] = dots_d
        st["E_down"] = e_shift
        st["y"] = list(y)
        return st


# ----------------------------------------------------------------------------
# statistics
# ----------------------------------------------------------------------------
def stats(vals) -> dict:
    a = np.asarray(vals, dtype=np.int64)
    return {
        "n": int(a.size),
        "sum": int(a.sum()),
        "sum_abs": int(np.abs(a).sum()),
        "max_abs": int(np.abs(a).max()) if a.size else 0,
        "norm": round(float(np.linalg.norm(a.astype(np.float64))), 6),
    }


def build_all(layer: Layer, out: Path) -> dict:
    out.mkdir(parents=True, exist_ok=True)
    meta = {
        "geometry": {
            "H": layer.h,
            "QH": layer.qh,
            "KVH": layer.kvh,
            "D": layer.d,
            "I": layer.i,
            "CTX": layer.ctx,
            "GROUP": layer.group,
            "q_dim": layer.qd,
            "kv_dim": layer.kvd,
            "GQA": layer.gqa,
            "GMAX": layer.gmax,
            "NMAX": layer.nmax,
        },
        "seed": layer.seed,
        "positions": [],
        "checksums": {},
    }

    # static tensors
    write_hex(out / "attn_norm.w.hex", q16(layer.attn_norm), 8)
    write_hex(out / "ffn_norm.w.hex", q16(layer.ffn_norm), 8)
    write_hex(out / "q_norm.w.hex", q16(layer.q_norm), 8)
    write_hex(out / "k_norm.w.hex", q16(layer.k_norm), 8)
    write_hex(out / "rsqrt_lut.hex", layer.rsqrt_lut, 8)
    write_hex(out / "silu_lut.hex", layer.silu_lut, 8)
    write_hex(out / "x0.hex", layer.x0, 8)
    for p in range(layer.ctx):
        write_hex(out / f"cos{p}.hex", layer.cos[p], 8)
        write_hex(out / f"sin{p}.hex", layer.sin[p], 8)
    write_hex(out / "wshift.hex", [layer.wshift[n] for n in SEL_NAMES], 2)

    # weights and per-(output,group) weight scales
    for name in SEL_NAMES:
        qw, _ = layer.w[name]
        n_out = layer.n_out[name]
        ng = layer.ng[name]
        write_weight_stream(out / f"{name}.w.hex", qw, ng, n_out)
        write_scale_stream(
            out / f"{name}.scale.hex", layer.scq[name], n_out, ng, layer.gmax
        )

    xin = layer.x0
    for p in range(layer.ctx):
        st = layer.run_position(p, xin)
        meta["positions"].append({"pos": p})
        for key in (
            "x",
            "h",
            "qraw",
            "kraw",
            "vraw",
            "q",
            "k",
            "attn",
            "ctx",
            "oproj",
            "hffn",
            "gate",
            "up",
            "swiglu",
            "y",
        ):
            write_hex(out / f"pos{p}.{key}.hex", st[key], 12 if key == "attn" else 8)
        for name in SEL_NAMES:
            write_dots(
                out / f"pos{p}.{name}.dots.hex",
                st[f"dots_{name}"],
                layer.n_out[name],
                layer.ng[name],
                layer.gmax,
            )
        chk = {}
        for key in (
            "x",
            "h",
            "qraw",
            "kraw",
            "vraw",
            "q",
            "k",
            "attn",
            "ctx",
            "oproj",
            "hffn",
            "gate",
            "up",
            "swiglu",
            "y",
        ):
            chk[key] = stats(st[key])
        for name in SEL_NAMES:
            chk[f"dots_{name}"] = stats([v for row in st[f"dots_{name}"] for v in row])
        chk["E"] = {name: int(st[f"E_{name}"]) for name in SEL_NAMES}
        chk["e"] = {
            "q": int(st["e_q_act"]),
            "k": int(st["e_k_act"]),
            "v": int(st["e_v_act"]),
            "o": int(st["e_o_act"]),
            "gate": int(st["e_gate_act"]),
            "up": int(st["e_up_act"]),
            "down": int(st["e_sw_act"]),
        }
        chk["score_shift"] = list(st["score_shift"])
        chk["kv_shift"] = list(st["kv_shift"])
        meta["checksums"][f"pos{p}"] = chk
        xin = st["y"]

    (out / "golden_meta.json").write_text(json.dumps(meta, indent=2), encoding="utf-8")
    return meta


# ----------------------------------------------------------------------------
# finalize: TB report -> integrated.json
# ----------------------------------------------------------------------------
def finalize(vec: Path, sim: Path, out_file: Path) -> int:
    meta = json.loads((vec / "golden_meta.json").read_text(encoding="utf-8"))
    report = sim / "tb_report.txt"
    stages = []
    dots = []
    cycles = 0
    result = None
    for line in report.read_text(encoding="utf-8").splitlines():
        parts = line.split()
        if not parts:
            continue
        if parts[0] == "STAGE":
            stages.append(
                {
                    "pos": int(parts[1]),
                    "name": parts[2],
                    "checked": int(parts[3]),
                    "max_abs": int(parts[4]),
                    "mismatches": int(parts[5]),
                    "cosine": float(parts[6]),
                    "tol": int(parts[7]),
                    "pass": parts[8] == "1",
                }
            )
        elif parts[0] == "GEMV":
            dots.append(
                {
                    "pos": int(parts[1]),
                    "tensor": parts[2],
                    "checked": int(parts[3]),
                    "max_abs": int(parts[4]),
                    "mismatches": int(parts[5]),
                    "pass": parts[6] == "1",
                }
            )
        elif parts[0] == "CYCLES":
            cycles = int(parts[1])
        elif parts[0] == "RESULT":
            result = {
                "pass": parts[1] == "1",
                "checked": int(parts[2]),
                "min_cos": float(parts[3]),
            }

    ok = (
        bool(result and result["pass"])
        and all(s["pass"] for s in stages)
        and all(d["pass"] for d in dots)
    )
    doc = {
        "pipeline": "integrated RTL layer-0 top (one FSM, real blocks)",
        "level": "L2 simulation (xsim), reduced geometry",
        "geometry": meta["geometry"],
        "positions": [p["pos"] for p in meta["positions"]],
        "stages": stages,
        "gemv_dots": dots,
        "cycles": cycles,
        "result": result,
        "pass": ok,
        "golden_meta": "vectors/golden_meta.json",
    }
    out_file.parent.mkdir(parents=True, exist_ok=True)
    out_file.write_text(json.dumps(doc, indent=2), encoding="utf-8")
    print(json.dumps({"pass": ok, "cycles": cycles, "result": result}, indent=2))
    return 0 if ok else 1


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--out", default="build/repro/hummingbird/integrated/vectors")
    ap.add_argument("--seed", type=int, default=20261203)
    ap.add_argument("--std", type=float, default=0.08)
    ap.add_argument("--finalize", action="store_true")
    ap.add_argument("--vec", default=None)
    ap.add_argument("--sim", default=None)
    args = ap.parse_args()

    if args.finalize:
        if not args.vec or not args.sim:
            raise SystemExit("--finalize needs --vec and --sim")
        return finalize(Path(args.vec), Path(args.sim), Path(args.out))

    layer = Layer(seed=args.seed, std=args.std)
    meta = build_all(layer, Path(args.out))
    json.dump(
        {
            "geometry": meta["geometry"],
            "seed": meta["seed"],
            "pos0_y_checksum": meta["checksums"]["pos0"]["y"],
            "pos1_y_checksum": meta["checksums"]["pos1"]["y"],
        },
        sys.stdout,
        indent=2,
    )
    print()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
