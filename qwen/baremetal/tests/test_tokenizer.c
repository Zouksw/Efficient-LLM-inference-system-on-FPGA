#include "qwen_tokenizer.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int failures = 0;

static void check(int cond, const char *what) {
    if (!cond) {
        printf("FAIL %s\n", what);
        ++failures;
    } else {
        printf("OK   %s\n", what);
    }
}

static uint8_t *read_file(const char *path, size_t *len) {
    FILE *f = fopen(path, "rb");
    if (!f) return NULL;
    if (fseek(f, 0, SEEK_END) != 0) { fclose(f); return NULL; }
    long n = ftell(f);
    if (n < 0) { fclose(f); return NULL; }
    rewind(f);
    uint8_t *p = (uint8_t *)malloc((size_t)n);
    if (!p) { fclose(f); return NULL; }
    if (fread(p, 1, (size_t)n, f) != (size_t)n) {
        free(p);
        fclose(f);
        return NULL;
    }
    fclose(f);
    *len = (size_t)n;
    return p;
}

int main(int argc, char **argv) {
    if (argc != 2) {
        printf("usage: %s tokenizer.bin\n", argv[0]);
        return 2;
    }
    size_t len = 0;
    uint8_t *blob = read_file(argv[1], &len);
    if (!blob) {
        printf("FAIL read %s\n", argv[1]);
        return 2;
    }

    qwen_tokenizer tok;
    char err[128] = {0};
    int rc = qwen_tokenizer_init(&tok, blob, len, err, sizeof(err));
    check(rc == 0, "init");
    if (rc != 0) {
        printf("init error: %s\n", err);
        free(blob);
        return 1;
    }

    printf("tokens=%u merges=%u chat_len=%u blob_len=%zu\n",
           tok.n_tokens, tok.n_merges, tok.chat_len, len);
    check(tok.n_tokens == 151936u, "token count");
    check(tok.n_merges == 151387u, "merge count");
    check(tok.chat_len == 4905u, "chat template length");

    uint8_t out[4096];
    int n = qwen_tokenizer_decode_token(&tok, 0, out, sizeof(out));
    check(n == 1 && out[0] == '!', "token 0 is '!'");

    n = qwen_tokenizer_decode_token(&tok, 15, out, sizeof(out));
    check(n == 1 && out[0] == '0', "token 15 is '0'");

    uint32_t space_id = 0;
    check(qwen_tokenizer_find(&tok, "\xC4\xA0", &space_id) == 0, "find space marker");
    n = qwen_tokenizer_decode_token(&tok, space_id, out, sizeof(out));
    check(n == 1 && out[0] == ' ', "space marker decodes to ' '");

    uint32_t hello_id = 0;
    check(qwen_tokenizer_find(&tok, "Hello", &hello_id) == 0, "find Hello");
    n = qwen_tokenizer_decode_token(&tok, hello_id, out, sizeof(out));
    check(n == 5 && memcmp(out, "Hello", 5) == 0, "Hello round trip");

    uint32_t im_start = 0, im_end = 0;
    check(qwen_tokenizer_find(&tok, "<|im_start|>", &im_start) == 0,
          "find <|im_start|>");
    check(qwen_tokenizer_find(&tok, "<|im_end|>", &im_end) == 0,
          "find <|im_end|>");
    printf("im_start=%u im_end=%u\n", im_start, im_end);

    n = qwen_tokenizer_decode_token(&tok, im_start, out, sizeof(out));
    check(n == 12 && memcmp(out, "<|im_start|>", 12) == 0,
          "control token is verbatim");

    uint32_t seq[] = {im_start, hello_id, im_end};
    n = qwen_tokenizer_decode(&tok, seq, 3, out, sizeof(out));
    check(n > 0, "sequence decode");
    if (n > 0) {
        printf("seq[%d]=", n);
        fwrite(out, 1, (size_t)n, stdout);
        printf("\n");
    }

    const char *chat = qwen_tokenizer_chat_template(&tok);
    check(chat != NULL && qwen_tokenizer_chat_template_len(&tok) == 4905u,
          "chat template accessor");
    if (chat) {
        printf("chat[0..31]=");
        fwrite(chat, 1, 32, stdout);
        printf("\n");
    }

    {
        const char *msg = "Hello world";
        uint32_t eids[64];
        uint8_t scratch[256];
        int ne = qwen_tokenizer_encode(&tok, msg, strlen(msg), eids, 64,
                                       scratch, sizeof(scratch));
        check(ne > 0, "greedy encode Hello world");
        if (ne > 0) {
            printf("encoded_tokens=%d:", ne);
            for (int i = 0; i < ne; ++i) printf(" %u", eids[i]);
            printf("\n");
            int nd = qwen_tokenizer_decode(&tok, eids, (size_t)ne, out, sizeof(out));
            check(nd == (int)strlen(msg) && memcmp(out, msg, strlen(msg)) == 0,
                  "encode/decode round trip");
        }
    }

    {
        const char *msg = "\xE4\xBD\xA0\xE5\xA5\xBD"; /* 你好 */
        uint32_t eids[64];
        uint8_t scratch[256];
        int ne = qwen_tokenizer_encode(&tok, msg, strlen(msg), eids, 64,
                                       scratch, sizeof(scratch));
        check(ne > 0, "greedy encode UTF-8");
        if (ne > 0) {
            int nd = qwen_tokenizer_decode(&tok, eids, (size_t)ne, out, sizeof(out));
            check(nd == (int)strlen(msg) && memcmp(out, msg, strlen(msg)) == 0,
                  "UTF-8 round trip");
        }
    }

    {
        const char *user = "Hello";
        uint32_t pids[256];
        uint8_t pscratch[1024];
        const char *expect =
            "<|im_start|>user\nHello<|im_end|>\n<|im_start|>assistant\n";
        int np = qwen_tokenizer_chat_prompt(&tok, user, strlen(user),
                                            pids, 256, pscratch,
                                            sizeof(pscratch));
        check(np > 0, "chat prompt build");
        if (np > 0) {
            int nd = qwen_tokenizer_decode(&tok, pids, (size_t)np, out, sizeof(out));
            check(nd == (int)strlen(expect) &&
                  memcmp(out, expect, strlen(expect)) == 0,
                  "chat prompt round trip");
            printf("chat_prompt[%d]=", nd);
            fwrite(out, 1, (size_t)nd, stdout);
            printf("\n");
        }
    }

    free(blob);
    if (failures == 0) {
        printf("QWEN_TOKENIZER_TEST_OK\n");
        return 0;
    }
    printf("QWEN_TOKENIZER_TEST_FAIL failures=%d\n", failures);
    return 1;
}
