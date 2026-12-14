#!/usr/bin/env python3
"""M1 regression: real Qwen3-8B layer 0 packed as W4 g128."""

from __future__ import annotations

import json
import unittest
from pathlib import Path

import numpy as np

from hb_format import W4Tensor, pack_w4, unpack_w4
from hb_real_layer import forward_layer, load_layer

LAYER_DIR = Path(__file__).resolve().parents[3] / "build/repro/hummingbird/m1/layer0"
HAVE_LAYER = (LAYER_DIR / "layer_manifest.json").exists()


@unittest.skipUnless(HAVE_LAYER, "packed layer0 not present")
class RealLayerTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.w = load_layer(LAYER_DIR)
        cls.manifest = json.loads((LAYER_DIR / "layer_manifest.json").read_text())

    def test_manifest_memory(self):
        m = self.manifest
        self.assertEqual(m["layer"], 0)
        self.assertEqual(m["group"], 128)
        self.assertEqual(m["tensors"], 11)
        self.assertEqual(m["q8_source_bytes"], 205_030_400)
        self.assertEqual(m["w4_qweight_bytes"], 192_937_984)
        self.assertEqual(m["w4_scale_bytes"], 3_014_656)
        self.assertEqual(m["w4_payload_bytes"], 195_952_640)

    def test_shapes(self):
        self.assertEqual(self.w["attn_q"].q.shape, (4096, 4096))
        self.assertEqual(self.w["attn_k"].q.shape, (1024, 4096))
        self.assertEqual(self.w["attn_v"].q.shape, (1024, 4096))
        self.assertEqual(self.w["attn_output"].q.shape, (4096, 4096))
        self.assertEqual(self.w["ffn_gate"].q.shape, (12288, 4096))
        self.assertEqual(self.w["ffn_up"].q.shape, (12288, 4096))
        self.assertEqual(self.w["ffn_down"].q.shape, (4096, 12288))
        self.assertEqual(self.w["attn_q_norm"].shape, (128,))
        self.assertEqual(self.w["attn_norm"].shape, (4096,))

    def test_nibble_roundtrip(self):
        for name in (
            "attn_q",
            "attn_k",
            "attn_v",
            "attn_output",
            "ffn_gate",
            "ffn_up",
            "ffn_down",
        ):
            t: W4Tensor = self.w[name]
            back = unpack_w4(pack_w4(t.q), t.q.shape[0], t.q.shape[1])
            np.testing.assert_array_equal(back, t.q, err_msg=name)

    def test_forward(self):
        rng = np.random.default_rng(20261128)
        x = rng.standard_normal(4096).astype(np.float32)
        y = forward_layer(self.w, x)
        self.assertEqual(y.shape, (4096,))
        self.assertTrue(np.isfinite(y).all())
        self.assertAlmostEqual(float(y.mean()), 0.0, delta=0.2)


if __name__ == "__main__":
    unittest.main(verbosity=2)
