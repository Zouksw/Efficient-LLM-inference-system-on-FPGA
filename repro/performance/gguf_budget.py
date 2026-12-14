#!/usr/bin/env python3
"""GGUF weight-budget scanner for the ZCU102 roofline.

Reads only the GGUF header (metadata + tensor infos), so it is cheap even for
multi-GB files.  It reports the exact on-disk bytes per tensor type and the
bytes that must be streamed for one decode token (everything except the token
embedding table, which is a single row lookup at decode).

No model data is loaded and no file is modified.
"""

from __future__ import annotations

import argparse
import json
import struct
from collections import Counter, defaultdict
from pathlib import Path

# ggml type -> (weights per block, bytes per block)
GGML_TYPES = {
    0: ("F32", 1, 4),
    1: ("F16", 1, 2),
    2: ("Q4_0", 32, 18),
    3: ("Q4_1", 32, 20),
    6: ("Q5_0", 32, 22),
    7: ("Q5_1", 32, 24),
    8: ("Q8_0", 32, 34),
    9: ("Q8_1", 32, 36),
    10: ("Q2_K", 256, 84),
    11: ("Q3_K", 256, 110),
    12: ("Q4_K", 256, 144),
    13: ("Q5_K", 256, 176),
    14: ("Q6_K", 256, 210),
    15: ("Q8_K", 256, 292),
    16: ("IQ2_XXS", 256, 66),
    17: ("IQ2_XS", 256, 74),
    18: ("IQ3_XXS", 256, 98),
    19: ("IQ1_S", 256, 50),
    20: ("IQ4_NL", 32, 18),
    21: ("IQ3_S", 256, 110),
    22: ("IQ2_S", 256, 82),
    23: ("IQ4_XS", 256, 136),
    24: ("I8", 1, 1),
    25: ("I16", 1, 2),
    26: ("I32", 1, 4),
    27: ("I64", 1, 8),
    28: ("F64", 1, 8),
    29: ("IQ1_M", 256, 56),
    30: ("BF16", 1, 2),
    31: ("Q4_0_4_4", 32, 18),
    32: ("Q4_0_4_8", 32, 18),
    33: ("Q4_0_8_8", 32, 18),
    34: ("TQ1_0", 256, 54),
    35: ("TQ2_0", 256, 66),
    36: ("IQ4_NL_4_4", 32, 18),
    37: ("IQ4_NL_4_8", 32, 18),
    38: ("IQ4_NL_8_8", 32, 18),
}

# scalar metadata value sizes
SCALAR = {0: 1, 1: 1, 2: 2, 3: 2, 4: 4, 5: 4, 6: 4, 7: 1, 10: 8, 11: 8, 12: 8}


class Reader:
    def __init__(self, f):
        self.f = f

    def u32(self) -> int:
        return struct.unpack("<I", self.f.read(4))[0]

    def u64(self) -> int:
        return struct.unpack("<Q", self.f.read(8))[0]

    def string(self) -> str:
        n = self.u64()
        return self.f.read(n).decode("utf-8", "replace")

    def skip_value(self, vtype: int):
        if vtype in SCALAR:
            self.f.seek(SCALAR[vtype], 1)
        elif vtype == 8:
            self.f.seek(self.u64(), 1)
        elif vtype == 9:
            etype = self.u32()
            n = self.u64()
            if etype in SCALAR:
                self.f.seek(SCALAR[etype] * n, 1)
            elif etype == 8:
                for _ in range(n):
                    self.f.seek(self.u64(), 1)
            else:
                raise ValueError(f"unsupported array element type {etype}")
        else:
            raise ValueError(f"unsupported metadata type {vtype}")


def tensor_bytes(n_elements: int, ggml_type: int) -> int:
    name, block, nbytes = GGML_TYPES[ggml_type]
    if n_elements % block:
        raise ValueError(f"{name}: {n_elements} not divisible by block {block}")
    return (n_elements // block) * nbytes


def scan(path: Path) -> dict:
    with path.open("rb") as f:
        magic = f.read(4)
        if magic != b"GGUF":
            raise ValueError("not a GGUF file")
        version = struct.unpack("<I", f.read(4))[0]
        r = Reader(f)
        tensor_count = r.u64()
        kv_count = r.u64()
        arch = None
        name = None
        for _ in range(kv_count):
            key = r.string()
            vtype = r.u32()
            if key == "general.architecture" and vtype == 8:
                arch = r.string()
            elif key == "general.name" and vtype == 8:
                name = r.string()
            else:
                r.skip_value(vtype)

        tensors = []
        type_bytes = Counter()
        type_count = Counter()
        total = 0
        decode = 0
        per_layer = defaultdict(lambda: {"bytes": 0, "tensors": 0})
        for _ in range(tensor_count):
            tname = r.string()
            nd = r.u32()
            dims = [r.u64() for _ in range(nd)]
            ttype = r.u32()
            _offset = r.u64()
            n_elements = 1
            for d in dims:
                n_elements *= d
            nbytes = tensor_bytes(n_elements, ttype)
            tname_s = GGML_TYPES[ttype][0]
            tensors.append(
                {
                    "name": tname,
                    "dims": dims,
                    "type": tname_s,
                    "elements": n_elements,
                    "bytes": nbytes,
                }
            )
            total += nbytes
            type_bytes[tname_s] += nbytes
            type_count[tname_s] += 1
            if "token_embd" not in tname:
                decode += nbytes
            # layer bucket: blk.N.*
            if tname.startswith("blk."):
                layer = tname.split(".")[1]
                per_layer[layer]["bytes"] += nbytes
                per_layer[layer]["tensors"] += 1

    return {
        "file": str(path),
        "file_bytes": path.stat().st_size,
        "gguf_version": version,
        "architecture": arch,
        "name": name,
        "tensor_count": tensor_count,
        "tensor_bytes_total": total,
        "decode_weight_bytes": decode,
        "embedding_bytes": total - decode,
        "types": {
            k: {"tensors": type_count[k], "bytes": v}
            for k, v in sorted(type_bytes.items(), key=lambda kv: -kv[1])
        },
        "layers": len(per_layer),
        "layer_bytes": {
            k: v["bytes"]
            for k, v in sorted(per_layer.items(), key=lambda kv: int(kv[0]))
        },
        "tensors": tensors,
    }


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("gguf", nargs="+", type=Path)
    ap.add_argument("--out", type=Path)
    args = ap.parse_args()
    rows = []
    for p in args.gguf:
        d = scan(p)
        rows.append(d)
        print(
            f"{p.name}: {d['file_bytes']:,} B file, {d['tensor_bytes_total']:,} B tensors, "
            f"{d['decode_weight_bytes']:,} B decode/token, {d['layers']} layers, "
            f"types={', '.join(f'{k}:{v['bytes']:,}' for k, v in d['types'].items())}"
        )
    if args.out:
        args.out.parent.mkdir(parents=True, exist_ok=True)
        args.out.write_text(
            json.dumps(rows, ensure_ascii=False, indent=2), encoding="utf-8"
        )
        print(f"wrote {args.out}")


if __name__ == "__main__":
    main()
