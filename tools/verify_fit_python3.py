#!/usr/bin/env python3
"""verify_fit_python3.py — 主机侧核验 image.ub（FIT 格式）根文件系统是否携带 python3 运行时。

背景：材料 board-python3 判据要求板上 python3 >= 3.9（react/zcu102/deploy/deploy_board.md §1 前提）。
上板前用本脚本对镜像本体做结构性核验：解析 FIT → 取 ramdisk 分量 → gunzip → 解 cpio(newc)
→ 检查解释器与 react 板上代码所需标准库文件是否在位，并读出解释器版本。

用法：python3 tools/verify_fit_python3.py <image.ub 路径>
退出码：0 = 核验通过（python3 解释器 + 关键 stdlib 文件均在，版本 >= 3.9）；1 = 不通过/出错。
注：板上 `python3 -c "import sys; print(sys.version)"`（D0）仍是最终判据，
本脚本提供的是上板前的镜像侧等价证据。
"""
import gzip
import re
import struct
import sys

FDT_BEGIN_NODE, FDT_END_NODE, FDT_PROP, FDT_NOP, FDT_END = 1, 2, 3, 4, 9


def parse_fdt(blob):
    """walk the FDT structure block; return list of (path, {prop_name: bytes})."""
    (magic, totalsize, off_struct, off_strings) = struct.unpack_from(">4I", blob)
    if magic != 0xD00DFEED:
        raise SystemExit(f"not an FDT/FIT (magic {magic:#x})")

    def cstring(off):
        end = blob.index(b"\0", off)
        return blob[off:end].decode()

    off = off_struct
    path, stack, nodes = [], [], []
    while off < totalsize:
        (token,) = struct.unpack_from(">I", blob, off)
        off += 4
        if token == FDT_BEGIN_NODE:
            name = cstring(off)
            off = (off + len(name) + 1 + 3) & ~3
            path.append(name)
            nodes.append(("/".join(path), {}))
            stack.append(len(nodes) - 1)
        elif token == FDT_END_NODE:
            path.pop()
            stack.pop()
        elif token == FDT_PROP:
            plen, name_off = struct.unpack_from(">II", blob, off)
            off += 8
            val_off = off
            off = (off + plen + 3) & ~3
            nodes[stack[-1]][1][cstring(off_strings + name_off)] = (
                blob[val_off:val_off + plen])
        elif token == FDT_NOP:
            continue
        elif token == FDT_END:
            break
    return nodes


def cpio_newc_names(data):
    """iterate names (+payload lazily skipped) of a cpio newc archive in memory."""
    pos = 0
    while pos + 110 <= len(data):
        if data[pos:pos + 6] not in (b"070701", b"070702"):
            if data[pos] == 0:
                pos += 1
                continue
            raise SystemExit(f"bad cpio magic at {pos:#x}")
        hdr = data[pos:pos + 110]
        fsize, namesize = (int(hdr[6 + i * 8:6 + (i + 1) * 8], 16) for i in (6, 11))
        name = data[pos + 110:pos + 110 + namesize - 1].decode("utf-8", "replace")
        fstart = (pos + 110 + namesize + 3) & ~3
        payload = data[fstart:fstart + fsize]
        yield name, payload
        pos = (fstart + fsize + 3) & ~3
        if name == "TRAILER!!!":
            break


# react 板上代码（env.py/llm.py/run_react.py/run_tests.py）import 面对应的 stdlib 文件
NEEDED_PATTERNS = [
    r"^usr/bin/python3$",
    r"^usr/bin/python3\.\d+$",
    r"^usr/lib/python3\.\d+/json/__init__\.py$",
    r"^usr/lib/python3\.\d+/urllib/request\.py$",
    r"^usr/lib/python3\.\d+/argparse\.py$",
    r"^usr/lib/python3\.\d+/hashlib\.py$",
    r"^usr/lib/python3\.\d+/random\.py$",
    r"^usr/lib/python3\.\d+/html/parser\.py$",
    r"^usr/lib/python3\.\d+/dataclasses\.py$",
    r"^usr/lib/python3\.\d+/pathlib\.py$",
]
MIN_VERSION = (3, 9)


def main():
    image = sys.argv[1] if len(sys.argv) > 1 else "build/sdcard/image.ub"
    blob = open(image, "rb").read()
    nodes = parse_fdt(blob)
    rds = [(p, props) for p, props in nodes if "ramdisk" in p and "data" in props]
    if not rds:
        raise SystemExit("no ramdisk component found in FIT")
    rd_path, props = rds[0]
    desc = props.get("description", b"").decode(errors="replace")
    data = props["data"]
    print(f"FIT {len(blob):,} B | ramdisk node {rd_path!r} desc={desc!r} len={len(data):,} B")
    rootfs = gzip.decompress(data)
    print(f"ramdisk gunzip -> {len(rootfs):,} B cpio(newc)")

    n, py_names, interpreter_bins = 0, [], []
    for name, payload in cpio_newc_names(rootfs):
        n += 1
        if "python" in name.lower():
            py_names.append(name)
            if re.match(r"^usr/bin/python3\.\d+$", name) and payload:
                interpreter_bins.append((name, payload))
    print(f"cpio entries: {n}; entries matching 'python' (case-insensitive): {len(py_names)}")
    for name in py_hits_preview(py_names):
        print(f"  {name}")
    if len(py_names) > 10:
        print(f"  ... +{len(py_names) - 10} more (usr/lib/python3.* 目录树等)")

    missing = [p for p in NEEDED_PATTERNS if not any(re.match(p, x) for x in py_names)]
    ver_str = ""
    if interpreter_bins:
        name, payload = max(interpreter_bins, key=lambda t: t[0])
        m = re.search(rb"\b3\.\d+\.\d+\b", payload)
        ver_str = m.group(0).decode() if m else ""
        print(f"interpreter binary: {name} ({len(payload):,} B)"
              + (f"; embedded version string: {ver_str}" if ver_str else ""))
        minor = re.match(r"^usr/bin/python3\.(\d+)$", name).group(1)
        ver_tuple = (3, int(minor))
    else:
        ver_tuple = (0, 0)
    if missing:
        print("MISSING required patterns:")
        for p in missing:
            print(f"  {p}")
    ok = bool(py_names) and not missing and ver_tuple >= MIN_VERSION
    print(f"python3 >= {MIN_VERSION[0]}.{MIN_VERSION[1]}: "
          f"{ver_tuple[0]}.{ver_tuple[1] if ver_tuple[0] else 'ABSENT'}")
    print("VERIFY:", "PASS" if ok else "FAIL")
    sys.exit(0 if ok else 1)


def py_hits_preview(names):
    out = []
    for x in names:
        if x.startswith("usr/bin/") or len(out) < 10:
            out.append(x)
        if len(out) >= 10:
            break
    return out


if __name__ == "__main__":
    main()
