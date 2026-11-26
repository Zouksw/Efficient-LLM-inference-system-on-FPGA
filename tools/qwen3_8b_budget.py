#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""tools/qwen3_8b_budget.py —— 「Qwen3-8B 在 ZCU102 上放不放得下」内存账计算器（只用 Python 标准库）。

用法（仓库根目录 F:/FPGA）：

    C:/Users/86187/.local/bin/uv.exe run --project hls4ml python tools/qwen3_8b_budget.py --facts tools/qwen3_8b_facts.json --memtotal-mb 3900 --pl-ddr-mb 512 --out build/qwen3-8b/budget.json
    可选（均有默认值）：--os-reserve-mb 350  --runtime-overhead-mb 300  --ctx 1024  --kv q8_0

数据与公式分离
    * 经验数字（config.json、GGUF 文件字节数、张量清单、块大小、板子口径）只来自 --facts 指向的文件；
    * 本文件只放公式与判据；
    * 同一份 facts + 同一组参数 => 逐字节相同的输出（无时间戳、无随机、无迭代序依赖）。

单位约定
    * 所有 *-mb 参数：1 MB = 1 MiB = 1,048,576 B（与 Linux MemTotal 的 KiB 口径一致）；
    * 带宽：GB/s 按十进制 1e9 B/s；
    * 字节数一律整数。

标记
    * 🟡 = 估算项（--os-reserve-mb / --runtime-overhead-mb / --ctx / --kv 四个参数及其派生量）。

退出码
    0 成功；2 命令行参数错误；3 facts 读不了或缺字段；4 facts 自相矛盾（交叉核对失败）；5 输出文件写不了。
"""

import argparse
import hashlib
import json
import os
import re
import sys

MB = 1024 * 1024              # 1 "MB"（命令行 *-mb 参数）= 1 MiB
EST = "🟡"                     # 估算标记
KV_CTX_TABLE = (512, 1024, 2048, 4096)   # (b) 要求的 ctx 扫描点
SCAN_HALF_BPW = (4, 5, 6, 7, 8, 9)       # (d) 2.0…4.5 bit，按 0.5 bit 计数
NORM_BYTES_PER_PARAM = 4                # 自定义格式里 norm 权重按 F32 保留（GGUF 中 norm 即 F32）

EXIT_OK, EXIT_ARGS, EXIT_FACTS, EXIT_INCONSISTENT, EXIT_WRITE = 0, 2, 3, 4, 5

# GGUF 张量名 -> Qwen3 dense 模板。证据：32 个 Qwen3-8B GGUF 的张量清单、safetensors index（均见 facts）
GGUF_MATRIX = {
    "blk.%d.attn_q.weight": "attn_q",
    "blk.%d.attn_k.weight": "attn_k",
    "blk.%d.attn_v.weight": "attn_v",
    "blk.%d.attn_output.weight": "attn_o",
    "blk.%d.ffn_gate.weight": "ffn_gate",
    "blk.%d.ffn_up.weight": "ffn_up",
    "blk.%d.ffn_down.weight": "ffn_down",
}
GGUF_NORM = {
    "blk.%d.attn_norm.weight": "attn_norm",
    "blk.%d.attn_q_norm.weight": "attn_q_norm",
    "blk.%d.attn_k_norm.weight": "attn_k_norm",
    "blk.%d.ffn_norm.weight": "ffn_norm",
}


class BudgetError(Exception):
    """带退出码的错误。"""

    def __init__(self, code, message):
        super().__init__(message)
        self.code = code


def fail(code, message):
    raise BudgetError(code, message)


def need(container, key, where):
    if not isinstance(container, dict) or key not in container:
        fail(EXIT_FACTS, "facts 缺字段：%s.%s" % (where, key))
    return container[key]


def pos_int(value, where):
    if isinstance(value, bool) or not isinstance(value, int) or value <= 0:
        fail(EXIT_FACTS, "facts 字段 %s 应为正整数，实际为 %r" % (where, value))
    return value


def load_facts(path):
    try:
        with open(path, "rb") as f:
            raw = f.read()
    except OSError as exc:
        fail(EXIT_FACTS, "读不了 facts 文件 %s：%s" % (path, exc))
    try:
        facts = json.loads(raw.decode("utf-8"))
    except (UnicodeDecodeError, ValueError) as exc:
        fail(EXIT_FACTS, "facts 文件 %s 不是合法的 UTF-8 JSON：%s" % (path, exc))
    if not isinstance(facts, dict):
        fail(EXIT_FACTS, "facts 文件 %s 顶层不是对象" % path)
    return facts, hashlib.sha256(raw).hexdigest()


def mb_to_bytes(mb):
    return int(round(mb * MB))


# --------------------------------------------------------------------------- (a) 参数量
def derive_params(config):
    """由 config.json 推导 Qwen3 dense 的参数量。

    每层 11 个张量 + 全局 3 个 = 399 个：
        attn_q [nH*hd, H]   attn_k [nKV*hd, H]   attn_v [nKV*hd, H]   attn_o [H, nH*hd]
        ffn_gate [I, H]     ffn_up [I, H]        ffn_down [H, I]
        attn_norm [H]       attn_q_norm [hd]     attn_k_norm [hd]     ffn_norm [H]
        token_embd [V, H]   output_norm [H]      output（lm_head）[V, H]（tie_word_embeddings=true 时不另存）
    """
    c = config
    if not isinstance(c, dict):
        fail(EXIT_FACTS, "facts.config 不是对象")
    L = pos_int(need(c, "num_hidden_layers", "config"), "config.num_hidden_layers")
    H = pos_int(need(c, "hidden_size", "config"), "config.hidden_size")
    nH = pos_int(need(c, "num_attention_heads", "config"), "config.num_attention_heads")
    nKV = pos_int(need(c, "num_key_value_heads", "config"), "config.num_key_value_heads")
    I = pos_int(need(c, "intermediate_size", "config"), "config.intermediate_size")
    V = pos_int(need(c, "vocab_size", "config"), "config.vocab_size")
    tied = need(c, "tie_word_embeddings", "config")
    if not isinstance(tied, bool):
        fail(EXIT_FACTS, "config.tie_word_embeddings 应为布尔值")
    head_dim_explicit = "head_dim" in c
    hd = pos_int(c["head_dim"], "config.head_dim") if head_dim_explicit else H // nH

    q_dim, kv_dim = nH * hd, nKV * hd
    # 模板名 -> (输出通道数 rows, 输入维 cols, 分组)
    matrix = {
        "attn_q": (q_dim, H, "attention"),
        "attn_k": (kv_dim, H, "attention"),
        "attn_v": (kv_dim, H, "attention"),
        "attn_o": (H, q_dim, "attention"),
        "ffn_gate": (I, H, "ffn"),
        "ffn_up": (I, H, "ffn"),
        "ffn_down": (H, I, "ffn"),
    }
    norm = {"attn_norm": H, "attn_q_norm": hd, "attn_k_norm": hd, "ffn_norm": H, "output_norm": H}
    norm_layer = sum(n for k, n in norm.items() if k != "output_norm")     # 每层 4 个 norm：H + hd + hd + H
    norms = L * norm_layer + norm["output_norm"]
    embedding = V * H
    lm_head = 0 if tied else V * H
    per_layer_matrix = {k: rows * cols for k, (rows, cols, _) in matrix.items()}
    attention = L * sum(per_layer_matrix[k] for k in matrix if matrix[k][2] == "attention")
    ffn = L * sum(per_layer_matrix[k] for k in matrix if matrix[k][2] == "ffn")
    return {
        "L": L, "H": H, "nH": nH, "nKV": nKV, "hd": hd, "I": I, "V": V, "tied": tied,
        "headDimExplicit": head_dim_explicit, "qDim": q_dim, "kvDim": kv_dim,
        "matrix": matrix, "norm": norm, "perLayerMatrixParams": per_layer_matrix,
        "attention": attention, "ffn": ffn, "norms": norms, "perLayerNorms": norm_layer,
        "perLayer": (attention + ffn) // L + norm_layer,
        "embedding": embedding, "lmHead": lm_head, "nonEmbedding": attention + ffn + norms,
        "total": attention + ffn + norms + embedding + lm_head,
    }


def decimals_of(x):
    """官方标称数给了几位小数（8.2 -> 1，6.95 -> 2）。"""
    s = repr(float(x))
    if "e" in s or "E" in s:
        return None
    return len(s.split(".")[1].rstrip("0")) if "." in s else 0


def check_official(P, official):
    """(a) 与官方标称对一下。对不上不报错，写进 notes。官方 Non-Embedding 按「总参数 − 嵌入表 − lm_head」理解。"""
    out = {"derivedTotalB": round(P["total"] / 1e9, 6), "derivedNonEmbeddingB": round(P["nonEmbedding"] / 1e9, 6),
           "derivedNonEmbeddingDefinition": "attention + ffn + norms（= 总参数 − 嵌入表 − lm_head）",
           "items": [], "consistent": None, "notes": []}
    if not isinstance(official, dict) or "totalParamsB" not in official:
        out["notes"].append("facts 里没有官方标称参数量（official.totalParamsB），未做对照")
        return out
    results = []
    for label, derived, key in (("总参数", P["total"], "totalParamsB"),
                                ("非嵌入参数", P["nonEmbedding"], "nonEmbeddingParamsB")):
        if key not in official:
            continue
        off = float(official[key])
        dec = decimals_of(official[key])
        rounded = round(derived / 1e9, dec) if dec is not None else None
        ok = rounded is not None and abs(rounded - off) < 1e-9
        results.append(ok)
        src = official.get("source") or {}
        line = src.get("totalParamsLine") if key == "totalParamsB" else src.get("nonEmbeddingParamsLine")
        item = {"label": label, "derivedParams": derived, "derivedB": round(derived / 1e9, 6), "officialB": off,
                "officialDecimals": dec, "derivedRoundedToOfficialDecimals": rounded, "consistent": ok,
                "officialSource": line}
        out["items"].append(item)
        tail = "（出处：%s）" % line if line else ""
        if ok:
            out["notes"].append("官方标称%s %.12gB%s；config 推导 %s 个参数（%.6fB），按官方的 %d 位小数四舍五入得 %.12gB —— 一致"
                                % (label, off, tail, "{:,}".format(derived), derived / 1e9, dec, rounded))
        else:
            out["notes"].append("官方标称%s %.12gB%s 与 config 推导值 %s 个参数（%.6fB，按官方小数位取 %s）对不上——需查原因"
                                % (label, off, tail, "{:,}".format(derived), derived / 1e9, rounded))
    if results:
        out["consistent"] = all(results)
    return out

# --------------------------------------------------------------------------- GGUF 头部（张量清单）
def parse_layer_ranges(text):
    """'0-3,6,9' -> [0, 1, 2, 3, 6, 9]"""
    out = []
    for part in text.split(","):
        if "-" in part:
            lo, hi = part.split("-")
            out.extend(range(int(lo), int(hi) + 1))
        else:
            out.append(int(part))
    return out


def expand_gguf_groups(groups, ggml_types, where):
    """tensorGroups 每行 [pattern, type, "ne0xne1", layers] -> [(name, ne, elements, bytes, type)]。

    bytes = (ne0 / blockElements) × bytesPerBlock × ne1，块大小查 facts.ggmlTypes。
    """
    out = []
    for row in groups:
        if not isinstance(row, list) or len(row) != 4:
            fail(EXIT_FACTS, "%s：tensorGroups 行格式不对：%r" % (where, row))
        pattern, tname, ne_text, layers = row
        t = ggml_types.get(tname) if isinstance(ggml_types, dict) else None
        if not isinstance(t, dict):
            fail(EXIT_FACTS, "%s：ggmlTypes 里没有类型 %r" % (where, tname))
        ne = [int(x) for x in str(ne_text).split("x")]
        blck, per_block = t["blockElements"], t["bytesPerBlock"]
        if ne[0] % blck:
            fail(EXIT_INCONSISTENT, "%s：%s 的 ne0=%d 不是块长 %d 的整数倍" % (where, pattern, ne[0], blck))
        elements = 1
        for d in ne:
            elements *= d
        nbytes = (ne[0] // blck) * per_block
        for d in ne[1:]:
            nbytes *= d
        if layers is None:
            out.append((pattern, ne, elements, nbytes, tname))
        else:
            for i in parse_layer_ranges(layers):
                out.append((pattern.replace("%d", str(i)), ne, elements, nbytes, tname))
    return out


def gguf_block_of(name):
    if name == "token_embd.weight":
        return "embedding"
    if name == "output.weight":
        return "lmHead"
    return "nonEmbedding"


def check_gguf_header(header, P, ggml_types):
    """用一个已解析的 GGUF 头部做三件事：复核 facts 内部的字节账、与 config 模板逐张量对照、取出三块字节数。"""
    url = header.get("url")
    where = "ggufHeaders[%s]" % url
    checks = need(header, "checks", where)
    if not isinstance(checks, dict) or not checks or not all(checks.values()):
        fail(EXIT_INCONSISTENT, "%s：头部解析自检未全部通过：%r" % (url, checks))
    tensors = expand_gguf_groups(need(header, "tensorGroups", where), ggml_types, where)
    totals = need(header, "totals", where)
    elements = sum(t[2] for t in tensors)
    nbytes = sum(t[3] for t in tensors)
    if (len(tensors) != totals.get("tensorCount") or elements != totals.get("elements")
            or nbytes != totals.get("tensorBytes")):
        fail(EXIT_INCONSISTENT, "%s：tensorGroups 展开结果（%d 个 / %d 元素 / %d B）与 totals 不符"
             % (url, len(tensors), elements, nbytes))
    file_size = need(header, "fileSizeBytes", where)
    if (file_size != totals.get("fileSizeBytes")
            or totals.get("nonTensorBytes", -1) + totals.get("paddedTensorBytes", -1) != file_size):
        fail(EXIT_INCONSISTENT, "%s：fileSizeBytes 不等于 nonTensorBytes + paddedTensorBytes" % url)

    blocks = {"nonEmbedding": 0, "embedding": 0, "lmHead": 0}
    actual = {}
    emb_row = None
    has_output = False
    norm_types = set()
    for name, ne, _, b, tname in tensors:
        key = (re.sub(r"^blk\.\d+\.", "blk.%d.", name), tuple(ne))
        actual[key] = actual.get(key, 0) + 1
        blocks[gguf_block_of(name)] += b
        if name == "token_embd.weight":
            emb_row = b // ne[1]
        if name == "output.weight":
            has_output = True
        if name.endswith("_norm.weight"):
            norm_types.add(tname)
    expected = {}
    for pattern, key in GGUF_MATRIX.items():
        rows, cols, _ = P["matrix"][key]
        expected[(pattern, (cols, rows))] = P["L"]
    for pattern, key in GGUF_NORM.items():
        expected[(pattern, (P["norm"][key],))] = P["L"]
    expected[("token_embd.weight", (P["H"], P["V"]))] = 1
    expected[("output_norm.weight", (P["H"],))] = 1
    if not P["tied"]:
        expected[("output.weight", (P["H"], P["V"]))] = 1
    if actual != expected:
        diff = sorted(k for k in set(actual) | set(expected) if actual.get(k) != expected.get(k))
        fail(EXIT_INCONSISTENT, "%s：张量清单与 config 推导的模板不一致，差异：%s" % (url, diff[:4]))
    meta = header.get("metadata") or {}
    for key, value in (("qwen3.block_count", P["L"]), ("qwen3.embedding_length", P["H"]),
                       ("qwen3.feed_forward_length", P["I"]), ("qwen3.attention.head_count", P["nH"]),
                       ("qwen3.attention.head_count_kv", P["nKV"]), ("qwen3.attention.key_length", P["hd"]),
                       ("qwen3.attention.value_length", P["hd"])):
        if key in meta and meta[key] != value:
            fail(EXIT_INCONSISTENT, "%s：元数据 %s=%r 与 config 推导值 %r 不符" % (url, key, meta[key], value))
    fact_blocks = need(header, "blocks", where)
    for key in blocks:
        if blocks[key] != fact_blocks[key]["bytes"]:
            fail(EXIT_INCONSISTENT, "%s：复算的 %s 字节数 %d 与 facts 记载的 %d 不符"
                 % (url, key, blocks[key], fact_blocks[key]["bytes"]))
    return {"blocks": blocks, "embRow": emb_row, "tensorBytes": nbytes, "elements": elements,
            "nonTensorBytes": totals["nonTensorBytes"],
            "lmHeadType": fact_blocks["lmHead"].get("type"), "embeddingType": fact_blocks["embedding"].get("type"),
            "normTypes": sorted(norm_types),
            "hasOutputWeight": has_output, "tensorCount": len(tensors)}


# --------------------------------------------------------------------------- (b) KV cache
def kv_per_token_bytes(P, ktype):
    """每 token 的 KV 字节数 = 层数 × 2(K, V) × 每层每 token 一行（nKV×hd 个元素，按块量化）。"""
    row = P["kvDim"]
    nblocks = -(-row // ktype["blockElements"])
    return P["L"] * 2 * nblocks * ktype["bytesPerBlock"], row % ktype["blockElements"] != 0


# --------------------------------------------------------------------------- (d) 自定义权重格式
def custom_formats():
    """自研引擎可用的权重格式。row(cols) = 一个输出通道（行，输入维 cols）的字节数。"""

    def int8_row(cols):                       # 对称 INT8：每权重 1 B + 每输出通道 1 个 fp16 scale（2 B）
        return cols + 2

    def int4_row(group):                      # 对称 INT4 分组：每组 group 个 4-bit 权重 + 1 个 fp16 scale（2 B）
        return lambda cols: (cols // group) * (group // 2 + 2)

    def bpw_row(half):                        # 有效 bit/权重 = half/2（含 scale 等全部开销的设计目标）
        return lambda cols: (cols * half + 15) // 16

    fmts = [
        {"key": "int8", "name": "custom/INT8-per-channel", "group": None, "half": None, "row": int8_row,
         "desc": "INT8 对称逐通道：权重 1 B/个 + 每输出通道 1 个 fp16 scale"},
        {"key": "int4g32", "name": "custom/INT4-g32", "group": 32, "half": None, "row": int4_row(32),
         "desc": "INT4 分组 g32：每 32 个权重 16 B + fp16 scale 2 B（18 B/32）"},
        {"key": "int4g128", "name": "custom/INT4-g128", "group": 128, "half": None, "row": int4_row(128),
         "desc": "INT4 分组 g128：每 128 个权重 64 B + fp16 scale 2 B（66 B/128）"},
    ]
    for half in SCAN_HALF_BPW:
        fmts.append({"key": "bpw%d" % half, "name": "custom/bpw-%.1f" % (half / 2), "group": None, "half": half,
                     "row": bpw_row(half),
                     "desc": "扫描档：嵌入表、lm_head 与各层矩阵统一按有效 %.1f bit/权重（含 scale 等全部开销）" % (half / 2)})
    return fmts


def custom_blocks(P, fmt):
    """三块字节数：非嵌入层（36 层全部矩阵 + norm）、嵌入表、lm_head。"""
    non = 0
    for key in sorted(P["matrix"]):
        rows, cols, _ = P["matrix"][key]
        if fmt["group"] and cols % fmt["group"]:
            fail(EXIT_FACTS, "输入维 %d 不能被分组 %d 整除，%s 不适用" % (cols, fmt["group"], fmt["name"]))
        non += P["L"] * rows * fmt["row"](cols)
    non += P["norms"] * NORM_BYTES_PER_PARAM
    row = fmt["row"](P["H"])
    return {"nonEmbedding": non, "embedding": P["V"] * row, "lmHead": 0 if P["tied"] else P["V"] * row}, row

# --------------------------------------------------------------------------- 判据与记账
def tok_per_sec(bytes_per_token, peak_bps, utils):
    """(e) decode 的 tok/s 上限 = 峰值带宽 × 利用率 ÷ 每 token 权重读取字节数。"""
    if not bytes_per_token:
        return None
    return [round(peak_bps * u / bytes_per_token, 4) for u in utils]


def assess(name, kind, total_bytes, blocks, emb_row, P, mem, kv_bytes, peak_bps, utils):
    """给一个档位记账。

    total_bytes：写进 variants.bytes 的数（GGUF = 文件字节；自定义 = 三块合计）。
    blocks：{"nonEmbedding", "embedding", "lmHead"} 三块字节；没读头部的 GGUF 为 None。
    mem：{"psBudget", "plDdr", "runtime"}，单位字节。
    fits：GGUF 按 (c)「整体驻留 PS DDR」；自定义按「分层放置」。
    """
    fixed = kv_bytes + mem["runtime"]
    ps_all = total_bytes + fixed
    fits_all = ps_all <= mem["psBudget"]
    v = {
        "name": name, "kind": kind, "bytes": total_bytes,
        "fits": fits_all if kind == "gguf" else None,
        "nonEmbeddingBytes": None, "embeddingBytes": None, "lmHeadBytes": None,
        "psDdrRequirementBytes": ps_all,                      # 整体放 PS DDR 时 PS 侧需求
        "psDdrMarginBytes": mem["psBudget"] - ps_all,
        "fitsAllInPsDdr": fits_all,
        "plDdrBlockBytes": None, "plDdrMarginBytes": None,
        "psDdrRequirementLayeredBytes": None, "psDdrMarginLayeredBytes": None,
        "fitsLayered": None, "fitsLayeredWithSpill": None,
        "bytesPerToken": total_bytes, "bytesPerTokenIsUpperBound": True,
        "tokPerSecUpperBound": None,
    }
    if blocks is not None:
        non = blocks["nonEmbedding"]
        pl_block = blocks["embedding"] + blocks["lmHead"]
        ps_layered = non + fixed
        fits_layered = pl_block <= mem["plDdr"] and ps_layered <= mem["psBudget"]
        fits_spill = non + max(0, pl_block - mem["plDdr"]) + fixed <= mem["psBudget"]
        if P["tied"]:
            read = non + blocks["embedding"]        # lm_head 复用嵌入表：每 token 整张表都要读
        else:
            read = non + blocks["lmHead"] + emb_row  # 嵌入表每 token 只读 1 行
        v.update({
            "nonEmbeddingBytes": non, "embeddingBytes": blocks["embedding"], "lmHeadBytes": blocks["lmHead"],
            "plDdrBlockBytes": pl_block, "plDdrMarginBytes": mem["plDdr"] - pl_block,
            "psDdrRequirementLayeredBytes": ps_layered,
            "psDdrMarginLayeredBytes": mem["psBudget"] - ps_layered,
            "fitsLayered": fits_layered, "fitsLayeredWithSpill": fits_spill,
            "bytesPerToken": read, "bytesPerTokenIsUpperBound": False,
        })
        if kind != "gguf":
            v["fits"] = fits_layered
    v["tokPerSecUpperBound"] = tok_per_sec(v["bytesPerToken"], peak_bps, utils)
    return v


def tidy_number(x):
    """3900.0 -> 3900，3900.5 保持不变（只为了输出好看）。"""
    return int(x) if isinstance(x, float) and x.is_integer() else x


# 四个估算参数的默认值（任务给定）
DEFAULTS = {"osReserveMb": 350.0, "runtimeOverheadMb": 300.0, "ctx": 1024, "kv": "q8_0"}


def estimate_basis(key, value):
    """估算参数的取值来源：是任务给的默认值，还是命令行传入的别的值。两者都不是实测。"""
    if value == DEFAULTS[key]:
        return "取任务给定的默认值 %s，不是板上实测" % tidy_number(DEFAULTS[key])
    return "取命令行传入的 %s（任务默认 %s），不是板上实测" % (tidy_number(value), tidy_number(DEFAULTS[key]))


def compute(facts, facts_path, facts_sha, inp, with_sensitivity=True):
    """主计算：facts + 输入参数 -> 结果字典（直接可 JSON 化）。"""
    P = derive_params(need(facts, "config", "facts"))
    ggml_types = need(facts, "ggmlTypes", "facts")
    raw_kv_types = need(facts, "kvCacheTypes", "facts")
    kv_types = {k: v for k, v in raw_kv_types.items() if isinstance(v, dict)}   # 跳过 source 之类的说明字段
    if not kv_types:
        fail(EXIT_FACTS, "facts.kvCacheTypes 里没有任何格式定义")
    for kname, ktype in sorted(kv_types.items()):           # KV 格式与 GGUF 张量类型同名时，块大小必须一致
        gt = ggml_types.get(kname.upper()) if isinstance(ggml_types, dict) else None
        if isinstance(gt, dict) and (gt["blockElements"], gt["bytesPerBlock"]) != (
                ktype["blockElements"], ktype["bytesPerBlock"]):
            fail(EXIT_INCONSISTENT, "facts 里 %s 的块大小在 kvCacheTypes 与 ggmlTypes 中不一致" % kname)
    board = need(facts, "board", "facts")
    peak = float(need(need(board, "psDdr", "board"), "peakBandwidthGBps", "board.psDdr"))
    utils = [float(u) for u in need(need(facts, "tokPerSec", "facts"), "utilizations", "facts.tokPerSec")]
    if peak <= 0 or not utils or any(u <= 0 for u in utils):
        fail(EXIT_FACTS, "facts 的带宽 / 利用率口径不合法")
    if inp["kv"] not in kv_types:
        fail(EXIT_ARGS, "--kv 只能取 %s，实际为 %r" % (" / ".join(sorted(kv_types)), inp["kv"]))
    peak_bps = peak * 1e9
    mem = {"memtotal": mb_to_bytes(inp["memtotalMb"]), "plDdr": mb_to_bytes(inp["plDdrMb"]),
           "osReserve": mb_to_bytes(inp["osReserveMb"]), "runtime": mb_to_bytes(inp["runtimeOverheadMb"])}
    if mem["memtotal"] <= 0:
        fail(EXIT_ARGS, "--memtotal-mb 必须大于 0")
    mem["psBudget"] = mem["memtotal"] - mem["osReserve"]

    # (a) 官方标称对照
    official = check_official(P, facts.get("official"))

    # (b) KV cache
    kv_order = [k for k in ("f16", "q8_0", "q4_0") if k in kv_types]
    kv_order += sorted(k for k in kv_types if k not in kv_order)
    kv_per_token, kv_by_ctx, kv_ragged = {}, {}, []
    for k in kv_order:
        per, ragged = kv_per_token_bytes(P, kv_types[k])
        kv_per_token[k] = per
        kv_by_ctx[k] = {str(c): per * c for c in KV_CTX_TABLE}
        if ragged:
            kv_ragged.append(k)
    kv_bytes = kv_per_token[inp["kv"]] * inp["ctx"]

    # (c) GGUF 现成档位
    variants, excluded = [], []
    headers = {}
    for h in facts.get("ggufHeaders") or []:
        if h.get("isQwen3_8BWeights"):
            headers[(h.get("repoId"), h.get("path"))] = h
    cross = {"ggufFiles": 0, "headersChecked": 0, "filesWithOutputWeight": 0, "elementsPerFile": [],
             "allConsistentWithConfig": None}
    per_repo = {}
    for repo in need(facts, "ggufRepos", "facts"):
        for f in repo.get("files", []):
            if not f.get("isQwen3_8BWeights"):
                excluded.append({"repoId": repo.get("repoId"), "path": f.get("path"),
                                 "reason": f.get("excludeReason")})
                continue
            cross["ggufFiles"] += 1
            per_repo[repo.get("repoId")] = per_repo.get(repo.get("repoId"), 0) + 1
            h = headers.get((repo.get("repoId"), f.get("path")))
            blocks = emb_row = None
            extra = {}
            if h is not None:
                if h.get("fileSizeBytes") != f.get("bytes"):
                    fail(EXIT_INCONSISTENT, "%s/%s：文件列表记 %r 字节，头部记录记 %r 字节"
                         % (repo.get("repoId"), f.get("path"), f.get("bytes"), h.get("fileSizeBytes")))
                info = check_gguf_header(h, P, ggml_types)
                blocks, emb_row = info["blocks"], info["embRow"]
                cross["headersChecked"] += 1
                cross["elementsPerFile"].append(info["elements"])
                cross["filesWithOutputWeight"] += 1 if info["hasOutputWeight"] else 0
                extra = {"tensorBytes": info["tensorBytes"], "nonTensorBytes": info["nonTensorBytes"],
                         "lmHeadType": info["lmHeadType"], "embeddingType": info["embeddingType"],
                         "normTypes": info["normTypes"]}
            v = assess(f["variantName"], "gguf", f["bytes"], blocks, emb_row, P, mem, kv_bytes, peak_bps, utils)
            v.update({"repoId": repo.get("repoId"), "path": f["path"], "revision": repo.get("revision"),
                      "sourceUrl": h.get("url") if h is not None else repo.get("apiUrl"),
                      "headerParsed": h is not None})
            v.update(extra)
            variants.append(v)
    if cross["ggufFiles"] == 0:
        fail(EXIT_FACTS, "facts 里没有任何 GGUF 档位（ggufRepos[].files[].isQwen3_8BWeights）")
    if cross["headersChecked"]:
        same = {e for e in cross["elementsPerFile"]}
        cross["allConsistentWithConfig"] = (len(same) == 1 and same == {P["total"]}
                                            and cross["filesWithOutputWeight"] == cross["headersChecked"]
                                            and P["tied"] is False)
        cross["normTypes"] = sorted({t for v in variants if v["kind"] == "gguf" for t in (v.get("normTypes") or [])})

    # (d) 自定义权重格式
    for fmt in custom_formats():
        blocks, row = custom_blocks(P, fmt)
        v = assess(fmt["name"], "custom", sum(blocks.values()), blocks, row, P, mem, kv_bytes, peak_bps, utils)
        v["format"] = {"desc": fmt["desc"], "group": fmt["group"],
                       "bitsPerWeight": None if fmt["half"] is None else fmt["half"] / 2,
                       "effectiveBitsPerWeight": round(v["bytes"] * 8 / P["total"], 6),
                       "normBytesPerParam": NORM_BYTES_PER_PARAM}
        variants.append(v)
    variants.sort(key=lambda v: (-v["bytes"], v["name"]))
    names = [v["name"] for v in variants]
    if len(set(names)) != len(names):
        fail(EXIT_INCONSISTENT, "档位名重复：%s" % sorted(n for n in set(names) if names.count(n) > 1))
    largest = next((v for v in variants if v["fits"]), None)
    # 备选读法：自定义格式放不进 PL DDR 的那部分允许溢出到 PS DDR（GGUF 仍按 (c)）。只作提示，不改变 fits / largestFitting。
    largest_spill = next((v for v in variants
                          if v["fits"] or (v["kind"] != "gguf" and v["fitsLayeredWithSpill"])), None)

    L, H, hd, I, V = P["L"], P["H"], P["hd"], P["I"], P["V"]
    params = {
        "attention": P["attention"], "ffn": P["ffn"], "norms": P["norms"],
        "embedding": P["embedding"], "lmHead": P["lmHead"],
        "nonEmbedding": P["nonEmbedding"], "total": P["total"],
        "perLayer": {"attention": P["attention"] // L, "ffn": P["ffn"] // L, "norms": P["perLayerNorms"],
                     "total": P["perLayer"]},
        "formulas": {
            "attention": "%d × (%d×%d + %d×%d + %d×%d + %d×%d)" % (L, P["qDim"], H, P["kvDim"], H, P["kvDim"], H, H, P["qDim"]),
            "ffn": "%d × (%d×%d + %d×%d + %d×%d)" % (L, I, H, I, H, H, I),
            "norms": "%d × (%d + %d + %d + %d) + %d" % (L, H, hd, hd, H, H),
            "embedding": "%d × %d" % (V, H),
            "lmHead": ("%d × %d（tie_word_embeddings=false，独立权重）" % (V, H)) if not P["tied"]
                      else "0（tie_word_embeddings=true，与嵌入表共享）",
        },
        "config": {"num_hidden_layers": L, "hidden_size": H, "num_attention_heads": P["nH"],
                   "num_key_value_heads": P["nKV"], "head_dim": hd, "intermediate_size": I, "vocab_size": V,
                   "tie_word_embeddings": P["tied"], "q_dim": P["qDim"], "kv_dim": P["kvDim"],
                   "max_position_embeddings": need(facts, "config", "facts").get("max_position_embeddings")},
    }
    est_label = EST + " 估算"
    estimates = [
        {"param": "--os-reserve-mb", "value": tidy_number(inp["osReserveMb"]), "bytes": mem["osReserve"],
         "label": est_label, "what": "initramfs 根文件系统常驻内存、内核与常驻进程",
         "basis": estimate_basis("osReserveMb", inp["osReserveMb"]) + "；PS 可用 = MemTotal − OS 预留 是它的派生量"},
        {"param": "--runtime-overhead-mb", "value": tidy_number(inp["runtimeOverheadMb"]), "bytes": mem["runtime"],
         "label": est_label, "what": "compute buffer、上下文缓冲、激活",
         "basis": estimate_basis("runtimeOverheadMb", inp["runtimeOverheadMb"]) + "；实际值随批大小、线程数与具体实现而变"},
        {"param": "--ctx", "value": inp["ctx"], "bytes": kv_bytes, "label": est_label,
         "what": "上下文长度（token）", "basis": estimate_basis("ctx", inp["ctx"]) + "；KV 按满额预留"},
        {"param": "--kv", "value": inp["kv"], "bytes": kv_bytes, "label": est_label,
         "what": "KV cache 格式（K、V 同档）",
         "basis": estimate_basis("kv", inp["kv"]) + "；每 token 字节数见 kvCache.perTokenBytes"},
    ]
    result = {
        "schema": "qwen3-8b-budget/v1",
        "model": facts.get("subject"),
        "facts": {"path": facts_path, "sha256": facts_sha,
                  "configAndListingsFetchedAtUtc": (facts.get("fetch") or {}).get("configAndListingsFetchedAtUtc")},
        "inputs": {k: tidy_number(val) for k, val in inp.items()},
        "unitConvention": {"mbBytes": MB, "bandwidth": "GB/s 按十进制 1e9 B/s", "bytesAreIntegers": True},
        "estimates": estimates,
        "board": facts.get("board") or {},
        "params": params,
        "totalParams": P["total"],
        "officialParamsCheck": official,
        "ggufHeaderCrossCheck": cross,
        "lmHead": {"tied": P["tied"], "params": P["lmHead"],
                   "ggufFilesWithIndependentOutputWeight": cross["filesWithOutputWeight"],
                   "ggufFilesChecked": cross["headersChecked"]},
        "kvCache": {
            "elementsPerTokenPerLayer": 2 * P["kvDim"],
            "perTokenBytes": kv_per_token,
            "totalByCtx": kv_by_ctx,
            "ctxTable": list(KV_CTX_TABLE),
            "selected": {"kv": inp["kv"], "ctx": inp["ctx"], "bytes": kv_bytes, "label": EST + " 估算"},
            "formula": "层数 × 2(K,V) × ceil(nKV×head_dim ÷ blockElements) × bytesPerBlock；块大小见 facts.kvCacheTypes",
            "raggedRowFormats": kv_ragged,
        },
        "budget": {
            "memtotalBytes": mem["memtotal"], "osReserveBytes": mem["osReserve"],
            "psUsableBytes": mem["psBudget"], "plDdrBytes": mem["plDdr"],
            "runtimeOverheadBytes": mem["runtime"], "kvBytes": kv_bytes,
            "ggufWholeFileLimitBytes": mem["psBudget"] - kv_bytes - mem["runtime"],
            "customNonEmbeddingLimitBytes": mem["psBudget"] - kv_bytes - mem["runtime"],
            "customPlDdrLimitBytes": mem["plDdr"],
        },
        "bandwidth": {"peakGBps": peak, "peakBytesPerSec": peak_bps, "utilizations": utils,
                      "effectiveGBps": [round(peak * u, 6) for u in utils],
                      "measured": bool(need(board, "psDdr", "board").get("bandwidthMeasured", False))},
        "variants": variants,
        "largestFitting": largest["name"] if largest else None,
        "bytesPerToken": largest["bytesPerToken"] if largest else 0,
        "largestFittingIfSpillAllowed": largest_spill["name"] if largest_spill else None,
        "bytesPerTokenIfSpillAllowed": largest_spill["bytesPerToken"] if largest_spill else 0,
        "tokPerSecUpperBound": {
            "largestFitting": largest["tokPerSecUpperBound"] if largest else None,
            "largestFittingIfSpillAllowed": largest_spill["tokPerSecUpperBound"] if largest_spill else None},
        "ggufSources": {"filesPerRepo": per_repo, "excluded": excluded,
                        "unavailable": [u.get("repoId") for u in facts.get("ggufReposUnavailable") or []]},
        "sensitivity": [],
        "notes": [],
    }
    result["notes"] = build_notes(result, P, facts)
    if with_sensitivity:
        result["sensitivity"] = sensitivity(facts, facts_path, facts_sha, inp, result)
        result["notes"].append(sensitivity_note(result))
    return result

# --------------------------------------------------------------------------- 口径说明与估算项
def fmt_int(n):
    return "{:,}".format(n)


def fmt_mib(n):
    """字节数 -> MiB 字符串，最多 1 位小数（3550.0 -> 3550，3173.5 -> 3173.5）。"""
    text = "%.1f" % (n / MB)
    return text[:-2] if text.endswith(".0") else text


def build_notes(res, P, facts):
    """notes：口径说明 + 🟡 估算项及其依据 + 交叉核对结论 + facts 里的缺口。全部由已算出的数生成。"""
    inp, bud, kv, bw = res["inputs"], res["budget"], res["kvCache"], res["bandwidth"]
    conv = facts.get("repoBudgetConventions") or {}
    refs = facts.get("references") or {}
    utils = bw["utilizations"]
    notes = []
    A = notes.append

    A("口径（单位）：*-mb 参数按 1 MB = %s B 换算；MemTotal %s MiB = %s B，OS 预留 %s MiB = %s B，PS 可用 = %s B；"
      "PL DDR %s MiB = %s B；带宽按十进制 GB/s。"
      % (fmt_int(MB), inp["memtotalMb"], fmt_int(bud["memtotalBytes"]), inp["osReserveMb"],
         fmt_int(bud["osReserveBytes"]), fmt_int(bud["psUsableBytes"]), inp["plDdrMb"], fmt_int(bud["plDdrBytes"])))
    A("fits 判据：GGUF 档位 = 整体驻留 PS DDR（文件字节 + KV + 运行时开销 ≤ MemTotal − OS 预留 = %s B）；"
      "自定义格式 = 分层放置（嵌入表 + lm_head ≤ PL DDR %s B，且 非嵌入层 + KV + 运行时开销 ≤ %s B）。"
      "variants 按字节从大到小排，largestFitting 是其中第一个 fits=true 的档位。"
      % (fmt_int(bud["psUsableBytes"]), fmt_int(bud["plDdrBytes"]), fmt_int(bud["psUsableBytes"])))

    rng = conv.get("osReserveEstimateRangeMiB")
    conv_src = (conv.get("sources") or [""])[0]
    if isinstance(rng, list) and len(rng) == 2 and conv_src:
        r20 = "仓库文档把 OS 驻留内存估为 %d–%d MiB（%s）" % (rng[0], rng[1], conv_src)
    else:
        r20 = "facts 里没有仓库对 OS 驻留内存的估计区间"
    A("%s 估算 --os-reserve-mb = %s MiB（%s B）：initramfs 根文件系统常驻内存、内核与常驻进程。"
      "依据：%s；%s。PS 可用、GGUF 整体驻留上限、自定义格式上限都是它的派生量。"
      % (EST, inp["osReserveMb"], fmt_int(bud["osReserveBytes"]), estimate_basis("osReserveMb", inp["osReserveMb"]), r20))
    A("%s 估算 --runtime-overhead-mb = %s MiB（%s B）：compute buffer、上下文缓冲、激活。"
      "依据：%s；实际值随批大小、线程数与具体实现而变。"
      % (EST, inp["runtimeOverheadMb"], fmt_int(bud["runtimeOverheadBytes"]),
         estimate_basis("runtimeOverheadMb", inp["runtimeOverheadMb"])))
    A("%s 估算 --ctx = %s：上下文长度是配置选择而不是测量值（%s）；KV 按满额预留（每 token 字节数 × ctx）。"
      % (EST, inp["ctx"], estimate_basis("ctx", inp["ctx"])))

    sel = inp["kv"]
    kt = (facts.get("kvCacheTypes") or {}).get(sel) or {}
    per = kv["perTokenBytes"].get(sel)
    if per is not None and kt:
        nblocks = -(-P["kvDim"] // kt["blockElements"])
        text = ("%s 估算 --kv = %s：KV 格式是配置选择（%s）；本表按 K、V 同档计算，每 token = 层数 %d × 2 × "
                "（nKV×head_dim = %d 个元素 = %d 块）× 每块 %d B = %s B。"
                % (EST, sel, estimate_basis("kv", inp["kv"]), P["L"], P["kvDim"], nblocks, kt["bytesPerBlock"], fmt_int(per)))
        kv_ref = refs.get("llamaCppKvCacheTypes")
        f16 = kv["perTokenBytes"].get("f16")
        if kv_ref and f16 is not None and sel != "f16":
            text += ("llama.cpp 里 K、V 缓存类型分别由 -ctk / -ctv 指定、默认都是 F16（%s）；"
                     "若只把 K 设成 %s 而 V 保持 F16，每 token 是 %s B。"
                     % (kv_ref, sel, fmt_int((per + f16) // 2)))
        elif kv_ref:
            text += "llama.cpp 的 K、V 缓存类型选项见：%s" % kv_ref
        if kv["raggedRowFormats"]:
            text += "行长不是块长整数倍、按整块向上取整的格式：%s" % "、".join(kv["raggedRowFormats"])
        A(text)

    notes.extend(res["officialParamsCheck"]["notes"])
    cross = res["ggufHeaderCrossCheck"]
    if cross["headersChecked"]:
        A("参数量交叉核对：%d 个 Qwen3-8B GGUF 文件的张量清单（HTTP Range 读文件头部所得）逐张量与 config 推导的模板一致，"
          "每个文件都是 %s 个元素，等于 config 推导的总参数量。" % (cross["headersChecked"], fmt_int(P["total"])))
    if not P["headDimExplicit"]:
        A("config.json 没给 head_dim，按 hidden_size ÷ num_attention_heads = %d 推得。" % P["hd"])

    if not P["tied"]:
        types = {}
        for v in res["variants"]:
            if v["kind"] == "gguf" and v.get("lmHeadType"):
                types[v["lmHeadType"]] = types.get(v["lmHeadType"], 0) + 1
        text = ("lm_head 未与嵌入表共享（config tie_word_embeddings=false；已读头部的 %d 个 GGUF 文件都带独立的 output.weight）"
                "——内存账里 lm_head 单列一块，%s 个参数，与嵌入表一样大。"
                % (res["lmHead"]["ggufFilesWithIndependentOutputWeight"], fmt_int(P["lmHead"])))
        if types:
            text += "GGUF 文件里 lm_head 的量化类型分布：%s。" % "、".join("%s ×%d" % pair for pair in sorted(types.items()))
        A(text)

    A("每 token 权重读取量 = 非嵌入层全部权重 + lm_head 全表 + 嵌入表 1 行；嵌入表其余行、GGUF 头部（tokenizer / chat template）、对齐填充都不计。")
    upper = [v["name"] for v in res["variants"] if v["bytesPerTokenIsUpperBound"]]
    if upper:
        A("以下 GGUF 档位在 facts 里没有解析过的头部，三块拆分未知，每 token 读取量按整文件字节记（上界，偏大）：%s" % "、".join(upper))
    A("GGUF 档位的 bytes 是 HF API 给出的文件字节数（含头部与对齐填充），fits 判据用它；三块拆分只含权重张量字节，"
      "由 facts 里的块大小从张量清单复算，并与文件大小对账一致。")

    largest = next((v for v in res["variants"] if v["name"] == res["largestFitting"]), None)
    text = ("tok/s 上限 = %s GB/s × 利用率（%s）÷ 每 token 权重读取量。%s GB/s 是文档口径的理论峰值"
            "（facts.board.psDdr.bandwidthMeasured = %s），不是板上实测；利用率三档是任务给定口径；"
            "没计 KV cache 读取（ctx 满载时每 token 另读 KV = %s B）、注意力计算与采样时间，所以只是上界。"
            % (bw["peakGBps"], " / ".join("%.0f%%" % (u * 100) for u in utils), bw["peakGBps"],
               bw["measured"], fmt_int(bud["kvBytes"])))
    if largest is not None and largest["kind"] != "gguf":
        need_bps = largest["lmHeadBytes"] * (largest["tokPerSecUpperBound"][-1] if largest["tokPerSecUpperBound"] else 0)
        text += ("当前 largestFitting 是自定义格式：lm_head 实际走 PL DDR，PS DDR 每 token 只需读非嵌入块；"
                 "本表把三块都记在 PS DDR 带宽上，只要 PL DDR 能提供 ≥ %.3f GB/s（= lm_head 每 token %s B × 最高档 tok/s）就仍是有效上界。"
                 % (need_bps / 1e9, fmt_int(largest["lmHeadBytes"])))
    A(text)

    norm_types = cross.get("normTypes") or []
    if norm_types == ["F32"]:
        norm_fact = "GGUF 里 norm 也是 F32"
    elif norm_types:
        norm_fact = "GGUF 里 norm 的类型是 %s" % "、".join(norm_types)
    else:
        norm_fact = "facts 里没有可对照的 GGUF norm 类型"
    A("%s 自定义格式的口径（格式定义 / 假设，非实测）：对称量化、scale 为 fp16、无 zero-point；"
      "INT8 逐通道 = 每输出通道 1 个 scale；INT4-g32 / INT4-g128 = 每 32 / 128 个权重 1 个 scale；"
      "norm 权重 %s 个不量化、按 F32 保留（%s B；%s）；"
      "扫描档 bpw 是含全部开销的有效 bit/权重，三块同格式；嵌入表与 lm_head 的「通道」= 每个词表行 1 个 scale。"
      % (EST, fmt_int(P["norms"]), fmt_int(P["norms"] * NORM_BYTES_PER_PARAM), norm_fact))

    custom = [v for v in res["variants"] if v["kind"] == "custom"]
    strict = [v["name"] for v in custom if v["fits"]]
    A("分层放置：能严格分层（嵌入表 + lm_head 整体进 PL DDR，其余进 PS DDR）的自定义档位：%s。"
      % ("、".join(strict) if strict else "无"))
    spill = [v for v in custom if not v["fits"] and v["fitsLayeredWithSpill"]]
    if spill:
        A("严格分层放不进 PL DDR、但把溢出部分留在 PS DDR 后总账放得下的自定义档位：%s"
          "（各档超出 PL DDR 的字节数见 plDdrMarginBytes 的负值；fits 仍按严格分层记 false）。"
          % "、".join("%s（超 %s B）" % (v["name"], fmt_int(-v["plDdrMarginBytes"])) for v in spill))
    if res["largestFittingIfSpillAllowed"] != res["largestFitting"]:
        alt = next(v for v in res["variants"] if v["name"] == res["largestFittingIfSpillAllowed"])
        A("备选读法（只作提示）：若自定义格式允许把放不进 PL DDR 的部分溢出到 PS DDR、GGUF 仍按整体驻留判，"
          "最大档位是 %s（%s B），每 token 读 %s B —— 见 largestFittingIfSpillAllowed / bytesPerTokenIfSpillAllowed；"
          "fits 与 largestFitting 不采用这种读法。"
          % (alt["name"], fmt_int(alt["bytes"]), fmt_int(alt["bytesPerToken"])))

    src = res["ggufSources"]
    per_repo = "、".join("%s %d 个" % (k, v) for k, v in sorted(src["filesPerRepo"].items()))
    A("档位构成：GGUF 现成档位 %s，共 %d 个（HF API 文件列表的真实字节数）；自定义格式档位 %d 个。"
      % (per_repo, sum(src["filesPerRepo"].values()), len(custom)))
    groups = {}
    for e in src["excluded"]:
        groups.setdefault(e["reason"], []).append("%s/%s" % (e["repoId"], e["path"]))
    for reason, names in sorted(groups.items()):
        A("已排除的 GGUF 文件（%d 个）：%s —— %s" % (len(names), "、".join(names), reason))
    not_found = facts.get("notFound") or []
    for repo_id in src["unavailable"]:
        if not any(repo_id in item for item in not_found):
            A("facts 缺口：取不到 %s 的文件列表（见 facts.ggufReposUnavailable）" % repo_id)
    for item in not_found:
        A("facts 缺口：%s" % item)
    return notes


def sensitivity(facts, facts_path, facts_sha, inp, base):
    """🟡 敏感性：每次只改一个估算项（或仓库既有口径），看 largestFitting 怎么变。不影响主结果。"""
    conv = facts.get("repoBudgetConventions") or {}
    kv_types = facts.get("kvCacheTypes") or {}
    scenarios = []
    rng = conv.get("osReserveEstimateRangeMiB")
    g1 = conv.get("g1MemAvailableAfterLoadMiB")
    if isinstance(rng, list) and len(rng) == 2 and rng[1] != inp["osReserveMb"]:
        scenarios.append(("OS 预留改取仓库文档估计上限 %s MiB（主口径 %s）"
                          % (tidy_number(float(rng[1])), tidy_number(inp["osReserveMb"])), {"osReserveMb": rng[1]}))
    if g1 is not None:
        scenarios.append(("叠加仓库 G1 门：加载后 MemAvailable ≥ %s MiB（等价于运行时开销再加 %s MiB）"
                          % (g1, g1), {"runtimeOverheadMb": inp["runtimeOverheadMb"] + g1}))
    if "f16" in kv_types and inp["kv"] != "f16":
        scenarios.append(("KV 改 f16（ctx 不变）", {"kv": "f16"}))
    if inp["ctx"] != KV_CTX_TABLE[-1]:
        scenarios.append(("ctx 改 %d（KV 格式不变）" % KV_CTX_TABLE[-1], {"ctx": KV_CTX_TABLE[-1]}))
    out = []
    for label, overrides in scenarios:
        new_inp = dict(inp)
        new_inp.update(overrides)
        r = compute(facts, facts_path, facts_sha, new_inp, with_sensitivity=False)
        out.append({"label": EST + " " + label, "overrides": {k: tidy_number(x) for k, x in overrides.items()},
                    "psUsableBytes": r["budget"]["psUsableBytes"], "kvBytes": r["budget"]["kvBytes"],
                    "largestFitting": r["largestFitting"], "bytesPerToken": r["bytesPerToken"],
                    "tokPerSecUpperBound": r["tokPerSecUpperBound"]["largestFitting"]})
    return out


def sensitivity_note(res):
    items = []
    for s in res["sensitivity"]:
        tok = s["tokPerSecUpperBound"]
        tail = ("tok/s 上限 %s" % " / ".join("%.2f" % x for x in tok)) if tok else "没有档位放得下"
        items.append("若 %s → largestFitting = %s，每 token 读 %s B，%s"
                     % (s["label"].replace(EST, "").strip(), s["largestFitting"], fmt_int(s["bytesPerToken"]), tail))
    if not items:
        return "%s 敏感性：没有可切换的估算项（或替代口径与主口径相同）。" % EST
    return "%s 敏感性（每次只改一个估算项、其余不变；只用于判断结论稳不稳，不改变主结果）：\n  - %s" % (
        EST, "\n  - ".join(items))

# --------------------------------------------------------------------------- (f) Markdown 汇总
def render_markdown(res):
    P, inp, bud, kv, bw = res["params"], res["inputs"], res["budget"], res["kvCache"], res["bandwidth"]
    utils = bw["utilizations"]
    pct = ["%.0f%%" % (u * 100) for u in utils]
    variants = res["variants"]
    largest = next((v for v in variants if v["name"] == res["largestFitting"]), None)
    out = []
    A = out.append

    A("# Qwen3-8B @ ZCU102 内存账")
    A("")
    A("由 `tools/qwen3_8b_budget.py` 生成；事实来自 `%s`（sha256 %s…）。%s = 估算项，不是实测。"
      % (res["facts"]["path"], res["facts"]["sha256"][:16], EST))
    A("")
    if largest is not None:
        is_gguf = largest["kind"] == "gguf"
        margin = largest["psDdrMarginBytes"] if is_gguf else largest["psDdrMarginLayeredBytes"]
        margin_text = "PS DDR 余量 %s MiB" % fmt_mib(margin)
        if not is_gguf:
            margin_text += "，PL DDR 余量 %s MiB" % fmt_mib(largest["plDdrMarginBytes"])
        A("**结论：当前口径下放得下的最大档位是 `%s`（%s B）；decode 每 token 读 %s B 权重，"
          "tok/s 上限 %s（利用率 %s）；%s。**"
          % (largest["name"], fmt_int(largest["bytes"]), fmt_int(largest["bytesPerToken"]),
             " / ".join("%.2f" % t for t in largest["tokPerSecUpperBound"]), " / ".join(pct), margin_text))
    else:
        A("**结论：当前口径下没有任何档位放得下（GGUF 整体驻留 PS DDR、自定义格式分层放置都不行）。**")
    alt = next((v for v in variants if v["name"] == res["largestFittingIfSpillAllowed"]), None)
    if alt is not None and alt["name"] != res["largestFitting"]:
        A("")
        A("备注：若允许自定义格式把放不进 PL DDR 的那一小块溢出到 PS DDR（GGUF 仍按整体驻留判），最大档位是 `%s`（%s B），"
          "每 token 读 %s B，tok/s 上限 %s；它超出 PL DDR %s B，溢出后 PS DDR 侧还余 %s MiB。"
          "fits / largestFitting 不采用这种读法（见 largestFittingIfSpillAllowed）。"
          % (alt["name"], fmt_int(alt["bytes"]), fmt_int(alt["bytesPerToken"]),
             " / ".join("%.2f" % t for t in alt["tokPerSecUpperBound"]), fmt_int(-alt["plDdrMarginBytes"]),
             fmt_mib(bud["psUsableBytes"] - (alt["nonEmbeddingBytes"] - alt["plDdrMarginBytes"]
                                            + bud["kvBytes"] + bud["runtimeOverheadBytes"]))))
    A("")

    board = res.get("board") or {}
    A("| 口径 | 值 | 性质 / 依据 |")
    A("|---|---|---|")
    A("| MemTotal（PS DDR） | %s MiB（%s B） | 任务给定；仓库文档口径 %s GB |"
      % (inp["memtotalMb"], fmt_int(bud["memtotalBytes"]), (board.get("psDdr") or {}).get("memTotalApproxGB", "?")))
    A("| PL DDR | %s MiB（%s B） | 任务给定；仓库文档口径 %s MB |"
      % (inp["plDdrMb"], fmt_int(bud["plDdrBytes"]), (board.get("plDdr") or {}).get("sizeMiB", "?")))
    A("| OS 预留 %s | %s MiB（%s B） | 估算：initramfs 根文件系统常驻内存、内核与常驻进程（%s） |"
      % (EST, inp["osReserveMb"], fmt_int(bud["osReserveBytes"]), estimate_basis("osReserveMb", inp["osReserveMb"])))
    A("| 运行时开销 %s | %s MiB（%s B） | 估算：compute buffer、上下文缓冲、激活（%s） |"
      % (EST, inp["runtimeOverheadMb"], fmt_int(bud["runtimeOverheadBytes"]),
         estimate_basis("runtimeOverheadMb", inp["runtimeOverheadMb"])))
    A("| ctx %s | %d | 估算 / 配置选择；KV 按满额预留（%s） |" % (EST, inp["ctx"], estimate_basis("ctx", inp["ctx"])))
    A("| KV %s | %s：%s B/token × %d = %s B | 估算 / 配置选择；K、V 同档（%s） |"
      % (EST, inp["kv"], fmt_int(kv["perTokenBytes"][inp["kv"]]), inp["ctx"], fmt_int(bud["kvBytes"]),
         estimate_basis("kv", inp["kv"])))
    A("| PS 可用 | %s MiB（%s B） | = MemTotal − OS 预留 |" % (fmt_mib(bud["psUsableBytes"]), fmt_int(bud["psUsableBytes"])))
    A("| GGUF 整体驻留上限（文件字节） | %s B（%s MiB） | = PS 可用 − 运行时开销 − KV |"
      % (fmt_int(bud["ggufWholeFileLimitBytes"]), fmt_mib(bud["ggufWholeFileLimitBytes"])))
    A("| 自定义格式上限 | 非嵌入层 ≤ %s B（PS DDR）；嵌入表 + lm_head ≤ %s B（PL DDR） | 非嵌入层上限 = PS 可用 − 运行时开销 − KV |"
      % (fmt_int(bud["customNonEmbeddingLimitBytes"]), fmt_int(bud["customPlDdrLimitBytes"])))
    A("| PS DDR 峰值带宽 | %s GB/s（%s） | × %s = %s GB/s |"
      % (bw["peakGBps"], "板上实测" if bw["measured"] else "文档口径，未实测",
         " / ".join(pct), " / ".join("%.2f" % e for e in bw["effectiveGBps"])))
    A("")

    A("## (a) 参数量（由 config.json 推导，Qwen3 dense，%d 层）" % P["config"]["num_hidden_layers"])
    A("")
    A("| 分组 | 算式 | 参数量 | 占比 |")
    A("|---|---|---|---|")
    lm_label = "lm_head（与嵌入表共享，不另占）" if P["lmHead"] == 0 else "lm_head（独立权重，未与嵌入表共享）"
    for label, key in (("注意力（q / k / v / o）", "attention"), ("FFN（gate / up / down）", "ffn"),
                       ("归一化等小张量", "norms"), ("嵌入表", "embedding"), (lm_label, "lmHead")):
        A("| %s | %s | %s | %.2f%% |" % (label, P["formulas"][key], fmt_int(P[key]), 100.0 * P[key] / P["total"]))
    A("| **合计** | | **%s** | 100.00%% |" % fmt_int(P["total"]))
    A("")
    off = res["officialParamsCheck"]
    for item in off["items"]:
        A("- 官方标称%s %.12gB；config 推导 %s 个参数（%.6fB），按官方的 %d 位小数四舍五入得 %.12gB —— **%s**"
          % (item["label"], item["officialB"], fmt_int(item["derivedParams"]), item["derivedB"],
             item["officialDecimals"], item["derivedRoundedToOfficialDecimals"], "一致" if item["consistent"] else "对不上"))
    cross = res["ggufHeaderCrossCheck"]
    if cross["headersChecked"]:
        A("- 交叉核对：%d 个 Qwen3-8B GGUF 文件的张量清单逐张量与上表模板一致，每个文件 %s 个元素。"
          % (cross["headersChecked"], fmt_int(P["total"])))
    A("")

    A("## (b) KV cache（每 token、每层 K 与 V 各 nKV×head_dim = %d 个元素；字节数，括号内为 MiB）"
      % P["config"]["kv_dim"])
    A("")
    A("| KV 格式 | 每 token 字芽数 | " + " | ".join("ctx=%d" % c for c in KV_CTX_TABLE) + " |")
    A("|---|---|" + "---|" * len(KV_CTX_TABLE))
    for kname, per in kv["perTokenBytes"].items():
        cells = ["%s（%s）" % (fmt_int(kv["totalByCtx"][kname][str(c)]), fmt_mib(kv["totalByCtx"][kname][str(c)]))
                 for c in KV_CTX_TABLE]
        A("| %s%s | %s | %s |" % (kname, " " + EST if kname == inp["kv"] else "", fmt_int(per), " | ".join(cells)))
    A("")

    A("## (c)(d)(e) 档位总表（按总字节数从大到小；大小列为 MiB，总字节与每 token 读为字节）")
    A("")
    A("| # | 档位 | 类 | 总字节 | 非嵌入层 | 嵌入表 | lm_head | PS DDR 侧需求 | 余量 | 放得下 | 每 token 读 | tok/s %s |"
      % " | ".join(pct))
    A("|---|---|---|---|---|---|---|---|---|---|---|---|---|---|")
    for i, v in enumerate(variants, 1):
        is_gguf = v["kind"] == "gguf"
        mark = "✅" if v["fits"] else ("❌*" if v["fitsLayeredWithSpill"] else "❌")
        ps = v["psDdrRequirementBytes"] if is_gguf or v["psDdrRequirementLayeredBytes"] is None else v["psDdrRequirementLayeredBytes"]
        if v["nonEmbeddingBytes"] is not None:
            parts = [fmt_mib(v["nonEmbeddingBytes"]), fmt_mib(v["embeddingBytes"]), fmt_mib(v["lmHeadBytes"])]
        else:
            parts = ["未读头部"] * 3
        cells = ([str(i), "`%s`" % v["name"], "GGUF" if is_gguf else "自定义", fmt_int(v["bytes"])] + parts
                 + [fmt_mib(ps), fmt_mib(bud["psUsableBytes"] - ps), mark, fmt_int(v["bytesPerToken"])]
                 + ["%.2f" % t for t in (v["tokPerSecUpperBound"] or [])])
        A("| " + " | ".join(cells) + " |")
    A("")
    A("读法：GGUF 行的「放得下」= 整体驻留 PS DDR（PS DDR 侧需求 = 文件字节 + KV + 运行时开销）；"
      "自定义行 = 严格分层放置（PS DDR 侧需求 = 非嵌入层 + KV + 运行时开销，另要求 嵌入表 + lm_head ≤ PL DDR）。"
      "余量 = PS 可用 − PS DDR 侧需求。`*` = 按前面判据放不下，但若把 嵌入表 + lm_head 放进 PL DDR、放不下的部分留在 PS DDR，总账放得下"
      "（见各档 fitsLayeredWithSpill）。每 token 读 = 非嵌入层 + lm_head 全表 + 嵌入表 1 行。")
    A("")

    custom = [v for v in variants if v["kind"] == "custom"]
    if custom:
        A("## (d) 自定义权重格式的三块字节数与分层放置（嵌入表 + lm_head → PL DDR %s MiB；其余 → PS DDR）"
          % fmt_mib(bud["plDdrBytes"]))
        A("")
        A("| 格式 | 有效 bit/权重 | 非嵌入层 B | 嵌入表 B | lm_head B | 合计 B | 嵌入表+lm_head MiB | PL DDR 余量 MiB | 非嵌入层+KV+运行时 MiB | PS DDR 余量 MiB | 严格分层 | 溢出后 | 全放 PS DDR |")
        A("|---|---|---|---|---|---|---|---|---|---|---|---|---|")
        for v in sorted(custom, key=lambda x: (-x["bytes"], x["name"])):
            cells = ["`%s`" % v["name"], "%.2f" % v["format"]["effectiveBitsPerWeight"],
                     fmt_int(v["nonEmbeddingBytes"]), fmt_int(v["embeddingBytes"]), fmt_int(v["lmHeadBytes"]), fmt_int(v["bytes"]),
                     fmt_mib(v["plDdrBlockBytes"]), fmt_mib(v["plDdrMarginBytes"]),
                     fmt_mib(v["psDdrRequirementLayeredBytes"]), fmt_mib(v["psDdrMarginLayeredBytes"]),
                     "✅" if v["fits"] else "❌", "✅" if v["fitsLayeredWithSpill"] else "❌",
                     "✅" if v["fitsAllInPsDdr"] else "❌"]
            A("| " + " | ".join(cells) + " |")
        A("")
        A("「有效 bit/权重」= 合计字节 × 8 ÷ 总参数量（已含 scale 与 F32 norm）。格式定义：%s。"
          % "；".join(v["format"]["desc"] for v in custom if not v["format"]["desc"].startswith("扫描档")))
        A("")

    if res["sensitivity"]:
        A("## %s 敏感性（每次只改一个估算项，其余不变；不影响上面的主结果）" % EST)
        A("")
        A("| 情形 | PS 可用 MiB | KV MiB | largestFitting | 每 token 读 B | tok/s %s |" % " / ".join(pct))
        A("|---|---|---|---|---|---|")
        for s in res["sensitivity"]:
            tok = " / ".join("%.2f" % t for t in s["tokPerSecUpperBound"]) if s["tokPerSecUpperBound"] else "—"
            A("| %s | %s | %s | %s | %s | %s |"
              % (s["label"].replace(EST, "").strip(), fmt_mib(s["psUsableBytes"]), fmt_mib(s["kvBytes"]),
                 "`%s`" % s["largestFitting"] if s["largestFitting"] else "无", fmt_int(s["bytesPerToken"]), tok))
        changed = [s for s in res["sensitivity"] if s["largestFitting"] != res["largestFitting"]]
        if changed:
            A("")
            A("与主口径相比 largestFitting 变了的情形：%s。"
              % "；".join("%s → %s" % (s["label"].replace(EST, "").strip(), s["largestFitting"] or "没有档位")
                         for s in changed))
        A("")

    A("## 口径说明与估算项")
    A("")
    for text in res["notes"]:
        A("- " + text.replace("\n", "\n  "))
    A("")
    return "\n".join(out)


# --------------------------------------------------------------------------- (g) 输出与入口
def write_json(path, res):
    out_path = os.path.abspath(path)
    tmp = out_path + ".tmp"
    try:
        parent = os.path.dirname(out_path)
        if parent:
            os.makedirs(parent, exist_ok=True)
        with open(tmp, "w", encoding="utf-8", newline="\n") as f:
            json.dump(res, f, ensure_ascii=False, indent=1)
            f.write("\n")
        os.replace(tmp, out_path)
    except OSError as exc:
        try:
            os.remove(tmp)
        except OSError:
            pass
        fail(EXIT_WRITE, "写不了输出文件 %s：%s" % (path, exc))


def parse_args(argv):
    ap = argparse.ArgumentParser(
        prog="qwen3_8b_budget.py",
        description="「Qwen3-8B 在 ZCU102 上放不放得下」内存账计算器（只用标准库）。带 %s 的四个参数是估算项。" % EST)
    ap.add_argument("--facts", required=True, help="事实清单 tools/qwen3_8b_facts.json")
    ap.add_argument("--memtotal-mb", required=True, type=float, help="PS DDR 的 MemTotal（MB = MiB）")
    ap.add_argument("--pl-ddr-mb", required=True, type=float, help="PL DDR 容量（MB = MiB）")
    ap.add_argument("--out", required=True, help="输出 JSON 路径（父目录不存在则创建）")
    ap.add_argument("--os-reserve-mb", type=float, default=DEFAULTS["osReserveMb"],
                    help="%s 估算：initramfs 根文件系统常驻内存、内核与常驻进程（默认：%%(default)s）" % EST)
    ap.add_argument("--runtime-overhead-mb", type=float, default=DEFAULTS["runtimeOverheadMb"],
                    help="%s 估算：compute buffer、上下文缓冲、激活（默认：%%(default)s）" % EST)
    ap.add_argument("--ctx", type=int, default=DEFAULTS["ctx"],
                    help="%s 估算：上下文长度，单位 token（默认：%%(default)s）" % EST)
    ap.add_argument("--kv", default=DEFAULTS["kv"],
                    help="%s 估算：KV cache 格式，取 facts.kvCacheTypes 的键（f16 / q8_0 / q4_0；默认：%%(default)s）" % EST)
    return ap.parse_args(argv)


def main(argv=None):
    for stream in (sys.stdout, sys.stderr):
        try:
            stream.reconfigure(encoding="utf-8")
        except (AttributeError, ValueError):
            pass
    args = parse_args(argv)
    try:
        numbers = ((args.memtotal_mb, "--memtotal-mb"), (args.pl_ddr_mb, "--pl-ddr-mb"),
                   (args.os_reserve_mb, "--os-reserve-mb"), (args.runtime_overhead_mb, "--runtime-overhead-mb"))
        for value, name in numbers:
            if value != value or abs(value) == float("inf"):          # NaN / ±Inf
                fail(EXIT_ARGS, "%s 的取值不合法：%r" % (name, value))
        if args.memtotal_mb <= 0:
            fail(EXIT_ARGS, "%s 的取值不合法：%r" % ("--memtotal-mb", args.memtotal_mb))
        for value, name in numbers[1:]:
            if value < 0:
                fail(EXIT_ARGS, "%s 的取值不合法：%r" % (name, value))
        if args.ctx < 1:
            fail(EXIT_ARGS, "--ctx 必须是不小于 1 的整数，实际为 %r" % args.ctx)
        facts, facts_sha = load_facts(args.facts)
        inp = {"memtotalMb": args.memtotal_mb, "plDdrMb": args.pl_ddr_mb, "osReserveMb": args.os_reserve_mb,
               "runtimeOverheadMb": args.runtime_overhead_mb, "ctx": args.ctx, "kv": args.kv}
        res = compute(facts, args.facts, facts_sha, inp)
        markdown = render_markdown(res)
        write_json(args.out, res)
    except BudgetError as exc:
        sys.stderr.write("错误（退出码 %d）：%s\n" % (exc.code, exc))
        return exc.code
    except (KeyError, TypeError, ValueError, AttributeError, IndexError) as exc:   # facts 结构不符合预期
        sys.stderr.write("错误（退出码 %d）：facts 的结构不符合预期（%s: %s）\n" % (EXIT_FACTS, type(exc).__name__, exc))
        return EXIT_FACTS
    print(markdown)
    return EXIT_OK


if __name__ == "__main__":
    sys.exit(main())
