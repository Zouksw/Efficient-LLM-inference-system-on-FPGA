#ifndef XIL_PRINTF_H
#define XIL_PRINTF_H
/* Minimal stand-in for standalone_v9_5 xil_printf.h (host syntax check only).
 * The real header declares: extern void outbyte(char c); extern char inbyte(void); */
void print(const char *s);
void outbyte(char c);
char inbyte(void);
#endif
