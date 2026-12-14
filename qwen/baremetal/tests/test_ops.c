#include "qwen_ops.h"

#include <math.h>
#include <stdio.h>
#include <string.h>

static int check_close(const char *name, float got, float want, float tol) {
    const float diff = fabsf(got - want);
    if (diff > tol) {
        printf("FAIL %s got=%.8f want=%.8f diff=%.8f\n", name, got, want, diff);
        return 1;
    }
    printf("ok %s got=%.8f\n", name, got);
    return 0;
}

int main(void) {
    int failures = 0;

    {
        const float x[2] = {3.0f, 4.0f};
        const float w[2] = {1.0f, 1.0f};
        float y[2] = {0};
        qwen_rmsnorm(y, x, w, 2, 0.0f);
        const float rstd = 1.0f / sqrtf(12.5f);
        failures += check_close("rmsnorm0", y[0], 3.0f * rstd, 1e-6f);
        failures += check_close("rmsnorm1", y[1], 4.0f * rstd, 1e-6f);
    }

    {
        float x[4] = {1.0f, 2.0f, 3.0f, 4.0f};
        qwen_rope(x, 1, 4, 0, 10000.0f);
        failures += check_close("rope_pos0_0", x[0], 1.0f, 1e-6f);
        failures += check_close("rope_pos0_3", x[3], 4.0f, 1e-6f);
    }

    {
        float x[4] = {1.0f, 2.0f, 3.0f, 4.0f};
        qwen_rope(x, 1, 4, 1, 10000.0f);
        const float c0 = cosf(1.0f);
        const float s0 = sinf(1.0f);
        const float c1 = cosf(0.01f);
        const float s1 = sinf(0.01f);
        failures += check_close("rope1_0", x[0], 1.0f * c0 - 3.0f * s0, 1e-6f);
        failures += check_close("rope1_2", x[2], 1.0f * s0 + 3.0f * c0, 1e-6f);
        failures += check_close("rope1_1", x[1], 2.0f * c1 - 4.0f * s1, 1e-6f);
        failures += check_close("rope1_3", x[3], 2.0f * s1 + 4.0f * c1, 1e-6f);
    }

    {
        float x[3] = {1.0f, 2.0f, 3.0f};
        qwen_softmax(x, 3);
        const float sum = x[0] + x[1] + x[2];
        failures += check_close("softmax_sum", sum, 1.0f, 1e-6f);
        if (!(x[0] < x[1] && x[1] < x[2])) {
            printf("FAIL softmax_order\n");
            ++failures;
        }
    }

    {
        enum { NH = 2, NKV = 1, HD = 2, CTX = 4 };
        float q[NH * HD] = {1.0f, 0.0f, 0.0f, 1.0f};
        float k[NKV * CTX * HD] = {0};
        float v[NKV * CTX * HD] = {0};
        float out[NH * HD] = {0};
        float scores[CTX] = {0};
        k[0] = 1.0f;
        k[1] = 0.0f;
        k[HD + 0] = 0.0f;
        k[HD + 1] = 1.0f;
        v[0] = 10.0f;
        v[1] = 0.0f;
        v[HD + 0] = 0.0f;
        v[HD + 1] = 20.0f;
        qwen_attention_step(out, q, k, v, NH, NKV, HD, CTX, 1, scores);
        const float scale = 1.0f / sqrtf((float)HD);
        const float e0 = expf(1.0f * scale);
        const float e1 = expf(0.0f);
        const float p0 = e0 / (e0 + e1);
        const float p1 = e1 / (e0 + e1);
        failures += check_close("attn_h0_d0", out[0], p0 * 10.0f, 1e-5f);
        failures += check_close("attn_h0_d1", out[1], p1 * 20.0f, 1e-5f);
        failures += check_close("attn_h1_d0", out[2], p1 * 10.0f, 1e-5f);
        failures += check_close("attn_h1_d1", out[3], p0 * 20.0f, 1e-5f);
    }

    if (failures == 0) {
        printf("QWEN_OPS_TEST_OK\n");
        return 0;
    }
    printf("QWEN_OPS_TEST_FAIL failures=%d\n", failures);
    return 1;
}
