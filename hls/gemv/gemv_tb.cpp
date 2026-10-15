// gemv_tb.cpp —— C 仿真测试平台：确定性伪随机数据 + 精确比对
#include "gemv_int8.hpp"
#include <cstdio>

static const int N = 1024;

int main() {
    static w_t   W[N * N];      // 1MB
    static w_t   x[N];
    static acc_t y[N], y_ref[N];

    // LCG 伪随机（确定性，便于复现）
    unsigned seed = 0x20261005u;
    auto rnd8 = [&]() {
        seed = seed * 1664525u + 1013904223u;
        return (int)(seed >> 24) - 128;          // [-128,127]
    };

    for (int i = 0; i < N * N; i++) W[i] = rnd8();
    for (int i = 0; i < N; i++)     x[i] = rnd8();

    // 黄金参考
    for (int o = 0; o < N; o++) {
        int32_t acc = 0;
        for (int i = 0; i < N; i++)
            acc += (int32_t)W[o * N + i] * (int32_t)x[i];
        y_ref[o] = acc;
    }

    // v3 双端口：W1 = W0 + 16 字节（行内奇偶 128bit 字交错）
    gemv_1024(W, W + 16, x, y);

    int err = 0;
    for (int o = 0; o < N; o++) {
        if (y[o] != y_ref[o]) {
            if (err < 5)
                printf("[FAIL] y[%d]=%d 期望 %d\n", o, (int)y[o], (int)y_ref[o]);
            err++;
        }
    }
    if (err == 0) {
        printf("CSIM PASSED: %dx%d GEMV 全部精确一致\n", N, N);
        return 0;
    }
    printf("CSIM FAILED: %d 处不一致\n", err);
    return 1;
}
