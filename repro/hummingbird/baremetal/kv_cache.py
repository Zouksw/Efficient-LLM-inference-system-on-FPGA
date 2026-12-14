#!/usr/bin/env python3
"""INT8 KV cache for the 36-layer Qwen3-8B decode skeleton.

Layout: k/v[layer, kv_head, pos, head_dim] int8, one float32 scale per
(layer, kv_head, pos).  The 8B cache is ~288 MiB at 4096 context.
"""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np


@dataclass
class Int8KVCache:
    cfg: object
    length: int = 0

    def __post_init__(self) -> None:
        c = self.cfg
        shape = (c.layers, c.kv_heads, c.context, c.head_dim)
        self.k = np.zeros(shape, dtype=np.int8)
        self.v = np.zeros(shape, dtype=np.int8)
        self.ks = np.zeros(shape[:3], dtype=np.float32)
        self.vs = np.zeros(shape[:3], dtype=np.float32)

    def append(self, layer: int, pos: int, k: np.ndarray, v: np.ndarray) -> None:
        c = self.cfg
        if not 0 <= layer < c.layers:
            raise IndexError(f"layer {layer} out of range")
        if not 0 <= pos < c.context:
            raise IndexError(f"pos {pos} out of range")
        if k.shape != (c.kv_heads, c.head_dim) or v.shape != (c.kv_heads, c.head_dim):
            raise ValueError(
                f"k/v shape {k.shape}/{v.shape}, expected {(c.kv_heads, c.head_dim)}"
            )
        for h in range(c.kv_heads):
            kmax = float(np.max(np.abs(k[h])))
            ks = kmax / 127.0 if kmax > 0.0 else 1.0
            vmax = float(np.max(np.abs(v[h])))
            vs = vmax / 127.0 if vmax > 0.0 else 1.0
            self.k[layer, h, pos] = np.clip(np.rint(k[h] / ks), -127, 127).astype(
                np.int8
            )
            self.v[layer, h, pos] = np.clip(np.rint(v[h] / vs), -127, 127).astype(
                np.int8
            )
            self.ks[layer, h, pos] = ks
            self.vs[layer, h, pos] = vs
        self.length = max(self.length, pos + 1)

    def read(self, layer: int, length: int) -> tuple[np.ndarray, np.ndarray]:
        if not 0 <= length <= self.cfg.context:
            raise IndexError(f"length {length} out of range")
        k = self.k[layer, :, :length].astype(np.float32)
        v = self.v[layer, :, :length].astype(np.float32)
        k *= self.ks[layer, :, :length, None]
        v *= self.vs[layer, :, :length, None]
        return k, v

    def nbytes(self) -> int:
        return int(self.k.nbytes + self.v.nbytes + self.ks.nbytes + self.vs.nbytes)

    def reset(self) -> None:
        self.length = 0
        self.k.fill(0)
        self.v.fill(0)
        self.ks.fill(0.0)
        self.vs.fill(0.0)
