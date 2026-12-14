"""qwen3_8b_physmap.py —— PS 虚拟地址 → 物理段表（pagemap 工具），量 QB4「物理段长分布」

方案出处：docs/archive/qwen3-8b/deployment-plan.md §2.3（QB4）、§3.6（连续性级别 CF1–CF4）。
v5 核的段表（hls/gemv_k/gemv_k_abi.h）有 4096 项、每项 16 字节，一项是一个物理连续段。本工具把一段虚址范围按
4 KiB 页读 /proc/<pid>/pagemap，物理地址连续的页并成一段：段数就是这段范围要占的段表项数，每段多长就是「段长分布」。
段数 ≤ 4096 才走 CF1（一张段表就装得下），超了要走 CF2/CF3。

对段表的要求（gemv_k_abi.h）：段地址 16 字节对齐；除最后一段外长度是 16 的倍数。按页并出来的段天然满足，
这里照样逐项核对。本工具只读 /proc 下的文件，不改任何东西，也不碰 /dev/mem。
板上要 root（pagemap 对非 root 不给页帧号，读到的是 0）。

用法：
    python3 -I qwen3_8b_physmap.py --pid <pid> [--start 0x.. --size 0x.. | --gguf] [--json <文件>]
        不给 --start 就量整张映射表；--gguf 只量文件名以 .gguf 结尾的映射（权重常驻后量）
    python3 -I qwen3_8b_physmap.py --selftest
        合成页表、合成 /proc/<pid>/maps 上断言全过，退出码 0
"""

import argparse
import json
import os
import struct
import sys

PAGE = 4096
PM_PRESENT = 1 << 63
PM_SWAPPED = 1 << 62
PM_SOFT_DIRTY = 1 << 55
PM_EXCLUSIVE = 1 << 56
PFN_MASK = (1 << 55) - 1

SEG_TABLE = 4096          # GEMV_K_SEG_COUNT
SEG_ALIGN = 16            # GEMV_K_S_ADDR_LO 的对齐要求


class Fail(Exception):
    pass


#------------------------------------------------------------------------------------------
# pagemap → 段
#------------------------------------------------------------------------------------------
def parse_pagemap(data, start):
    """data 是从虚址 start（页对齐）起读到的 pagemap 原始字节；返回逐页的字典。"""
    n = len(data) // 8
    out = []
    for i in range(n):
        (e,) = struct.unpack_from("<Q", data, 8 * i)
        out.append(dict(va=start + i * PAGE,
                        present=bool(e & PM_PRESENT),
                        swapped=bool(e & PM_SWAPPED),
                        soft_dirty=bool(e & PM_SOFT_DIRTY),
                        exclusive=bool(e & PM_EXCLUSIVE),
                        pfn=e & PFN_MASK,
                        phys=(e & PFN_MASK) * PAGE))
    return out


def merge_pages(entries):
    """逐页条目 → 物理连续段 + 缺页清单。只在位的页参与合并；不在位的（被换出或没映射）记进 gaps。"""
    segs, gaps = [], []
    for e in entries:
        if not e["present"] or e["pfn"] == 0:
            if gaps and gaps[-1][0] + gaps[-1][1] == e["va"]:
                gaps[-1][1] += PAGE
            else:
                gaps.append([e["va"], PAGE])
            continue
        if segs and segs[-1][0] + segs[-1][1] == e["phys"]:
            segs[-1][1] += PAGE
        else:
            segs.append([e["phys"], PAGE])
    return segs, gaps


def read_pagemap(pid, start, size):
    """读 /proc/<pid>/pagemap。start 向下取整到页，size 向上取整到页。"""
    s = start & ~(PAGE - 1)
    n = -(-(start + size - s) // PAGE)
    path = "/proc/%d/pagemap" % pid
    with open(path, "rb") as fh:
        fh.seek((s // PAGE) * 8)
        data = fh.read(8 * n)
    if len(data) != 8 * n:
        raise Fail("%s：要读 %d 字节，只读到 %d" % (path, 8 * n, len(data)))
    return s, parse_pagemap(data, s)


def segments_of(pid, start, size):
    """一段虚址范围的段表与缺页清单。"""
    s, entries = read_pagemap(pid, start, size)
    segs, gaps = merge_pages(entries)
    return dict(start=s, size=len(entries) * PAGE, segments=segs, gaps=gaps, pages=len(entries),
                present=sum(1 for e in entries if e["present"] and e["pfn"] != 0))


#------------------------------------------------------------------------------------------
# /proc/<pid>/maps
#------------------------------------------------------------------------------------------
def parse_maps(text):
    out = []
    for line in text.splitlines():
        f = line.split(None, 5)
        if len(f) < 5:
            continue
        a, b = f[0].split("-")
        out.append(dict(start=int(a, 16), end=int(b, 16), perms=f[1], offset=int(f[2], 16),
                        path=f[5].strip() if len(f) == 6 else ""))
    return out


def regions_for(pid, start=None, size=None, gguf_only=False):
    if start is not None:
        if size is None:
            raise Fail("给了 --start 就要给 --size")
        return [dict(start=start, end=start + size, perms="", offset=0, path="(命令行给的范围)")]
    with open("/proc/%d/maps" % pid, "r", encoding="utf-8", errors="replace") as fh:
        maps = parse_maps(fh.read())
    if gguf_only:
        maps = [m for m in maps if m["path"].endswith(".gguf")]
    return maps


#------------------------------------------------------------------------------------------
# 汇总与段表格式
#------------------------------------------------------------------------------------------
def summarize(segs):
    if not segs:
        return dict(count=0, total=0, min_len=0, max_len=0, median_len=0, hist={})
    lens = sorted(s[1] for s in segs)
    hist = {}
    for L in lens:
        k = 1
        while (1 << k) < L:
            k += 1
        name = "2^%d" % k if L == (1 << k) else "<2^%d" % k
        hist[name] = hist.get(name, 0) + 1
    return dict(count=len(lens), total=sum(lens), min_len=lens[0], max_len=lens[-1],
                median_len=lens[len(lens) // 2], hist=hist)


def abi_check(segs):
    """按 gemv_k_abi.h 核对：地址 16 字节对齐；除最后一段外长度是 16 的倍数。返回问题清单（空就是没问题）。"""
    bad = []
    for i, (addr, length) in enumerate(segs):
        if addr % SEG_ALIGN:
            bad.append("第 %d 段地址 0x%x 不是 %d 字节对齐" % (i, addr, SEG_ALIGN))
        if i + 1 < len(segs) and length % SEG_ALIGN:
            bad.append("第 %d 段长度 %d 不是 %d 的倍数（只有最后一段可以）" % (i, length, SEG_ALIGN))
    return bad


def to_table(segs):
    """段 → 段表项（4 个 32 位字，与 gemv_k_abi.h 的 GEMV_K_S_* 同序）。"""
    table = []
    for addr, length in segs:
        table.append([addr & 0xFFFFFFFF, addr >> 32, length, 0])
    return table


#------------------------------------------------------------------------------------------
# 自测
#------------------------------------------------------------------------------------------
def synth_pagemap(pfns, start=0x7F0000000000):
    """按给的页帧号序列造 pagemap 字节；None 表示这一页不在位，负数表示被换出。"""
    out = bytearray()
    for p in pfns:
        if p is None:
            out += struct.pack("<Q", 0)
        elif isinstance(p, str):
            out += struct.pack("<Q", PM_SWAPPED | 0x123)
        else:
            out += struct.pack("<Q", PM_PRESENT | PM_EXCLUSIVE | p)
    return bytes(out), start


def selftest():
    n_ok = 0

    def check(name, cond, detail=""):
        nonlocal n_ok
        if not cond:
            raise Fail("自测 %s 失败%s" % (name, ("：" + detail) if detail else ""))
        n_ok += 1

    # 1. 四页连续 → 一段 16 KiB
    data, va = synth_pagemap([10, 11, 12, 13])
    segs, gaps = merge_pages(parse_pagemap(data, va))
    check("1 四页连续并成一段", segs == [[10 * PAGE, 4 * PAGE]] and not gaps, str(segs))

    # 2. 中间跳一次 → 两段
    data, va = synth_pagemap([10, 11, 12, 20, 21])
    segs, gaps = merge_pages(parse_pagemap(data, va))
    check("2 物理跳变分成两段", segs == [[10 * PAGE, 3 * PAGE], [20 * PAGE, 2 * PAGE]], str(segs))

    # 3. 中间一页不在位 → 两段 + 一处缺口
    data, va = synth_pagemap([10, 11, None, 13, 14])
    segs, gaps = merge_pages(parse_pagemap(data, va))
    check("3 不在位的页记成缺口", segs == [[10 * PAGE, 2 * PAGE], [13 * PAGE, 2 * PAGE]]
          and gaps == [[va + 2 * PAGE, PAGE]], "%s %s" % (segs, gaps))

    # 4. 被换出的页与不在位同样处理
    data, va = synth_pagemap([10, "swap", 12])
    segs, gaps = merge_pages(parse_pagemap(data, va))
    check("4 换出的页不并段", segs == [[10 * PAGE, PAGE], [12 * PAGE, PAGE]]
          and gaps == [[va + PAGE, PAGE]], "%s %s" % (segs, gaps))

    # 5. 1024 页连续（相当于两个 2 MiB 大页挨着）→ 一段 4 MiB
    data, va = synth_pagemap(list(range(1000, 2024)))
    segs, _ = merge_pages(parse_pagemap(data, va))
    check("5 大页并成一段 4 MiB", segs == [[1000 * PAGE, 1024 * PAGE]], str(segs))

    # 6. 逐页交替（最坏情况：每页一段）
    data, va = synth_pagemap([5, 7, 9, 11])
    segs, gaps = merge_pages(parse_pagemap(data, va))
    check("6 逐页断开时每页一段", len(segs) == 4 and not gaps, str(segs))

    # 7. 页帧号 0 是内核保留页：非 root 读 pagemap 时各页的页帧号全是 0，视同不在位，不并段
    data, va = synth_pagemap([10, 0, 12])
    segs, gaps = merge_pages(parse_pagemap(data, va))
    check("7 页帧号为 0 视同不在位", segs == [[10 * PAGE, PAGE], [12 * PAGE, PAGE]]
          and gaps == [[va + PAGE, PAGE]], "%s %s" % (segs, gaps))

    # 8. 汇总：段数、总长、最短、最长、中位数、直方图
    s = summarize([[0, 4096], [8192, 8192], [1 << 20, 1 << 20]])
    check("8 汇总", s["count"] == 3 and s["total"] == 4096 + 8192 + (1 << 20)
          and s["min_len"] == 4096 and s["max_len"] == 1 << 20 and s["median_len"] == 8192
          and s["hist"] == {"2^12": 1, "2^13": 1, "2^20": 1}, json.dumps(s))

    # 9. 段表格式与约束：逐项展开回读
    segs = [[0x1000, 3 * PAGE], [0x100000, 2 * PAGE], [0x200000000, PAGE]]
    check("9a 页粒度的段满足 ABI", abi_check(segs) == [], str(abi_check(segs)))
    check("9b 段表项布局", to_table(segs) == [[0x1000, 0, 3 * PAGE, 0], [0x100000, 0, 2 * PAGE, 0],
                                              [0, 2, PAGE, 0]], str(to_table(segs)))
    bad = abi_check([[0x1008, PAGE], [PAGE, PAGE]])
    check("9c 不对齐的段被查出来", len(bad) == 1 and "对齐" in bad[0], str(bad))
    bad = abi_check([[PAGE, PAGE + 4], [PAGE, PAGE]])
    check("9d 非末段长度不是 16 的倍数被查出来", len(bad) == 1 and "倍数" in bad[0], str(bad))

    # 10. maps 解析：匿名、带路径、路径带空格、可执行段
    maps_text = (
        "55d3c0a00000-55d3c0a20000 r--p 00000000 08:01 1234   /usr/bin/llama-cli\n"
        "55d3c0a20000-55d3c0c00000 r-xp 00020000 08:01 1234   /usr/bin/llama-cli\n"
        "7f0000000000-7f0020000000 r--s 00000000 08:01 5678   /mnt/sd/models/Qwen3-8B-Q2_K.gguf\n"
        "7f4000000000-7f4001000000 rw-p 00000000 00:00 0                          [heap]\n"
        "7f5000000000-7f5000100000 rw-p 00000000 08:01 9999   /mnt/sd/my dir/a b.gguf\n"
    )
    m = parse_maps(maps_text)
    check("10a maps 逐行解析", [x["start"] for x in m] == [0x55D3C0A00000, 0x55D3C0A20000, 0x7F0000000000,
                                                          0x7F4000000000, 0x7F5000000000]
          and m[2]["path"].endswith("Qwen3-8B-Q2_K.gguf") and m[2]["offset"] == 0 and m[3]["path"] == "[heap]"
          and m[4]["path"] == "/mnt/sd/my dir/a b.gguf", json.dumps(m))
    gg = [x for x in m if x["path"].endswith(".gguf")]
    check("10b 只挑 gguf 映射", len(gg) == 2 and gg[0]["end"] - gg[0]["start"] == 0x20000000, str(gg))

    # 11. 段数门槛：4096 段装得下、4097 段装不下
    fits = summarize([[i * 2 * PAGE, PAGE] for i in range(SEG_TABLE)])
    over = summarize([[i * 2 * PAGE, PAGE] for i in range(SEG_TABLE + 1)])
    check("11 段表容量判据", fits["count"] <= SEG_TABLE and over["count"] > SEG_TABLE)

    print("QWEN3_8B_PHYSMAP SELFTEST PASSED: %d 项断言通过" % n_ok)
    return 0


#------------------------------------------------------------------------------------------
def main():
    ap = argparse.ArgumentParser(description="PS 虚拟地址 → 物理段表（QB4 物理段长分布）")
    ap.add_argument("--selftest", action="store_true")
    ap.add_argument("--pid", type=int)
    ap.add_argument("--start", type=lambda x: int(x, 0))
    ap.add_argument("--size", type=lambda x: int(x, 0))
    ap.add_argument("--gguf", action="store_true", help="只量文件名以 .gguf 结尾的映射")
    ap.add_argument("--json", default="")
    args = ap.parse_args()

    if args.selftest:
        return selftest()
    if args.pid is None:
        ap.error("要给 --pid（或者 --selftest）")
    try:
        regions = regions_for(args.pid, args.start, args.size, args.gguf)
        if not regions:
            print("没有可量的映射%s" % ("（--gguf 没匹配到）" if args.gguf else ""))
            return 1
        all_segs = []
        per_region = []
        for r in regions:
            res = segments_of(args.pid, r["start"], r["end"] - r["start"])
            s = summarize(res["segments"])
            problems = abi_check(res["segments"])
            all_segs += res["segments"]
            per_region.append(dict(path=r["path"], start="0x%x" % r["start"], bytes=res["size"],
                                   pages=res["pages"], present_pages=res["present"],
                                   segments=s, gaps=len(res["gaps"]), gap_bytes=sum(g[1] for g in res["gaps"]),
                                   abi_problems=problems))
        total = summarize(all_segs)
        verdict = "装得下（≤ %d 段，走 CF1）" % SEG_TABLE if total["count"] <= SEG_TABLE else \
                  "装不下（> %d 段，要走 CF2/CF3）" % SEG_TABLE
        out = dict(pid=args.pid, regions=per_region, total=total, verdict=verdict,
                   gaps=sum(x["gaps"] for x in per_region), gap_bytes=sum(x["gap_bytes"] for x in per_region),
                   abi_problems=sum(x["abi_problems"] for x in per_region))
        for x in per_region:
            print("%16s  %14s  %8d 页  段 %5d（最短 %d B，最长 %d B，中位 %d B）缺口 %d 处%s"
                  % (x["start"], x["bytes"], x["pages"], x["segments"]["count"], x["segments"]["min_len"],
                     x["segments"]["max_len"], x["segments"]["median_len"], x["gaps"],
                     ("  " + x["path"]) if x["path"] else ""))
        print("合计 %d 段、%d B；段长分布 %s；%s" % (total["count"], total["total"], json.dumps(total["hist"]), verdict))
        if out["gaps"]:
            print("注意：%d 处、共 %d B 不在位（被换出或没映射），这些页不能进段表" % (out["gaps"], out["gap_bytes"]))
        if out["abi_problems"]:
            for p in sum((x["abi_problems"] for x in per_region), []):
                print("FAIL: " + p)
            return 1
        if args.json:
            with open(args.json, "w", encoding="utf-8", newline="\n") as fh:
                json.dump(out, fh, ensure_ascii=False, indent=2)
                fh.write("\n")
        return 0 if not out["gaps"] else 2
    except (Fail, OSError) as exc:
        print("FAIL: %s" % exc)
        return 1


if __name__ == "__main__":
    sys.exit(main())
