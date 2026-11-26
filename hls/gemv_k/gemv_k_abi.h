/* gemv_k_abi.h —— v5 K-quant GEMV 核的寄存器与数据结构 ABI
 *
 * 使用者：HLS 实现（hls/gemv_k/gemv_k_hls.cpp）、ggml-fpga 后端（chipdoctor/ggml-fpga/）、测试平台。
 * 设计出处：docs/archive/qwen3-8b/deployment-plan.md §3.4（通路表与 v5 设计规格）、§3.7（控制面三个出口）。
 *
 * 这里只放常量。偏移都是 AXI-Lite 地址空间内的字节偏移；AXI-Lite 基址由 BD 分配（方案为 0xA000_0000）。
 * 所有多字节数据都是小端，与 Cortex-A53、GGUF 文件一致。
 */
#ifndef GEMV_K_ABI_H
#define GEMV_K_ABI_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define GEMV_K_AXI_BASE       0xA0000000u  /* 方案给的 AXI-Lite 基址；实际以 BD 地址分配为准 */
#define GEMV_K_ID_VALUE       0x474B5635u  /* ASCII "GKV5" */
#define GEMV_K_VERSION_VALUE  0x00010000u  /* 1.0 */

/* ---- 寄存器（32 位，字节偏移） ---- */
#define GEMV_K_REG_ID         0x000  /* ro：恒为 GEMV_K_ID_VALUE */
#define GEMV_K_REG_VERSION    0x004  /* ro */
#define GEMV_K_REG_CTRL       0x008  /* rw */
#define GEMV_K_REG_STATUS     0x00C  /* ro */
#define GEMV_K_REG_EXIT       0x010  /* rw：控制面出口，见 GEMV_K_EXIT_* */
#define GEMV_K_REG_DESC_HEAD  0x014  /* ro：内核已取走的描述符个数（对环大小取模即队首） */
#define GEMV_K_REG_DESC_TAIL  0x018  /* rw：门铃。PS 写入新的队尾序号，内核开始取描述符 */
#define GEMV_K_REG_DONE_CNT   0x01C  /* ro：已完成的描述符数（方案里的 MUL_CNT） */
#define GEMV_K_REG_SYNC_CNT   0x020  /* ro：完成次数（方案里的 SYNC_CNT；每完成一个描述符加一） */
#define GEMV_K_REG_ERR        0x024  /* ro：错误码，见 GEMV_K_ERR_* */
#define GEMV_K_REG_AR_CNT     0x028  /* ro：权重流读地址通道发出的 AR 个数 */
#define GEMV_K_REG_BEAT_CNT   0x02C  /* ro：权重流读回的拍数（128 位一拍） */

/* CTRL 位 */
#define GEMV_K_CTRL_START     0x00000001u  /* 置 1 开始取描述符；写 0 暂停 */
#define GEMV_K_CTRL_RESET     0x00000002u  /* 置 1 软复位（自清零）：清 STATUS 的 DONE/ERROR 与各计数器 */

/* STATUS 位 */
#define GEMV_K_ST_IDLE        0x00000001u  /* 队列空，内核空闲 */
#define GEMV_K_ST_BUSY        0x00000002u  /* 正在处理描述符 */
#define GEMV_K_ST_DONE        0x00000004u  /* 黏滞：至少完成过一个描述符；写 DESC_TAIL 时清除 */
#define GEMV_K_ST_ERROR       0x00000008u  /* 黏滞：出错停机；CTRL_RESET 清除 */

/* 出口 */
#define GEMV_K_EXIT_A         0u  /* DDR 环：PL 经 HP 口自取激活行、自写结果 */
#define GEMV_K_EXIT_B         1u  /* 结果写片上结果 RAM，PS 经 AXI-Lite 读回 */
#define GEMV_K_EXIT_C         2u  /* 对 PL 与 A 相同；差别在 PS 侧是可缓存映射，读写前后自己做缓存维护 */

/* ERR */
#define GEMV_K_ERR_NONE       0u
#define GEMV_K_ERR_TYPE       1u  /* 不支持的权重类型 */
#define GEMV_K_ERR_K          2u  /* K 不是 256 的倍数，或超过 GEMV_K_MAX_K */
#define GEMV_K_ERR_SEGS       3u  /* 段数为 0，或起始项加段数超过段表容量 */
#define GEMV_K_ERR_LEN        4u  /* 段表给出的总字节数与 M × 每行字节数不符 */
#define GEMV_K_ERR_ROWS       5u  /* 出口 B 下行数超过结果 RAM 容量 */
#define GEMV_K_ERR_RESP       6u  /* AXI 读写返回错误响应 */
#define GEMV_K_ERR_FIFO       7u  /* 内部 FIFO 溢出或下溢（调试用） */

/* ---- AXI-Lite 地址空间里的三块存储 ---- */
#define GEMV_K_DESC_RING      0x10000u  /* 描述符环基址 */
#define GEMV_K_DESC_RING_SIZE 16        /* 环内项数（2 的幂） */
#define GEMV_K_DESC_BYTES     32        /* 每项 8 个 32 位字 */
#define GEMV_K_SEG_TABLE      0x20000u  /* 段表基址 */
#define GEMV_K_SEG_COUNT      4096      /* 段表项数 */
#define GEMV_K_SEG_BYTES      16        /* 每项 16 字节 */
#define GEMV_K_RESULT_RAM     0x40000u  /* 出口 B 的结果 RAM 基址 */
#define GEMV_K_RESULT_FLOATS  151936    /* 最多 151,936 个 float（lm_head 全表），594 KiB */
#define GEMV_K_ADDR_SPAN      0x100000u /* AXI-Lite 地址跨度：20 位地址 */

#define GEMV_K_MAX_K          12288     /* 收缩维上限：256 的倍数 */
#define GEMV_K_MAX_ROWS       151936    /* 行数上限 */
#define GEMV_K_Q8K_BLOCK_BYTES 292      /* 一个 Q8_K 块：float d + int8 qs[256] + int16 bsums[16] */

/* ---- 描述符（GEMV_K_DESC_BYTES 字节，按 32 位字） ---- */
#define GEMV_K_D_TYPE         0  /* [7:0] GGML 类型：10=Q2_K 11=Q3_K 12=Q4_K 14=Q6_K */
#define GEMV_K_D_K            1  /* 收缩维：256 的倍数，≤ GEMV_K_MAX_K */
#define GEMV_K_D_ROWS         2  /* 行数 M，≤ GEMV_K_MAX_ROWS */
#define GEMV_K_D_SEGS         3  /* [15:0] 段表起始项，[31:16] 段数 */
#define GEMV_K_D_ACT_LO       4  /* 激活环地址低 32 位：一行 Q8_K，K/256 个块，每块 292 字节 */
#define GEMV_K_D_ACT_HI       5  /* 激活环地址高 32 位 */
#define GEMV_K_D_RES_LO       6  /* 结果环地址低 32 位：M 个 float */
#define GEMV_K_D_RES_HI       7  /* 结果环地址高 32 位 */

/* ---- 段表项（GEMV_K_SEG_BYTES 字节，按 32 位字） ----
 * 段表按顺序拼起来就是「M 行权重」的字节流（GGUF 里行优先、连续）。
 */
#define GEMV_K_S_ADDR_LO      0  /* 物理地址低 32 位 */
#define GEMV_K_S_ADDR_HI      1  /* 物理地址高 32 位 */
#define GEMV_K_S_LEN          2  /* 字节数；除最后一段外都要是 16 的倍数 */
#define GEMV_K_S_RSVD         3  /* 保留，写 0 */

#ifdef __cplusplus
}
#endif

#endif /* GEMV_K_ABI_H */
