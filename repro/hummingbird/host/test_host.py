#!/usr/bin/env python3
"""Phase-2A host contract tests (no board, no 8B tensors)."""

from __future__ import annotations

import sys
import unittest
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from hb_decode import HBTinyModel  # noqa: E402
from hb_format import (  # noqa: E402
    W4Tensor,
    dequant_w4,
    memory_plan,
    pack_w4,
    qwen3_8b,
    tiny,
    unpack_w4,
)


class HostContractTest(unittest.TestCase):
    def test_pack_roundtrip(self):
        rng = np.random.default_rng(1)
        q = rng.integers(-7, 8, size=(4, 256), dtype=np.int8)
        self.assertTrue(np.array_equal(unpack_w4(pack_w4(q), 4, 256), q))

    def test_dequant_error(self):
        rng = np.random.default_rng(2)
        w = rng.normal(size=(16, 256)).astype(np.float32)
        t = W4Tensor.from_float(w)
        err = np.abs(t.dequant() - w)
        self.assertLessEqual(float(err.max()), 0.6 * float(t.scales.max()))

    def test_linear_matches_dequant(self):
        rng = np.random.default_rng(3)
        w = rng.normal(size=(32, 64)).astype(np.float32)
        t = W4Tensor.from_float(w)
        x = rng.normal(size=(3, 64)).astype(np.float32)
        y = t.linear(x)
        ref = x @ t.dequant().T
        scale = max(1.0, float(np.abs(ref).max()))
        self.assertLess(float(np.abs(y - ref).max()) / scale, 0.02)

    def test_tiny_decode(self):
        cfg = tiny()
        a, b = HBTinyModel(cfg), HBTinyModel(cfg)
        la = lb = None
        for pos in range(2):
            la = a.decode(7 + pos, pos)
            lb = b.decode(7 + pos, pos)
        self.assertEqual(la.shape, (cfg.vocab,))
        self.assertTrue(np.isfinite(la).all())
        self.assertTrue(np.array_equal(la, lb))
        self.assertEqual(len(a.kv[0]["k"]), 2)

    def test_qwen3_plan(self):
        p = memory_plan(qwen3_8b())
        self.assertLess(p["resident_weights_kv_mib"], 4096)
        self.assertGreater(p["per_step_mb_decimal"], 3850)
        self.assertLess(p["per_step_mb_decimal"], 3950)
        self.assertGreater(p["tok_s_at_17_06_gbps_93pct"], 4.0)
        self.assertLess(p["tok_s_at_17_06_gbps_93pct"], 4.2)


if __name__ == "__main__":
    unittest.main(verbosity=2)
