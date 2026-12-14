#ifndef QWEN_OPS_H
#define QWEN_OPS_H

#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

/* RMSNorm over n elements: out = x * rsqrt(mean(x^2) + eps) * weight. */
void qwen_rmsnorm(float *out, const float *x, const float *weight, int n, float eps);

/* NeoX-style RoPE (half-split pairs) for n_heads x head_dim. */
void qwen_rope(float *x, int n_heads, int head_dim, int pos, float theta);

/* In-place softmax over n elements. */
void qwen_softmax(float *x, int n);

/*
 * One-token causal attention with GQA.
 *   q:       [n_heads][head_dim]
 *   k_cache: [n_kv][ctx][head_dim]
 *   v_cache: [n_kv][ctx][head_dim]
 *   out:     [n_heads][head_dim]
 *   scores:  caller scratch, at least ctx floats
 * Position pos is the newly written slot; scores use 0..pos inclusive.
 */
void qwen_attention_step(float *out, const float *q,
                         const float *k_cache, const float *v_cache,
                         int n_heads, int n_kv, int head_dim, int ctx, int pos,
                         float *scores);

#ifdef __cplusplus
}
#endif

#endif
