"""qwen3_8b_slices.py —— 给方案 S15 的单算子对拍切真实张量切片（主机上做，切片随 SD 卡带上板）

每种种权重类型从 GGUF 里切一个张量的前若干行，配一行固定的 F32 激活，写成一个切片文件，
tools/qwen3_8b_single 在板上拿它去驱动 v5 核、与可移植模型逐位对拍。

切片文件（小端）：
    magic "Q8BS"（4 字节）、version u32 = 1、wtype u32（GGML 类型值）、k u32、rows u32，
    然后是权重（rows × k/256 个块，GGUF 的块字节照抄，行优先连续），再是 k 个 F32 激活。
激活用固定种子生成（区间 [-1, 1)，每 7 个有一个缩到 1%），主机与板上读到的是同一份字节，不靠重新生成。

用法：
    uv run --frozen --no-sync --project hls4ml python -I -X utf8 tools/qwen3_8b_slices.py \
        --out build/qwen3-8b/bringup/root/slices [--q2k GGUF] [--q3k GGUF] [--q4k GGUF] [--q6k GGUF] [--k 4096] [--rows 16]
        不给某个类型的 GGUF 就用默认的：Q2_K 取 build/qwen3-8b/dl/q2_k/Qwen3-8B-Q2_K.gguf，
        Q4_K、Q6_K 取 chipdoctor/models/Qwen3-0.6B-Q4_K_M.gguf；Q3_K 没有默认来源（8B 的 L0、I2 里没有 Q3_K，
        要等 S3 生成含 Q3_K 的档，再用 --q3k 指过去）。找不到某种类型就报出来，退出码 1。

只读 GGUF 的头部与张量目录，权重只读要切的那几行。
"""

import argparse
import os
import struct
import sys

MAGIC = b"Q8BS"
VERSION = 1
QK = 256
BLOCK_BYTES = {10: 84, 11: 110, 12: 144, 14: 210}       # Q2_K、Q3_K、Q4_K、Q6_K
TYPE_NAMES = {10: "Q2_K", 11: "Q3_K", 12: "Q4_K", 14: "Q6_K"}

GGUF_MAGIC = 0x46554747                                   # 文件里是字节序 "GGUF"，按小端读成 u32 是这个值
GGUF_VERSION = 3
# GGUF 的值类型（ggml_ftype 同序）
T_UINT8, T_INT8, T_UINT16, T_INT16, T_UINT32, T_INT32, T_FLOAT32, T_BOOL, T_STRING, T_ARRAY = range(0, 10)
T_UINT64, T_INT64, T_FLOAT64 = 10, 11, 12
SCALAR_SIZE = {T_UINT8: 1, T_INT8: 1, T_UINT16: 2, T_INT16: 2, T_UINT32: 4, T_INT32: 4, T_FLOAT32: 4, T_BOOL: 1,
               T_UINT64: 8, T_INT64: 8, T_FLOAT64: 8}


class Fail(Exception):
    pass


def read_exact(fh, n):
    data = fh.read(n)
    if len(data) != n:
        raise Fail("文件不够长：要读 %d 字节，只读到 %d" % (n, len(data)))
    return data


def read_string(fh):
    (n,) = struct.unpack("<Q", read_exact(fh, 8))
    return read_exact(fh, n).decode("utf-8", errors="replace")


def skip_value(fh, vtype):
    if vtype == T_STRING:
        read_string(fh)
        return
    if vtype == T_ARRAY:
        (etype,) = struct.unpack("<I", read_exact(fh, 4))
        (n,) = struct.unpack("<Q", read_exact(fh, 8))
        if etype == T_STRING:
            for _ in range(n):
                read_string(fh)
        else:
            if etype not in SCALAR_SIZE:
                raise Fail("不认识的数组元素类型 %d" % etype)
            fh.seek(SCALAR_SIZE[etype] * n, 1)
        return
    if vtype not in SCALAR_SIZE:
        raise Fail("不认识的值类型 %d" % vtype)
    fh.seek(SCALAR_SIZE[vtype], 1)


def read_tensor_dir(path):
    """返回 (alignment, [(name, dims, type, offset)])。dims 照 GGUF 的顺序：dims[0] 是连续维的长度。"""
    tensors = []
    with open(path, "rb") as fh:
        (magic, version, n_tensors, n_kv) = struct.unpack("<IIQQ", read_exact(fh, 24))
        if magic != GGUF_MAGIC:
            raise Fail("%s 不是 GGUF（magic %08x）" % (path, magic))
        if version != GGUF_VERSION:
            raise Fail("%s 是 GGUF v%d，本工具只认 v3" % (path, version))
        alignment = 32
        for _ in range(n_kv):
            key = read_string(fh)
            (vtype,) = struct.unpack("<I", read_exact(fh, 4))
            if key == "general.alignment" and vtype in (T_UINT32, T_UINT64):
                (alignment,) = struct.unpack("<I" if vtype == T_UINT32 else "<Q", read_exact(fh, SCALAR_SIZE[vtype]))
                continue
            skip_value(fh, vtype)
        for _ in range(n_tensors):
            name = read_string(fh)
            (n_dims,) = struct.unpack("<I", read_exact(fh, 4))
            dims = struct.unpack("<%dQ" % n_dims, read_exact(fh, 8 * n_dims))
            (wtype,) = struct.unpack("<I", read_exact(fh, 4))
            (offset,) = struct.unpack("<Q", read_exact(fh, 8))
            tensors.append((name, dims, wtype, offset))
        data_start = (fh.tell() + alignment - 1) // alignment * alignment
    return data_start, tensors


def find_tensor(tensors, wtype, k, rows):
    """挑一个 wtype 类型、收缩维正好是 k（或比 k 大且 k 是 256 的倍数时也能切前 k 列？不能：行里的块是连着的，
    切前 k 列要逐行挪）、行数不少于 rows 的二维张量。优先挑名字里带 attn_q 的（每层都有，位置固定）。"""
    cands = [t for t in tensors if t[2] == wtype and len(t[1]) == 2 and t[1][0] == k and t[1][1] >= rows]
    if not cands:
        return None
    cands.sort(key=lambda t: (0 if "attn_q" in t[0] else 1, t[0]))
    return cands[0]


def activation(k, seed):
    """固定种子的 F32 激活：与测试平台一个口径（LCG，区间 [-1, 1)，每 7 个缩到 1%）。返回打包好的字节。"""
    out = bytearray()
    state = seed & 0xFFFFFFFF
    for i in range(k):
        state = (state * 1664525 + 1013904223) & 0xFFFFFFFF
        v = ((state >> 8) / 8388608.0 - 1.0) * (0.01 if i % 7 == 0 else 1.0)
        out += struct.pack("<f", v)
    return bytes(out)


def make_slice(gguf, wtype, k, rows, out_path):
    data_start, tensors = read_tensor_dir(gguf)
    t = find_tensor(tensors, wtype, k, rows)
    if t is None:
        raise Fail("%s 里没有 %s、收缩维 %d、行数 ≥ %d 的二维张量" % (gguf, TYPE_NAMES[wtype], k, rows))
    name, dims, _, offset = t
    bs = BLOCK_BYTES[wtype]
    row_bytes = (k // QK) * bs
    with open(gguf, "rb") as fh:
        fh.seek(data_start + offset)
        weights = read_exact(fh, row_bytes * rows)
    header = MAGIC + struct.pack("<IIII", VERSION, wtype, k, rows)
    with open(out_path, "wb") as out:
        out.write(header)
        out.write(weights)
        out.write(activation(k, 0x5EED0000 + wtype))
    return name, dims[1]


def main():
    repo = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    ap = argparse.ArgumentParser(description="给 S15 单算子对拍切真实张量切片")
    ap.add_argument("--out", required=True, help="输出目录（生成 Q2_K.bin、Q3_K.bin、Q4_K.bin、Q6_K.bin）")
    ap.add_argument("--q2k", default=os.path.join(repo, "build", "qwen3-8b", "dl", "q2_k", "Qwen3-8B-Q2_K.gguf"))
    ap.add_argument("--q3k", default="", help="含 Q3_K 张量的 GGUF（没有默认来源）")
    ap.add_argument("--q4k", default=os.path.join(repo, "chipdoctor", "models", "Qwen3-0.6B-Q4_K_M.gguf"))
    ap.add_argument("--q6k", default=os.path.join(repo, "chipdoctor", "models", "Qwen3-0.6B-Q4_K_M.gguf"))
    ap.add_argument("--k", type=int, default=4096, help="收缩维（256 的倍数）")
    ap.add_argument("--rows", type=int, default=16, help="每个切片取的行数（4 的倍数）")
    args = ap.parse_args()
    if args.k % QK != 0 or args.k <= 0:
        ap.error("--k 要是 256 的倍数")
    if args.rows % 4 != 0 or args.rows <= 0:
        ap.error("--rows 要是 4 的倍数（出口 A/C 按结果字读）")
    os.makedirs(args.out, exist_ok=True)
    missing = []
    for wtype, gguf in ((10, args.q2k), (11, args.q3k), (12, args.q4k), (14, args.q6k)):
        name = TYPE_NAMES[wtype] + ".bin"
        if not gguf or not os.path.isfile(gguf):
            print("缺 %s：没有可用的 GGUF（%s）" % (TYPE_NAMES[wtype], gguf or "未指定"))
            missing.append(TYPE_NAMES[wtype])
            continue
        try:
            tname, total_rows = make_slice(gguf, wtype, args.k, args.rows, os.path.join(args.out, name))
        except (Fail, OSError) as exc:
            print("缺 %s：%s" % (TYPE_NAMES[wtype], exc))
            missing.append(TYPE_NAMES[wtype])
            continue
        size = os.path.getsize(os.path.join(args.out, name))
        print("%s：%s（%s 的前 %d/%d 行，k=%d）→ %s，%d 字节" % (TYPE_NAMES[wtype], tname, os.path.basename(gguf),
                                                              args.rows, total_rows, args.k, name, size))
    if missing:
        print("QWEN3_8B_SLICES INCOMPLETE: 缺 %s" % "、".join(missing))
        return 1
    print("QWEN3_8B_SLICES PASSED: 四种类型各一个切片，%s" % args.out)
    return 0


if __name__ == "__main__":
    sys.exit(main())
