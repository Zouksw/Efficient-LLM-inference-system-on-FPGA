"""Q-G3 评估：核对 ggml-fpga 后端的执行计数、decode 模式困惑度与逐 token 一致性。

读 check_emulation.sh（或板上同一套命令）留下的日志，逐项判 Q-G3 的三个条件（方案 §4.3）：
  ① 执行计数：supports_op 上静态候选被拒 0 次、落回 0 次；要 logits 的 decode 步每个执行 expect_exec 个 MUL_MAT。
     执行计数来自后端随进程退出打印的 [ggml-fpga] 行（GGML_FPGA_STATS=1）。
     「一步的边界＝同一张权重再次出现」；每步执行数的直方图原样打印。
     注：llama-perplexity 只对后半段上下文取 logits（tools/perplexity/perplexity.cpp：need_logits = pos >= n_ctx/2），
     不要 logits 的步图里本来就没有末层 FFN 与 lm_head，执行数是 expect_exec − 4；llama-completion 的 decode 步步步要 logits。
  ② decode 模式困惑度：后端开（ppl_on.err）与关（ppl_off.err）各一遍，相对差 ≤ --ppl-tol。
  ③ 逐 token 一致：N 条 prompt，后端开与关的贪心输出逐 token 相同。token 取自 llama-completion 的会话文件
     （--prompt-cache-all --prompt-cache），生成部分＝会话文件里的 token 去掉提示词那一段。

用法：
    python -I qg3_eval.py --run-dir <目录> --name 0.6B --expect-exec 197 [--prompts 10]
            [--ppl-tol 1e-3] [--json <输出>]
目录里应有：ppl_on.err、ppl_off.err，以及 prompts 条 prompt_on_<i>.out/.err、prompt_off_<i>.out/.err 与
cache_on_<i>.bin、cache_off_<i>.bin（--prompts 0 时跳过 ③）。
全部通过退出码 0，并把结果写成 JSON；任何一项不过退出码 1，逐条列出原因。
"""
import argparse
import json
import os
import re
import struct
import sys

RE_ASKED = re.compile(r"\[ggml-fpga\] supports_op：静态候选被问 (\d+) 次，应 (\d+)，拒 (\d+)")
RE_COUNTS = re.compile(
    r"\[ggml-fpga\] 执行计数：步数 (\d+)，执行 (\d+)，落回 (\d+)；graph_compute (\d+) 次，synchronize (\d+) 次")
RE_HIST = re.compile(r"\[ggml-fpga\] 每步直方图：执行数 (.+?)；同步点 (.+)")
RE_HIST_ITEM = re.compile(r"(\d+) ×(\d+) 步")
RE_SELFCHECK_OK = re.compile(r"量化器一致性自检：256 行 × 16 块，CPU 后端的 quantize_row_q8_K 与参考实现逐位相同")
RE_SELFCHECK_BAD = re.compile(r"量化器一致性自检：256 行里有 (\d+) 行")
RE_PPL = re.compile(r"Final estimate: PPL = ([0-9.]+) \+/- ([0-9.]+)")
RE_FINAL_TOKENS = re.compile(r"saved final session to .*?, n_tokens = (\d+)")
RE_RUNS = re.compile(r"eval time = .*? / (\d+) runs")
RE_OP = re.compile(r"\[ggml-fpga\]\s+(\S+)\s+×\s+(\d+)\s+合计\s+([0-9.]+) ms\s+均值\s+([0-9.]+) us\s+最大\s+([0-9.]+) us\s+权重\s+([0-9.]+) MiB/次")

SESSION_MAGIC = 0x6E736767  # "ggsn"


def read_text(path):
    with open(path, "rb") as fh:
        return fh.read().decode("utf-8", errors="replace")


def parse_hist(s):
    return {int(a): int(b) for a, b in RE_HIST_ITEM.findall(s)}


def merge_hist(dst, src):
    for k, v in src.items():
        dst[k] = dst.get(k, 0) + v
    return dst


def parse_stats(text):
    """取日志里最后一份 [ggml-fpga] 执行计数（一个进程只打一份）。没有就是 None。"""
    found = RE_COUNTS.findall(text)
    if not found:
        return None
    steps, e, f, g, y = (int(v) for v in found[-1])
    asked = RE_ASKED.findall(text)
    hist = RE_HIST.findall(text)
    bad = RE_SELFCHECK_BAD.findall(text)
    ops = [dict(name=n, n=int(k), total_ms=float(t), mean_us=float(m), max_us=float(x), mib_per_call=float(b))
           for n, k, t, m, x, b in RE_OP.findall(text)]
    return dict(
        steps=steps, executed=e, fallback=f, graph_computes=g, syncs=y,
        asked=[int(v) for v in asked[-1]] if asked else None,      # 问、应、拒
        hist_exec=parse_hist(hist[-1][0]) if hist else {},
        hist_gc=parse_hist(hist[-1][1]) if hist else {},
        selfcheck="ok" if RE_SELFCHECK_OK.search(text) else ("mismatch:%s" % bad[-1] if bad else "absent"),
        ops=ops,
    )


def parse_ppl(text):
    found = RE_PPL.findall(text)
    if not found:
        return None
    return float(found[-1][0])


def session_tokens(path):
    """llama.cpp 会话文件：magic(u32) version(u32) n_tokens(u32) 然后 n_tokens 个 i32。"""
    with open(path, "rb") as fh:
        data = fh.read()
    if len(data) < 12:
        return None
    magic, _version, n = struct.unpack_from("<III", data, 0)
    if magic != SESSION_MAGIC or 12 + 4 * n > len(data):
        return None
    return list(struct.unpack_from("<%di" % n, data, 12))


def first_diff(a, b):
    n = min(len(a), len(b))
    for i in range(n):
        if a[i] != b[i]:
            return i
    return None if len(a) == len(b) else n


def hist_text(h):
    return "，".join("%d ×%d 步" % (k, v) for k, v in sorted(h.items())) or "（无）"


def check_counts(tag, st, expect_exec, fails, notes):
    """① 的判据：拒 0、落回 0、量化器自检过；每步执行数不超过 expect_exec，且出现过的最大值正好是 expect_exec。"""
    if st is None:
        fails.append("① %s：日志里没有 [ggml-fpga] 执行计数行" % tag)
        return
    if st["fallback"] != 0:
        fails.append("① %s：落回 %d 次（应为 0）" % (tag, st["fallback"]))
    if st["asked"] is None:
        fails.append("① %s：日志里没有 supports_op 的问/应/拒计数" % tag)
    elif st["asked"][2] != 0:
        fails.append("① %s：静态候选被拒 %d 次（应为 0，拒了就是静默落回 CPU）" % (tag, st["asked"][2]))
    if st["selfcheck"] != "ok":
        fails.append("① %s：量化器一致性自检：%s" % (tag, st["selfcheck"]))
    h = st["hist_exec"]
    if not h:
        fails.append("① %s：一步解码都没记到" % tag)
        return
    mx = max(h)
    if mx != expect_exec:
        fails.append("① %s：一步最多执行 %d 个 MUL_MAT，应为 %d" % (tag, mx, expect_exec))
    if any(k > expect_exec for k in h):
        fails.append("① %s：有步执行数超过 %d：%s" % (tag, expect_exec, hist_text(h)))
    small = {k: v for k, v in h.items() if k < expect_exec}
    if small:
        notes.append("%s 有 %d 步执行数不足 %d（%s）：不要 logits 的步没有末层 FFN 与 lm_head，或提示词批里只接走了单行的几个算子"
                     % (tag, sum(small.values()), expect_exec, hist_text(small)))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--run-dir", required=True)
    ap.add_argument("--name", required=True, help="模型名，只用于打印")
    ap.add_argument("--expect-exec", type=int, required=True)
    ap.add_argument("--prompts", type=int, default=10)
    ap.add_argument("--ppl-tol", type=float, default=1e-3)
    ap.add_argument("--strict", action="store_true",
                    help="②③ 必须过（同一个 CPU 内核口径的对照）；不给时 ②③ 只记录")
    ap.add_argument("--json", default="")
    args = ap.parse_args()

    d = args.run_dir
    fails = []
    notes = []
    result = dict(model=args.name, expect_exec=args.expect_exec)

    # ---- ② decode 模式困惑度 ----
    ppl_on_text = read_text(os.path.join(d, "ppl_on.err"))
    ppl_off_text = read_text(os.path.join(d, "ppl_off.err"))
    ppl_on = parse_ppl(ppl_on_text)
    ppl_off = parse_ppl(ppl_off_text)
    if ppl_on is None or ppl_off is None:
        fails.append("② 困惑度：日志里没有 Final estimate（on=%s off=%s）" % (ppl_on, ppl_off))
        result["ppl"] = None
    else:
        rel = abs(ppl_on - ppl_off) / ppl_off
        result["ppl"] = dict(on=ppl_on, off=ppl_off, rel=rel, tol=args.ppl_tol, ok=rel <= args.ppl_tol)
        if args.strict and not rel <= args.ppl_tol:
            fails.append("② 困惑度相对差 %.3e 超过 %.0e（on=%.6f off=%.6f）" % (rel, args.ppl_tol, ppl_on, ppl_off))

    # ---- ① 执行计数（困惑度那一次）----
    st = parse_stats(ppl_on_text)
    result["stats_ppl"] = st
    check_counts("困惑度那一次", st, args.expect_exec, fails, notes)

    # ---- ③ 逐 token 一致 ----
    rows = []
    tot = dict(candidates=0, executed=0, fallback=0, graph_computes=0, steps=0, asked=None, hist_exec={}, hist_gc={})
    if args.prompts > 0:
        for i in range(1, args.prompts + 1):
            row = dict(prompt=i)
            try:
                on_out = open(os.path.join(d, "prompt_on_%d.out" % i), "rb").read()
                off_out = open(os.path.join(d, "prompt_off_%d.out" % i), "rb").read()
                on_err = read_text(os.path.join(d, "prompt_on_%d.err" % i))
                off_err = read_text(os.path.join(d, "prompt_off_%d.err" % i))
                on_tok = session_tokens(os.path.join(d, "cache_on_%d.bin" % i))
                off_tok = session_tokens(os.path.join(d, "cache_off_%d.bin" % i))
            except OSError as exc:
                fails.append("③ 第 %d 条：缺文件（%s）" % (i, exc))
                row["ok"] = False
                rows.append(row)
                continue

            def gen_part(tokens, text):
                m_n = RE_FINAL_TOKENS.findall(text)
                m_r = RE_RUNS.findall(text)
                if tokens is None or not m_n or not m_r:
                    return None, None
                n_all, n_gen = int(m_n[-1]), int(m_r[-1])
                if n_gen > n_all:
                    return None, None
                return tokens[n_all - n_gen:], n_all - n_gen   # 生成部分、提示词 token 数

            gen_on, n_prompt = gen_part(on_tok, on_err)
            gen_off, _ = gen_part(off_tok, off_err)
            if gen_on is None or gen_off is None:
                fails.append("③ 第 %d 条：读不出会话文件或生成的 token 数" % i)
                row.update(ok=False)
                rows.append(row)
                continue
            div = first_diff(gen_on, gen_off)
            row.update(
                ok=(div is None and on_out == off_out),
                text_same=on_out == off_out,
                n_prompt=n_prompt, n_gen_on=len(gen_on), n_gen_off=len(gen_off),
                first_divergence=(None if div is None else div + 1),   # 第几个生成 token 起不同（从 1 数）
                text=on_out.decode("utf-8", errors="replace"),
            )
            rows.append(row)
            ps = parse_stats(on_err)
            if ps:
                row["hist_exec"] = ps["hist_exec"]
                tot["executed"] += ps["executed"]
                tot["fallback"] += ps["fallback"]
                tot["graph_computes"] += ps["graph_computes"]
                tot["steps"] += ps["steps"]
                tot["asked"] = ps["asked"]
                merge_hist(tot["hist_exec"], ps["hist_exec"])
                merge_hist(tot["hist_gc"], ps["hist_gc"])

        result["prompts"] = rows
        result["stats_prompts_on"] = tot
        same = sum(1 for r in rows if r.get("ok"))
        result["prompts_identical"] = same
        if args.strict and same != args.prompts:
            fails.append("③ 只有 %d/%d 条 prompt 的贪心输出逐 token 相同" % (same, args.prompts))
        # 10 条 prompt 的 decode 步步步要 logits：每步执行数应正好是 expect_exec
        full = sum(v for k, v in tot["hist_exec"].items() if k == args.expect_exec)
        if full == 0:
            fails.append("③ %d 条 prompt 合计：没有一步执行数是 %d（直方图：%s）" % (args.prompts, args.expect_exec, hist_text(tot["hist_exec"])))
        elif any(k > args.expect_exec for k in tot["hist_exec"]):
            fails.append("③ %d 条 prompt 合计：有步执行数超过 %d" % (args.prompts, args.expect_exec))
        if tot["fallback"] or (tot["asked"] and tot["asked"][2]):
            fails.append("③ %d 条 prompt 合计：落回 %d，拒 %s" % (args.prompts, tot["fallback"], tot["asked"][2] if tot["asked"] else "?"))
        other = {k: v for k, v in tot["hist_exec"].items() if k != args.expect_exec}
        if other:
            notes.append("prompt 运行里另有 %d 步执行数不是 %d（%s）：那是提示词批里被接走的单行算子"
                         % (sum(other.values()), args.expect_exec, hist_text(other)))

    # ---- 打印 ----
    print("Q-G3 @ %s（要 logits 的 decode 步应执行 %d 个 MUL_MAT）" % (args.name, args.expect_exec))
    if result.get("ppl"):
        p = result["ppl"]
        print("  ② 困惑度：后端开 %.6f，关 %.6f，相对差 %.3e（阈 %.0e）%s" % (p["on"], p["off"], p["rel"], p["tol"], "PASS" if p["ok"] else "DIFF"))
    if st:
        a = st["asked"]
        print("  ① 困惑度那一次：步数 %d，执行 %d，落回 %d；supports_op 问 %s、拒 %s；graph_compute %d 次；量化器自检 %s"
              % (st["steps"], st["executed"], st["fallback"], a[0] if a else "?", a[2] if a else "?", st["graph_computes"], st["selfcheck"]))
        print("     每步执行数：%s；每步同步点：%s" % (hist_text(st["hist_exec"]), hist_text(st["hist_gc"])))
    if args.prompts > 0 and tot["steps"]:
        print("  ① %d 条 prompt 合计：步数 %d，执行 %d，落回 %d；每步执行数：%s；每步同步点：%s"
              % (args.prompts, tot["steps"], tot["executed"], tot["fallback"], hist_text(tot["hist_exec"]), hist_text(tot["hist_gc"])))
    for r in rows:
        print("  ③ 第 %2d 条：%-10s 生成 %d token%s" % (r["prompt"], "逐 token 相同" if r.get("ok") else "不一致", r.get("n_gen_on", 0),
                                                       "" if r.get("ok") else "（第一次分叉在第 %s 个）" % r.get("first_divergence")))
    if args.prompts > 0:
        print("  ③ 合计：%d/%d 条逐 token 相同" % (result.get("prompts_identical", 0), args.prompts))
    for n in notes:
        print("  注：" + n)
    if st and st["ops"]:
        print("  逐算子墙钟（按权重字节；仿真模式只是标量模型的速度，不代表 PL）：")
        for op in st["ops"][:8]:
            print("    %-26s × %-5d 合计 %9.3f ms 均值 %8.1f us 最大 %8.1f us" % (op["name"], op["n"], op["total_ms"], op["mean_us"], op["max_us"]))

    result["ok"] = not fails
    result["fails"] = fails
    result["notes"] = notes
    if args.json:
        with open(args.json, "w", encoding="utf-8", newline="\n") as fh:
            json.dump(result, fh, ensure_ascii=False, indent=2)
            fh.write("\n")
    for f in fails:
        print("FAIL: " + f)
    print("QG3 %s %s" % (args.name, "PASS" if not fails else "FAIL"))
    return 0 if not fails else 1


if __name__ == "__main__":
    sys.exit(main())
