#!/usr/bin/env python3
"""Minimal GGUF reader for one Qwen3-8B tensor.

The 8B GGUF is ~8.7 GB, so this module seeks directly to the requested tensor
instead of loading the file. Only the metadata, tensor directory, and the
selected tensor are read. Q8_0 is decoded to float32; F16/F32 are also accepted.

GGUF stores dimensions with ne[0] as the fastest axis; a linear weight is
therefore returned as [ne1, ne0] = [out_features, in_features].
"""

from __future__ import annotations

import argparse
import json
import struct
from dataclasses import dataclass
from pathlib import Path

import numpy as np

GGUF_MAGIC = b"GGUF"
GGML_F32 = 0
GGML_F16 = 1
GGML_Q8_0 = 8
Q8_0_BLOCK = 32
Q8_0_BYTES = 34

_TYPE_NAMES = {GGML_F32: "F32", GGML_F16: "F16", GGML_Q8_0: "Q8_0"}


class GGUFError(RuntimeError):
    pass


@dataclass(frozen=True)
class TensorInfo:
    name: str
    dims: tuple[int, ...]
    ggml_type: int
    offset: int

    @property
    def n_elements(self) -> int:
        return int(np.prod(self.dims, dtype=np.int64))

    @property
    def nbytes(self) -> int:
        if self.ggml_type == GGML_Q8_0:
            if self.n_elements % Q8_0_BLOCK:
                raise GGUFError(f"{self.name}: Q8_0 elements not a multiple of 32")
            return self.n_elements // Q8_0_BLOCK * Q8_0_BYTES
        if self.ggml_type == GGML_F16:
            return self.n_elements * 2
        if self.ggml_type == GGML_F32:
            return self.n_elements * 4
        raise GGUFError(f"{self.name}: unsupported ggml type {self.ggml_type}")


def _read_exact(f, n: int) -> bytes:
    b = f.read(n)
    if len(b) != n:
        raise GGUFError(f"short read: wanted {n}, got {len(b)}")
    return b


def _read_u32(f) -> int:
    return struct.unpack("<I", _read_exact(f, 4))[0]


def _read_u64(f) -> int:
    return struct.unpack("<Q", _read_exact(f, 8))[0]


def _read_string(f) -> str:
    n = _read_u64(f)
    return _read_exact(f, n).decode("utf-8", "replace")


def _skip_value(f, vtype: int) -> None:
    sizes = {0: 1, 1: 1, 2: 2, 3: 2, 4: 4, 5: 4, 6: 4, 7: 1, 10: 8, 11: 8, 12: 8}
    if vtype == 8:
        _read_string(f)
    elif vtype == 9:
        etype = _read_u32(f)
        count = _read_u64(f)
        for _ in range(count):
            _skip_value(f, etype)
    elif vtype in sizes:
        _read_exact(f, sizes[vtype])
    else:
        raise GGUFError(f"unknown metadata value type {vtype}")


def _align_up(x: int, a: int) -> int:
    return (x + a - 1) // a * a


class GGUFReader:
    def __init__(self, path: str | Path):
        self.path = Path(path)
        self.metadata: dict[str, object] = {}
        self.tensors: dict[str, TensorInfo] = {}
        with self.path.open("rb") as f:
            if _read_exact(f, 4) != GGUF_MAGIC:
                raise GGUFError("not a GGUF file")
            version = _read_u32(f)
            if version not in (2, 3):
                raise GGUFError(f"unsupported GGUF version {version}")
            n_tensors = _read_u64(f)
            n_kv = _read_u64(f)
            for _ in range(n_kv):
                key = _read_string(f)
                vtype = _read_u32(f)
                # Only alignment is needed by this reader; skip the rest.
                if key == "general.alignment" and vtype == 4:
                    self.metadata[key] = _read_u32(f)
                else:
                    _skip_value(f, vtype)
            for _ in range(n_tensors):
                name = _read_string(f)
                n_dims = _read_u32(f)
                dims = tuple(_read_u64(f) for _ in range(n_dims))
                ggml_type = _read_u32(f)
                offset = _read_u64(f)
                self.tensors[name] = TensorInfo(name, dims, ggml_type, offset)
            self.data_start = _align_up(
                f.tell(), int(self.metadata.get("general.alignment", 32))
            )

    def info(self, name: str) -> TensorInfo:
        try:
            return self.tensors[name]
        except KeyError as exc:
            raise GGUFError(f"tensor not found: {name}") from exc

    def read_bytes(self, name: str) -> bytes:
        ti = self.info(name)
        with self.path.open("rb") as f:
            f.seek(self.data_start + ti.offset)
            return _read_exact(f, ti.nbytes)

    def read_rows(self, name: str, start: int, count: int) -> np.ndarray:
        """Read [start, start+count) output rows of a 2-D tensor."""
        ti = self.info(name)
        if len(ti.dims) != 2:
            raise GGUFError(f"{name}: read_rows needs a 2-D tensor")
        ne0, ne1 = ti.dims
        if start < 0 or count < 0 or start + count > ne1:
            raise GGUFError(f"{name}: rows {start}..{start + count} out of range")
        if ti.ggml_type == GGML_Q8_0:
            row_bytes = ne0 // Q8_0_BLOCK * Q8_0_BYTES
            with self.path.open("rb") as f:
                f.seek(self.data_start + ti.offset + start * row_bytes)
                raw = _read_exact(f, count * row_bytes)
            blocks = np.frombuffer(raw, dtype=np.uint8).reshape(-1, Q8_0_BYTES)
            d = (
                np.ascontiguousarray(blocks[:, :2])
                .view("<f2")
                .reshape(-1, 1)
                .astype(np.float32)
            )
            q = blocks[:, 2:].view(np.int8).astype(np.float32)
            return (d * q).reshape(count, ne0)
        return self.read_tensor(name)[start : start + count]

    def read_row(self, name: str, row: int) -> np.ndarray:
        """Read one output row (ne1 index) of a 2-D tensor without loading it all."""
        ti = self.info(name)
        if len(ti.dims) != 2:
            raise GGUFError(f"{name}: read_row needs a 2-D tensor")
        ne0, ne1 = ti.dims
        if not 0 <= row < ne1:
            raise GGUFError(f"{name}: row {row} out of range 0..{ne1 - 1}")
        if ti.ggml_type == GGML_Q8_0:
            row_bytes = ne0 // Q8_0_BLOCK * Q8_0_BYTES
            with self.path.open("rb") as f:
                f.seek(self.data_start + ti.offset + row * row_bytes)
                raw = _read_exact(f, row_bytes)
            blocks = np.frombuffer(raw, dtype=np.uint8).reshape(-1, Q8_0_BYTES)
            d = (
                np.ascontiguousarray(blocks[:, :2])
                .view("<f2")
                .reshape(-1, 1)
                .astype(np.float32)
            )
            q = blocks[:, 2:].view(np.int8).astype(np.float32)
            return (d * q).reshape(-1)
        w = self.read_tensor(name)
        return w[row]

    def read_tensor(self, name: str) -> np.ndarray:
        ti = self.info(name)
        raw = self.read_bytes(name)
        if ti.ggml_type == GGML_Q8_0:
            blocks = np.frombuffer(raw, dtype=np.uint8).reshape(-1, Q8_0_BYTES)
            d = (
                np.ascontiguousarray(blocks[:, :2])
                .view("<f2")
                .reshape(-1, 1)
                .astype(np.float32)
            )
            q = blocks[:, 2:].view(np.int8).astype(np.float32)
            flat = (d * q).reshape(-1)
        elif ti.ggml_type == GGML_F16:
            flat = np.frombuffer(raw, dtype="<f2").astype(np.float32)
        elif ti.ggml_type == GGML_F32:
            flat = np.frombuffer(raw, dtype="<f4").astype(np.float32)
        else:
            raise GGUFError(f"unsupported type for {name}")
        # ne[0] is fastest: reshape reversed dims, then return [out, in].
        return flat.reshape(tuple(reversed(ti.dims)))

    def describe(self, name: str) -> dict:
        ti = self.info(name)
        return {
            "name": ti.name,
            "dims_ne": list(ti.dims),
            "shape_out_in": list(reversed(ti.dims)),
            "type": _TYPE_NAMES.get(ti.ggml_type, str(ti.ggml_type)),
            "nbytes": ti.nbytes,
        }


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--gguf", required=True)
    ap.add_argument("--list", action="store_true")
    ap.add_argument("--tensor")
    ap.add_argument("--out-npy")
    args = ap.parse_args()
    r = GGUFReader(args.gguf)
    if args.list:
        for name, ti in r.tensors.items():
            print(json.dumps(r.describe(name), ensure_ascii=False))
        return 0
    if not args.tensor:
        ap.error("--tensor or --list is required")
    w = r.read_tensor(args.tensor)
    print(
        json.dumps(
            {
                **r.describe(args.tensor),
                "decoded_shape": list(w.shape),
                "min": float(w.min()),
                "max": float(w.max()),
                "mean_abs": float(np.abs(w).mean()),
            },
            ensure_ascii=False,
        )
    )
    if args.out_npy:
        np.save(args.out_npy, w)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
