/*
 * Qwen3-8B bare-metal probe.
 *
 * This is the first Q0 milestone for the llama-free Qwen runtime:
 *   - boot from FSBL/PMUFW + Qwen bitstream + this ELF,
 *   - talk to the v5 GEMV AXI-Lite aperture directly,
 *   - read the GKV5 ID and sync counter.
 *
 * It deliberately does not use llama.cpp, Linux, or the EdgeLLM app.
 * Expected output on PS UART0 (115200 8N1):
 *   QWEN_BAREMETAL_PROBE
 *   GEMV_K ID = 0x474b5635
 *   QWEN_PL_ID_OK
 */

#include "platform.h"
#include "xil_io.h"
#include "xil_printf.h"
#include "xil_types.h"

#define QWEN_AXI_BASE      0xA0000000u
#define GEMV_K_REG_ID      0x028u
#define GEMV_K_REG_SYNC    0x078u
#define GEMV_K_ID_VALUE    0x474B5635u

int main(void) {
    init_platform();

    xil_printf("\r\nQWEN_BAREMETAL_PROBE\r\n");
    xil_printf("QWEN_AXI_BASE = 0x%08x\r\n", (unsigned)QWEN_AXI_BASE);

    const u32 id = Xil_In32(QWEN_AXI_BASE + GEMV_K_REG_ID);
    const u32 sync = Xil_In32(QWEN_AXI_BASE + GEMV_K_REG_SYNC);
    xil_printf("GEMV_K ID = 0x%08x\r\n", (unsigned)id);
    xil_printf("GEMV_K SYNC_CNT = %u\r\n", (unsigned)sync);

    if (id == GEMV_K_ID_VALUE) {
        xil_printf("QWEN_PL_ID_OK\r\n");
    } else {
        xil_printf("QWEN_PL_ID_FAIL\r\n");
    }

    cleanup_platform();
    return 0;
}
