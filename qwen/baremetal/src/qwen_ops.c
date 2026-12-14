#include "qwen_ops.h"

#include <math.h>
#include <stddef.h>

void qwen_rmsnorm(float *out, const float *x, const float *weight, int n, float eps) {
    if (!out || !x || !weight || n <= 0) {
        return;
    }
    double ss = 0.0;
    for (int i = 0; i < n; ++i) {
        ss += (double)x[i] * (double)x[i];
    }
    const double mean = ss / (double)n;
    const float rstd = (float)(1.0 / sqrt(mean + (double)eps));
    for (int i = 0; i < n; ++i) {
        out[i] = x[i] * rstd * weight[i];
    }
}

void qwen_rope(float *x, int n_heads, int head_dim, int pos, float theta) {
    if (!x || n_heads <= 0 || head_dim <= 0 || (head_dim & 1) != 0) {
        return;
    }
    const int half = head_dim / 2;
    for (int h = 0; h < n_heads; ++h) {
        float *xh = x + (size_t)h * (size_t)head_dim;
        for (int i = 0; i < half; ++i) {
            const double freq = pow((double)theta, -2.0 * (double)i / (double)head_dim);
            const double angle = (double)pos * freq;
            const float c = (float)cos(angle);
            const float s = (float)sin(angle);
            const float x0 = xh[i];
            const float x1 = xh[i + half];
            xh[i] = x0 * c - x1 * s;
            xh[i + half] = x0 * s + x1 * c;
        }
    }
}

void qwen_softmax(float *x, int n) {
    if (!x || n <= 0) {
        return;
    }
    float mx = x[0];
    for (int i = 1; i < n; ++i) {
        if (x[i] > mx) {
            mx = x[i];
        }
    }
    double sum = 0.0;
    for (int i = 0; i < n; ++i) {
        x[i] = (float)exp((double)(x[i] - mx));
        sum += (double)x[i];
    }
    if (sum == 0.0) {
        return;
    }
    const float inv = (float)(1.0 / sum);
    for (int i = 0; i < n; ++i) {
        x[i] *= inv;
    }
}

void qwen_attention_step(float *out, const float *q,
                         const float *k_cache, const float *v_cache,
                         int n_heads, int n_kv, int head_dim, int ctx, int pos,
                         float *scores) {
    if (!out || !q || !k_cache || !v_cache || !scores) {
        return;
    }
    if (n_heads <= 0 || n_kv <= 0 || head_dim <= 0 || ctx <= 0 || pos < 0 || pos >= ctx) {
        return;
    }
    if (n_heads % n_kv != 0) {
        return;
    }
    const int group = n_heads / n_kv;
    const float scale = 1.0f / sqrtf((float)head_dim);

    for (int h = 0; h < n_heads; ++h) {
        const int kv = h / group;
        const float *qh = q + (size_t)h * (size_t)head_dim;
        const float *kh = k_cache + ((size_t)kv * (size_t)ctx) * (size_t)head_dim;
        const float *vh = v_cache + ((size_t)kv * (size_t)ctx) * (size_t)head_dim;

        for (int t = 0; t <= pos; ++t) {
            const float *kt = kh + (size_t)t * (size_t)head_dim;
            double dot = 0.0;
            for (int d = 0; d < head_dim; ++d) {
                dot += (double)qh[d] * (double)kt[d];
            }
            scores[t] = (float)(dot * (double)scale);
        }
        qwen_softmax(scores, pos + 1);

        float *oh = out + (size_t)h * (size_t)head_dim;
        for (int d = 0; d < head_dim; ++d) {
            double acc = 0.0;
            for (int t = 0; t <= pos; ++t) {
                const float *vt = vh + (size_t)t * (size_t)head_dim;
                acc += (double)scores[t] * (double)vt[d];
            }
            oh[d] = (float)acc;
        }
    }
}
