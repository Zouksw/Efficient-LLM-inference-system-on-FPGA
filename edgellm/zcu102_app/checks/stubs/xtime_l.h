#ifndef XTIME_L_H
#define XTIME_L_H
/* Minimal stand-in for the ZynqMP standalone xtime_l.h (host syntax check).
 * Real BSP: typedef u64 XTime; XTime_GetTime() reads CNTVCT_EL0;
 * COUNTS_PER_SECOND = CPU clock (100 MHz for psu_cortexa53). */
#include "xil_types.h"
typedef u64 XTime;
#ifndef COUNTS_PER_SECOND
#define COUNTS_PER_SECOND 100000000ULL
#endif
void XTime_GetTime(XTime *Xtime_Global);
#endif
