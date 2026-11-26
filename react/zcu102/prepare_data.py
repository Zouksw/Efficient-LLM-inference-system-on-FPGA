#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Host-side data preparation for the ReAct-on-ZCU102 reproduction.

Official protocol facts (verified 2026-10-24 against the official notebooks,
fetched from api.github.com ysymyth/ReAct master):

  hotpotqa.ipynb (final cell, verbatim):
      idxs = list(range(7405))
      random.Random(233).shuffle(idxs)
      for i in idxs[:500]: webthink(i, ...)
  FEVER.ipynb (final cell, verbatim):  identical -- `list(range(7405))`,
  even though react_paper_dev.jsonl has 9,999 lines.  We reproduce the
  notebook verbatim (indices only cover 0..7404 of the 9,999-line file);
  this quirk is recorded in react/data/MANIFEST.md and must be surfaced to
  the integration stage (docs/archive/react-zcu102-reproduction-plan-2026.md
  appendix A row 1 claims "FEVER 9,999", which does NOT match the notebook).

  The notebook itself contains no download URL; it loads
  `data/hotpot_dev_v1_simplified.json` from the repository layout, i.e. the
  file ysymyth/ReAct hosts at data/hotpot_dev_v1_simplified.json
  (7,405 entries, schema {answer, question, type}; wrappers.py only uses
  d['question'] and d['answer']).  That GitHub file is our primary source;
  the canonical HotpotQA server (curtis.ml.cmu.edu) and other mirrors are
  fallbacks.

CLI (shared spec contract):
  python prepare_data.py --task hotpotqa|fever [--sample 500]
                         [--download-dir react/data] [--proxy URL]
                         [--smoke-only]

Outputs (under --download-dir, default <repo>/react/data):
  downloads/hotpot_dev_v1_simplified.json   raw dev cache (hotpotqa)
  hotpotqa_dev_500.json                     sampled N entries, official run order
  fever_dev_500.jsonl                       sampled N raw jsonl lines, run order
  fixtures/hotpot_smoke.json                first 3 of the sample (3 official-schema entries)
  fixtures/fever_smoke.json                 first 3 of the sample (3 official jsonl lines)
  MANIFEST.md                               provenance + checksums (three-color tags)

Exit codes: 0 ok; 2 = hotpotqa full run could not obtain the dev set
(only smoke fixtures + TODO written).  --smoke-only exits 0 whenever the
task's fixture exists.

Python 3.9+; standard library only.  Binary I/O / newline='\n' everywhere so
outputs are byte-identical on Windows and Linux.
"""

import argparse
import hashlib
import json
import random
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

# --------------------------------------------------------------------------
# Official protocol constants (sources: official notebooks + ysymyth/ReAct repo)
# --------------------------------------------------------------------------

SEED = 233                      # official notebooks: random.Random(233)
OFFICIAL_POOL = 7405            # BOTH notebooks: idxs = list(range(7405))
DEFAULT_SAMPLE = 500            # official: idxs[:500]

HOTPOT_DEV_FILENAME = "hotpot_dev_v1_simplified.json"
EXPECTED_HOTPOT_ENTRIES = 7405  # ysymyth/ReAct data/ file, counted 2026-10-24
EXPECTED_FEVER_LINES = 9999     # react/data/official-repo/react_paper_dev.jsonl

# Checksums recorded 2026-10-24 (实测).
SHA256_YSYMOTH_HOTPOT_DEV = (
    "05001dcdeb2b2b2243a88f23daaf8de9237494cd387e13bc25854d3e031101d3")
SHA256_FEVER_PAPER_DEV = (
    "41158707810008747946bf23471e82df53e77a513524b9e3ec1c2e674ef5ef8c")
# git blob sha of data/hotpot_dev_v1_simplified.json in ysymyth/ReAct master,
# used to pin the git-blobs fallback download.
GIT_BLOB_YSYMOTH_HOTPOT_DEV = "91c0a8bd7ac80a479d5d6dee6f24f40ab010adfe"

UA = "react-zcu102-prepare-data/1.0 (+local research reproduction)"

# Download ladder for the HotpotQA dev set.  "direct" bypasses env proxies;
# "proxy" uses --proxy (or env HTTPS_PROXY/HTTP_PROXY) explicitly.
HOTPOT_URL_SOURCES = [
    ("github-api-direct",          # official notebook's own data file
     "https://api.github.com/repos/ysymyth/ReAct/contents/data/"
     + HOTPOT_DEV_FILENAME + "?ref=master",
     False, {"Accept": "application/vnd.github.raw"}, 60),
    ("github-blob-direct",         # pinned blob of the same file
     "https://api.github.com/repos/ysymyth/ReAct/git/blobs/"
     + GIT_BLOB_YSYMOTH_HOTPOT_DEV,
     False, {"Accept": "application/vnd.github.raw"}, 60),
    ("github-raw-via-proxy",
     "https://raw.githubusercontent.com/ysymyth/ReAct/master/data/"
     + HOTPOT_DEV_FILENAME,
     True, {}, 120),
    ("cmu-official-direct",        # canonical HotpotQA server (full schema)
     "http://curtis.ml.cmu.edu/datasets/hotpot/" + HOTPOT_DEV_FILENAME,
     False, {}, 30),
    ("cmu-official-via-proxy",
     "http://curtis.ml.cmu.edu/datasets/hotpot/" + HOTPOT_DEV_FILENAME,
     True, {}, 60),
]
# hf-mirror.com hosts hotpotqa/hotpot_qa only as parquet
# (distractor/validation-00000-of-00001.parquet, 27 MB, verified 2026-10-24
# via https://hf-mirror.com/api/datasets/hotpotqa/hotpot_qa/tree/main) --
# conversion needs pyarrow, which is not standard library.  TODO rung,
# documented in MANIFEST.md when the ladder above is exhausted.
HF_MIRROR_TODO_NOTE = (
    "TODO: hf-mirror.com parquet fallback not implemented (needs pyarrow; "
    "hf-mirror hosts hotpotqa/hotpot_qa as parquet only, no raw simplified "
    "json). Ladder exhausted.")

MAX_DOWNLOAD_BYTES = 100 * 1024 * 1024  # hard cap; full CMU file is ~46 MB

# Hand-written fallback smoke entries, official ysymyth schema
# {answer, question, type}.  Used ONLY when the dev set cannot be fetched at
# all; always flagged as hand-written in MANIFEST.md -- never presented as
# sampled official items.
FALLBACK_HOTPOT_SMOKE = [
    {"question": "What is the capital city of the country where the Eiffel "
                 "Tower is located?",
     "answer": "Paris", "type": "bridge"},
    {"question": "Which planet in the Solar System is known as the Red Planet?",
     "answer": "Mars", "type": "bridge"},
    {"question": "Were Scott Derrickson and Ed Wood of the same nationality?",
     "answer": "yes", "type": "comparison"},
]


class DataError(Exception):
    """Raised when data does not match the official schema/protocol."""


# --------------------------------------------------------------------------
# Helpers
# --------------------------------------------------------------------------

def repo_root():
    """F:/FPGA (this file lives at <root>/react/zcu102/prepare_data.py)."""
    return Path(__file__).resolve().parent.parent.parent


def default_download_dir():
    return repo_root() / "react" / "data"


def sha256_bytes(data):
    return hashlib.sha256(data).hexdigest()


def official_sample(pool_size, n, seed=SEED):
    """Notebook-verbatim sampling of run indices.

    hotpotqa.ipynb / FEVER.ipynb (identical final cells):
        idxs = list(range(7405))
        random.Random(233).shuffle(idxs)
        ... idxs[:500]
    Returns the first n shuffled indices (the official *run order*).
    """
    idxs = list(range(pool_size))
    random.Random(seed).shuffle(idxs)
    return idxs[:n]


def _opener(proxy):
    """direct -> bypass env proxies; proxy -> explicit proxy if available."""
    if proxy:
        handlers = [urllib.request.ProxyHandler({
            "http": proxy, "https": proxy})]
    else:
        handlers = [urllib.request.ProxyHandler({})]  # bypass env proxy
    return urllib.request.build_opener(*handlers)


def fetch_url(name, url, use_proxy, headers, timeout, proxy_url):
    """Fetch `url` as bytes. Returns (bytes, description) or raises."""
    if use_proxy and not proxy_url:
        raise DataError("source %s wants a proxy but none configured "
                        "(--proxy / HTTPS_PROXY)" % name)
    req = urllib.request.Request(url, headers={"User-Agent": UA, **headers})
    with _opener(proxy_url if use_proxy else None).open(req, timeout=timeout) \
            as resp:
        data = resp.read(MAX_DOWNLOAD_BYTES + 1)
    if len(data) > MAX_DOWNLOAD_BYTES:
        raise DataError("source %s exceeded size cap" % name)
    return data, url


def load_hotpot_dev(download_dir, proxy_url, log=print):
    """Obtain the official dev set. Cache first, then the URL ladder.

    Returns (entries, source_name, sha256hex) or raises DataError after the
    whole ladder fails.
    """
    cache = download_dir / "downloads" / HOTPOT_DEV_FILENAME
    if cache.is_file():
        data = cache.read_bytes()
        log("[cache] using %s (%d bytes)" % (cache, len(data)))
        entries = json.loads(data.decode("utf-8"))
        return entries, "cache:" + str(cache), sha256_bytes(data)

    errors = []
    for name, url, use_proxy, headers, timeout in HOTPOT_URL_SOURCES:
        try:
            log("[fetch] trying %s ..." % name)
            data, _ = fetch_url(name, url, use_proxy, headers, timeout,
                                proxy_url)
            entries = json.loads(data.decode("utf-8"))
            cache.parent.mkdir(parents=True, exist_ok=True)
            cache.write_bytes(data)
            log("[fetch] OK via %s (%d bytes) -> cached to %s"
                % (name, len(data), cache))
            return entries, name, sha256_bytes(data)
        except Exception as exc:  # noqa: BLE001 - ladder must try every rung
            errors.append("%s: %s" % (name, exc))
            log("[fetch] %s failed: %s" % (name, exc))
    raise DataError("HotpotQA dev download failed on all sources:\n  "
                    + "\n  ".join(errors) + "\n" + HF_MIRROR_TODO_NOTE)


def find_fever_jsonl(download_dir):
    for cand in (download_dir / "official-repo" / "react_paper_dev.jsonl",
                 repo_root() / "react" / "data" / "official-repo"
                 / "react_paper_dev.jsonl"):
        if cand.is_file():
            return cand
    raise DataError(
        "react_paper_dev.jsonl not found (expected at "
        "react/data/official-repo/react_paper_dev.jsonl; the official-repo "
        "archive is a read-only input shipped with this repository)")


def validate_hotpot(entries, expected=EXPECTED_HOTPOT_ENTRIES):
    """Official schema check: list of dicts each with question+answer.

    The ysymyth/ReAct file carries {answer, question, type}; the canonical
    curtis.ml.cmu.edu file additionally carries id/context/supporting_facts/
    level.  wrappers.py only reads d['question'] and d['answer'], so both
    variants are accepted.
    """
    if not isinstance(entries, list):
        raise DataError("hotpot dev: top level is not a list")
    if len(entries) != expected:
        raise DataError("hotpot dev: expected %d entries, got %d "
                        "(official notebook shuffles range(7405))"
                        % (expected, len(entries)))
    for i, d in enumerate(entries):
        if not isinstance(d, dict) or "question" not in d or "answer" not in d:
            raise DataError("hotpot dev entry #%d lacks question/answer" % i)
    keys = sorted(entries[0].keys())
    variant = ("ysymyth-trimmed" if keys == ["answer", "question", "type"]
               else "full-schema")
    return variant


def load_fever_lines(path, expected=EXPECTED_FEVER_LINES):
    """Parse official FEVER jsonl. Returns (raw_lines, parsed_first_line)."""
    raw = path.read_bytes()
    lines = [ln for ln in raw.split(b"\n") if ln.strip()]
    if len(lines) != expected:
        raise DataError("fever dev: expected %d lines, got %d"
                        % (expected, len(lines)))
    parsed = []
    for i, ln in enumerate(lines):
        obj = json.loads(ln.decode("utf-8"))
        if "label" not in obj or "claim" not in obj:
            raise DataError("fever dev line #%d lacks label/claim" % i)
        parsed.append(obj)
    return lines, parsed


def write_bytes(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)


def write_json_lines(path, lines):
    """Write raw jsonl lines byte-verbatim (no newline translation)."""
    write_bytes(path, b"\n".join(lines) + b"\n")


def manifest_row(tag, text):
    return "| %s | %s |" % (tag, text)


# --------------------------------------------------------------------------
# Task runners
# --------------------------------------------------------------------------

def prepare_hotpot(args, download_dir):
    manifest = ["# react/data 数据清单（prepare_data.py 生成）", "",
                "标注：🟢实测（本机核验）｜📖官方（上游文档/notebook 原文）｜🟡估算",
                ""]
    idxs_full = official_sample(OFFICIAL_POOL, max(args.sample, 3))
    smoke_idxs = idxs_full[:3]

    ok = True
    entries = None
    source = None
    sha = None
    try:
        entries, source, sha = load_hotpot_dev(download_dir, args.proxy)
    except DataError as exc:
        ok = False
        print("[TODO] %s" % exc)

    sampled = None
    if entries is not None:
        try:
            variant = validate_hotpot(entries)
        except DataError as exc:
            ok = False
            print("[TODO] dev set failed validation: %s" % exc)
            entries = None
        else:
            if sha == SHA256_YSYMOTH_HOTPOT_DEV:
                manifest.append(manifest_row(
                    "🟢实测",
                    "hotpot dev sha256 与 2026-10-24 首次下载一致（%s）" % sha))
            else:
                manifest.append(manifest_row(
                    "🟡估算",
                    "hotpot dev sha256=%s 与已知 ysymyth 版本不同（可能为 "
                    "CMU 全量 schema 变体，已通过 schema 校验）" % sha))
            manifest.append(manifest_row(
                "📖官方", "采样：hotpotqa.ipynb 原文 `idxs = list(range(7405)); "
                "random.Random(233).shuffle(idxs)` 取前 %d（变体=%s，源=%s）"
                % (args.sample, variant, source)))
            sampled = [entries[i] for i in idxs_full[:args.sample]]
            if not args.smoke_only:
                out = download_dir / ("hotpotqa_dev_%d.json" % args.sample)
                write_bytes(out, json.dumps(
                    sampled, ensure_ascii=False, separators=(",", ": "))
                    .encode("utf-8"))
                print("[ok] wrote %s (%d entries, official run order)" %
                      (out, len(sampled)))
                manifest.append(manifest_row(
                    "🟢实测", "%s：%d 条（sha256 见上），文件顺序＝官方洗牌运行序"
                    % (out.name, len(sampled))))

    # smoke fixture: prefer first 3 of the official sample (always 3 items)
    fixture_path = download_dir / "fixtures" / "hotpot_smoke.json"
    if entries is not None:
        smoke = [entries[i] for i in smoke_idxs]
        note = "official dev sample[:3] (idx %s)" % smoke_idxs
    else:
        smoke = FALLBACK_HOTPOT_SMOKE
        note = ("HAND-WRITTEN fallback (dev set unavailable) -- NOT sampled "
                "official items; official schema {answer, question, type}")
    write_bytes(fixture_path, json.dumps(
        smoke, ensure_ascii=False, indent=1).encode("utf-8"))
    print("[ok] wrote %s (%d entries; %s)" % (fixture_path, len(smoke), note))
    manifest.append(manifest_row(
        "🟢实测" if sampled is not None else "🟡估算",
        "fixtures/hotpot_smoke.json：%s" % note))
    return manifest, ok


def prepare_fever(args, download_dir):
    manifest = ["# react/data 数据清单（prepare_data.py 生成）", "",
                "标注：🟢实测（本机核验）｜📖官方（上游文档/notebook 原文）｜🟡估算",
                ""]
    jsonl = find_fever_jsonl(download_dir)
    raw = jsonl.read_bytes()
    sha = sha256_bytes(raw)
    lines, _parsed = load_fever_lines(jsonl)
    if sha != SHA256_FEVER_PAPER_DEV:
        print("[warn] react_paper_dev.jsonl sha256=%s differs from recorded "
              "%s (archive may have been replaced)" % (sha,
                                                       SHA256_FEVER_PAPER_DEV))
    manifest.append(manifest_row(
        "🟢实测", "FEVER 源=%s（%d 行，sha256=%s）" % (jsonl, len(lines), sha)))

    idxs_full = official_sample(OFFICIAL_POOL, max(args.sample, 3))
    # NOTE (must reach the integration stage): FEVER.ipynb's final cell is
    # verbatim `idxs = list(range(7405))` even though the data file has 9,999
    # lines; we reproduce the notebook verbatim.  A range(9999) sample would
    # select a DIFFERENT 500.
    print("[note] official FEVER.ipynb shuffles range(%d), not range(%d) "
          "(data has %d lines) -- notebook-verbatim" %
          (OFFICIAL_POOL, EXPECTED_FEVER_LINES, len(lines)))
    manifest.append(manifest_row(
        "📖官方", "采样：FEVER.ipynb 原文 `list(range(%d))` + Random(%d).shuffle"
        " 取前 %d（数据 %d 行；notebook 原文即 7405，与计划附录A『FEVER 9,999』"
        "表述不一致，以 notebook 为准）"
        % (OFFICIAL_POOL, SEED, args.sample, len(lines))))

    chosen = idxs_full[:args.sample]
    sampled_lines = [lines[i] for i in chosen]
    if not args.smoke_only:
        out = download_dir / ("fever_dev_%d.jsonl" % args.sample)
        write_json_lines(out, sampled_lines)
        print("[ok] wrote %s (%d raw lines, official run order)" %
              (out, len(sampled_lines)))
        manifest.append(manifest_row(
            "🟢实测", "%s：%d 行原样复制（字节不变），顺序＝官方洗牌运行序"
            % (out.name, len(sampled_lines))))

    smoke = [lines[i] for i in idxs_full[:3]]  # fixture is always 3 lines
    fixture_path = download_dir / "fixtures" / "fever_smoke.json"
    write_json_lines(fixture_path, smoke)
    print("[ok] wrote %s (%d raw jsonl lines; official sample[:3], idx %s)" %
          (fixture_path, len(smoke), idxs_full[:3]))
    manifest.append(manifest_row(
        "🟢实测", "fixtures/fever_smoke.json：官方采样前 3 行（idx %s）原样复制"
        % idxs_full[:3]))
    return manifest, True


# --------------------------------------------------------------------------
# CLI
# --------------------------------------------------------------------------

def env_proxy():
    import os
    return os.environ.get("HTTPS_PROXY") or os.environ.get("HTTP_PROXY") \
        or os.environ.get("https_proxy") or os.environ.get("http_proxy")


def main(argv=None):
    ap = argparse.ArgumentParser(
        description="ReAct-on-ZCU102 data preparation (official sampling "
                    "protocol; see module docstring for provenance)")
    ap.add_argument("--task", required=True, choices=["hotpotqa", "fever"])
    ap.add_argument("--sample", type=int, default=DEFAULT_SAMPLE,
                    help="sample size (official notebooks use 500; the "
                         "shuffle pool stays range(7405) regardless)")
    ap.add_argument("--download-dir", default=None,
                    help="data dir (default: <repo>/react/data)")
    ap.add_argument("--proxy", default=None,
                    help="explicit proxy for proxied fallbacks, e.g. "
                         "http://127.0.0.1:7897 (falls back to env)")
    ap.add_argument("--smoke-only", action="store_true",
                    help="only (re)write the task's smoke fixture")
    args = ap.parse_args(argv)

    if args.sample < 1:
        ap.error("--sample must be >= 1")
    if args.sample > OFFICIAL_POOL:
        ap.error("--sample must be <= %d (official pool)" % OFFICIAL_POOL)

    download_dir = Path(args.download_dir) if args.download_dir \
        else default_download_dir()
    proxy_url = args.proxy or env_proxy()
    print("[cfg] task=%s sample=%d dir=%s proxy=%s smoke_only=%s" %
          (args.task, args.sample, download_dir,
           proxy_url if proxy_url else "<none>", args.smoke_only))

    t0 = time.time()
    if args.task == "hotpotqa":
        manifest, ok = prepare_hotpot(args, download_dir)
    else:
        manifest, ok = prepare_fever(args, download_dir)

    manifest.append(manifest_row(
        "🟢实测", "生成时间 %s（耗时 %.1fs，prepare_data.py）"
        % (time.strftime("%Y-%m-%d %H:%M:%S"), time.time() - t0)))
    # Rewrite this task's section; keep the other task's most recent
    # section (bounded by the next "## " header) when the manifest exists.
    mpath = download_dir / "MANIFEST.md"
    mpath.parent.mkdir(parents=True, exist_ok=True)
    hdr = "## %s" % args.task
    merged = manifest[:3] + [hdr] + manifest[3:]
    if mpath.is_file():
        old = mpath.read_text(encoding="utf-8").splitlines()
        other_key = "## fever" if args.task == "hotpotqa" else "## hotpotqa"
        section, inside = [], False
        for line in old:
            if line == other_key:
                inside = True
                continue
            if inside and line.startswith("## "):
                break
            if inside and line.strip():
                section.append(line)
        if section:
            merged += ["", other_key] + section
    mpath.write_text("\n".join(merged) + "\n", encoding="utf-8",
                     newline="\n")
    print("[ok] manifest -> %s" % mpath)

    if not ok and not args.smoke_only:
        print("[exit 2] task incomplete (see TODO above); smoke fixture "
              "was still written")
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
