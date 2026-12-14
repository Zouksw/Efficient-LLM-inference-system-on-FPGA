#!/usr/bin/env python3
"""Hummingbird 8B host format: signed INT4, group-128 scales, INT24 activations.

This is the phase-2A contract from docs/repro/hummingbird-8b-scope.md.  It is
RTN W4, not paper GPTQ calibration; the paper does not publish its format.
"""

from __future__ import annotations

import argparse
import json
from dataclasses import dataclass
from typing import Optional

import numpy as np

GROUP = 128
INT24_MAX = (1 << 23) - 1
INT4_MIN, INT4_MAX = -7, 7


@dataclass(frozen=True)
class HBConfig:
    name: str
    vocab: int
    hidden: int
    layers: int
    q_heads: int
    kv_heads: int
    head_dim: int
    intermediate: int
    context: int
    rope_theta: float = 1.0e6
    eps: float = 1.0e-6
    tie: bool = False

    @property
    def q_dim(self) -> int:
        return self.q_heads * self.head_dim

    @property
    def kv_dim(self) -> int:
        return self.kv_heads * self.head_dim


def qwen3_8b() -> HBConfig:
    return HBConfig("qwen3-8b", 151936, 4096, 36, 32, 8, 128, 12288, 4096)


def tiny() -> HBConfig:
    return HBConfig("tiny", 128, 64, 2, 4, 2, 16, 128, 32)


def quantize_w4(w: np.ndarray, group: int = GROUP):
    """Symmetric signed INT4, one FP16 scale per input-group of 128."""
    w = np.asarray(w, dtype=np.float32)
    n, k = w.shape
    pad = (-k) % group
    if pad:
        w = np.pad(w, ((0, 0), (0, pad)))
    kp = k + pad
    wg = w.reshape(n, kp // group, group)
    scale = np.max(np.abs(wg), axis=2) / float(INT4_MAX)
    scale = np.where(scale == 0.0, 1.0, scale)
    q = np.clip(np.rint(wg / scale[..., None]), INT4_MIN, INT4_MAX).astype(np.int8)
    return q.reshape(n, kp), scale.astype(np.float16), k, pad


def dequant_w4(
    q: np.ndarray, scales: np.ndarray, k: Optional[int] = None, group: int = GROUP
) -> np.ndarray:
    q = np.asarray(q, dtype=np.float32)
    n, kp = q.shape
    out = (
        q.reshape(n, kp // group, group)
        * np.asarray(scales, dtype=np.float32)[..., None]
    ).reshape(n, kp)
    return out[:, :k] if k is not None else out


def pack_w4(q: np.ndarray) -> bytes:
    """Low nibble = even K index, high nibble = odd K index."""
    q = np.asarray(q, dtype=np.int8)
    if q.shape[1] % 2:
        q = np.pad(q, ((0, 0), (0, 1)))
    u = (q & 0x0F).astype(np.uint8)
    return (u[:, 0::2] | (u[:, 1::2] << 4)).astype(np.uint8).tobytes()


def unpack_w4(data: bytes, n: int, k: int) -> np.ndarray:
    row_bytes = (k + 1) // 2
    a = np.frombuffer(data, dtype=np.uint8).reshape(n, row_bytes)
    out = np.empty((n, row_bytes * 2), dtype=np.int16)
    out[:, 0::2] = a & 0x0F
    out[:, 1::2] = a >> 4
    out = np.where(out >= 8, out - 16, out).astype(np.int8)
    return out[:, :k]


@dataclass
class W4Tensor:
    """INT4 weights plus group scales; linear() mirrors the VPU contract."""

    q: np.ndarray  # [N, Kp] int8, Kp multiple of group
    scales: np.ndarray  # [N, Kp/group] float16
    k: int  # original K
    group: int = GROUP

    @classmethod
    def from_float(cls, w: np.ndarray, group: int = GROUP) -> "W4Tensor":
        q, s, k, _ = quantize_w4(w, group)
        q = unpack_w4(pack_w4(q), q.shape[0], q.shape[1])
        return cls(q, s, k, group)

    def dequant(self) -> np.ndarray:
        return dequant_w4(self.q, self.scales, self.k, self.group)

    def linear(self, x: np.ndarray) -> np.ndarray:
        """x[..., k] -> y[..., n]; INT24 x, INT4 w, INT48 group dot."""
        x = np.asarray(x, dtype=np.float32)
        lead = x.shape[:-1]
        x2 = x.reshape(-1, self.k)
        sx = np.max(np.abs(x2), axis=1) / float(INT24_MAX)
        sx = np.where(sx == 0.0, 1.0, sx)
        xq = np.clip(np.rint(x2 / sx[:, None]), -INT24_MAX, INT24_MAX).astype(np.int64)
        kp = self.q.shape[1]
        if kp > self.k:
            xq = np.pad(xq, ((0, 0), (0, kp - self.k)))
        ng = kp // self.group
        xg = xq.reshape(-1, ng, self.group)
        qg = self.q.reshape(self.q.shape[0], ng, self.group).astype(np.int64)
        dots = np.einsum("ngk,ogk->nog", xg, qg, optimize=True)
        y = np.einsum(
            "nog,og->no", dots.astype(np.float32), self.scales.astype(np.float32)
        )
        y *= sx[:, None]
        return y.reshape(*lead, self.q.shape[0])


def _w4_bytes(params: int) -> int:
    return (params + 1) // 2


def _scale_bytes(params: int, group: int = GROUP) -> int:
    return (params // group + 1) * 2


def memory_plan(cfg: HBConfig = qwen3_8b()) -> dict:
    per_layer = (
        cfg.hidden * (cfg.q_dim + 2 * cfg.kv_dim)
        + cfg.hidden * cfg.hidden
        + 3 * cfg.hidden * cfg.intermediate
    )
    nonembed = per_layer * cfg.layers
    lm_head = 0 if cfg.tie else cfg.vocab * cfg.hidden
    embed = cfg.vocab * cfg.hidden * 2
    kv = cfg.layers * cfg.kv_heads * cfg.head_dim * 2 * cfg.context
    nw = _w4_bytes(nonembed)
    ns = _scale_bytes(nonembed)
    lw = _w4_bytes(lm_head)
    ls = _scale_bytes(lm_head)
    resident = nw + ns + lw + ls + kv
    mib = 1024 * 1024
    return {
        "config": cfg.name,
        "params_nonembed": nonembed,
        "params_lm_head": lm_head,
        "nonembed_w4_bytes": nw,
        "nonembed_scale_bytes": ns,
        "lm_head_w4_bytes": lw,
        "lm_head_scale_bytes": ls,
        "embed_fp16_bytes": embed,
        "kv_int8_bytes": kv,
        "resident_weights_kv_mib": round(resident / mib, 1),
        "headroom_to_4gib_mib": round(4096 - resident / mib, 1),
        "per_step_mb_decimal": round((nw + ns + lw + ls) / 1e6, 1),
        "tok_s_at_17_06_gbps_93pct": round(17.06e9 * 0.93 / (nw + ns + lw + ls), 2),
    }


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--plan", choices=["qwen3-8b", "tiny"], default="qwen3-8b")
    ap.add_argument("--pack-demo", action="store_true")
    a = ap.parse_args()
    cfg = qwen3_8b() if a.plan == "qwen3-8b" else tiny()
    print(json.dumps(memory_plan(cfg), indent=2))
    if a.pack_demo:
        rng = np.random.default_rng(20261128)
        w = rng.normal(size=(8, 256)).astype(np.float32)
        t = W4Tensor.from_float(w)
        err = np.abs(t.dequant() - w).max()
        rt = unpack_w4(pack_w4(t.q), *t.q.shape)
        print(
            json.dumps(
                {
                    "demo_shape": list(w.shape),
                    "roundtrip_exact": bool(np.array_equal(rt, t.q)),
                    "max_abs_dequant_error": float(err),
                },
                indent=2,
            )
        )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
