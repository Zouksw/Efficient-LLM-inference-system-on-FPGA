#!/usr/bin/env python3
"""extract_shadow_from_fit.py — 从 FIT 镜像(image.ub)里提取 /etc/shadow 的 root 行做核验。

复用同目录 tools/verify_fit_python3.py 的 parse_fdt / cpio_newc_names：
解析 FIT → 取 ramdisk 分量 data → gzip.decompress → 在 cpio 名单里找 etc/shadow
→ 打印其 root 行全文，并核对期望子串是否出现在该行中。

用法：python tools/extract_shadow_from_fit.py <image.ub 路径> <期望子串>
例：python tools/extract_shadow_from_fit.py build/sdcard/image.ub "root:*"
    python tools/extract_shadow_from_fit.py build/sdcard/image.ub.debug-... "root::"
退出码：0 = root 行含期望子串；1 = 不含；2 = 出错（非 FIT / 无 ramdisk / 无 etc/shadow 等）。
"""
import gzip
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from verify_fit_python3 import parse_fdt, cpio_newc_names  # noqa: E402


def extract_shadow_root_line(image_path):
    """返回 (ramdisk 节点路径, gunzip 后字节数, /etc/shadow 的 root 行文本)。"""
    with open(image_path, "rb") as f:
        blob = f.read()
    nodes = parse_fdt(blob)
    rds = [(p, props) for p, props in nodes if "ramdisk" in p and "data" in props]
    if not rds:
        raise RuntimeError("no ramdisk component found in FIT")
    rd_path, props = rds[0]
    rootfs = gzip.decompress(props["data"])
    for name, payload in cpio_newc_names(rootfs):
        if name.lstrip("./") == "etc/shadow":
            for line in payload.decode("utf-8", "replace").splitlines():
                if line.startswith("root:"):
                    return rd_path, len(rootfs), line
            raise RuntimeError("etc/shadow found but has no root: line")
    raise RuntimeError("etc/shadow not found in ramdisk cpio")


def main():
    if len(sys.argv) != 3:
        print(__doc__)
        return 2
    image_path, expect = sys.argv[1], sys.argv[2]
    rd_path, rootfs_len, root_line = extract_shadow_root_line(image_path)
    print(f"image: {image_path}")
    print(f"ramdisk node {rd_path!r} gunzip -> {rootfs_len:,} B cpio(newc)")
    print(f"etc/shadow root line: {root_line}")
    ok = expect in root_line
    print(f"VERIFY: expect {expect!r} in root line -> {'PASS' if ok else 'FAIL'}")
    return 0 if ok else 1


if __name__ == "__main__":
    try:
        code = main()
    except SystemExit as exc:  # parse_fdt/cpio_newc_names 用 SystemExit 报结构错误
        print(f"ERROR: {exc}", file=sys.stderr)
        code = 2
    except Exception as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        code = 2
    sys.exit(code)
