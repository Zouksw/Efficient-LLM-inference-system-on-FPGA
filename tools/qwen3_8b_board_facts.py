"""qwen3_8b_board_facts.py —— 板上事实包采集（方案 §2.3 的 QB1–QB5），结果回填 bench/RESULTS-QWEN3-8B.md 的 §B0

方案出处：docs/archive/qwen3-8b/deployment-plan.md §2（内存账）、§2.3（QB1–QB5）、§3.6（连续性 CF1）、§3.7（三个出口）。
只读、不改板上任何文件。全部要 root（pagemap、/dev/mem）。

QB1 OS 预留     空载 /proc/meminfo：MemTotal、MemAvailable、Shmem、Slab、CmaTotal、HugePages_Total；OS 预留＝MemTotal − MemAvailable。
                /proc/config.gz 复核内核选项（DEVMEM、STRICT_DEVMEM 未设、PROC_PAGE_MONITOR、THP、HUGETLBFS、CMA 堆、IKCONFIG）。
QB2 运行时开销   两种加载模式（-lm mmap、-lm mlock）各跑一遍：抄 -v 输出的 model / KV / compute / output 缓冲（日志带 ANSI
                色码，先剥再解析）、加载前后的 MemAvailable、进程峰值常驻（ru_maxrss）、dmesg 里有没有 oom-killer。
                所有命令显式 -b 128 -ub 128，KV 类型显式 -ctk q8_0 -ctv q8_0（bench 默认 -b 2048 -ub 512 会把 compute buffer 推到
                337.85 MiB，llama-bench 没有 -c，上下文由 -p/-n 决定）。
QB3 常驻        decode 前后 /proc/vmstat 的 pgpgin。mmap 模式下增长表示权重页被回收又从 SD 重读；mlock 模式下不应增长。
QB4 物理段数    qwen3_8b_physmap.py 按真实分配形态量 GGUF 映射的段数；≤ 4096 才走 CF1。
QB5 控制面吞吐  qwen3_8b_cp_probe：WC 映射的 DDR 环写/读、可缓存对照、出口 C 的 dc civac、Device 映射读写 BRAM、AXI-Lite 往返。

用法（板上，root；工具都拷到同一个目录）：
    python3 -I qwen3_8b_board_facts.py facts --bin <llama 二进制目录> --model <GGUF> --out <结果目录>
            [--cp-probe <qwen3_8b_cp_probe>] [--dev-base 0x.. --dev-bytes 0x..] [--axilite-base 0x..] [--threads 4] [--skip-run]
    python3 -I qwen3_8b_board_facts.py --selftest          合成 /proc/meminfo、内核配置、带色码的 -v 日志上断言全过
内部的 measure 子命令是给自己用的（每个被测命令各起一个进程量峰值常驻）。
"""

import argparse
import gzip
import json
import os
import re
import subprocess
import sys
import time

try:
    import resource                     # 峰值常驻（ru_maxrss）：只有类 Unix 上有；自测在 Windows 主机上跑，用不到它
except ImportError:                     # pragma: no cover
    resource = None

MIB = 1024 * 1024

# 方案 §2 的主机读数与任务口径（自测拿来对账）
PLAN_MEMTOTAL_MIB = 3900
PLAN_OS_RESERVE_MIB = 350
PLAN_RUNTIME_MIB = 161.6          # 主机 -c 1024 -b 128 -ub 128 -t 8：KV q8_0 76.50 ＋ compute 84.52 ＋ output 0.58
PLAN_RUNTIME_TASK_MIB = 376.5     # 任务口径：300 MiB 运行时 ＋ 76.5 MiB KV
L0_BYTES = 3281733440             # unsloth/Qwen3-8B-Q2_K.gguf


class Fail(Exception):
    pass


#------------------------------------------------------------------------------------------
# 解析（全是纯函数，自测直接喂文本）
#------------------------------------------------------------------------------------------
ANSI = re.compile(r"\x1b\[[0-9;?]*[ -/]*[@-~]")


def strip_ansi(text):
    return ANSI.sub("", text)


def parse_meminfo(text):
    out = {}
    for line in text.splitlines():
        f = line.replace(")", "").split()
        if len(f) >= 2 and f[0].endswith(":"):
            try:
                out[f[0][:-1]] = int(f[1])
            except ValueError:
                pass
    return out


def read_meminfo(path="/proc/meminfo"):
    with open(path, "r", encoding="utf-8", errors="replace") as fh:
        return parse_meminfo(fh.read())


def os_reserve_bytes(meminfo):
    """OS 预留＝MemTotal − 空载 MemAvailable（QB1）。单位是 kB，这里换成字节。"""
    if "MemTotal" not in meminfo or "MemAvailable" not in meminfo:
        raise Fail("/proc/meminfo 里没有 MemTotal 或 MemAvailable")
    return (meminfo["MemTotal"] - meminfo["MemAvailable"]) * 1024


def mib_to_bytes(mib):
    """MiB 换字节，四舍五入到整字节（方案 §2 的 161.6 MiB → 169,449,882 B 就是这么来的）。"""
    return int(round(mib * MIB))


def weight_limit_bytes(memtotal_bytes, reserve_bytes, runtime_bytes):
    """权重文件上限＝MemTotal − OS 预留 − 运行时开销（方案 §2）。"""
    return memtotal_bytes - reserve_bytes - runtime_bytes


BUFSIZE = re.compile(r"(\S+)\s+(model\s+)?buffer size\s*=\s*([0-9.]+)\s*MiB")


def parse_buffers(text):
    """从剥了色码的 -v 日志里抄缓冲四行：model（可能分 CPU_Mapped、CPU_REPACK、CPU 等几块，求和）、KV、compute、output。"""
    out = dict(model_mib=0.0, model_parts=[], kv_mib=None, compute_mib=None, output_mib=None, load_mode=None)
    for name, is_model, mib in BUFSIZE.findall(text):
        v = float(mib)
        if is_model:
            out["model_parts"].append((name, v))
            out["model_mib"] += v
        elif "KV" in name:
            out["kv_mib"] = v if out["kv_mib"] is None else out["kv_mib"] + v
        elif "compute" in name.lower():
            out["compute_mib"] = v
        elif "output" in name.lower():
            out["output_mib"] = v
    m = re.search(r"load_mode\s*=\s*(\w+)", text)
    if m:
        out["load_mode"] = m.group(1)
    # 运行时开销＝KV ＋ compute ＋ output（权重另算，见方案 §2）
    out["runtime_mib"] = sum(x for x in (out["kv_mib"], out["compute_mib"], out["output_mib"]) if x is not None)
    return out


def parse_config(text):
    """内核配置文本 → {选项: 值}。'# CONFIG_X is not set' 记成 False。"""
    out = {}
    for line in text.splitlines():
        m = re.match(r"CONFIG_(\w+)=(.+)", line)
        if m:
            out[m.group(1)] = m.group(2).strip()
            continue
        m = re.match(r"# CONFIG_(\w+) is not set", line)
        if m:
            out[m.group(1)] = False
    return out


def thp_mode(cfg):
    """透明大页在内核配置里是个三选一（ALWAYS / MADVISE / NEVER），返回选中的那个词；都没选就是 None。"""
    for mode in ("always", "madvise", "never"):
        if cfg.get("TRANSPARENT_HUGEPAGE_" + mode.upper()) == "y":
            return mode
    return None


def check_config(cfg):
    """方案用到的内核选项逐项核对，返回 [{选项, 期望, 实际, 是否符合, 说明}]。"""
    want = [
        ("DEVMEM", "y", "/dev/mem 可用"),
        ("STRICT_DEVMEM", "不设", "不设：/dev/mem 才映射得到 RAM 页帧（出口 A/C 的 DDR 环）"),
        ("PROC_PAGE_MONITOR", "y", "pagemap 可读（CF1 的段表）"),
        ("TRANSPARENT_HUGEPAGE_(ALWAYS|MADVISE)", "always 或 madvise", "透明大页编进内核（CF1 靠 THP 折叠出 2 MiB 页）"),
        ("HUGETLBFS", "y", "大页文件系统（CF2）"),
        ("DMABUF_HEAPS_CMA", "y", "dma-buf CMA 堆（出口 A 连续内存的来路之一）"),
        ("IKCONFIG_PROC", "y", "/proc/config.gz"),
    ]
    got = [
        cfg.get("DEVMEM", "(配置里没有)"),
        "不设" if cfg.get("STRICT_DEVMEM", False) is False else "y",
        cfg.get("PROC_PAGE_MONITOR", "(配置里没有)"),
        thp_mode(cfg) or "(没编透明大页)",
        cfg.get("HUGETLBFS", "(配置里没有)"),
        cfg.get("DMABUF_HEAPS_CMA", "(配置里没有)"),
        cfg.get("IKCONFIG_PROC", "(配置里没有)"),
    ]
    ok = [
        cfg.get("DEVMEM") == "y",
        cfg.get("STRICT_DEVMEM", False) is False,
        cfg.get("PROC_PAGE_MONITOR") == "y",
        thp_mode(cfg) in ("always", "madvise"),
        cfg.get("HUGETLBFS") == "y",
        cfg.get("DMABUF_HEAPS_CMA") == "y",
        cfg.get("IKCONFIG_PROC") == "y",
    ]
    return [dict(option="CONFIG_" + w[0], expect=w[1], got=g, ok=bool(o), why=w[2]) for w, g, o in zip(want, got, ok)]


def parse_vmstat(text):
    out = {}
    for line in text.splitlines():
        f = line.split()
        if len(f) == 2:
            try:
                out[f[0]] = int(f[1])
            except ValueError:
                pass
    return out


def read_vmstat(path="/proc/vmstat"):
    with open(path, "r", encoding="utf-8", errors="replace") as fh:
        return parse_vmstat(fh.read())


def parse_cp_probe(text):
    out = {}
    for line in text.splitlines():
        m = re.match(r"CP_PROBE\s+([a-z_]+)=(.*)$", line.strip())
        if m:
            out[m.group(1)] = m.group(2).strip()
    return out


def read_config_gz(path="/proc/config.gz"):
    with gzip.open(path, "rb") as fh:
        return fh.read().decode("utf-8", errors="replace")


def ulimit_l():
    """ulimit -l（mlock 上限，KiB）。"""
    try:
        r = subprocess.run(["sh", "-c", "ulimit -l"], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, universal_newlines=True)
        return r.stdout.strip()
    except OSError as exc:
        return "(%s)" % exc


def dmesg_oom():
    try:
        r = subprocess.run(["dmesg"], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, universal_newlines=True)
        hits = [l for l in r.stdout.splitlines() if re.search(r"oom-kill|Out of memory|Killed process", l, re.I)]
        return hits
    except OSError:
        return None


#------------------------------------------------------------------------------------------
# 跑一条被测命令并量它的内存（measure 子命令）
#------------------------------------------------------------------------------------------
def measure(argv, timeout):
    """在当前进程里跑 argv（stdout、stderr 合流进日志），量 MemAvailable 前后差、峰值常驻、pgpgin 增量。"""
    before = read_meminfo()
    pg0 = read_vmstat().get("pgpgin")
    t0 = time.time()
    try:
        p = subprocess.run(argv, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                           timeout=timeout)
        rc, log = p.returncode, p.stdout.decode("utf-8", errors="replace")
    except subprocess.TimeoutExpired as exc:
        rc, log = -999, (exc.output or b"").decode("utf-8", errors="replace") + "\n(timeout)"
    dt = time.time() - t0
    after = read_meminfo()
    pg1 = read_vmstat().get("pgpgin")
    ru = resource.getrusage(resource.RUSAGE_CHILDREN) if resource else None
    return dict(argv=argv, rc=rc, seconds=round(dt, 3),
                mem_available_before_kb=before.get("MemAvailable"), mem_available_after_kb=after.get("MemAvailable"),
                maxrss_kb=(ru.ru_maxrss if ru else None),
                pgpgin_before=pg0, pgpgin_after=pg1, log=log)


def measure_via_self(argv, timeout):
    """另起一个进程跑 measure：ru_maxrss 是「到目前为终止的子进程的最大值」，同进程里连跑几个命令分不开。"""
    cmd = [sys.executable, "-I", os.path.abspath(__file__), "measure", "--timeout", str(timeout), "--"] + list(argv)
    p = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    try:
        return json.loads(p.stdout.decode("utf-8", errors="replace"))
    except ValueError:
        raise Fail("measure 子进程没有给出结果：%s" % p.stderr.decode("utf-8", errors="replace")[-400:])


#------------------------------------------------------------------------------------------
# 采集
#------------------------------------------------------------------------------------------
def cmd_qb2(bench, model, load_mode, threads):
    """llama-bench：-p 128 -n 128 -d 0 → 上下文 256；-p 512 -n 512 → 上下文 1024。显式 -b/-ub 与 KV 类型。"""
    return [bench, "-m", model, "-p", "128", "-n", "128", "-d", "0", "-b", "128", "-ub", "128",
            "-ctk", "q8_0", "-ctv", "q8_0", "-lm", load_mode, "-t", str(threads), "-r", "1", "-v"]


def cmd_qb23(bench, model, load_mode, threads):
    """decode 256 个 token 的那一条（量 pgpgin 与峰值常驻）：llama-bench -n 256。"""
    return [bench, "-m", model, "-p", "0", "-n", "256", "-d", "0", "-b", "128", "-ub", "128",
            "-ctk", "q8_0", "-ctv", "q8_0", "-lm", load_mode, "-t", str(threads), "-r", "1", "-v"]


def collect_facts(args):
    out = dict(when=time.strftime("%Y-%m-%d %H:%M:%S"), host=os.uname().nodename, uname=" ".join(os.uname()),
               threads=args.threads)

    # QB1
    mi = read_meminfo()
    cfg = parse_config(read_config_gz())
    checks = check_config(cfg)
    reserve = os_reserve_bytes(mi)
    out["qb1"] = dict(meminfo={k: mi.get(k) for k in ("MemTotal", "MemAvailable", "Shmem", "Slab", "CmaTotal", "HugePages_Total",
                                                        "MemFree", "Cached", "Buffers")},
                      os_reserve_bytes=reserve, config=checks, ulimit_l=ulimit_l())

    if not args.skip_run:
        bench = os.path.join(args.bin, "llama-bench")
        runs = {}
        for mode in ("mmap", "mlock"):
            runs[mode] = measure_via_self(cmd_qb2(bench, args.model, mode, args.threads), args.timeout)
            runs[mode]["buffers"] = parse_buffers(strip_ansi(runs[mode]["log"]))
        out["qb2"] = runs
        # QB3：decode 前后的 pgpgin（上面两条 -n 256 的运行已经量了）
        out["qb3"] = {m: dict(pgpgin_delta=runs[m]["pgpgin_after"] - runs[m]["pgpgin_before"]) for m in runs}
        oom = dmesg_oom()
        out["qb2"]["dmesg_oom"] = oom

        # QB4：mlock 模式下权重常驻时量 GGUF 映射的段数。让 llama-bench 跑一个长的 decode，加载完就量
        out["qb4"] = qb4_segments(args)

    # QB5
    if args.cp_probe:
        cmd = [args.cp_probe, "--loops", "10"]
        if args.dev_base is not None and args.dev_bytes:
            cmd += ["--dev-base", "0x%x" % args.dev_base, "--dev-bytes", str(args.dev_bytes)]
        if args.axilite_base is not None:
            cmd += ["--axilite-base", "0x%x" % args.axilite_base]
        try:
            p = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL, timeout=120)
            out["qb5"] = dict(argv=cmd, rc=p.returncode, values=parse_cp_probe(p.stdout.decode("utf-8", errors="replace")),
                              log=p.stdout.decode("utf-8", errors="replace"))
        except (OSError, subprocess.TimeoutExpired) as exc:
            out["qb5"] = dict(argv=cmd, error=str(exc))
    return out


def qb4_segments(args):
    """起 llama-bench（mlock、长 decode），等模型加载完就对它的 GGUF 映射量段数，然后等它跑完。"""
    tool = os.path.join(os.path.dirname(os.path.abspath(__file__)), "qwen3_8b_physmap.py")
    log_path = os.path.join(args.out, "qb4_bench.log")
    with open(log_path, "wb") as lf:
        p = subprocess.Popen(cmd_qb23(os.path.join(args.bin, "llama-bench"), args.model, "mlock", args.threads),
                             stdin=subprocess.DEVNULL, stdout=lf, stderr=subprocess.STDOUT)
        res = dict(pid=p.pid)
        try:
            deadline = time.time() + args.timeout
            loaded = False
            while time.time() < deadline and p.poll() is None:
                with open(log_path, "rb") as fh:
                    txt = strip_ansi(fh.read().decode("utf-8", errors="replace"))
                if "model buffer size" in txt and "compute buffer size" in txt:
                    loaded = True        # 权重、KV、compute 缓冲都建好了，decode 已经在跑
                    break
                time.sleep(0.5)
            time.sleep(2.0)                              # 给驱动一点时间把 mlock 的页都填实
            r = subprocess.run([sys.executable, "-I", tool, "--pid", str(p.pid), "--gguf",
                                "--json", os.path.join(args.out, "qb4_segments.json")],
                               stdout=subprocess.PIPE, stderr=subprocess.STDOUT, universal_newlines=True)
            res.update(loaded=loaded, rc=r.returncode, summary=r.stdout.strip())
            p.wait(timeout=max(1.0, deadline - time.time()))
        finally:
            if p.poll() is None:
                p.kill()
                p.wait()
        with open(log_path, "rb") as fh:
            res["buffers"] = parse_buffers(strip_ansi(fh.read().decode("utf-8", errors="replace")))
        return res


#------------------------------------------------------------------------------------------
# 报告
#------------------------------------------------------------------------------------------
def closure_report(facts):
    """内存闭合：MemTotal − OS 预留 − 运行时开销 = 权重文件上限，对 L0（Q2_K 3,281,733,440 B）的余量。"""
    mt = facts["qb1"]["meminfo"]["MemTotal"] * 1024
    reserve = facts["qb1"]["os_reserve_bytes"]
    rows = []
    for mode, r in (facts.get("qb2") or {}).items():
        if not isinstance(r, dict) or "buffers" not in r:
            continue
        rt = mib_to_bytes(r["buffers"]["runtime_mib"])
        limit = weight_limit_bytes(mt, reserve, rt)
        rows.append(dict(mode=mode, runtime_bytes=int(rt), limit_bytes=int(limit), margin_bytes=int(limit - L0_BYTES),
                         margin_mib=(limit - L0_BYTES) / MIB,
                         reserve_max_for_l0_bytes=int(mt - rt - L0_BYTES)))
    return rows


def fmt_md(facts):
    L = []
    mi = facts["qb1"]["meminfo"]
    L.append("### B0 板上事实包（%s，%s）\n" % (facts["when"], facts["host"]))
    L.append("**QB1 OS 预留**：MemTotal %.1f MiB，空载 MemAvailable %.1f MiB → OS 预留 %.1f MiB（方案估 350）；`ulimit -l` = %s"
             % (mi["MemTotal"] / 1024, mi["MemAvailable"] / 1024, facts["qb1"]["os_reserve_bytes"] / MIB, facts["qb1"]["ulimit_l"]))
    L.append("")
    L.append("| 内核选项 | 期望 | 实际 | | 说明 |")
    L.append("|---|---|---|---|---|")
    for c in facts["qb1"]["config"]:
        L.append("| %s | %s | %s | %s | %s |" % (c["option"], c["expect"], c["got"],
                                             "✅" if c["ok"] else "❌", c["why"]))
    if "qb2" in facts:
        L.append("")
        L.append("**QB2 运行时开销**（llama-bench -p 128 -n 128 -b 128 -ub 128 -ctk q8_0 -ctv q8_0 -t %d -r 1）：" % facts["threads"])
        L.append("")
        L.append("| 加载模式 | rc | model MiB | KV MiB | compute MiB | output MiB | 合计 MiB | MemAvailable 前→后 MiB | 峰值常驻 MiB |")
        L.append("|---|---|---|---|---|---|---|---|---|")
        for mode in ("mmap", "mlock"):
            r = facts["qb2"][mode]
            b = r["buffers"]
            L.append("| %s | %d | %.2f | %s | %s | %s | %.2f | %.1f → %.1f | %.1f |" % (
                mode, r["rc"], b["model_mib"],
                "%.2f" % b["kv_mib"] if b["kv_mib"] is not None else "?",
                "%.2f" % b["compute_mib"] if b["compute_mib"] is not None else "?",
                "%.2f" % b["output_mib"] if b["output_mib"] is not None else "?",
                b["runtime_mib"], r["mem_available_before_kb"] / 1024, r["mem_available_after_kb"] / 1024, r["maxrss_kb"] / 1024))
        L.append("")
        L.append("**QB3 常驻**（decode 前后 pgpgin 增量，页）：mmap %s，mlock %s；dmesg 的 oom-killer 记录：%s"
                 % (facts["qb3"]["mmap"]["pgpgin_delta"], facts["qb3"]["mlock"]["pgpgin_delta"],
                    "无" if facts["qb2"]["dmesg_oom"] == [] else (str(facts["qb2"]["dmesg_oom"]) if facts["qb2"]["dmesg_oom"] is not None else "读不到")))
        L.append("")
        for row in closure_report(facts):
            L.append("- **%s 内存闭合**：运行时开销 %.1f MiB → 权重文件上限 %.1f MiB；L0（Q2_K %.1f MiB）余量 **%.1f MiB**（L0 要求 OS 预留 ≤ %.1f MiB）"
                     % (row["mode"], row["runtime_bytes"] / MIB, row["limit_bytes"] / MIB, L0_BYTES / MIB, row["margin_mib"],
                        row["reserve_max_for_l0_bytes"] / MIB))
    if "qb4" in facts:
        q = facts["qb4"]
        L.append("")
        L.append("**QB4 物理段数**（mlock，GGUF 映射）：%s" % (q.get("summary", "").replace("\n", "；") or "（没有量到）"))
    if "qb5" in facts:
        q = facts["qb5"]
        L.append("")
        L.append("**QB5 控制面吞吐**：" + ("；".join("%s=%s" % kv for kv in q["values"].items()) if "values" in q else "出错 " + q.get("error", "")))
    L.append("")
    return "\n".join(L)


#------------------------------------------------------------------------------------------
def selftest():
    n = [0]

    def check(name, cond, detail=""):
        if not cond:
            raise Fail("自测 %s 失败%s" % (name, ("：" + detail) if detail else ""))
        n[0] += 1

    mi = parse_meminfo("MemTotal:       3992400 kB\nMemFree:        1234567 kB\nMemAvailable:   3624960 kB\n"
                       "Buffers:         12345 kB\nCached:          234567 kB\nSlab:            45678 kB\n"
                       "SReclaimable:    12345 kB\nShmem:            2345 kB\nCmaTotal:       262144 kB\nHugePages_Total:       0\n")
    check("meminfo", mi["MemTotal"] == 3992400 and mi["MemAvailable"] == 3624960 and mi["CmaTotal"] == 262144
          and mi["HugePages_Total"] == 0 and "SReclaimable" in mi, json.dumps(mi))
    r = os_reserve_bytes(mi)
    check("OS 预留 = MemTotal − MemAvailable", r == (3992400 - 3624960) * 1024, str(r))

    # 方案 §2 的对账：任务口径（MemTotal 3900、预留 350、运行时 376.5）与主机读数口径（161.6）。字节取整后与方案逐字节相等
    lim_task = weight_limit_bytes(PLAN_MEMTOTAL_MIB * MIB, PLAN_OS_RESERVE_MIB * MIB, mib_to_bytes(PLAN_RUNTIME_TASK_MIB))
    lim_host = weight_limit_bytes(PLAN_MEMTOTAL_MIB * MIB, PLAN_OS_RESERVE_MIB * MIB, mib_to_bytes(PLAN_RUNTIME_MIB))
    check("任务口径权重上限 = 3,327,655,936 B", lim_task == 3327655936, str(lim_task))
    check("主机读数口径权重上限 = 3,552,994,918 B", lim_host == 3552994918, str(lim_host))
    check("L0 余量（主机口径）= 271,261,478 B", lim_host - L0_BYTES == 271261478, str(lim_host - L0_BYTES))
    check("L0 余量（任务口径）= 45,922,496 B", lim_task - L0_BYTES == 45922496, str(lim_task - L0_BYTES))
    check("L0 闭合要求的 OS 预留上限（主机口径）= 608.7 MiB",
          abs((PLAN_MEMTOTAL_MIB * MIB - int(PLAN_RUNTIME_MIB * MIB) - L0_BYTES) / MIB - 608.7) < 0.2)

    log = ("\x1b[1;32mload_tensors\x1b[0m: \x1b[1;34mCPU_Mapped\x1b[0m model buffer size =    65.59 MiB\n"
           "\x1b[1;32mload_tensors\x1b[0m: \x1b[1;34mCPU_Mapped\x1b[0m model buffer size =   695.07 MiB\n"
           "\x1b[1;32mload_tensors\x1b[0m: \x1b[1;34mCPU_REPACK\x1b[0m model buffer size =    81.00 MiB\n"
           "load_tensors: loading model tensors, this can take a while... (load_mode = mmap)\n"
           "\x1b[1;35mllama_kv_cache\x1b[0m:      \x1b[1;34mCPU_KV\x1b[0m KV buffer size =    76.50 MiB\n"
           "\x1b[1;35mgraph_load\x1b[0m: \x1b[1;34mCPU\x1b[0m compute buffer size =    84.52 MiB\n"
           "\x1b[1;35mgraph_load\x1b[0m: \x1b[1;34mCPU\x1b[0m output buffer size =     0.58 MiB\n"
           "main: ggml_init memo 0 bytes\n")
    b = parse_buffers(strip_ansi(log))
    check("-v 日志抄缓冲四行", abs(b["model_mib"] - (65.59 + 695.07 + 81.00)) < 1e-6 and b["kv_mib"] == 76.50
          and b["compute_mib"] == 84.52 and b["output_mib"] == 0.58 and b["load_mode"] == "mmap", json.dumps(b))
    check("运行时开销 = KV + compute + output（161.6 - model）", abs(b["runtime_mib"] - 161.60) < 0.01, str(b["runtime_mib"]))
    check("色码剥离", "\x1b" not in strip_ansi(log))
    b2 = parse_buffers(strip_ansi("load_tensors:        CPU model buffer size =  3124.02 MiB\n"
                                  "llama_kv_cache: CPU_KV KV buffer size = 76.50 MiB\n"
                                  "graph_load: CPU compute buffer size = 84.52 MiB\n"
                                  "graph_load: CPU output buffer size = 0.58 MiB\n(load_mode = mlock)\n"))
    check("mlock 模式只有一块 CPU model 缓冲", abs(b2["model_mib"] - 3124.02) < 1e-6 and len(b2["model_parts"]) == 1
          and b2["load_mode"] == "mlock", json.dumps(b2))

    cfg = parse_config("CONFIG_DEVMEM=y\n# CONFIG_STRICT_DEVMEM is not set\nCONFIG_PROC_PAGE_MONITOR=y\n"
                       "CONFIG_TRANSPARENT_HUGEPAGE_MADVISE=y\n# CONFIG_TRANSPARENT_HUGEPAGE_ALWAYS is not set\n"
                       "CONFIG_HUGETLBFS=y\nCONFIG_CMA_SIZE_MBYTES=256\nCONFIG_DMABUF_HEAPS_CMA=y\nCONFIG_IKCONFIG_PROC=y\n")
    ck = check_config(cfg)
    check("内核选项全符合时 7 项都对", len(ck) == 7 and all(c["ok"] for c in ck), json.dumps(ck))
    ck = check_config(parse_config("CONFIG_DEVMEM=y\nCONFIG_STRICT_DEVMEM=y\nCONFIG_TRANSPARENT_HUGEPAGE_NEVER=y\n"))
    check("STRICT_DEVMEM 设了、THP 关了会被标出来", [c["ok"] for c in ck] == [True, False, False, False, False, False, False]
          and ck[3]["got"] == "never", json.dumps(ck))
    ck = check_config(parse_config("CONFIG_TRANSPARENT_HUGEPAGE_ALWAYS=y\n"))
    check("THP=ALWAYS 也算符合", ck[3]["ok"] and ck[3]["got"] == "always", json.dumps(ck[3]))

    vm = parse_vmstat("nr_free_pages 123456\npgpgin 4096\npgpgout 2048\n")
    check("vmstat", vm == dict(nr_free_pages=123456, pgpgin=4096, pgpgout=2048), json.dumps(vm))

    cp = parse_cp_probe("CP_PROBE mlock=ok\nCP_PROBE dc_civac=ok\nCP_PROBE wc_write_mbps=512.3\nCP_PROBE wc_read_mbps=734.9\n"
                        "CP_PROBE dev_read_mbps=12.5\nCP_PROBE status=done\n")
    check("cp_probe 输出", cp["dc_civac"] == "ok" and cp["wc_write_mbps"] == "512.3" and cp["dev_read_mbps"] == "12.5"
          and cp["status"] == "done", json.dumps(cp))

    # 内存闭合成表：按自测的 meminfo 与上面的缓冲读数
    facts = dict(when="t", host="h", threads=4,
                 qb1=dict(meminfo=mi, os_reserve_bytes=r, config=check_config(cfg), ulimit_l="unlimited"),
                 qb2={"mmap": dict(rc=0, buffers=b, mem_available_before_kb=1, mem_available_after_kb=1, maxrss_kb=1),
                      "mlock": dict(rc=0, buffers=b2, mem_available_before_kb=1, mem_available_after_kb=1, maxrss_kb=1),
                      "dmesg_oom": []},
                 qb3=dict(mmap=dict(pgpgin_delta=5), mlock=dict(pgpgin_delta=0)),
                 qb4=dict(summary="合计 40 段、3435845120 B；装得下"), qb5=dict(values=cp))
    rows = closure_report(facts)
    # MemTotal 3992400 kB，预留 367440 kB，运行时 161.60 MiB
    exp_limit = (3992400 - 367440) * 1024 - mib_to_bytes(161.60)
    check("闭合成表：mlock 行的上限", abs(rows[1]["limit_bytes"] - exp_limit) <= 2 and rows[1]["mode"] == "mlock", json.dumps(rows))
    md = fmt_md(facts)
    check("Markdown 里各节都在", all(k in md for k in ("QB1 OS 预留", "QB2 运行时开销", "QB3 常驻", "QB4 物理段数", "QB5 控制面吞吐")))

    print("QWEN3_8B_BOARD_FACTS SELFTEST PASSED: %d 项断言通过" % n[0])
    return 0


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd")
    f = sub.add_parser("facts")
    f.add_argument("--bin", required=True, help="llama-bench、llama-completion 所在目录")
    f.add_argument("--model", required=True)
    f.add_argument("--out", required=True)
    f.add_argument("--cp-probe", default="")
    f.add_argument("--dev-base", type=lambda x: int(x, 0), default=None)
    f.add_argument("--dev-bytes", type=lambda x: int(x, 0), default=0)
    f.add_argument("--axilite-base", type=lambda x: int(x, 0), default=None)
    f.add_argument("--threads", type=int, default=4)
    f.add_argument("--timeout", type=int, default=1800)
    f.add_argument("--skip-run", action="store_true", help="只采 QB1（不跑模型）")
    m = sub.add_parser("measure")
    m.add_argument("--timeout", type=int, default=1800)
    m.add_argument("argv", nargs=argparse.REMAINDER)
    ap.add_argument("--selftest", action="store_true")
    args = ap.parse_args()

    if args.selftest:
        return selftest()
    if args.cmd == "measure":
        argv = [a for a in args.argv if a != "--"]
        print(json.dumps(measure(argv, args.timeout)))
        return 0
    if args.cmd != "facts":
        ap.error("要给 facts 或者 --selftest")

    os.makedirs(args.out, exist_ok=True)
    try:
        facts = collect_facts(args)
    except Fail as exc:
        print("FAIL: %s" % exc)
        return 1
    with open(os.path.join(args.out, "facts.json"), "w", encoding="utf-8", newline="\n") as fh:
        json.dump(facts, fh, ensure_ascii=False, indent=2)
        fh.write("\n")
    md = fmt_md(facts)
    with open(os.path.join(args.out, "facts.md"), "w", encoding="utf-8", newline="\n") as fh:
        fh.write(md)
    print(md)
    print("QWEN3_8B_BOARD_FACTS DONE: %s" % args.out)
    return 0


if __name__ == "__main__":
    sys.exit(main())
