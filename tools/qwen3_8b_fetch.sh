#!/usr/bin/env bash
# qwen3_8b_fetch.sh —— 取回 8B 线要用的模型文件与语料
#
# 用法：
#   bash tools/qwen3_8b_fetch.sh                 # 全部（Q2_K、UD-IQ2_M、Q8_0 参照、WikiText-2 语料）
#   bash tools/qwen3_8b_fetch.sh q2_k corpus     # 只要其中几件
#
# 来源与字节数取自方案（docs/archive/qwen3-8b/deployment-plan.md §2.1、§4.3、§9.3 第 10–11 条）与
# tools/qwen3_8b_facts.json；sha256 取自 Hugging Face 接口里各文件的 LFS 摘要（2026-11-27 查询），
# 与方案里记的前后缀一致（Q2_K 7226e018…a5cf、UD-IQ2_M 1dfd67f3…68b2、语料 ef7edb56…35a11）。
# 这些文件只在被忽略的 build/ 下（2026-11-27 整理时上一份随临时目录删掉了），不入库。
#
# 每个文件放自己的新目录，下完先核对字节数与 sha256，再改成正式文件名；已有的合格文件直接跳过。
# 网络：先走 hf-mirror.com 直连，不通再走 Clash（http://127.0.0.1:7897）访问 huggingface.co。
# 断点续传：没下完的 .part 接着下。环境变量：DL_DIR（默认 build/qwen3-8b/dl）、PROXY（默认 http://127.0.0.1:7897）。

set -euo pipefail

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
dl=${DL_DIR:-$repo/build/qwen3-8b/dl}
proxy=${PROXY:-http://127.0.0.1:7897}
uv_exe=${UV_EXE:-C:/Users/86187/.local/bin/uv.exe}
py() { "$uv_exe" run --frozen --no-sync --project "$repo/hls4ml" python -I -X utf8 "$@"; }

fail() { echo "FAIL: $*" >&2; exit 1; }
note() { echo "[qwen3_8b_fetch] $*"; }

hf=unsloth/Qwen3-8B-GGUF/resolve/main
entries=(
    "q2_k|$hf/Qwen3-8B-Q2_K.gguf|Qwen3-8B-Q2_K.gguf|3281733440|7226e0183d31dca14d81c6f799ada2944be62160b8b7549a70254fba4124a5cf"
    "iq2_m|$hf/Qwen3-8B-UD-IQ2_M.gguf|Qwen3-8B-UD-IQ2_M.gguf|3110897472|1dfd67f311a5a82f57ecc1763b54884066ccf1727c45cbe1a619f85ac96368b2"
    "q8_0|Qwen/Qwen3-8B-GGUF/resolve/main/Qwen3-8B-Q8_0.gguf|Qwen3-8B-Q8_0.gguf|8709518112|408b955510e196121c1c375201744783b5c9a43c7956d73fc78df54c66e883d6"
    "corpus|datasets/ggml-org/ci/resolve/main/wikitext-2-raw-v1.zip|wikitext-2-raw-v1.zip|4721645|ef7edb566e3e2b2d31b29c1fdb0c89a4cc683597484c3dc2517919c615435a11"
)

want=("$@")
[ ${#want[@]} -eq 0 ] && want=(q2_k iq2_m q8_0 corpus)

sha256_of() { sha256sum "$1" | cut -d' ' -f1; }

ok_file() {   # $1 路径  $2 字节数  $3 sha256：已有文件合不合格
    [ -f "$1" ] || return 1
    [ "$(stat -c %s "$1")" = "$2" ] || return 1
    [ "$(sha256_of "$1")" = "$3" ]
}

# 代理在不在线（全局规则：先探测）
proxy_up=0
code=$(curl -x "$proxy" -sS -m 6 -o /dev/null -w '%{http_code}' https://www.gstatic.com/generate_204 2>/dev/null || true)
[ "$code" = 204 ] && proxy_up=1
note "Clash 代理（$proxy）：$([ $proxy_up = 1 ] && echo 在线 || echo 不在线)"

fetch_one() {   # $1 名字  $2 相对路径  $3 文件名  $4 字节数  $5 sha256
    local name=$1 rel=$2 fname=$3 bytes=$4 sha=$5
    local dir=$dl/$name
    local out=$dir/$fname
    mkdir -p "$dir"
    if ok_file "$out" "$bytes" "$sha"; then
        note "[$name] 已有合格文件：${out#$repo/}"
        return 0
    fi
    local urls=("https://hf-mirror.com/$rel" "https://huggingface.co/$rel")
    local url netopt
    for url in "${urls[@]}"; do
        # 镜像站直连；huggingface.co 走 Clash，代理不在线就不试这一条
        netopt=(--noproxy '*')
        case "$url" in
            https://huggingface.co/*)
                [ $proxy_up = 1 ] || continue
                netopt=(-x "$proxy")
                ;;
        esac
        note "[$name] 下载 $url"
        if curl -L -sS --fail --retry 5 --retry-delay 3 -C - "${netopt[@]}" -o "$out.part" "$url"; then
            break
        fi
        note "[$name] 这一条没下完，换下一条"
    done
    [ -f "$out.part" ] || fail "[$name] 一个来源都没下到"
    [ "$(stat -c %s "$out.part")" = "$bytes" ] || fail "[$name] 字节数不对：$(stat -c %s "$out.part")，应为 $bytes"
    local got
    got=$(sha256_of "$out.part")
    [ "$got" = "$sha" ] || { rm -f "$out.part"; fail "[$name] sha256 不对：$got"; }
    mv -f "$out.part" "$out"
    note "[$name] 完成：${out#$repo/}（$bytes B，sha256 $sha）"
}

for e in "${entries[@]}"; do
    IFS='|' read -r name rel fname bytes sha <<< "$e"
    for w in "${want[@]}"; do
        if [ "$w" = "$name" ]; then
            fetch_one "$name" "$rel" "$fname" "$bytes" "$sha"
        fi
    done
done

# 语料解包：压缩包里是 wikitext-2-raw/ 目录，wiki.test.raw 是 Q-G2/Q-G3 用的测试集
# （各脚本默认取 build/qwen3-8b/dl/corpus_raw/wikitext-2-raw/wiki.test.raw）
if [ -f "$dl/corpus/wikitext-2-raw-v1.zip" ]; then
    cdir=$dl/corpus_raw
    if [ ! -f "$cdir/wikitext-2-raw/wiki.test.raw" ]; then
        mkdir -p "$cdir"
        py -m zipfile -e "$dl/corpus/wikitext-2-raw-v1.zip" "$cdir/"
        note "语料已解到 ${cdir#$repo/}：$(ls "$cdir/wikitext-2-raw" | tr '\n' ' ')"
    fi
    test_raw=$cdir/wikitext-2-raw/wiki.test.raw
    tsha=$(sha256_of "$test_raw")
    note "wiki.test.raw：$(stat -c %s "$test_raw") B，sha256 $tsha（方案记 1,290,590 B，173c87a5…7dd08）"
    [ "$(stat -c %s "$test_raw")" = 1290590 ] || fail "wiki.test.raw 字节数不对"
    case "$tsha" in 173c87a5*7dd08) ;; *) fail "wiki.test.raw sha256 与方案记的不符：$tsha" ;; esac
fi

note "QWEN3_8B_FETCH PASSED"
exit 0
