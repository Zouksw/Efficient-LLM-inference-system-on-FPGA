"""qwen3_8b_layout.py —— 内存阶梯闭合器（方案 S3）：各档 GGUF 的位宽表、文件字节、每 token 读取量与 PS DDR 余量

设计出处：docs/archive/qwen3-8b/deployment-plan.md §2（内存账）、§2.1（内存阶梯 L0–L5）。
数字出处：build/qwen3-8b/budget.json（tools/qwen3_8b_budget.py 产出，不改）。

两种用法：
  1. 生成位宽表（逐张量组的类型与位宽）：
       uv run --frozen --no-sync --project hls4ml python -I -X utf8 tools/qwen3_8b_layout.py \\
           --write-table docs/archive/qwen3-8b/bitwidth-table.json
     磁盘上有的档（L0、I2、4B，以及 build/qwen3-8b/tiers/ 下已经用 llama-quantize 生成的 L1、L2、L4、L5）直接读 GGUF 的
     张量目录，逐张量组的类型、字节都以文件为准；还没有文件的派生档按「基准档 + 改哪几组」算出来（方案 §2.1 的做法），
     并在表里标明是算出来的。表里同时记下每个派生档重新量化时要给 llama-quantize 的参数。
  2. 闭合计算：
       uv run --frozen --no-sync --project hls4ml python -I -X utf8 tools/qwen3_8b_layout.py \\
           --budget build/qwen3-8b/budget.json --table docs/archive/qwen3-8b/bitwidth-table.json \\
           --runtime-mib 161.6 --out build/qwen3-8b/layout.json
     对表里每一档算：文件字节、每 token 读的字节、在给定的运行时开销下还剩多少（余量）、放不放得下、
     要放得下 OS 预留最多能到多少。输出里没有时间戳、没有浮点数，连跑两次 sha256 相同。
     任务口径 --runtime-mib 376.5（300 MiB 运行时开销 + 76.5 MiB KV）下，L0 的文件字节与余量要跟 budget.json 逐项相等。
  自测：--selftest（合成数据上断言阶梯算术、两种口径的余量、输出的确定性）。

张量组：层号抹平、去掉 .weight（blk.3.attn_q.weight → attn_q）。一组里各层类型可以不同（UD-IQ2_M 就是逐层混的），
所以每组记一张类型直方图；派生档只改得到「整组同一种类型」的组。
"""

import argparse
import hashlib
import json
import os
import re
import struct
import sys
import tempfile

MIB = 1048576

# GGML 类型值 → (名字, 块内权重数, 每块字节)。出处 llama.cpp f5027fb 的 ggml.h 与 ggml-common.h
GGML_TYPES = {
    0: ("F32", 1, 4), 1: ("F16", 1, 2), 2: ("Q4_0", 32, 18), 3: ("Q4_1", 32, 20), 6: ("Q5_0", 32, 22), 7: ("Q5_1", 32, 24),
    8: ("Q8_0", 32, 34), 10: ("Q2_K", 256, 84), 11: ("Q3_K", 256, 110), 12: ("Q4_K", 256, 144), 13: ("Q5_K", 256, 176),
    14: ("Q6_K", 256, 210), 16: ("IQ2_XXS", 256, 66), 17: ("IQ2_XS", 256, 74), 18: ("IQ3_XXS", 256, 98), 19: ("IQ1_S", 256, 50),
    20: ("IQ4_NL", 32, 18), 21: ("IQ3_S", 256, 110), 22: ("IQ2_S", 256, 82), 23: ("IQ4_XS", 256, 136), 29: ("IQ1_M", 256, 56),
    30: ("BF16", 1, 2), 34: ("TQ1_0", 256, 54), 35: ("TQ2_0", 256, 66), 36: ("IQ2_M", 256, 110),
}
TYPE_BYTES = {v[0]: (v[1], v[2]) for v in GGML_TYPES.values()}       # 名字 → (块内权重数, 每块字节)

# 磁盘上现成的三档（仓库相对路径）
ON_DISK = [
    ("L0", "原厂 unsloth/Qwen3-8B-Q2_K（主配置）", "Qwen3-8B", "build/qwen3-8b/dl/q2_k/Qwen3-8B-Q2_K.gguf"),
    ("I2", "原厂 unsloth/Qwen3-8B-UD-IQ2_M（含 IQ 码本类型）", "Qwen3-8B", "build/qwen3-8b/dl/iq2_m/Qwen3-8B-UD-IQ2_M.gguf"),
    ("4B", "原厂 Qwen3-4B-Instruct-2507-Q4_K_M（嵌入表与 lm_head 绑定）", "Qwen3-4B",
     "chipdoctor/models/Qwen3-4B-Instruct-2507-Q4_K_M.gguf"),
]
# 派生档（方案 §2.1）：在基准档上改哪几组；quantize 是从 Q8_0 重新量化时给 llama-quantize 的参数（类型那串在前）
LADDER = [
    {"id": "L1", "label": "L0，lm_head Q6_K→Q4_K", "base": "L0", "overrides": {"output": "Q4_K"},
     "quantize": "Q2_K --output-tensor-type Q4_K"},
    {"id": "L2", "label": "L1，attn_q 升 Q3_K", "base": "L1", "overrides": {"attn_q": "Q3_K"},
     "quantize": "Q2_K --output-tensor-type Q4_K --tensor-type attn_q=Q3_K"},
    {"id": "L4", "label": "L0，lm_head→Q2_K", "base": "L0", "overrides": {"output": "Q2_K"},
     "quantize": "Q2_K --output-tensor-type Q2_K"},
    {"id": "L5", "label": "层、lm_head、嵌入全 Q2_K", "base": "L4",
     "overrides": {"attn_v": "Q2_K", "attn_output": "Q2_K", "ffn_down": "Q2_K"},
     "quantize": "Q2_K --pure --output-tensor-type Q2_K --token-embedding-type Q2_K"},
]
ORDER = ["L0", "L1", "L2", "L4", "L5", "I2", "4B"]

GGUF_MAGIC = 0x46554747            # 文件里是字节序 "GGUF"，按小端读成 u32 是这个值（大端文件是 0x47475546，本工具不认）
GGUF_MAGIC_BE = 0x47475546
STR, ARR, U32, U64 = 8, 9, 4, 10
SCALAR = {0: 1, 1: 1, 2: 2, 3: 2, 4: 4, 5: 4, 6: 4, 7: 1, 10: 8, 11: 8, 12: 8}
EMBEDDING, LM_HEAD = "token_embd", "output"


class Fail(Exception):
    pass


#------------------------------------------------------------------------------------------
# GGUF 张量目录（v3，小端）。只读头部与张量目录，不读权重
#------------------------------------------------------------------------------------------
def _read(fh, n):
    data = fh.read(n)
    if len(data) != n:
        raise Fail("文件不够长：要读 %d 字节，只读到 %d" % (n, len(data)))
    return data


def _string(fh):
    (n,) = struct.unpack("<Q", _read(fh, 8))
    return _read(fh, n).decode("utf-8", errors="replace")


def _skip_value(fh, vtype):
    if vtype == STR:
        _string(fh)
    elif vtype == ARR:
        (etype,) = struct.unpack("<I", _read(fh, 4))
        (n,) = struct.unpack("<Q", _read(fh, 8))
        if etype == STR:
            for _ in range(n):
                _string(fh)
        elif etype in SCALAR:
            fh.seek(SCALAR[etype] * n, 1)
        else:
            raise Fail("不认识的数组元素类型 %d" % etype)
    elif vtype in SCALAR:
        fh.seek(SCALAR[vtype], 1)
    else:
        raise Fail("不认识的值类型 %d" % vtype)


def read_gguf(path):
    """返回 (alignment, data_start, [(name, dims, wtype, offset)])；dims[0] 是连续维的长度。"""
    tensors = []
    with open(path, "rb") as fh:
        magic, version, n_tensors, n_kv = struct.unpack("<IIQQ", _read(fh, 24))
        if magic == GGUF_MAGIC_BE:
            raise Fail("%s 是大端的 GGUF，本工具只认小端" % path)
        if magic != GGUF_MAGIC:
            raise Fail("%s 不是 GGUF（magic %08x）" % (path, magic))
        if version != 3:
            raise Fail("%s 是 GGUF v%d，本工具只认 v3" % (path, version))
        alignment = 32
        for _ in range(n_kv):
            key = _string(fh)
            (vtype,) = struct.unpack("<I", _read(fh, 4))
            if key == "general.alignment" and vtype in (U32, U64):
                alignment = struct.unpack("<I" if vtype == U32 else "<Q", _read(fh, SCALAR[vtype]))[0]
            else:
                _skip_value(fh, vtype)
        for _ in range(n_tensors):
            name = _string(fh)
            (n_dims,) = struct.unpack("<I", _read(fh, 4))
            dims = struct.unpack("<%dQ" % n_dims, _read(fh, 8 * n_dims))
            wtype, offset = struct.unpack("<IQ", _read(fh, 12))
            tensors.append((name, dims, wtype, offset))
        data_start = (fh.tell() + alignment - 1) // alignment * alignment
    return alignment, data_start, tensors


def group_of(name):
    """张量名 → 张量组：层号抹平、去掉 .weight（blk.3.attn_q.weight → attn_q，token_embd.weight → token_embd）。"""
    m = re.match(r"^blk\.\d+\.(.+?)(\.weight)?$", name)
    if m:
        return m.group(1)
    return name[:-7] if name.endswith(".weight") else name


def type_of(wtype, path, name):
    if wtype not in GGML_TYPES:
        raise Fail("%s：%s 的类型值 %d 不认识" % (path, name, wtype))
    return GGML_TYPES[wtype][0]


def group_bytes(dims, tname, count=1):
    block, size = TYPE_BYTES[tname]
    n = 1
    for d in dims:
        n *= d
    if block > 1 and n % block != 0:
        raise Fail("张量元素数 %d 不是 %s 块大小 %d 的倍数" % (n, tname, block))
    return n // block * size * count


def survey(path):
    """一个 GGUF：按张量组汇总。返回 (groups, file_bytes)；groups 是 {组名: {dims, count, bytes, types}}。"""
    _, _, tensors = read_gguf(path)
    groups = {}
    for name, dims, wtype, _ in tensors:
        g, t = group_of(name), type_of(wtype, path, name)
        if g not in groups:
            groups[g] = {"dims": [int(d) for d in dims], "count": 0, "bytes": 0, "types": {}}
        elif groups[g]["dims"] != [int(d) for d in dims]:
            raise Fail("%s：张量组 %s 里各层的形状不一致（%s 与 %s）" % (path, g, groups[g]["dims"], list(dims)))
        groups[g]["count"] += 1
        groups[g]["bytes"] += group_bytes(dims, t)
        groups[g]["types"][t] = groups[g]["types"].get(t, 0) + 1
    for g in groups.values():
        g["types"] = dict(sorted(g["types"].items()))
    return groups, os.path.getsize(path)


def bpw(groups, skip=()):
    """每权重位数 × 10000（整数），skip 里的组不计。"""
    weights = nbytes = 0
    for name, g in groups.items():
        if name in skip:
            continue
        n = 1
        for d in g["dims"]:
            n *= d
        weights += n * g["count"]
        nbytes += g["bytes"]
    return (nbytes * 8 * 10000 + weights // 2) // weights if weights else 0


def read_bytes(groups, tied):
    """每 token 读取的字节：lm_head 不与嵌入表绑定时是「除嵌入表外的全部 + 嵌入表 1 行」；绑定时整张嵌入表都要读
    （拿嵌入表当 lm_head 算 logits）。"""
    total = 0
    for name, g in groups.items():
        if name == EMBEDDING and not tied:
            if len(g["dims"]) != 2:
                raise Fail("嵌入表的形状不对：%s" % g["dims"])
            total += g["bytes"] // g["dims"][1]        # 1 行
        else:
            total += g["bytes"]
    return total


def derive(base_groups, overrides):
    """派生档的张量组：基准档改掉几组的类型，字节按新类型重算（头部与对齐填充不变）。只改得到整组同一种类型的组。"""
    groups = {}
    for name, g in base_groups.items():
        types = dict(g["types"])
        if name in overrides:
            if len(types) != 1:
                raise Fail("张量组 %s 里各层类型不同（%s），没法整体改成 %s" % (name, list(types), overrides[name]))
            types = {overrides[name]: g["count"]}
        groups[name] = {"dims": list(g["dims"]), "count": g["count"], "bytes": sum(group_bytes(g["dims"], t, c) for t, c in types.items()),
                        "types": types}
    return groups


def tier_entry(tid, label, shape, groups, file_bytes, path, source):
    tied = LM_HEAD not in groups
    return {"id": tid, "label": label, "shape": shape, "tiedEmbedding": tied, "source": source, "file": path,
            "fileBytes": int(file_bytes), "tensorBytes": sum(g["bytes"] for g in groups.values()),
            "readBytes": read_bytes(groups, tied), "bitsPerWeightX10000": bpw(groups),
            "linearBitsPerWeightX10000": bpw(groups, skip=(EMBEDDING, LM_HEAD)),
            "groups": {k: dict(v) for k, v in sorted(groups.items())}}


def dump(obj, path):
    d = os.path.dirname(os.path.abspath(path))
    if d:
        os.makedirs(d, exist_ok=True)
    text = json.dumps(obj, ensure_ascii=False, sort_keys=True, indent=2) + "\n"
    with open(path, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(text)
    return text


def write_table(repo, out_path, tier_dir):
    """生成位宽表：磁盘上有的档读文件；派生档先按基准档算，tier_dir 下有生成好的文件就用文件的。"""
    tiers = {}
    for tid, label, shape, path in ON_DISK:
        full = os.path.join(repo, path)
        if not os.path.isfile(full):
            raise Fail("找不到 %s（L0、I2 由 tools/qwen3_8b_fetch.sh 取回，4B 在 chipdoctor/models/）" % path)
        groups, fbytes = survey(full)
        tiers[tid] = tier_entry(tid, label, shape, groups, fbytes, path, "file")
    for e in LADDER:
        base = tiers[e["base"]]
        groups = derive(base["groups"], e["overrides"])
        fbytes = base["fileBytes"] + sum(groups[k]["bytes"] - base["groups"][k]["bytes"] for k in groups)
        path, source = "", "derived"
        if tier_dir and os.path.isfile(os.path.join(tier_dir, e["id"] + ".gguf")):
            cand = os.path.join(tier_dir, e["id"] + ".gguf")
            groups, fbytes = survey(cand)
            path = os.path.relpath(cand, repo).replace(os.sep, "/")
            source = "file"
        entry = tier_entry(e["id"], e["label"], base["shape"], groups, fbytes, path, source)
        entry["deriveFrom"] = e["base"]
        entry["overrides"] = e["overrides"]
        entry["quantize"] = e["quantize"]
        tiers[e["id"]] = entry
    table = {
        "schema": "qwen3-8b-bitwidth-table/v1",
        "model": "Qwen/Qwen3-8B",
        "plan": "docs/archive/qwen3-8b/deployment-plan.md §2.1",
        "note": "逐张量组的类型与字节。source=file 的档以 GGUF 文件的张量目录为准；source=derived 的档按「基准档 + 改哪几组」"
                "算出来（头部与对齐填充不变），要用 llama-quantize 按 quantize 那一栏生成后复核。"
                "bitsPerWeightX10000 是每权重位数 × 10000；linear 那一项不含嵌入表与 lm_head。"
                "readBytes 是 decode 时每 token 要读的字节（lm_head 与嵌入表绑定的模型要读整张嵌入表）。",
        "types": {name: [block, size] for name, (block, size) in sorted(TYPE_BYTES.items())},
        "tiers": [tiers[t] for t in ORDER if t in tiers],
    }
    text = dump(table, out_path)
    for t in table["tiers"]:
        print("%-3s %-8s 文件 %13d B  每 token 读 %12d B  线性层 %.4f 位/权重  %s%s" % (
            t["id"], t["source"], t["fileBytes"], t["readBytes"], t["linearBitsPerWeightX10000"] / 10000.0, t["label"],
            ("  ← " + t["file"]) if t["file"] else ""))
    print("QWEN3_8B_BITWIDTH TABLE WRITTEN: %s（%d 档，sha256 %s）" % (
        os.path.relpath(out_path, repo).replace(os.sep, "/"), len(table["tiers"]), hashlib.sha256(text.encode("utf-8")).hexdigest()))
    return 0


def close(budget, table, runtime_mib, repo):
    """闭合计算。返回输出字典；与 budget 对不上的地方记在 matchesBudget 里，由调用方决定报不报错。"""
    b = budget["budget"]
    memtotal, os_res = b["memtotalBytes"], b["osReserveBytes"]
    runtime_bytes = int(runtime_mib * MIB + 0.5)
    task_runtime = b["runtimeOverheadBytes"] + b["kvBytes"]
    limit = memtotal - os_res - runtime_bytes
    variants = {v.get("path"): v for v in budget.get("variants", []) if v.get("path")}
    rows = []
    for t in table["tiers"]:
        margin = limit - t["fileBytes"]
        row = {"id": t["id"], "label": t["label"], "source": t["source"], "fileBytes": t["fileBytes"],
               "readBytes": t["readBytes"], "linearBitsPerWeightX10000": t["linearBitsPerWeightX10000"],
               "marginBytes": margin, "marginMiBX10": (10 * margin + MIB // 2) // MIB, "fits": margin >= 0,
               "osReserveMaxBytes": memtotal - t["fileBytes"] - runtime_bytes,
               "budgetVariant": None, "budgetBytes": None, "budgetMarginBytes": None, "matchesBudget": None,
               "fileOnDisk": None}
        v = variants.get(os.path.basename(t["file"])) if t["file"] else None
        if v is not None:
            same = v["bytes"] == t["fileBytes"]
            row["budgetVariant"], row["budgetBytes"] = v["name"], v["bytes"]
            if runtime_bytes == task_runtime:                 # 任务口径下余量也要相等
                row["budgetMarginBytes"] = v["psDdrMarginBytes"]
                same = same and v["psDdrMarginBytes"] == margin
            row["matchesBudget"] = same
        if t["file"]:
            full = os.path.join(repo, t["file"])
            if os.path.isfile(full):
                actual = os.path.getsize(full)
                row["fileOnDisk"] = {"file": t["file"], "bytes": actual, "matches": actual == t["fileBytes"]}
        rows.append(row)
    fitting = [r["id"] for r in rows if r["fits"]]
    return {
        "schema": "qwen3-8b-layout/v1",
        "budget": {"schema": budget.get("schema"), "memtotalBytes": memtotal, "osReserveBytes": os_res,
                   "runtimeOverheadBytes": b["runtimeOverheadBytes"], "kvBytes": b["kvBytes"],
                   "taskRuntimeBytes": task_runtime, "taskRuntimeMiBX10": (10 * task_runtime + MIB // 2) // MIB,
                   "ggufWholeFileLimitBytes": b["ggufWholeFileLimitBytes"]},
        "runtimeMiBX10": int(runtime_mib * 10 + 0.5),
        "runtimeBytes": runtime_bytes,
        "taskCaliber": runtime_bytes == task_runtime,
        "ggufLimitBytes": limit,
        "tiers": rows,
        "largestFitting": fitting[0] if fitting else None,
        "allMatchBudget": all(r["matchesBudget"] in (True, None) for r in rows),
        "allFilesMatch": all(r["fileOnDisk"] is None or r["fileOnDisk"]["matches"] for r in rows),
    }


#------------------------------------------------------------------------------------------
# 自测
#------------------------------------------------------------------------------------------
def selftest():
    n = [0]

    def check(name, cond, detail=""):
        if not cond:
            raise Fail("自测 %s 失败%s" % (name, ("：" + str(detail)) if detail else ""))
        n[0] += 1

    # 合成的 8B 张量组（方案 §2.1 的类型构成；norm 是 F32）
    def grp(rows_, k, t, count):
        return {"dims": [k, rows_], "count": count, "bytes": group_bytes([k, rows_], t, count), "types": {t: count}}

    l0 = {
        "attn_q": grp(4096, 4096, "Q2_K", 36), "attn_k": grp(1024, 4096, "Q2_K", 36), "attn_v": grp(1024, 4096, "Q4_K", 36),
        "attn_output": grp(4096, 4096, "Q3_K", 36), "ffn_gate": grp(12288, 4096, "Q2_K", 36), "ffn_up": grp(12288, 4096, "Q2_K", 36),
        "ffn_down": grp(4096, 12288, "Q3_K", 36), "attn_norm": grp(1, 4096, "F32", 36), "attn_q_norm": grp(1, 128, "F32", 36),
        "attn_k_norm": grp(1, 128, "F32", 36), "ffn_norm": grp(1, 4096, "F32", 36), "output_norm": grp(1, 4096, "F32", 1),
        "token_embd": grp(151936, 4096, "Q2_K", 1), "output": grp(151936, 4096, "Q6_K", 1),
    }
    linear = [k for k in l0 if "norm" not in k and k not in (EMBEDDING, LM_HEAD)]
    l0_file = 3281733440
    check("1 L0 每 token 读取量 = 3,071,575,360", read_bytes(l0, False) == 3071575360, read_bytes(l0, False))
    check("2 L0 线性层读取量 = 2,559,836,160", sum(l0[k]["bytes"] for k in linear) == 2559836160)
    check("3 lm_head（Q6_K）= 510,504,960", l0["output"]["bytes"] == 510504960)
    # 阶梯算术与方案 §2.1 的表逐项相等
    want = {"L1": 3121289024, "L2": 3182630720, "L4": 2975430464, "L5": 2694674240}
    want_read = {"L1": 2911130944, "L2": 2972472640, "L4": 2765272384, "L5": 2484516160}
    bases, files = {"L0": l0}, {"L0": l0_file}
    for e in LADDER:
        g = derive(bases[e["base"]], e["overrides"])
        bases[e["id"]] = g
        f = files[e["base"]] + sum(g[k]["bytes"] - bases[e["base"]][k]["bytes"] for k in g)
        files[e["id"]] = f
        check("4 %s 文件字节 = %d" % (e["id"], want[e["id"]]), f == want[e["id"]], f)
        check("5 %s 每 token 读取量 = %d" % (e["id"], want_read[e["id"]]), read_bytes(g, False) == want_read[e["id"]], read_bytes(g, False))
    # 混类型的组改不了；绑定时整张嵌入表都读
    try:
        derive({"attn_k": {"dims": [1, 256], "count": 2, "bytes": 200, "types": {"Q2_K": 1, "Q3_K": 1}}}, {"attn_k": "Q4_K"})
        mixed_ok = False
    except Fail:
        mixed_ok = True
    check("6 各层类型不同的组不能整体改类型", mixed_ok)
    check("7 绑定时嵌入表整张读", read_bytes(l0, True) == read_bytes(l0, False) + l0["token_embd"]["bytes"] - l0["token_embd"]["bytes"] // 151936)
    check("8 张量名归组", group_of("blk.3.attn_q.weight") == "attn_q" and group_of("token_embd.weight") == EMBEDDING
          and group_of("output_norm.weight") == "output_norm")
    # 两种口径的余量
    memtotal, os_res = 4089446400, 367001600
    task_limit = memtotal - os_res - (314572800 + 80216064)
    check("9 任务口径上限 = 3,327,655,936", task_limit == 3327655936, task_limit)
    check("10 任务口径 L0 余量 = 45,922,496", task_limit - l0_file == 45922496, task_limit - l0_file)
    host_bytes = int(161.6 * MIB + 0.5)
    check("11 主机读数 161.6 MiB = 169,449,882 B", host_bytes == 169449882, host_bytes)
    check("12 主机读数口径 L0 余量 = 271,261,478", memtotal - os_res - host_bytes - l0_file == 271261478)
    # 闭合计算与输出的确定性
    budget = {"schema": "x", "budget": {"memtotalBytes": memtotal, "osReserveBytes": os_res, "runtimeOverheadBytes": 314572800,
                                        "kvBytes": 80216064, "ggufWholeFileLimitBytes": 3327655936},
              "variants": [{"name": "unsloth/Qwen3-8B-Q2_K", "path": "x-Q2_K.gguf", "bytes": l0_file, "psDdrMarginBytes": 45922496}]}
    table = {"tiers": [tier_entry("L0", "", "Qwen3-8B", l0, l0_file, "nope/x-Q2_K.gguf", "file")]}
    r1 = close(budget, table, 376.5, ".")
    check("13 任务口径：L0 放得下、余量与 budget 相等", r1["tiers"][0]["fits"] and r1["tiers"][0]["matchesBudget"] is True)
    check("14 识别为任务口径", r1["taskCaliber"] and r1["largestFitting"] == "L0" and r1["ggufLimitBytes"] == budget["budget"]["ggufWholeFileLimitBytes"])
    r2 = close(budget, table, 161.6, ".")
    check("15 主机口径：余量 271,261,478、不与 budget 比余量", r2["tiers"][0]["marginBytes"] == 271261478
          and r2["tiers"][0]["budgetMarginBytes"] is None and not r2["taskCaliber"])
    r3 = close(budget, table, 376.5 + 60.0, ".")      # 运行时开销再大 60 MiB：L0 就放不下了
    check("16 开销再大 60 MiB 时 L0 放不下", not r3["tiers"][0]["fits"] and r3["largestFitting"] is None)
    with tempfile.TemporaryDirectory() as d:
        p = os.path.join(d, "layout.json")
        t1 = dump(r1, p)
        h1 = hashlib.sha256(open(p, "rb").read()).hexdigest()
        t2 = dump(close(budget, table, 376.5, "."), p)
        h2 = hashlib.sha256(open(p, "rb").read()).hexdigest()
    check("17 连跑两次输出相同", t1 == t2 and h1 == h2)
    check("18 输出里没有时间戳字段、没有浮点数", not re.search(r'"(date|time|timestamp|generated|host)[^"]*"', t1, re.I)
          and not re.search(r"\d+\.\d+", t1), re.search(r"\d+\.\d+", t1))
    print("QWEN3_8B_LAYOUT SELFTEST PASSED: %d 项断言通过" % n[0])
    return 0


def main():
    repo = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    ap = argparse.ArgumentParser(description="内存阶梯闭合器（方案 S3）")
    ap.add_argument("--selftest", action="store_true")
    ap.add_argument("--write-table", default="", metavar="JSON", help="生成位宽表到这个路径")
    ap.add_argument("--tier-dir", default=os.path.join(repo, "build", "qwen3-8b", "tiers"),
                    help="L1–L5 生成后的 GGUF 所在目录（有文件就以文件为准）")
    ap.add_argument("--budget", default=os.path.join(repo, "build", "qwen3-8b", "budget.json"))
    ap.add_argument("--table", default=os.path.join(repo, "docs", "archive", "qwen3-8b", "bitwidth-table.json"))
    ap.add_argument("--runtime-mib", type=float, default=161.6,
                    help="运行时开销（KV＋compute＋output）的 MiB：任务口径 376.5，主机读数 161.6")
    ap.add_argument("--out", default="", help="闭合结果 JSON（不给就只打印）")
    args = ap.parse_args()
    if args.selftest:
        return selftest()
    try:
        if args.write_table:
            return write_table(repo, args.write_table, args.tier_dir)
        with open(args.budget, encoding="utf-8") as fh:
            budget = json.load(fh)
        with open(args.table, encoding="utf-8") as fh:
            table = json.load(fh)
        res = close(budget, table, args.runtime_mib, repo)
        if args.out:
            dump(res, args.out)
        print("运行时开销 %.1f MiB（%d B），%s；权重文件上限 %d B" % (
            args.runtime_mib, res["runtimeBytes"], "任务口径" if res["taskCaliber"] else "主机读数口径", res["ggufLimitBytes"]))
        print("%-3s %-8s %14s %14s %10s  %-4s %13s  %s" % ("档", "来源", "文件 B", "每 token 读 B", "余量 MiB", "放下", "OS 预留上限 B", "与 budget"))
        for r in res["tiers"]:
            print("%-3s %-8s %14d %14d %10.1f  %-4s %13d  %s" % (
                r["id"], r["source"], r["fileBytes"], r["readBytes"], r["marginMiBX10"] / 10.0, "是" if r["fits"] else "否",
                r["osReserveMaxBytes"], {True: "一致", False: "不一致", None: "—"}[r["matchesBudget"]]))
        print("放得下的最大一档：%s" % (res["largestFitting"] or "无"))
        bad = [r["id"] for r in res["tiers"] if r["matchesBudget"] is False] + \
              [r["id"] for r in res["tiers"] if r["fileOnDisk"] and not r["fileOnDisk"]["matches"]]
        if args.out:
            print("结果：%s" % os.path.relpath(args.out, repo).replace(os.sep, "/"))
        if bad:
            print("FAIL: 与 budget.json 或磁盘上的文件对不上的档：%s" % "、".join(bad))
            return 1
        print("QWEN3_8B_LAYOUT PASSED")
        return 0
    except (Fail, OSError, KeyError, ValueError) as exc:
        print("FAIL: %s" % exc)
        return 1


if __name__ == "__main__":
    sys.exit(main())
