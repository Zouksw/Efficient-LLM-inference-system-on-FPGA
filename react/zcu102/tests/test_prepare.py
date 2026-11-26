#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Offline tests for prepare_data.py -- synthetic data only, no network.

Golden values in test_sample_* were produced by executing the official
notebook cell verbatim (fetched 2026-10-24 from api.github.com
ysymyth/ReAct master hotpotqa.ipynb / FEVER.ipynb, identical final cells):

    idxs = list(range(7405))
    random.Random(233).shuffle(idxs)

first 10 on CPython 3.12: [3687, 6238, 5388, 3522, 3824, 2866, 1551,
2544, 1557, 5762]
"""

import importlib.util
import json
import random
import sys
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
_spec = importlib.util.spec_from_file_location(
    "prepare_data", HERE.parent / "prepare_data.py")
prepare_data = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(prepare_data)

GOLDEN_FIRST10 = [3687, 6238, 5388, 3522, 3824, 2866, 1551, 2544, 1557, 5762]


def synthetic_hotpot(n):
    return [{"question": "q%d?" % i, "answer": "a%d" % i, "type": "bridge"}
            for i in range(n)]


def synthetic_fever_lines(n):
    lines = []
    for i in range(n):
        lines.append(json.dumps(
            {"id": i, "verifiable": "VERIFIABLE", "label": "SUPPORTS",
             "claim": "claim number %d." % i,
             "evidence": [[[i, None, None, None]]]}).encode("utf-8"))
    return lines


class TestOfficialSample(unittest.TestCase):
    def test_matches_official_notebook_golden(self):
        idxs = prepare_data.official_sample(7405, 10)
        self.assertEqual(idxs, GOLDEN_FIRST10)

    def test_notebook_reference_implementation_agrees(self):
        # re-run the notebook cell verbatim, independently
        idxs = list(range(7405))
        random.Random(233).shuffle(idxs)
        self.assertEqual(prepare_data.official_sample(7405, 500), idxs[:500])

    def test_deterministic_across_calls(self):
        a = prepare_data.official_sample(7405, 500)
        b = prepare_data.official_sample(7405, 500)
        self.assertEqual(a, b)

    def test_seed_change_alters_sample(self):
        self.assertNotEqual(prepare_data.official_sample(7405, 50),
                            prepare_data.official_sample(7405, 50, seed=1))

    def test_pool_prefix_property(self):
        idxs = prepare_data.official_sample(7405, 500)
        self.assertEqual(len(idxs), 500)
        self.assertTrue(all(0 <= i < 7405 for i in idxs))
        self.assertEqual(len(set(idxs)), 500)  # no duplicates
        # official run order is the shuffled order, not sorted
        self.assertNotEqual(idxs, sorted(idxs))

    def test_caps_at_pool_size(self):
        self.assertEqual(len(prepare_data.official_sample(10, 500)), 10)

    def test_fever_uses_notebook_pool_7405_not_9999(self):
        # FEVER.ipynb final cell is verbatim list(range(7405)) although the
        # data file has 9,999 lines; our sampling must stay notebook-verbatim
        self.assertEqual(prepare_data.OFFICIAL_POOL, 7405)
        self.assertEqual(prepare_data.official_sample(
            prepare_data.OFFICIAL_POOL, 3), GOLDEN_FIRST10[:3])


class TestHotpotSchema(unittest.TestCase):
    def test_ysymyth_variant_accepted(self):
        variant = prepare_data.validate_hotpot(
            synthetic_hotpot(7405), expected=7405)
        self.assertEqual(variant, "ysymyth-trimmed")

    def test_full_schema_variant_accepted(self):
        entries = synthetic_hotpot(7405)
        for d in entries:
            d.update({"id": "x", "context": [["t", ["s"]]],
                      "supporting_facts": ["t", 0], "level": "hard"})
        variant = prepare_data.validate_hotpot(entries, expected=7405)
        self.assertEqual(variant, "full-schema")

    def test_missing_answer_rejected(self):
        entries = synthetic_hotpot(7405)
        del entries[10]["answer"]
        with self.assertRaises(prepare_data.DataError):
            prepare_data.validate_hotpot(entries, expected=7405)

    def test_wrong_count_rejected(self):
        with self.assertRaises(prepare_data.DataError):
            prepare_data.validate_hotpot(synthetic_hotpot(999), expected=7405)

    def test_non_list_rejected(self):
        with self.assertRaises(prepare_data.DataError):
            prepare_data.validate_hotpot({"question": "q"}, expected=7405)


class TestFeverSchema(unittest.TestCase):
    def _write(self, tmpdir, lines):
        p = tmpdir / "f.jsonl"
        p.write_bytes(b"\n".join(lines) + b"\n")
        return p

    def test_parse_and_count(self):
        import tempfile
        with tempfile.TemporaryDirectory() as td:
            p = self._write(Path(td), synthetic_fever_lines(9999))
            raw, parsed = prepare_data.load_fever_lines(p, expected=9999)
            self.assertEqual(len(raw), 9999)
            self.assertEqual(parsed[0]["label"], "SUPPORTS")
            self.assertEqual(parsed[42]["claim"], "claim number 42.")

    def test_wrong_line_count_rejected(self):
        import tempfile
        with tempfile.TemporaryDirectory() as td:
            p = self._write(Path(td), synthetic_fever_lines(10))
            with self.assertRaises(prepare_data.DataError):
                prepare_data.load_fever_lines(p, expected=9999)

    def test_missing_claim_rejected(self):
        import tempfile
        lines = synthetic_fever_lines(3)
        bad = json.loads(lines[1])
        del bad["claim"]
        lines[1] = json.dumps(bad).encode("utf-8")
        with tempfile.TemporaryDirectory() as td:
            p = self._write(Path(td), lines)
            with self.assertRaises(prepare_data.DataError):
                prepare_data.load_fever_lines(p, expected=3)

    def test_lines_preserved_byte_verbatim(self):
        # fever sampling copies original raw lines, not re-serialized JSON
        import tempfile
        lines = synthetic_fever_lines(50)
        idx = prepare_data.official_sample(50, 3)  # indices valid for 50 lines
        with tempfile.TemporaryDirectory() as td:
            src = self._write(Path(td), lines)
            raw, _ = prepare_data.load_fever_lines(src, expected=50)
            out = Path(td) / "out.jsonl"
            prepare_data.write_json_lines(out, [raw[i] for i in idx])
            self.assertEqual(out.read_bytes(),
                             b"\n".join(lines[i] for i in idx) + b"\n")


class TestSmokeFixtures(unittest.TestCase):
    def test_hotpot_smoke_is_sample_prefix(self):
        entries = synthetic_hotpot(7405)
        idxs = prepare_data.official_sample(7405, 3)
        smoke = [entries[i] for i in idxs]
        self.assertEqual([s["question"] for s in smoke],
                         ["q%d?" % i for i in idxs])
        self.assertEqual(len(smoke), 3)

    def test_fallback_fixture_official_schema(self):
        fb = prepare_data.FALLBACK_HOTPOT_SMOKE
        self.assertEqual(len(fb), 3)
        for d in fb:
            self.assertIn("question", d)
            self.assertIn("answer", d)
            self.assertIn("type", d)
        self.assertEqual(len({d["question"] for d in fb}), 3)


if __name__ == "__main__":
    unittest.main()
