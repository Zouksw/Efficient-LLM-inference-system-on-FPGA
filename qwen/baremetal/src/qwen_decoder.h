#ifndef QWEN_DECODER_H
#define QWEN_DECODER_H

#include <stdint.h>

#include "qwen3_8b_config.h"
#include "qwen3_8b_tensors.h"

#ifdef __cplusplus
extern "C" {
#endif

#define QWEN_DECODER_CTX 1024

typedef int (*qwen_linear_fn)(void *user, const qwen_tensor_desc_t *w,
                              const float *x, int n_in, int n_out, float *y);
typedef int (*qwen_embed_fn)(void *user, const qwen_tensor_desc_t *w,
                             int token, float *out, int n);
typedef const float *(*qwen_norm_fn)(void *user, const qwen_tensor_desc_t *w);

typedef struct {
    const qwen_tensor_desc_t *tensors;
    int n_tensors;
    const uint8_t *base;
    qwen_linear_fn linear;
    qwen_embed_fn embed;
    qwen_norm_fn norm;
    void *user;
} qwen_model;

typedef struct {
    const qwen_tensor_desc_t *attn_q, *attn_k, *attn_v, *attn_output;
    const qwen_tensor_desc_t *attn_q_norm, *attn_k_norm, *attn_norm;
    const qwen_tensor_desc_t *ffn_gate, *ffn_up, *ffn_down, *ffn_norm;
    const float *attn_norm_data, *ffn_norm_data;
    const float *q_norm_data, *k_norm_data;
} qwen_layer_weights;

typedef struct {
    const qwen_model *model;
    const qwen_tensor_desc_t *token_embd, *output, *output_norm;
    const float *output_norm_data;
    qwen_layer_weights layers[QWEN3_8B_N_LAYER];

    float *k_cache;
    float *v_cache;
    int ctx;

    float x[QWEN3_8B_EMBEDDING_LEN];
    float xn[QWEN3_8B_EMBEDDING_LEN];
    float q[QWEN3_8B_EMBEDDING_LEN];
    float k[QWEN3_8B_KV_DIM];
    float v[QWEN3_8B_KV_DIM];
    float attn[QWEN3_8B_EMBEDDING_LEN];
    float proj[QWEN3_8B_EMBEDDING_LEN];
    float gate[QWEN3_8B_FFN_LEN];
    float up[QWEN3_8B_FFN_LEN];
    float ffn[QWEN3_8B_FFN_LEN];
    float scores[QWEN_DECODER_CTX];
    float logits[QWEN3_8B_VOCAB_SIZE];
} qwen_decoder;

int qwen_decoder_init(qwen_decoder *d, const qwen_model *m,
                      float *k_cache, float *v_cache, int ctx,
                      char *err, int errcap);
int qwen_decoder_step(qwen_decoder *d, int token, int pos);
int qwen_argmax(const float *x, int n);

#ifdef __cplusplus
}
#endif

#endif /* QWEN_DECODER_H */
