"""qwen3_8b_quality.py —— 质量门（方案 S2）：位宽降下来之后模型还能不能用

设计出处：docs/archive/qwen3-8b/deployment-plan.md §4.3（指标与阈值）、§4.3 的「怎么跑」。
三道门，参照模型是同一家族的 Q8_0：
  Q-G2  WikiText-2 raw test 的困惑度相对 Q8_0 的增幅 ≤ 25%（先跑前 N 块初筛，--full 才跑全集）
  Q-G1  10 条固定 prompt（chipdoctor/ggml-fpga/prompts.txt），对话模板、/no_think、贪心、-n 64：格式合法率 ≥ 80%。
        答案对错与是否重复另记，不设门（对错是按规则自动判的：算术、单位换算、数数、JSON 这类有客观答案的才判）
  Q-G4  贪心输出与 Q8_0 的 token 级一致率（前 64 token），只记录不设门
没跑出来的项如实记 SKIP 并写原因（比如 4B 没有 Q8_0 参照），不凑数。

用法（uv run --frozen --no-sync --project hls4ml python -I -X utf8 tools/qwen3_8b_quality.py ...）：
    --round 1 --run-dir build/qwen3-8b/quality --out bench/qwen3-8b-quality.json
        候选 L0、I2、4B（磁盘上现成的三档）
    --round 2 --table docs/archive/qwen3-8b/bitwidth-table.json [--make-tiers] ...
        候选补 L1–L5（build/qwen3-8b/tiers/<档>.gguf；--make-tiers 表示缺的就用 llama-quantize 从 Q8_0 生成）
其它参数：--bin（llama-perplexity、llama-completion、llama-quantize 所在目录，默认 build/qwen3-8b/host/bin）、
        --corpus（默认 tools/qwen3_8b_fetch.sh 取回的 wiki.test.raw）、--chunks（初筛块数，默认 16；--full 是全集）、
        --threads（默认 8）、--ref-4b（4B 的 Q8_0 GGUF；不给的话 4B 的 Q-G2、Q-G4 记 SKIP）。
退出码 0：这一轮的候选都跑完了，Q-G1、Q-G2 没有 FAIL（SKIP 不算 FAIL，但会列出来）。
"""

import argparse
import hashlib
import json
import os
import re
import struct
import subprocess
import sys

MIB = 1048576
Q_G1_MIN = 0.80          # 格式合法率
Q_G2_MAX = 0.25          # 困惑度相对 Q8_0 的增幅
CTX = 512                # 困惑度：-c 512 -b 512 -ub 512
N_GEN = 64               # prompt：-n 64

ROUND_1 = ["L0", "I2", "4B"]
ROUND_2 = ["L1", "L2", "L4", "L5"]
REF_PATH = {"Qwen3-8B": "build/qwen3-8b/dl/q8_0/Qwen3-8B-Q8_0.gguf", "Qwen3-4B": ""}

RE_PPL = re.compile(r"Final estimate: (?:NLL = ([0-9.]+), )?PPL = ([0-9.]+) \+/- ([0-9.]+)")
RE_FINAL_TOKENS = re.compile(r"saved final session to .*?, n_tokens = (\d+)")
RE_RUNS = re.compile(r"eval time = .*? / (\d+) runs")
RE_REPEAT = re.compile(r"(.{6,60}?)\1{3,}", re.S)
RE_THINK = re.compile(r"<think>.*?</think>", re.S)
SESSION_MAGIC = 0x6E736767          # "ggsn"，llama.cpp 的会话文件

PROVINCES = ["北京", "天津", "上海", "重庆", "河北", "山西", "辽宁", "吉林", "黑龙江", "江苏", "浙江", "安徽", "福建", "江西", "山东",
             "河南", "湖北", "湖南", "广东", "海南", "四川", "贵州", "云南", "陕西", "甘肃", "青海", "台湾", "内蒙古", "广西", "西藏",
             "宁夏", "新疆", "香港", "澳门"]


class Fail(Exception):
    pass


def read_text(path):
    with open(path, "rb") as fh:
        return fh.read().decode("utf-8", errors="replace")


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def run(cmd, out_path, err_path, timeout):
    """跑一条命令，stdout、stderr 落文件，标准输入接空。返回退出码；超时返回 None。"""
    with open(out_path, "wb") as out, open(err_path, "wb") as err:
        try:
            p = subprocess.run(cmd, stdin=subprocess.DEVNULL, stdout=out, stderr=err, timeout=timeout)
            return p.returncode
        except subprocess.TimeoutExpired:
            return None
        except OSError as exc:
            err.write(("启动失败：%s\n" % exc).encode("utf-8"))
            return -1


def tail(path, n=3):
    lines = [l for l in read_text(path).splitlines() if l.strip()]
    return " | ".join(l.strip() for l in lines[-n:])


#------------------------------------------------------------------------------------------
# 量与判
#------------------------------------------------------------------------------------------
def perplexity(exe, model, corpus, chunks, threads, d, tag, timeout):
    """困惑度。返回 (ppl, nll, stderr, chunk 数, 用时秒)；失败抛 Fail。"""
    import time
    cmd = [exe, "-m", model, "-f", corpus, "-c", str(CTX), "-b", str(CTX), "-ub", str(CTX), "--chunks", str(chunks),
           "-t", str(threads), "--no-repack"]
    t0 = time.time()
    rc = run(cmd, os.path.join(d, "ppl_%s.out" % tag), os.path.join(d, "ppl_%s.err" % tag), timeout)
    if rc != 0:
        raise Fail("困惑度没跑完（%s，%s）：%s" % (os.path.basename(model), "超时" if rc is None else "退出码 %s" % rc,
                                              tail(os.path.join(d, "ppl_%s.err" % tag))))
    err = read_text(os.path.join(d, "ppl_%s.err" % tag))
    m = RE_PPL.findall(err)
    if not m:
        raise Fail("困惑度输出里找不到 Final estimate：%s" % tail(os.path.join(d, "ppl_%s.err" % tag)))
    nll = float(m[-1][0]) if m[-1][0] else None
    return float(m[-1][1]), nll, err, chunks, time.time() - t0


def complete(exe, model, prompt_file, cache, d, tag, threads, cnv, timeout):
    """一条 prompt 的贪心生成。返回 (stdout 文本, stderr 文本, 退出码)。"""
    cmd = [exe, "-m", model, "-f", prompt_file, "-n", str(N_GEN), "--temp", "0", "-c", "1024", "--no-repack",
           "-t", str(threads), "--no-display-prompt", "--no-warmup", "--prompt-cache-all", "--prompt-cache", cache]
    if not cnv:
        cmd.append("-no-cnv")
    rc = run(cmd, os.path.join(d, "%s.out" % tag), os.path.join(d, "%s.err" % tag), timeout)
    return read_text(os.path.join(d, "%s.out" % tag)), read_text(os.path.join(d, "%s.err" % tag)), rc


def session_tokens(path):
    """llama.cpp 会话文件：magic(u32) version(u32) n_tokens(u32)，然后 n_tokens 个 i32。"""
    with open(path, "rb") as fh:
        data = fh.read()
    if len(data) < 12:
        return None
    magic, _version, n = struct.unpack_from("<III", data, 0)
    if magic != SESSION_MAGIC or 12 + 4 * n > len(data):
        return None
    return list(struct.unpack_from("<%di" % n, data, 12))


def generated(tokens, err):
    """会话文件里的 token 去掉提示词那一段：提示词 token 数 = 会话里的 token 数 − 生成数（两个数都从日志里取）。"""
    m_n, m_r = RE_FINAL_TOKENS.findall(err), RE_RUNS.findall(err)
    if tokens is None or not m_n or not m_r:
        return None, None
    n_all, n_gen = int(m_n[-1]), int(m_r[-1])
    if n_gen > n_all:
        return None, None
    return tokens[n_all - n_gen:], n_all - n_gen


def first_diff(a, b):
    n = min(len(a), len(b))
    for i in range(n):
        if a[i] != b[i]:
            return i
    return None if len(a) == len(b) else n


def clean_answer(text):
    """去掉 <think>…</think> 与首尾空白。返回 (答案, 有没有思考段)。"""
    think = bool(RE_THINK.search(text))
    return RE_THINK.sub("", text).strip(), think


def format_ok(answer):
    """格式合法：非空、没有乱码替代符、没有整段原地打转。返回 (是否合法, 毛病)。"""
    if not answer:
        return False, "空输出"
    if "\ufffd" in answer:
        return False, "有乱码替代符"
    if answer.lstrip().startswith("<|"):
        return False, "把模板标记当成了输出"
    m = RE_REPEAT.search(answer.replace("\n", ""))
    if m:
        return False, "原地重复「%s…」" % m.group(1)[:20]
    return True, ""


def correctness(i, answer):
    """有客观答案的几条按规则判对错；其余不判。返回 (对/错/不判, 依据)。"""
    a = answer.replace(" ", "").replace("*", "")
    if i == 2:
        return ("对" if re.search(r"=\s*391\b|答案是?\s*391\b|^391\b", answer.replace("*", "")) else "错"), "23×17 = 391"
    if i == 6:
        return ("对" if re.search(r"1000|一千", a) and not re.search(r"10000|一万", a) else "错"), "1 公里 = 1000 米"
    if i == 9:
        seq = re.findall(r"\d+", a)
        return ("对" if seq[:10] == [str(k) for k in range(1, 11)] else "错"), "1 到 10 依次出现"
    if i == 7:
        m = re.search(r"\{.*\}", answer, re.S)
        if not m:
            return "错", "没有 JSON 对象"
        try:
            obj = json.loads(m.group(0))
        except ValueError:
            return "错", "JSON 解析不了"
        return ("对" if str(obj.get("name", "")).upper() == "ZCU102" and str(obj.get("type", "")).upper() == "FPGA" else "错"),
               "name=ZCU102、type=FPGA 的 JSON 对象"
    if i == 1:
        return ("对" if re.search(r"[A-Za-z]{3,}", answer) and re.search(r"weather", answer, re.I)
                and re.search(r"nice|good|fine|great|lovely|beautiful|sunny|pleasant|clear", answer, re.I) else "错"), \
               "英文、含 weather 与一个「好」的形容词"
    if i == 3:
        n = sum(1 for p in PROVINCES if p in answer)
        return ("对" if n >= 3 else "错"), "至少出现 3 个省级行政区名称"
    if i == 5:
        lines = [l for l in answer.splitlines() if l.strip()]
        return ("对" if len(lines) == 4 else "错"), "正好 4 行非空"
    if i == 8:
        return ("对" if ("请" in answer or "您" in answer) and "发我" not in answer else "错"), "用了「请」或「您」，没有「发我」"
    return "不判", "开放题"


def agreement(a, b):
    """两段 token 的一致率与第一次分叉的位置（从 1 数）。"""
    same = 0
    for x, y in zip(a, b):
        if x != y:
            break
        same += 1
    n = max(len(a), len(b), 1)
    return same / n, (None if same == min(len(a), len(b)) and len(a) == len(b) else same + 1)

#------------------------------------------------------------------------------------------
# 跑一轮
#------------------------------------------------------------------------------------------
def load_table(path):
    with open(path, encoding="utf-8") as fh:
        return {t["id"]: t for t in json.load(fh)["tiers"]}


def make_tiers(tiers, repo, tier_dir, exe, threads, timeout):
    """缺的派生档用 llama-quantize 从 Q8_0 生成（参数取自位宽表的 quantize 栏）。返回日志行。"""
    src = os.path.join(repo, REF_PATH["Qwen3-8B"])
    if not os.path.isfile(src):
        raise Fail("要生成派生档得先有 %s（tools/qwen3_8b_fetch.sh 取回）" % REF_PATH["Qwen3-8B"])
    os.makedirs(tier_dir, exist_ok=True)
    notes = []
    for tid, t in tiers.items():
        out = os.path.join(tier_dir, tid + ".gguf")
        if os.path.isfile(out):
            continue
        opts = t["quantize"].split()
        cmd = [exe] + opts[1:] + ["--max-buffer-size", "512", src, out, opts[0], str(threads)]
        print("  生成 %s：%s" % (tid, " ".join(opts)), flush=True)
        rc = run(cmd, os.path.join(tier_dir, tid + ".quant.out"), os.path.join(tier_dir, tid + ".quant.err"), timeout)
        if rc != 0 or not os.path.isfile(out):
            raise Fail("%s 没生成出来（%s）：%s" % (tid, "超时" if rc is None else "退出码 %s" % rc,
                                                  tail(os.path.join(tier_dir, tid + ".quant.err"))))
        notes.append("%s → %s（%d B）" % (tid, os.path.relpath(out, repo).replace(os.sep, "/"), os.path.getsize(out)))
    return notes


def reference(shape, repo, bin_dir, corpus, chunks, threads, prompts, run_dir, timeout):
    """参照模型（Q8_0）的困惑度与 10 条 prompt 的贪心 token。跑过一次就存在 run_dir/ref_<家族>/ 里，下一轮接着用。"""
    ref = REF_PATH[shape] if shape in REF_PATH else ""
    if not ref or not os.path.isfile(os.path.join(repo, ref)):
        return None, None
    d = os.path.join(run_dir, "ref_" + shape)
    os.makedirs(d, exist_ok=True)
    cache = os.path.join(d, "ref.json")
    if os.path.isfile(cache):
        with open(cache, encoding="utf-8") as fh:
            saved = json.load(fh)
        if saved.get("chunks") == chunks and saved.get("nPrompts") == len(prompts) and saved.get("fileBytes") == os.path.getsize(os.path.join(repo, ref)):
            return saved, None
    model = os.path.join(repo, ref)
    import time
    t0 = time.time()
    ppl, nll, _, _, secs = perplexity(os.path.join(bin_dir, "llama-perplexity" + EXE), model, corpus, chunks, threads, d, "ref", timeout)
    print("  参照 %s 困惑度 %.4f ±（%d 块，%.0f 秒）" % (shape, ppl, chunks, secs), flush=True)
    gen = {}
    for i in range(len(prompts)):
        _, err, rc = complete(os.path.join(bin_dir, "llama-completion" + EXE), model,
                              os.path.join(run_dir, "prompt_%d.txt" % i), os.path.join(d, "ref_%d.bin" % i), d,
                              "raw_ref_%d" % i, threads, False, timeout)
        toks, n_prompt = generated(session_tokens(os.path.join(d, "ref_%d.bin" % i)), err)
        if rc != 0 or toks is None:
            raise Fail("参照模型第 %d 条 prompt 没跑出来：%s" % (i, tail(os.path.join(d, "raw_ref_%d.err" % i))))
        gen[str(i)] = toks
    saved = {"shape": shape, "file": ref, "fileBytes": os.path.getsize(model), "chunks": chunks, "ppl": ppl, "nll": nll,
             "nPrompts": len(prompts), "generated": gen}
    with open(cache, "w", encoding="utf-8", newline="\n") as fh:
        json.dump(saved, fh, ensure_ascii=False, sort_keys=True)
    return saved, time.time() - t0


def evaluate(tier, repo, bin_dir, corpus, chunks, threads, prompts, run_dir, ref, timeout):
    """一个候选的三道门。返回结果字典。"""
    d = os.path.join(run_dir, tier["id"])
    os.makedirs(d, exist_ok=True)
    model = os.path.join(repo, tier["file"])
    res = {"id": tier["id"], "label": tier["label"], "file": tier["file"], "fileBytes": os.path.getsize(model),
           "linearBitsPerWeightX10000": tier["linearBitsPerWeightX10000"], "fits8bPlan": None}
    # Q-G2
    if ref is None:
        res["qg2"] = {"verdict": "SKIP", "why": "这个家族没有 Q8_0 参照（--ref-4b 指一个）"}
    else:
        try:
            ppl, nll, _, _, secs = perplexity(os.path.join(bin_dir, "llama-perplexity" + EXE), model, corpus, chunks, threads,
                                              d, "cand", timeout)
            rel = ppl / ref["ppl"] - 1.0
            res["qg2"] = {"verdict": "PASS" if rel <= Q_G2_MAX else "FAIL", "ppl": ppl, "nll": nll, "pplRef": ref["ppl"],
                          "relative": rel, "chunks": chunks, "full": chunks < 0, "seconds": int(secs)}
        except Fail as exc:
            res["qg2"] = {"verdict": "SKIP", "why": str(exc)}
    # Q-G1：对话口径
    rows, n_valid = [], 0
    for i, prompt in enumerate(prompts):
        out, err, rc = complete(os.path.join(bin_dir, "llama-completion" + EXE), model, os.path.join(run_dir, "prompt_%d.txt" % i),
                                os.path.join(d, "cnv_%d.bin" % i), d, "cnv_%d" % i, threads, True, timeout)
        answer, think = clean_answer(out)
        ok, why = format_ok(answer) if rc == 0 else (False, "没跑完（%s）" % ("超时" if rc is None else "退出码 %s" % rc))
        verdict, basis = correctness(i, answer) if ok else ("—", basis_of(i))
        n_valid += 1 if ok else 0
        rows.append({"prompt": prompt, "formatOk": ok, "formatIssue": why, "think": think, "correct": verdict, "basis": basis,
                     "answer": answer[:2000]})
    rate = n_valid / float(len(rows)) if rows else 0.0
    n_right = sum(1 for r in rows if r["correct"] == "对")
    n_wrong = sum(1 for r in rows if r["correct"] == "错")
    res["qg1"] = {"verdict": "PASS" if rate >= Q_G1_MIN else "FAIL", "formatRate": rate, "valid": n_valid, "total": len(rows),
                  "right": n_right, "wrong": n_wrong, "openEnded": len(rows) - n_right - n_wrong, "prompts": rows}
    # Q-G4：与参照的贪心输出逐 token 比
    if ref is None:
        res["qg4"] = {"verdict": "SKIP", "why": "没有 Q8_0 参照"}
    else:
        agree, firsts, per = [], [], []
        for i in range(len(prompts)):
            _, err, rc = complete(os.path.join(bin_dir, "llama-completion" + EXE), model, os.path.join(run_dir, "prompt_%d.txt" % i),
                                  os.path.join(d, "raw_%d.bin" % i), d, "raw_%d" % i, threads, False, timeout)
            toks, n_prompt = generated(session_tokens(os.path.join(d, "raw_%d.bin" % i)), err) if rc == 0 else (None, None)
            r_toks = ref["generated"].get(str(i))
            if toks is None or r_toks is None:
                per.append({"prompt": i, "agreement": None, "firstDivergence": None})
                continue
            a, f = agreement(toks, r_toks)
            agree.append(a)
            if f is not None:
                firsts.append(f)
            per.append({"prompt": i, "agreement": a, "firstDivergence": f, "nTokens": len(toks), "nTokensRef": len(r_toks)})
        res["qg4"] = {"verdict": "RECORD", "meanAgreement": (sum(agree) / len(agree)) if agree else None,
                      "identical": sum(1 for x in agree if x == 1.0), "total": len(prompts),
                      "firstDivergence": (min(firsts) if firsts else None), "prompts": per}
    return res


def basis_of(i):
    return {2: "23×17 = 391", 6: "1 公里 = 1000 米", 9: "1 到 10 依次出现", 7: "JSON 对象", 1: "英文翻译", 3: "三个省份",
            5: "四行短诗", 8: "礼貌改写"}.get(i, "开放题")


def main():
    repo = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    ap = argparse.ArgumentParser(description="质量门（方案 S2）")
    ap.add_argument("--round", type=int, choices=(1, 2), required=True)
    ap.add_argument("--run-dir", default=os.path.join(repo, "build", "qwen3-8b", "quality"))
    ap.add_argument("--out", default="")
    ap.add_argument("--table", default=os.path.join(repo, "docs", "archive", "qwen3-8b", "bitwidth-table.json"))
    ap.add_argument("--tier-dir", default=os.path.join(repo, "build", "qwen3-8b", "tiers"))
    ap.add_argument("--make-tiers", action="store_true", help="缺的派生档用 llama-quantize 从 Q8_0 生成")
    ap.add_argument("--bin", default=os.path.join(repo, "build", "qwen3-8b", "host", "bin"))
    ap.add_argument("--corpus", default=os.path.join(repo, "build", "qwen3-8b", "dl", "corpus_raw", "wikitext-2-raw", "wiki.test.raw"))
    ap.add_argument("--prompts", default=os.path.join(repo, "chipdoctor", "ggml-fpga", "prompts.txt"))
    ap.add_argument("--chunks", type=int, default=16, help="困惑度初筛的块数（每块 512 token）")
    ap.add_argument("--full", action="store_true", help="困惑度跑全集（要几个小时一个模型）")
    ap.add_argument("--threads", type=int, default=8)
    ap.add_argument("--ref-4b", default="", help="4B 的 Q8_0 GGUF（Q-G2、Q-G4 的参照）")
    ap.add_argument("--timeout", type=int, default=5400, help="每条命令的上限秒数")
    args = ap.parse_args()
    global EXE
    EXE = ".exe" if os.name == "nt" else ""
    if args.ref_4b:
        REF_PATH["Qwen3-4B"] = os.path.relpath(args.ref_4b, repo).replace(os.sep, "/")
    chunks = -1 if args.full else args.chunks
    try:
        for name in ("llama-perplexity", "llama-completion"):
            if not os.path.isfile(os.path.join(args.bin, name + EXE)):
                raise Fail("找不到 %s（先跑 bash tools/qwen3_8b_toolchain_check.sh host）" % os.path.join(args.bin, name + EXE))
        if not os.path.isfile(args.corpus):
            raise Fail("找不到语料 %s（tools/qwen3_8b_fetch.sh 取回）" % args.corpus)
        with open(args.prompts, encoding="utf-8") as fh:
            prompts = [l.strip() for l in fh if l.strip()]
        if len(prompts) != 10:
            raise Fail("prompts.txt 要正好 10 条，现在是 %d 条" % len(prompts))
        os.makedirs(args.run_dir, exist_ok=True)
        for i, p in enumerate(prompts):
            with open(os.path.join(args.run_dir, "prompt_%d.txt" % i), "w", encoding="utf-8", newline="\n") as fh:
                fh.write(p + " /no_think\n")          # 对话口径：带上 /no_think
        table = load_table(args.table)
        want = ROUND_1 if args.round == 1 else ROUND_2
        missing = [t for t in want if t not in table]
        if missing:
            raise Fail("位宽表 %s 里没有这些档：%s" % (args.table, "、".join(missing)))
        tiers = {t: table[t] for t in want}
        print("第 %d 轮：候选 %s；语料 %s（%d 块）；prompt %d 条；%d 线程" % (
            args.round, "、".join(want), os.path.relpath(args.corpus, repo).replace(os.sep, "/"), chunks, len(prompts), args.threads),
            flush=True)
        if args.make_tiers:
            if not os.path.isfile(os.path.join(args.bin, "llama-quantize" + EXE)):
                raise Fail("找不到 llama-quantize")
            for line in make_tiers(tiers, repo, args.tier_dir, os.path.join(args.bin, "llama-quantize" + EXE), args.threads,
                                   6 * args.timeout):
                print("  生成好了：%s" % line, flush=True)
        results, skips = [], []
        refs = {}
        for tid in want:
            tier = tiers[tid]
            if not tier.get("file") or not os.path.isfile(os.path.join(repo, tier["file"])):
                skips.append("%s：文件不存在（%s）" % (tid, tier.get("file") or "派生档还没生成，加 --make-tiers"))
                continue
            shape = tier["shape"]
            if shape not in refs:
                print("参照（%s）…" % shape, flush=True)
                refs[shape] = reference(shape, repo, args.bin, args.corpus, chunks, args.threads, prompts, args.run_dir,
                                        12 * args.timeout)[0]
            print("候选 %s：%s" % (tid, tier["label"]), flush=True)
            results.append(evaluate(tier, repo, args.bin, args.corpus, chunks, args.threads, prompts, args.run_dir,
                                    refs.get(shape), args.timeout))
        out = {"schema": "qwen3-8b-quality/v1", "round": args.round,
               "corpus": {"file": os.path.relpath(args.corpus, repo).replace(os.sep, "/"), "sha256": sha256(args.corpus), "chunks": chunks,
                          "full": chunks < 0},
               "prompts": {"file": os.path.relpath(args.prompts, repo).replace(os.sep, "/"), "sha256": sha256(args.prompts), "n": len(prompts),
                           "mode": "对话模板 + /no_think，贪心，-n 64，-c 1024，--no-repack"},
               "gates": {"QG1": "格式合法率 ≥ 80%%", "QG2": "困惑度相对 Q8_0 的增幅 ≤ 25%%", "QG4": "只记录"},
               "threads": args.threads, "tiers": results, "skipped": skips}
        print()
        print("%-3s %8s  %-7s %-16s  %-7s %-13s  %-7s %s" % ("档", "位/权重", "Q-G1", "格式率 对/错/开放", "Q-G2", "PPL 相对", "Q-G4",
                                                          "一致率 · 首次分叉"))
        n_fail = 0
        for r in results:
            q1, q2, q4 = r["qg1"], r["qg2"], r["qg4"]
            g1 = "%s" % q1["verdict"]
            g1d = "%.0f%% %d/%d/%d" % (100 * q1["formatRate"], q1["right"], q1["wrong"], q1["openEnded"])
            if q2["verdict"] == "SKIP":
                g2, g2d = "SKIP", q2["why"][:28]
            else:
                g2 = "%s%s" % (q2["verdict"], "" if q2["full"] else "(初筛)")
                g2d = "%.4f %+.1f%%" % (q2["ppl"], 100 * q2["relative"])
                if q2["verdict"] == "FAIL":
                    n_fail += 1
            if q1["verdict"] == "FAIL":
                n_fail += 1
            if q4["verdict"] == "SKIP":
                g4 = "SKIP"
            else:
                g4 = "%.0f%%（%d/%d 条全同）%s" % (100 * (q4["meanAgreement"] or 0), q4["identical"], q4["total"],
                                              "" if q4["firstDivergence"] is None else " · 第 %d 个 token 起分叉" % q4["firstDivergence"])
            print("%-3s %8.4f  %-7s %-16s  %-7s %-13s  %-7s %s" % (r["id"], r["linearBitsPerWeightX10000"] / 10000.0, g1, g1d, g2, g2d,
                                                              "记录", g4))
        for s in skips:
            print("SKIP %s" % s)
        for r in results:
            for p in r["qg1"]["prompts"]:
                if not p["formatOk"] or p["correct"] == "错":
                    print("  %s「%s」%s%s：%s" % (r["id"], p["prompt"], "" if p["formatOk"] else "格式：" + p["formatIssue"] + "；",
                                              ("判错（%s）" % p["basis"]) if p["correct"] == "错" else "", p["answer"][:120].replace("\n", " ")))
        if args.out:
            d = os.path.dirname(os.path.abspath(args.out))
            if d:
                os.makedirs(d, exist_ok=True)
            with open(args.out, "w", encoding="utf-8", newline="\n") as fh:
                json.dump(out, fh, ensure_ascii=False, indent=2)
                fh.write("\n")
            print("结果：%s" % os.path.relpath(args.out, repo).replace(os.sep, "/"))
        if skips:
            print("QWEN3_8B_QUALITY INCOMPLETE: 有候选没跑（%d 个），Q-G1/Q-G2 FAIL %d 项" % (len(skips), n_fail))
            return 1
        if n_fail:
            print("QWEN3_8B_QUALITY FAILED: Q-G1/Q-G2 有 %d 项不过" % n_fail)
            return 1
        print("QWEN3_8B_QUALITY PASSED: %d 个候选，Q-G1、Q-G2 没有不过的（SKIP 的项见上表）" % len(results))
        return 0
    except (Fail, OSError, ValueError, KeyError) as exc:
        print("FAIL: %s" % exc)
        return 1


if __name__ == "__main__":
    sys.exit(main())
