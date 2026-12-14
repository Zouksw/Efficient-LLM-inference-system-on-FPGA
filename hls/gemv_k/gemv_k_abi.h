/* gemv_k_abi.h —— v5 K-quant GEMV 核的寄存器与数据结构 ABI
 *
 * 使用者：HLS 实现（hls/gemv_k/gemv_k_hls.cpp）、ggml-fpga 后端（chipdoctor/ggml-fpga/）、测试平台、板上脚本。
 * 设计出处：docs/archive/qwen3-8b/deployment-plan.md §3.4（通路表与 v5 设计规格）、§3.7（控制面三个出口）。
 *
 * 寄存器与三块存储都在核的 AXI-Lite 从口上（32 位数据、21 位地址，跨度 2 MiB）；从口的基址由 BD 分配
 * （方案为 0xA000_0000）。偏移是 Vitis HLS 综合出来的，hls/gemv_k/gemv_k_regs.h 是工具生成的寄存器表的抄本，
 * run_checks.sh 拿它逐项核对本文件。所有多字节数据都是小端，与 Cortex-A53、GGUF 文件一致。
 */
#ifndef GEMV_K_ABI_H
#define GEMV_K_ABI_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define GEMV_K_AXI_BASE       0xA0000000u  /* 方案给的 AXI-Lite 基址；实际以 BD 地址分配为准 */
#define GEMV_K_ID_VALUE       0x474B5635u  /* ASCII "GKV5" */

/* ---- 寄存器（32 位，从口内的字节偏移） ---- */
#define GEMV_K_REG_CTRL       0x000  /* rw：位 0 START，ro：位 1 DONE、位 2 IDLE、位 3 READY（AP_CTRL_HS） */
#define GEMV_K_REG_GIER       0x004  /* rw：中断总开关（不用） */
#define GEMV_K_REG_IER        0x008  /* rw：中断使能（不用） */
#define GEMV_K_REG_ISR        0x00C  /* rw：中断状态（不用） */
#define GEMV_K_REG_FIRST      0x010  /* rw：队首序号。第 i 个描述符在环的 (FIRST + i) mod 16 号槽里 */
#define GEMV_K_REG_COUNT      0x018  /* rw：本次入队的描述符个数，0..16 */
#define GEMV_K_REG_EXIT       0x020  /* rw：控制面出口，见 GEMV_K_EXIT_*；对本批的全部描述符生效 */
#define GEMV_K_REG_ID         0x028  /* ro：一次启动结束后恒为 GEMV_K_ID_VALUE */
#define GEMV_K_REG_ERR        0x038  /* ro：出错码，见 GEMV_K_ERR_* */
#define GEMV_K_REG_AR_CNT     0x048  /* ro：本批权重流 4 个主口发出的读地址通道事务（AR）总数 */
#define GEMV_K_REG_BEAT_CNT   0x058  /* ro：本批权重流读回的拍数（128 位一拍） */
#define GEMV_K_REG_MUL_CNT    0x068  /* ro：上电以来完成的描述符数（方案里的 MUL_CNT） */
#define GEMV_K_REG_SYNC_CNT   0x078  /* ro：上电以来的启动次数（方案里的 SYNC_CNT） */
#define GEMV_K_REG_DONE_CNT   0x088  /* ro：本批里完成的描述符数 */

#define GEMV_K_CTRL_START     0x00000001u
#define GEMV_K_CTRL_DONE      0x00000002u
#define GEMV_K_CTRL_IDLE      0x00000004u
#define GEMV_K_CTRL_READY     0x00000008u

/* 一次启动的流程（出错码与计数只在启动结束后读才有意义）：
 *   1. 往段表写段（只在权重布局变了的时候写），往描述符环的 (FIRST + i) mod 16 号槽写第 i 个描述符的 8 个字；
 *   2. 写 FIRST、COUNT、EXIT；
 *   3. 往 CTRL 写 START（置 1 后自动清零）；
 *   4. 轮询 CTRL 直到 IDLE 为 1（START 被接受后 IDLE 变 0）；
 *   5. 读 ERR、DONE_CNT；没出错就读结果：出口 A/C 在结果环（RES 地址起 M 个 float），
 *      出口 B 在结果 RAM（每 4 行占一个 128 位字：第 i 行在 RESULT_RAM + 16·(i/4) + 4·(i mod 4) 处）。
 *   出错停机：出错的那个描述符不产生任何总线访问，它后面的也不再处理；DONE_CNT 是出错前完成的个数。
 *   MUL_CNT、SYNC_CNT 是上电以来累计的，不出错也不清零。
 */

/* 出口 */
#define GEMV_K_EXIT_A         0u  /* DDR 环：PL 经环口自取激活行、自写结果 */
#define GEMV_K_EXIT_B         1u  /* 结果留在片上结果 RAM，PS 经 AXI-Lite 读回 */
#define GEMV_K_EXIT_C         2u  /* 对 PL 与 A 相同；差别在 PS 侧是可缓存映射，读写前后自己做缓存维护 */

/* ERR */
#define GEMV_K_ERR_NONE       0u
#define GEMV_K_ERR_TYPE       1u  /* 不支持的权重类型 */
#define GEMV_K_ERR_K          2u  /* K 不是 256 的倍数，或超过 GEMV_K_MAX_K */
#define GEMV_K_ERR_SEGS       3u  /* 段数为 0，或起始项加段数超过段表容量 */
#define GEMV_K_ERR_LEN        4u  /* 段表给出的总字节数与 M × 每行字节数不符；或段地址不是 16 字节对齐；
                                      或除最后一段外有长度不是 16 的倍数 */
#define GEMV_K_ERR_ROWS       5u  /* 行数为 0、超过结果 RAM 容量（151,936），或不是 4 的倍数（三个出口的结果都是 4 行凑一个字） */
#define GEMV_K_ERR_ADDR       6u  /* 激活环或结果环的地址不是 16 字节对齐 */

/* ---- AXI-Lite 从口上的三块存储 ---- */
#define GEMV_K_DESC_RING      0x010000u /* 描述符环基址 */
#define GEMV_K_DESC_RING_SIZE 16        /* 环内项数（2 的幂） */
#define GEMV_K_DESC_BYTES     32        /* 每项 8 个 32 位字 */
#define GEMV_K_SEG_TABLE      0x020000u /* 段表基址 */
#define GEMV_K_SEG_COUNT      4096      /* 段表项数 */
#define GEMV_K_SEG_BYTES      16        /* 每项 16 字节 */
#define GEMV_K_RESULT_RAM     0x100000u /* 结果 RAM 基址（工具要求大数组按 2 的幂对齐，所以不在 0x40000）；出口 B 由 PS 经这里读 */
#define GEMV_K_RESULT_FLOATS  151936    /* 最多 151,936 个 float（lm_head 全表）：4 个 float 占一个 128 位字，共 37,984 个字（607,744 字节） */
#define GEMV_K_ADDR_SPAN      0x200000u /* AXI-Lite 地址跨度：21 位地址 */

#define GEMV_K_MAX_K          12288     /* 收缩维上限：256 的倍数 */
#define GEMV_K_MAX_ROWS       151936    /* 行数上限 */
#define GEMV_K_Q8K_BLOCK_BYTES 292      /* 一个 Q8_K 块：float d + int8 qs[256] + int16 bsums[16] */
#define GEMV_K_ACT_BLOCK_BYTES 304      /* 激活环里一块 Q8_K 占的字节数：19 个 128 位字。块按 16 字节对齐存放，核里就不用再对齐
                                           （前 292 字节是块本身，后 12 字节不读）。PS 每块多写 12 字节，激活行的控制面字节多 4% */

/* ---- 描述符（GEMV_K_DESC_BYTES 字节，按 32 位字） ---- */
#define GEMV_K_D_TYPE         0  /* [7:0] GGML 类型：10=Q2_K 11=Q3_K 12=Q4_K 14=Q6_K */
#define GEMV_K_D_K            1  /* 收缩维：256 的倍数，≤ GEMV_K_MAX_K */
#define GEMV_K_D_ROWS         2  /* 行数 M，≤ GEMV_K_MAX_ROWS */
#define GEMV_K_D_SEGS         3  /* [15:0] 段表起始项，[31:16] 段数 */
#define GEMV_K_D_ACT_LO       4  /* 激活环地址低 32 位：一行 Q8_K，K/256 个块，每块占 GEMV_K_ACT_BLOCK_BYTES 字节（304，16 字节对齐）；地址 16 字节对齐 */
#define GEMV_K_D_ACT_HI       5  /* 激活环地址高 32 位 */
#define GEMV_K_D_RES_LO       6  /* 结果环地址低 32 位：出口 A/C 写 M 个 float；16 字节对齐 */
#define GEMV_K_D_RES_HI       7  /* 结果环地址高 32 位 */

/* ---- 段表项（GEMV_K_SEG_BYTES 字节，按 32 位字）
 * 段表按顺序拼起来就是「M 行权重」的字节流（GGUF 里行优先、连续）。物理地址是 PL 看到的地址（PS DDR 的物理地址）。
 */ 
#define GEMV_K_S_ADDR_LO      0  /* 物理地址低 32 位；16 字节对齐 */
#define GEMV_K_S_ADDR_HI      1  /* 物理地址高 32 位 */
#define GEMV_K_S_LEN          2  /* 字节数；除最后一段外都要是 16 的倍数 */
#define GEMV_K_S_RSVD         3  /* 保留，写 0 */

#ifdef __cplusplus
}
#endif

#endif /* GEMV_K_ABI_H */
