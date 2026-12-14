#include "qwen_decoder.h"

#include <math.h>
#include <stdio.h>
#include <string.h>

#include "qwen_ops.h"

static const qwen_tensor_desc_t *find_tensor(const qwen_model *m, const char *name) {
    for (int i = 0; i < m->n_tensors; ++i) {
        if (strcmp(m->tensors[i].name, name) == 0) return &m->tensors[i];
    }
    return NULL;
}

static int fail(char *err, int cap, const char *msg, const char *name) {
    if (err && cap > 0) snprintf(err, (size_t)cap, "%s: %s", msg, name ? name : "?");
    return -1;
}

int qwen_decoder_init(qwen_decoder *d, const qwen_model *m,
                      float *k_cache, float *v_cache, int ctx,
                      char *err, int errcap) {
    if (!d || !m || !m->linear || !m->embed || !m->norm || !k_cache || !v_cache)
        return fail(err, errcap, "bad argument", NULL);
    if (ctx < 1 || ctx > QWEN3_8B_CTX_LEN)
        return fail(err, errcap, "bad ctx", NULL);

    memset(d, 0, sizeof(*d));
    d->model = m;
    d->ctx = ctx;
    d->k_cache = k_cache;
    d->v_cache = v_cache;

    d->token_embd = find_tensor(m, "token_embd.weight");
    d->output = find_tensor(m, "output.weight");
    d->output_norm = find_tensor(m, "output_norm.weight");
    if (!d->token_embd || !d->output || !d->output_norm)
        return fail(err, errcap, "missing top tensor", NULL);
    d->output_norm_data = m->norm(m->user, d->output_norm);
    if (!d->output_norm_data) return fail(err, errcap, "missing output norm", NULL);

    char name[96];
    for (int l = 0; l < QWEN3_8B_N_LAYER; ++l) {
        qwen_layer_weights *w = &d->layers[l];
#define GET(field, suffix)                                                   \
        do {                                                                  \
            snprintf(name, sizeof(name), "blk.%d." suffix, l);                \
            w->field = find_tensor(m, name);                                  \
            if (!w->field) return fail(err, errcap, "missing tensor", name);  \
        } while (0)
        GET(attn_q, "attn_q.weight");
        GET(attn_k, "attn_k.weight");
        GET(attn_v, "attn_v.weight");
        GET(attn_output, "attn_output.weight");
        GET(attn_q_norm, "attn_q_norm.weight");
        GET(attn_k_norm, "attn_k_norm.weight");
        GET(attn_norm, "attn_norm.weight");
        GET(ffn_gate, "ffn_gate.weight");
        GET(ffn_up, "ffn_up.weight");
        GET(ffn_down, "ffn_down.weight");
        GET(ffn_norm, "ffn_norm.weight");
#undef GET
        w->attn_norm_data = m->norm(m->user, w->attn_norm);
        w->ffn_norm_data = m->norm(m->user, w->ffn_norm);
        w->q_norm_data = m->norm(m->user, w->attn_q_norm);
        w->k_norm_data = m->norm(m->user, w->attn_k_norm);
        if (!w->attn_norm_data || !w->ffn_norm_data ||
            !w->q_norm_data || !w->k_norm_data)
            return fail(err, errcap, "missing norm data", name);
    }
    return 0;
}

static float silu(float x) {
    return x / (1.0f + expf(-x));
}

int qwen_decoder_step(qwen_decoder *d, int token, int pos) {
    if (!d || pos < 0 || pos >= d->ctx ||
        token < 0 || token >= QWEN3_8B_VOCAB_SIZE)
        return -1;
    const qwen_model *m = d->model;

    if (m->embed(m->user, d->token_embd, token, d->x, QWEN3_8B_EMBEDDING_LEN) != 0)
        return -2;

    for (int l = 0; l < QWEN3_8B_N_LAYER; ++l) {
        const qwen_layer_weights *w = &d->layers[l];

        qwen_rmsnorm(d->xn, d->x, w->attn_norm_data,
                     QWEN3_8B_EMBEDDING_LEN, QWEN3_8B_RMS_EPS);
        if (m->linear(m->user, w->attn_q, d->xn,
                      QWEN3_8B_EMBEDDING_LEN, QWEN3_8B_EMBEDDING_LEN, d->q) != 0)
            return -3;
        if (m->linear(m->user, w->attn_k, d->xn,
                      QWEN3_8B_EMBEDDING_LEN, QWEN3_8B_KV_DIM, d->k) != 0)
            return -3;
        if (m->linear(m->user, w->attn_v, d->xn,
                      QWEN3_8B_EMBEDDING_LEN, QWEN3_8B_KV_DIM, d->v) != 0)
            return -3;

        for (int h = 0; h < QWEN3_8B_N_HEAD; ++h) {
            float *qh = d->q + h * QWEN3_8B_HEAD_DIM;
            qwen_rmsnorm(qh, qh, w->q_norm_data, QWEN3_8B_HEAD_DIM,
                         QWEN3_8B_RMS_EPS);
        }
        for (int h = 0; h < QWEN3_8B_N_HEAD_KV; ++h) {
            float *kh = d->k + h * QWEN3_8B_HEAD_DIM;
            qwen_rmsnorm(kh, kh, w->k_norm_data, QWEN3_8B_HEAD_DIM,
                         QWEN3_8B_RMS_EPS);
        }

        qwen_rope(d->q, QWEN3_8B_N_HEAD, QWEN3_8B_HEAD_DIM, pos,
                  QWEN3_8B_ROPE_FREQ_BASE);
        qwen_rope(d->k, QWEN3_8B_N_HEAD_KV, QWEN3_8B_HEAD_DIM, pos,
                  QWEN3_8B_ROPE_FREQ_BASE);

        const size_t layer_stride =
            (size_t)QWEN3_8B_N_HEAD_KV * d->ctx * QWEN3_8B_HEAD_DIM;
        float *kl = d->k_cache + (size_t)l * layer_stride;
        float *vl = d->v_cache + (size_t)l * layer_stride;
        for (int h = 0; h < QWEN3_8B_N_HEAD_KV; ++h) {
            const size_t off = ((size_t)h * d->ctx + (size_t)pos) * QWEN3_8B_HEAD_DIM;
            memcpy(kl + off, d->k + h * QWEN3_8B_HEAD_DIM,
                   QWEN3_8B_HEAD_DIM * sizeof(float));
            memcpy(vl + off, d->v + h * QWEN3_8B_HEAD_DIM,
                   QWEN3_8B_HEAD_DIM * sizeof(float));
        }

        qwen_attention_step(d->attn, d->q, kl, vl,
                            QWEN3_8B_N_HEAD, QWEN3_8B_N_HEAD_KV,
                            QWEN3_8B_HEAD_DIM, d->ctx, pos, d->scores);

        if (m->linear(m->user, w->attn_output, d->attn,
                      QWEN3_8B_EMBEDDING_LEN, QWEN3_8B_EMBEDDING_LEN, d->proj) != 0)
            return -4;
        for (int i = 0; i < QWEN3_8B_EMBEDDING_LEN; ++i) d->x[i] += d->proj[i];

        qwen_rmsnorm(d->xn, d->x, w->ffn_norm_data,
                     QWEN3_8B_EMBEDDING_LEN, QWEN3_8B_RMS_EPS);
        if (m->linear(m->user, w->ffn_gate, d->xn,
                      QWEN3_8B_EMBEDDING_LEN, QWEN3_8B_FFN_LEN, d->gate) != 0)
            return -5;
        if (m->linear(m->user, w->ffn_up, d->xn,
                      QWEN3_8B_EMBEDDING_LEN, QWEN3_8B_FFN_LEN, d->up) != 0)
            return -5;
        for (int i = 0; i < QWEN3_8B_FFN_LEN; ++i)
            d->ffn[i] = silu(d->gate[i]) * d->up[i];
        if (m->linear(m->user, w->ffn_down, d->ffn,
                      QWEN3_8B_FFN_LEN, QWEN3_8B_EMBEDDING_LEN, d->proj) != 0)
            return -5;
        for (int i = 0; i < QWEN3_8B_EMBEDDING_LEN; ++i) d->x[i] += d->proj[i];
    }

    qwen_rmsnorm(d->xn, d->x, d->output_norm_data,
                 QWEN3_8B_EMBEDDING_LEN, QWEN3_8B_RMS_EPS);
    if (m->linear(m->user, d->output, d->xn,
                  QWEN3_8B_EMBEDDING_LEN, QWEN3_8B_VOCAB_SIZE, d->logits) != 0)
        return -6;
    return 0;
}

int qwen_argmax(const float *x, int n) {
    if (!x || n <= 0) return -1;
    int best = 0;
    for (int i = 1; i < n; ++i) {
        if (x[i] > x[best]) best = i;
    }
    return best;
}
