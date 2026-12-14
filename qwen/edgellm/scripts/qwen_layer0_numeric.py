"""Numeric layer-0 check for Qwen3-8B against the real Q2_K GGUF.

Two-token prefill (positions 0 and 1), causal GQA, per-head QK-Norm,
RoPE theta 1e6, SwiGLU FFN. All math in float32.
"""

import sys
import numpy as np
import gguf
from gguf.quants import dequantize

GGUF = r"F:\FPGA\build\sd_candidate\pl\Qwen3-8B-Q2_K.gguf"
H, KV, HD, DIM, MLP = 32, 8, 128, 4096, 12288
THETA = 1e6
EPS = 1e-6

reader = gguf.GGUFReader(GGUF)
T = {t.name: t for t in reader.tensors}


def w(name):
    t = T[name]
    if str(t.tensor_type).endswith("F32"):
        a = np.asarray(t.data, dtype=np.float32)
    elif str(t.tensor_type).endswith("F16"):
        a = np.asarray(t.data, dtype=np.float16).astype(np.float32)
    else:
        a = dequantize(t.data, t.tensor_type).astype(np.float32)
    if len(t.shape) == 2:
        return a.reshape(int(t.shape[1]), int(t.shape[0]))
    return a


def emb_row(tid):
    t = T["token_embd.weight"]
    stride = (DIM // 256) * 84
    off = tid * stride
    flat = np.asarray(t.data).reshape(-1)
    row = flat[off : off + stride].reshape(DIM // 256, 84)
    return dequantize(row, t.tensor_type).astype(np.float32).reshape(DIM)


def rms(x, g):
    return x / np.sqrt(np.mean(x * x, axis=-1, keepdims=True) + EPS) * g


def rope(x, pos):
    inv = 1.0 / (THETA ** (np.arange(0, HD, 2) / HD))
    ang = pos * inv
    c, s = np.cos(ang)[None, :], np.sin(ang)[None, :]
    x1, x2 = x[:, : HD // 2], x[:, HD // 2 :]
    return np.concatenate([x1 * c - x2 * s, x2 * c + x1 * s], axis=-1)


tokens = [0, 1]
x = np.stack([emb_row(t) for t in tokens])  # [2,4096]
print("emb", x.shape, float(x.min()), float(x.max()), float(x.std()))

Wq, Wk, Wv, Wo = (
    w("blk.0.attn_q.weight"),
    w("blk.0.attn_k.weight"),
    w("blk.0.attn_v.weight"),
    w("blk.0.attn_output.weight"),
)
an, qn, kn = (
    w("blk.0.attn_norm.weight"),
    w("blk.0.attn_q_norm.weight"),
    w("blk.0.attn_k_norm.weight"),
)

h = rms(x, an)
q = (h @ Wq.T).reshape(2, H, HD)
k = (h @ Wk.T).reshape(2, KV, HD)
v = (h @ Wv.T).reshape(2, KV, HD)

q = np.stack([rms(q[t], qn) for t in range(2)])
k = np.stack([rms(k[t], kn) for t in range(2)])
for t in range(2):
    q[t] = rope(q[t], t)
    k[t] = rope(k[t], t)

print("q", q.shape, float(q.std()), "k", k.shape, float(k.std()))

att = np.zeros((2, H, HD), dtype=np.float32)
for t in range(2):
    for hh in range(H):
        kvh = hh // (H // KV)
        sc = k[: t + 1, kvh] @ q[t, hh] / np.sqrt(HD)
        p = np.exp(sc - sc.max())
        p /= p.sum()
        att[t, hh] = p @ v[: t + 1, kvh]

o = att.reshape(2, DIM) @ Wo.T
x = x + o
fn, Wg, Wu, Wd = (
    w("blk.0.ffn_norm.weight"),
    w("blk.0.ffn_gate.weight"),
    w("blk.0.ffn_up.weight"),
    w("blk.0.ffn_down.weight"),
)
fh = rms(x, fn)
act = (fh @ Wg.T) * (1.0 / (1.0 + np.exp(-(fh @ Wg.T)))) * (fh @ Wu.T)
x = x + act @ Wd.T

print("out", x.shape, float(x.min()), float(x.max()), float(x.mean()), float(x.std()))
print("token1[:8]", x[1, :8].tolist())
assert np.isfinite(x).all(), "non-finite output"
print("QWEN_LAYER0_NUMERIC_OK")
