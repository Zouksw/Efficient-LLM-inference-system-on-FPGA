#ifndef FF_H
#define FF_H
/* Minimal stand-in for xilffs_v5_6 ff.h, matching the calls used by
 * zcu102_sdk.c (host syntax check only).
 * Real FatFs types: UINT = unsigned int, DWORD/FSIZE_t = unsigned long (u32
 * in a non-exFAT build), FIL/FATFS are opaque structures. */
typedef unsigned int  UINT;
typedef unsigned long DWORD;
typedef DWORD FSIZE_t;

typedef int FRESULT;

#define FR_OK 0
#define FA_READ 0x01
#define FA_OPEN_EXISTING 0x00

typedef struct { unsigned char opaque[64]; } FIL;
typedef struct { unsigned char opaque[64]; } FATFS;

FRESULT f_mount(FATFS *fs, const char *path, unsigned char opt);
FRESULT f_open(FIL *fp, const char *path, unsigned char mode);
FRESULT f_read(FIL *fp, void *buff, UINT btr, UINT *br);
FRESULT f_write(FIL *fp, const void *buff, UINT btw, UINT *bw);
FRESULT f_lseek(FIL *fp, FSIZE_t ofs);
FRESULT f_close(FIL *fp);
#endif
