#!/usr/bin/env python3
"""Analytical PS/PL dataflow budget for the 36-layer 8B decode skeleton.

All bandwidth/tok/s numbers here are estimates from byte counts and a chosen
DDR bandwidth.  They are not board measurements.
"""

from __future__ import annotations

from token_loop import layer_manifest, w4_bytes

GIB = 1 << 30
MIB = 1 << 20


def kv_bytes(cfg, layers: int | None = None, ctx: int | None = None) -> int:
    layers = cfg.layers if layers is None else layers
    ctx = cfg.context if ctx is None else ctx
    data = layers * cfg.kv_heads * ctx * cfg.head_dim * 2  # int8 k+v
    scales = layers * cfg.kv_heads * ctx * 4 * 2  # fp32 scales
    return data + scales


def activation_bytes(cfg) -> int:
    # hidden residual, q, k/v, MLP intermediate, and a small staging buffer.
    return int(4 * (cfg.hidden + cfg.q_dim + 2 * cfg.kv_dim + cfg.intermediate))


def budget(cfg, layers: int, ctx: int, bandwidth_gbps: float = 17.06) -> dict:
    lm = layer_manifest(cfg)
    weights = lm["total"] * layers
    kv = kv_bytes(cfg, layers, ctx)
    act = activation_bytes(cfg)
    peak = 2 * lm["total"] + kv + act  # double-buffered layer weights
    per_token = weights
    kv_traffic = 2 * kv  # K/V are appended and read back per layer
    sec = (per_token + kv_traffic) / (bandwidth_gbps * 1e9)
    return {
        "layers": layers,
        "context": ctx,
        "bandwidth_gbps": bandwidth_gbps,
        "layer_weight_bytes": lm["total"],
        "weight_bytes_per_token": weights,
        "kv_cache_bytes": kv,
        "activation_bytes": act,
        "peak_resident_bytes": peak,
        "peak_resident_gib": round(peak / GIB, 3),
        "fits_4gib": peak <= 4 * GIB,
        "weight_gib_per_token": round(weights / GIB, 3),
        "bandwidth_only_estimate_tok_s": round(1.0 / sec, 4) if sec else 0.0,
        "note": "estimate; no board measurement",
    }


def events(cfg, layers: int) -> list[dict]:
    lm = layer_manifest(cfg)
    out = []
    for layer in range(layers):
        out.append({"layer": layer, "kind": "weights", "bytes": lm["total"]})
        out.append(
            {
                "layer": layer,
                "kind": "kv_append_read",
                "bytes": 2 * cfg.kv_heads * cfg.head_dim * 2,
            }
        )
    return out
