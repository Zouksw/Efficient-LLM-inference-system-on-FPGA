#include "qwen_tokenizer.h"

#include <string.h>

static uint32_t rd32(const uint8_t *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) |
           ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

static int fail(char *err, size_t cap, const char *msg) {
    if (err && cap) {
        size_t n = strlen(msg);
        if (n >= cap) n = cap - 1;
        memcpy(err, msg, n);
        err[n] = '\0';
    }
    return -1;
}

static int utf8_next(const uint8_t *s, size_t len, size_t *i,
                     uint32_t *cp, size_t *nbytes) {
    size_t p = *i;
    if (p >= len) return -1;
    uint8_t b0 = s[p];
    if (b0 < 0x80) {
        *cp = b0;
        *nbytes = 1;
        *i = p + 1;
        return 0;
    }
    if ((b0 & 0xE0) == 0xC0 && p + 1 < len) {
        uint8_t b1 = s[p + 1];
        if ((b1 & 0xC0) == 0x80) {
            *cp = ((uint32_t)(b0 & 0x1F) << 6) | (b1 & 0x3F);
            *nbytes = 2;
            *i = p + 2;
            return 0;
        }
    }
    if ((b0 & 0xF0) == 0xE0 && p + 2 < len) {
        uint8_t b1 = s[p + 1], b2 = s[p + 2];
        if ((b1 & 0xC0) == 0x80 && (b2 & 0xC0) == 0x80) {
            *cp = ((uint32_t)(b0 & 0x0F) << 12) |
                  ((uint32_t)(b1 & 0x3F) << 6) | (b2 & 0x3F);
            *nbytes = 3;
            *i = p + 3;
            return 0;
        }
    }
    if ((b0 & 0xF8) == 0xF0 && p + 3 < len) {
        uint8_t b1 = s[p + 1], b2 = s[p + 2], b3 = s[p + 3];
        if ((b1 & 0xC0) == 0x80 && (b2 & 0xC0) == 0x80 &&
            (b3 & 0xC0) == 0x80) {
            *cp = ((uint32_t)(b0 & 0x07) << 18) |
                  ((uint32_t)(b1 & 0x3F) << 12) |
                  ((uint32_t)(b2 & 0x3F) << 6) | (b3 & 0x3F);
            *nbytes = 4;
            *i = p + 4;
            return 0;
        }
    }
    *cp = b0;
    *nbytes = 1;
    *i = p + 1;
    return -1;
}

int qwen_tokenizer_init(qwen_tokenizer *t, const void *blob, size_t len,
                        char *err, size_t err_cap) {
    if (!t) return fail(err, err_cap, "null tokenizer");
    memset(t, 0, sizeof(*t));
    if (!blob || len < 24) return fail(err, err_cap, "blob too small");

    const uint8_t *p = (const uint8_t *)blob;
    if (memcmp(p, "QWTK0001", 8) != 0)
        return fail(err, err_cap, "bad magic");

    uint32_t nt = rd32(p + 8);
    uint32_t nm = rd32(p + 12);
    uint32_t cl = rd32(p + 16);
    if (nt == 0 || nt > 2000000u || nm > 2000000u || cl > (1u << 24))
        return fail(err, err_cap, "bad counts");

    size_t need = 24u;
    size_t toff_bytes = 4u * ((size_t)nt + 1u);
    size_t moff_bytes = 4u * ((size_t)nm + 1u);
    if (toff_bytes > len - need) return fail(err, err_cap, "truncated toff");
    const uint8_t *toff = p + need;
    need += toff_bytes;
    if (moff_bytes > len - need) return fail(err, err_cap, "truncated moff");
    const uint8_t *moff = p + need;
    need += moff_bytes;
    if ((size_t)nt > len - need) return fail(err, err_cap, "truncated types");
    const uint8_t *types = p + need;
    need += nt;

    uint32_t tok_len = rd32(toff + 4u * nt);
    uint32_t mer_len = rd32(moff + 4u * nm);
    if ((size_t)tok_len > len - need)
        return fail(err, err_cap, "truncated token bytes");
    const uint8_t *token_bytes = p + need;
    need += tok_len;
    if ((size_t)mer_len > len - need)
        return fail(err, err_cap, "truncated merge bytes");
    const uint8_t *merge_bytes = p + need;
    need += mer_len;
    if ((size_t)cl > len - need)
        return fail(err, err_cap, "truncated chat template");
    const uint8_t *chat = p + need;
    need += cl;
    if (need != len)
        return fail(err, err_cap, "trailing bytes");

    uint32_t prev = 0;
    for (uint32_t i = 0; i <= nt; ++i) {
        uint32_t v = rd32(toff + 4u * i);
        if (v < prev || v > tok_len)
            return fail(err, err_cap, "bad token offsets");
        prev = v;
    }
    prev = 0;
    for (uint32_t i = 0; i <= nm; ++i) {
        uint32_t v = rd32(moff + 4u * i);
        if (v < prev || v > mer_len)
            return fail(err, err_cap, "bad merge offsets");
        prev = v;
    }

    t->blob = p;
    t->blob_len = len;
    t->n_tokens = nt;
    t->n_merges = nm;
    t->chat_len = cl;
    t->toff = toff;
    t->moff = moff;
    t->types = types;
    t->token_bytes = token_bytes;
    t->merge_bytes = merge_bytes;
    t->chat = chat;

    /* GPT-2 bytes_to_unicode(): build forward and inverse maps. */
    for (int i = 0; i < 0x144; ++i) t->inverse_cp[i] = -1;
    for (int i = 0; i < 256; ++i) t->byte_to_cp[i] = 0;
    int bs[256];
    int cs[256];
    int n = 0;
    for (int b = 0x21; b <= 0x7E; ++b) { bs[n] = b; cs[n] = b; ++n; }
    for (int b = 0xA1; b <= 0xAC; ++b) { bs[n] = b; cs[n] = b; ++n; }
    for (int b = 0xAE; b <= 0xFF; ++b) { bs[n] = b; cs[n] = b; ++n; }
    int present[256] = {0};
    for (int i = 0; i < n; ++i) present[bs[i]] = 1;
    int extra = 0;
    for (int b = 0; b < 256; ++b) {
        if (!present[b]) {
            bs[n] = b;
            cs[n] = 256 + extra++;
            ++n;
        }
    }
    for (int i = 0; i < n; ++i) {
        int b = bs[i];
        int cp = cs[i];
        if (cp < 0x144) t->inverse_cp[cp] = (int16_t)b;
        t->byte_to_cp[b] = (uint32_t)cp;
    }
    return 0;
}

uint32_t qwen_tokenizer_n_tokens(const qwen_tokenizer *t) {
    return t ? t->n_tokens : 0;
}

int qwen_tokenizer_token(const qwen_tokenizer *t, uint32_t id,
                         const uint8_t **ptr, uint32_t *len) {
    if (!t || !ptr || !len || id >= t->n_tokens) return -1;
    uint32_t start = rd32(t->toff + 4u * id);
    uint32_t end = rd32(t->toff + 4u * (id + 1u));
    if (end < start) return -1;
    *ptr = t->token_bytes + start;
    *len = end - start;
    return 0;
}

int qwen_tokenizer_decode_token(const qwen_tokenizer *t, uint32_t id,
                                uint8_t *out, size_t cap) {
    const uint8_t *s = NULL;
    uint32_t len = 0;
    if (!t || !out || qwen_tokenizer_token(t, id, &s, &len) != 0) return -1;

    uint8_t type = t->types[id];
    if (type == 3 || type == 4) { /* control / user-defined: verbatim */
        if (len > cap) return -1;
        memcpy(out, s, len);
        return (int)len;
    }

    size_t o = 0, i = 0;
    while (i < len) {
        uint32_t cp = 0;
        size_t nb = 0;
        size_t at = i;
        (void)utf8_next(s, len, &i, &cp, &nb);
        if (cp < 0x144 && t->inverse_cp[cp] >= 0) {
            if (o >= cap) return -1;
            out[o++] = (uint8_t)t->inverse_cp[cp];
        } else {
            if (nb > cap - o) return -1;
            memcpy(out + o, s + at, nb);
            o += nb;
        }
    }
    return (int)o;
}

int qwen_tokenizer_decode(const qwen_tokenizer *t, const uint32_t *ids,
                          size_t n_ids, uint8_t *out, size_t cap) {
    if (!t || !ids || !out) return -1;
    size_t o = 0;
    for (size_t i = 0; i < n_ids; ++i) {
        if (o > cap) return -1;
        int n = qwen_tokenizer_decode_token(t, ids[i], out + o, cap - o);
        if (n < 0) return -1;
        o += (size_t)n;
    }
    return (int)o;
}

int qwen_tokenizer_find(const qwen_tokenizer *t, const char *text, uint32_t *id) {
    if (!t || !text || !id) return -1;
    size_t n = strlen(text);
    for (uint32_t i = 0; i < t->n_tokens; ++i) {
        const uint8_t *p = NULL;
        uint32_t len = 0;
        if (qwen_tokenizer_token(t, i, &p, &len) != 0) continue;
        if (len == n && memcmp(p, text, n) == 0) {
            *id = i;
            return 0;
        }
    }
    return -1;
}

const char *qwen_tokenizer_chat_template(const qwen_tokenizer *t) {
    return t ? (const char *)t->chat : NULL;
}

uint32_t qwen_tokenizer_chat_template_len(const qwen_tokenizer *t) {
    return t ? t->chat_len : 0;
}

static int utf8_put(uint32_t cp, uint8_t *out, size_t cap) {
    if (cp < 0x80) {
        if (cap < 1) return -1;
        out[0] = (uint8_t)cp;
        return 1;
    }
    if (cp < 0x800) {
        if (cap < 2) return -1;
        out[0] = (uint8_t)(0xC0 | (cp >> 6));
        out[1] = (uint8_t)(0x80 | (cp & 0x3F));
        return 2;
    }
    if (cp < 0x10000) {
        if (cap < 3) return -1;
        out[0] = (uint8_t)(0xE0 | (cp >> 12));
        out[1] = (uint8_t)(0x80 | ((cp >> 6) & 0x3F));
        out[2] = (uint8_t)(0x80 | (cp & 0x3F));
        return 3;
    }
    return -1;
}

int qwen_tokenizer_encode(const qwen_tokenizer *t, const char *text,
                          size_t text_len, uint32_t *ids, size_t cap,
                          uint8_t *scratch, size_t scratch_cap) {
    if (!t || !text || !ids || !scratch) return -1;

    size_t m = 0;
    for (size_t i = 0; i < text_len; ++i) {
        uint32_t cp = t->byte_to_cp[(uint8_t)text[i]];
        int n = utf8_put(cp, scratch + m, scratch_cap - m);
        if (n < 0) return -1;
        m += (size_t)n;
    }

    size_t pos = 0;
    int count = 0;
    while (pos < m) {
        uint32_t best_id = 0;
        size_t best_len = 0;
        int found = 0;
        for (uint32_t id = 0; id < t->n_tokens; ++id) {
            const uint8_t *p = NULL;
            uint32_t len = 0;
            if (qwen_tokenizer_token(t, id, &p, &len) != 0) continue;
            if (len == 0 || len <= best_len || (size_t)len > m - pos) continue;
            if (p[0] != scratch[pos]) continue;
            if (memcmp(p, scratch + pos, len) == 0) {
                best_id = id;
                best_len = len;
                found = 1;
            }
        }
        if (!found) return -1;
        if ((size_t)count >= cap) return -1;
        ids[count++] = best_id;
        pos += best_len;
    }
    return count;
}

static int append_text(const qwen_tokenizer *t, const char *s, size_t n,
                       uint32_t *ids, size_t cap, size_t *count,
                       uint8_t *scratch, size_t scratch_cap) {
    if (*count >= cap) return -1;
    int k = qwen_tokenizer_encode(t, s, n, ids + *count, cap - *count,
                                  scratch, scratch_cap);
    if (k < 0) return -1;
    *count += (size_t)k;
    return 0;
}

int qwen_tokenizer_chat_prompt(const qwen_tokenizer *t, const char *user,
                               size_t user_len, uint32_t *ids, size_t cap,
                               uint8_t *scratch, size_t scratch_cap) {
    if (!t || !user || !ids || !scratch) return -1;
    uint32_t im_start = 0, im_end = 0;
    if (qwen_tokenizer_find(t, "<|im_start|>", &im_start) != 0) return -1;
    if (qwen_tokenizer_find(t, "<|im_end|>", &im_end) != 0) return -1;

    size_t count = 0;
    if (count >= cap) return -1;
    ids[count++] = im_start;
    if (append_text(t, "user\n", 5, ids, cap, &count, scratch, scratch_cap) != 0)
        return -1;
    if (append_text(t, user, user_len, ids, cap, &count, scratch, scratch_cap) != 0)
        return -1;
    if (count >= cap) return -1;
    ids[count++] = im_end;
    if (append_text(t, "\n", 1, ids, cap, &count, scratch, scratch_cap) != 0)
        return -1;
    if (count >= cap) return -1;
    ids[count++] = im_start;
    if (append_text(t, "assistant\n", 10, ids, cap, &count, scratch, scratch_cap) != 0)
        return -1;
    return (int)count;
}

