#ifndef XIL_IO_H
#define XIL_IO_H
/* Minimal stand-in for standalone_v9_5 xil_io.h (host syntax check only). */
#include "xil_types.h"
void Xil_Out32(UINTPTR Addr, u32 Value);
u32  Xil_In32(UINTPTR Addr);
#endif
