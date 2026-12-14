#ifndef QWEN_TOKENIZER_H
#define QWEN_TOKENIZER_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/*
 * Read-only view of qwen3_8b/tokenizer.bin produced by extract_gguf.py.
 *
 * The blob is little-endian and has no alignment padding:
 *   header  : "QWTK0001", n_tokens, n_merges, chat_len, reserved
 *   toff    : (n_tokens + 1) uint32
 *   moff    : (n_merges + 1) uint32
 *   types   : n_tokens bytes
 *   tokens  : concatenated UTF-8 bytes (GPT-2 byte-level alphabet)
 *   merges  : concatenated UTF-8 bytes
 *   chat    : chat template bytes
 */
typedef struct qwen_tokenizer {
    const uint8_t *blob;
    size_t blob_len;
    uint32_t n_tokens;
    uint32_t n_merges;
    uint32_t chat_len;
    const uint8_t *toff;
    const uint8_t *moff;
    const uint8_t *types;
    const uint8_t *token_bytes;
    const uint8_t *merge_bytes;
    const uint8_t *chat;
    int16_t inverse_cp[0x144];
    uint32_t byte_to_cp[256];
} qwen_tokenizer;

/* Returns 0 on success, -1 on malformed/truncated input. */
int qwen_tokenizer_init(qwen_tokenizer *t, const void *blob, size_t len,
                        char *err, size_t err_cap);

uint32_t qwen_tokenizer_n_tokens(const qwen_tokenizer *t);

/* Raw token bytes as stored in the GGUF vocabulary. */
int qwen_tokenizer_token(const qwen_tokenizer *t, uint32_t id,
                         const uint8_t **ptr, uint32_t *len);

/* Decode one token to original bytes (GPT-2 byte-level inverse mapping).
 * Control/special tokens are copied verbatim. Returns bytes written, or -1. */
int qwen_tokenizer_decode_token(const qwen_tokenizer *t, uint32_t id,
                                uint8_t *out, size_t cap);

/* Decode a token sequence. Returns bytes written (may exceed cap), or -1. */
int qwen_tokenizer_decode(const qwen_tokenizer *t, const uint32_t *ids,
                          size_t n_ids, uint8_t *out, size_t cap);

/* Exact raw-token match (special tokens are plain ASCII in the vocab). */
int qwen_tokenizer_find(const qwen_tokenizer *t, const char *text, uint32_t *id);

/* Greedy longest-match encoder over the byte-level alphabet.  This is a
 * correct-format fallback, not the full GPT-2 merge algorithm: it always
 * emits valid vocabulary tokens and round-trips through decode(), but token
 * boundaries may differ from llama.cpp's BPE.  scratch must hold at least
 * 4 * text_len bytes.  Returns token count, or -1. */
int qwen_tokenizer_encode(const qwen_tokenizer *t, const char *text,
                          size_t text_len, uint32_t *ids, size_t cap,
                          uint8_t *scratch, size_t scratch_cap);

/* Build the Qwen3 single-turn chat prefix:
 *   <|im_start|>user\n<user><|im_end|>\n<|im_start|>assistant\n
 * Returns token count, or -1. */
int qwen_tokenizer_chat_prompt(const qwen_tokenizer *t, const char *user,
                               size_t user_len, uint32_t *ids, size_t cap,
                               uint8_t *scratch, size_t scratch_cap);

const char *qwen_tokenizer_chat_template(const qwen_tokenizer *t);
uint32_t qwen_tokenizer_chat_template_len(const qwen_tokenizer *t);

#ifdef __cplusplus
}
#endif

#endif
