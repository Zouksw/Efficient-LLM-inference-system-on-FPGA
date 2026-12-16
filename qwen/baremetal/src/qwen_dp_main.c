/******************************************************************************
 * qwen_dp_main.c
 *
 * Qwen3-8B bare-metal PS runtime for the EdgeLLM whole-network datapath.
 *
 * What it does
 * ------------
 *   1. mounts the FAT32 SD card and streams the two packed DDR images into
 *      place with 1 MiB chunked reads,
 *   2. tokenises a fixed chat prompt with the existing qwen_tokenizer.c,
 *   3. for every token (prefill and decode) copies the token's fp16 embedding
 *      row into each core's 4096 B staging buffer and hands the token to the
 *      PL through the AXI-Lite control registers,
 *   4. polls the arg-max valid bit, reads the produced token id and repeats.
 *
 * Output is self-describing; a serial capture can be parsed with:
 *
 *   QWEN_RT_BOOT ...
 *   SD_LOAD_OK core0=<bytes> core1=<bytes> ms=<t>
 *   QWEN_RT_LOAD ...
 *   QWEN_RT_STEP n=<i> token=<id> ms=<t>
 *   QWEN_RT_TEXT ...
 *   QWEN_RT_DONE tokens=<n> ms=<t> reason=<eos|limit>
 *   QWEN_RT_FAIL reason=...
 *
 * Address / register facts are documented in qwen/baremetal/docs/ddr-map.md.
 ******************************************************************************/

#include <stdio.h>
#include <string.h>

#include "ff.h"
#include "platform.h"
#include "sleep.h"
#include "xil_cache.h"
#include "xil_io.h"
#include "xil_printf.h"
#include "xil_types.h"
#include "xtime_l.h"

#include "qwen_tokenizer.h"

/* ------------------------------------------------------------------ model */
#define QWEN_VOCAB              151936u
#define QWEN_DIM                4096u
#define QWEN_EOS_TOKEN_ID       151645u   /* <|im_end|>, see qwen3_8b_config.h */
#define QWEN_MAX_GEN_TOKENS     24u

/* --------------------------------------------------------- packed images */
/* Per-core image size from pack_manifest.json: 2,032,594,944 B = 0x7926F000. */
#define QWEN_IMAGE_BYTES        2032594944ULL
/* Core 0 sits at the bottom of DDR_LOW; core 1 lives in DDR_HIGH.  The PS and
 * the PL both use these same 40-bit physical addresses: the PL masters are 40
 * bits wide and the BD maps M00/M01 identity to HP0_DDR_LOW / HP2_DDR_HIGH
 * (there is no 32-bit window or BD offset).  Both macro values are the PS
 * (physical) view, which is also the PL view. */
#define QWEN_CORE0_DDR          0x00000000ULL
#define QWEN_CORE1_DDR          0x800000000ULL

/*
 * Each core keeps a 4096 B token staging buffer at its image base
 * (mmap.vocabTable_addr = 0, tokenIn(4096, 2) = 4096 B).  4096 B is 2048 fp16,
 * i.e. one core-local half of the 4096-wide embedding row.
 */
#define QWEN_STAGE_BYTES        4096u
#define QWEN_EMBED_ROW_BYTES    (QWEN_DIM * 2u)          /* 8192 */
#define QWEN_EMBED_BYTES        (151936ULL * 8192ULL)    /* 1,244,659,712 */

/* ---------------------------------------------------------- SD file names */
/*
 * The platform BSP is built with xilffs use_lfn=1, so the long names work.
 * Keep an 8.3 alias as a fallback for cards prepared with use_lfn=0.
 */
#define FILE_CORE0_LONG  "qwen_core0.bin"
#define FILE_CORE0_83    "QCORE0.BIN"
#define FILE_CORE1_LONG  "qwen_core1.bin"
#define FILE_CORE1_83    "QCORE1.BIN"
#define FILE_EMBED_LONG  "qwen_embed_fp16.bin"
#define FILE_EMBED_83    "QEMBED.BIN"
#define FILE_TOKZ_LONG   "tokenizer.bin"
#define FILE_TOKZ_83     "TOKZ.BIN"

#define TOKENIZER_MAX_BYTES (6u * 1024u * 1024u)
#define LOAD_CHUNK_BYTES    (1024u * 1024u)

/* ------------------------------------------------------------- AXI-Lite */
#define EDGELLM_BASE        ((UINTPTR)0x1000000000ULL)

#define REG_TOKEN           0x00u   /* [15:0] token, 16 vld, 17/18 prefill, 19 decode */
#define REG_STATUS          0x04u   /* [15:0] tokenCnt, [30:16] argMax low 15 bits, 31 vld */
#define REG_ARGMAX_IDX      0x88u   /* [17:0] full arg-max index (vocab 151936) */
#define REG_PREFILL         0x08u   /* read-only  */
#define REG_TEST            0x0Cu   /* RW scratch */
#define REG_DESTTOK         0x10u   /* timer compare */
#define REG_LAYERCNT        0x20u   /* read-only  */
#define REG_CMDSEL          0x24u   /* W: 2 bits, sparse/relu select; 0 for Qwen */
#define REG_MAGIC           0x44u   /* reads 77 */
#define REG_ARGMAX_CLR      0x80u   /* W: 1 clears the latched arg-max */
#define REG_SOFT_RESET      0xC0u   /* W: 1 resets the datapath */

#define TOK_FLAG_PREFILL      0x00030000u
#define TOK_FLAG_PREFILL_LAST 0x00050000u
#define TOK_FLAG_DECODE       0x00090000u
#define TOK_FLAGS_MASK        0x000F0000u
#define STATUS_VLD            0x80000000u
#define STATUS_ARGMAX(v)      (((v) >> 16) & 0x7FFFu)
#define ARGMAX_IDX_MASK       0x3FFFFu   /* 18-bit index for vocab 151936 */
#define STATUS_CNT(v)         ((v) & 0xFFFFu)

#define STEP_TIMEOUT_MS       120000u
#define RESET_SETTLE_US       10000u

/* ---------------------------------------------------------------------- */
static FATFS fatfs;
static FIL emb_fil;                       /* kept open; one row read per step */
static u8 tokz_blob[TOKENIZER_MAX_BYTES] __attribute__((aligned(64)));
static u16 emb_row[QWEN_DIM] __attribute__((aligned(64)));   /* 8192 B */
static u32 prompt_ids[96];
static u8 tokz_scratch[8 * 1024];
static qwen_tokenizer tokenizer;

static u64 t_boot;
static u32 tokz_len;

/* ------------------------------------------------------------------ misc */
static u32 now_ms(void)
{
    XTime t;
    XTime_GetTime(&t);
    return (u32)(((t - t_boot) * 1000u) / (COUNTS_PER_SECOND));
}

static u32 rd_reg(u32 off) { return Xil_In32(EDGELLM_BASE + off); }
static void wr_reg(u32 off, u32 v) { Xil_Out32(EDGELLM_BASE + off, v); }

static int fail(const char *why)
{
    xil_printf("\r\nQWEN_RT_FAIL reason=%s ms=%u\r\n", why, now_ms());
    cleanup_platform();
    return 1;
}

static void halt_forever(void)
{
    for (;;) {
        /* keep the UART quiet; the capture already has the failure marker */
    }
}

/* --------------------------------------------------------------- loading */
static FRESULT open_either(FIL *fp, const char *long_name, const char *short83)
{
    FRESULT fr = f_open(fp, long_name, FA_OPEN_EXISTING | FA_READ);
    if (fr == FR_OK) return fr;
    fr = f_open(fp, short83, FA_OPEN_EXISTING | FA_READ);
    if (fr == FR_OK) {
        xil_printf("open fallback %s\r\n", short83);
    }
    return fr;
}

/*
 * Stream one image straight into DDR.  f_read writes through the cache, so the
 * caller flushes the D-cache before the PL is allowed to read the image.
 */
static int load_image(const char *long_name, const char *short83, u64 dst,
                      u64 expected, u64 *elapsed_ms)
{
    FIL fil;
    FRESULT fr;
    UINT br;
    u64 done = 0;
    XTime t0, t1;

    fr = open_either(&fil, long_name, short83);
    if (fr != FR_OK) {
        xil_printf("open %s failed fr=%d\r\n", long_name, (int)fr);
        return -1;
    }
    if ((u64)f_size(&fil) != expected) {
        xil_printf("size %s = %u, want %u\r\n", long_name,
                   (u32)f_size(&fil), (u32)expected);
        f_close(&fil);
        return -1;
    }

    XTime_GetTime(&t0);
    while (done < expected) {
        UINT want = (UINT)((expected - done) > LOAD_CHUNK_BYTES
                               ? LOAD_CHUNK_BYTES
                               : (expected - done));
        fr = f_read(&fil, (void *)(UINTPTR)(dst + done), want, &br);
        if (fr != FR_OK || br != want) {
            xil_printf("read %s at %u failed fr=%d br=%u\r\n", long_name,
                       (u32)done, (int)fr, (unsigned)br);
            f_close(&fil);
            return -1;
        }
        done += br;
    }
    fr = f_close(&fil);
    XTime_GetTime(&t1);
    *elapsed_ms = (u64)(((t1 - t0) * 1000u) / COUNTS_PER_SECOND);
    if (fr != FR_OK) return -1;
    return 0;
}

/* ------------------------------------------------------------ token step */
/*
 * Byte copy into raw DDR.  A volatile loop keeps the compiler from folding the
 * core-0 destination (address 0x0) into a literal null memcpy() argument.
 */
static void stage_copy(u64 ddr, const void *src, u32 n)
{
    volatile u8 *dst = (volatile u8 *)(UINTPTR)ddr;
    const u8 *s = (const u8 *)src;
    u32 i;
    for (i = 0; i < n; ++i) dst[i] = s[i];
}

static u16 stage_embedding(u32 token)
{
    FRESULT fr;
    UINT br;
    u64 off = (u64)token * QWEN_EMBED_ROW_BYTES;

    fr = f_lseek(&emb_fil, (FSIZE_t)off);
    if (fr != FR_OK) {
        xil_printf("embed seek token=%u off=%x:%x fr=%d\r\n", (unsigned)token,
                   (u32)(off >> 32), (u32)off, (int)fr);
        return 0;
    }
    fr = f_read(&emb_fil, emb_row, QWEN_EMBED_ROW_BYTES, &br);
    if (fr != FR_OK || br != QWEN_EMBED_ROW_BYTES) {
        xil_printf("embed read token=%u fr=%d br=%u\r\n", (unsigned)token,
                   (int)fr, (unsigned)br);
        return 0;
    }

    /* core 0 owns embedding columns [0,2048), core 1 owns [2048,4096) */
    stage_copy(QWEN_CORE0_DDR, emb_row, QWEN_STAGE_BYTES);
    stage_copy(QWEN_CORE1_DDR, (const u8 *)emb_row + QWEN_STAGE_BYTES,
               QWEN_STAGE_BYTES);
    Xil_DCacheFlushRange((INTPTR)QWEN_CORE0_DDR, QWEN_STAGE_BYTES);
    Xil_DCacheFlushRange((INTPTR)QWEN_CORE1_DDR, QWEN_STAGE_BYTES);
    return 1;
}

/* Wait until the status register satisfies (v & mask) == want. */
static int wait_status(u32 mask, u32 want, u32 timeout_ms)
{
    XTime t0, t;
    XTime_GetTime(&t0);
    while (1) {
        if ((rd_reg(REG_STATUS) & mask) == want) return 0;
        XTime_GetTime(&t);
        if ((u64)((t - t0) * 1000u) / COUNTS_PER_SECOND > timeout_ms) return -1;
    }
}

/*
 * Hand one token to the PL.  Order matters:
 *   0x80 <- 1          clear any stale latched arg-max
 *   0x00 <- flags|tok  token valid strobe, tag selects prefill/last/decode
 *
 * The strobe both queues the token index and causes GenMemCmdLenAlign to emit
 * the MM2S command that reads this core's 4096 B staging buffer
 * (DataPath_xN.v: tokenIn address = image base, length 0x1000).  The buffer is
 * therefore captured right after the write; the caller only needs to keep it
 * stable until the token has been accepted, which wait_token_cnt()/wait_argmax()
 * guarantee before the next stage_embedding().
 */
static int issue_token(u32 token, u32 flags)
{
    u32 v;

    if (token >= QWEN_VOCAB) return -1;
    wr_reg(REG_ARGMAX_CLR, 1);
    v = (flags & TOK_FLAGS_MASK) | token;
    wr_reg(REG_TOKEN, v);
    return 0;
}

static int wait_argmax(u32 *token, u32 timeout_ms)
{
    if (wait_status(STATUS_VLD, STATUS_VLD, timeout_ms) != 0) return -1;
    /* The 15-bit legacy field at 0x04[30:16] cannot represent ids >= 32768,
     * so read the full 18-bit index from 0x88 instead. */
    *token = rd_reg(REG_ARGMAX_IDX) & ARGMAX_IDX_MASK;
    return 0;
}

/* tokenCnt is stateGen.status.token: it advances after a token's last layer. */
static int wait_token_cnt(u32 expected)
{
    return wait_status(0xFFFFu, expected & 0xFFFFu, STEP_TIMEOUT_MS);
}

/* --------------------------------------------------------------- payload */
static const char *kPrompt = "Give me a short introduction to FPGA.";

static u8 text[4096];
static u32 text_len;

static void append_piece(u32 token)
{
    u8 piece[256];
    int n = qwen_tokenizer_decode_token(&tokenizer, token, piece, sizeof(piece));
    int i;
    if (n <= 0) return;
    for (i = 0; i < n && text_len + 1 < sizeof(text); ++i) {
        u8 c = piece[i];
        text[text_len++] = (c >= 0x20 && c < 0x7F) || c == '\n' || c == '\t' ? c : '.';
    }
    text[text_len] = '\0';
}

int main(void)
{
    FRESULT fr;
    int n_prompt, i, rc;
    u32 tok = 0, gen = 0;
    u64 ms0 = 0, ms1 = 0;
    u64 ms;

    init_platform();
    XTime_GetTime(&t_boot);

    xil_printf("\r\nQWEN_RT_BOOT\r\n");
    xil_printf("link_base=%s\r\n", "0x79270000");
    xil_printf("core0_ddr=%s core1_ddr=%s\r\n", "0x00000000", "0x800000000");
    xil_printf("axi_base=%s\r\n", "0x1000000000");

    /* AXI-Lite sanity: magic and the RW test register. */
    {
        u32 magic = rd_reg(REG_MAGIC);
        wr_reg(REG_TEST, 0x5A5A1234u);
        u32 echo = rd_reg(REG_TEST);
        xil_printf("magic=%u(0x%x) test=0x%08x\r\n", (unsigned)magic,
                   (unsigned)magic, (unsigned)echo);
        if (magic != 77u || echo != 0x5A5A1234u) {
            xil_printf("QWEN_RT_FAIL reason=axi_probe magic=%u echo=0x%x\r\n",
                       (unsigned)magic, (unsigned)echo);
            halt_forever();
        }
    }

    /* Soft-reset the datapath, leave cmdSel at 0 (Qwen: no sparse relu). */
    wr_reg(REG_CMDSEL, 0);
    wr_reg(REG_SOFT_RESET, 1);
    usleep(RESET_SETTLE_US);

    fr = f_mount(&fatfs, "0:", 0);
    if (fr != FR_OK) {
        xil_printf("QWEN_RT_FAIL reason=fatfs_mount fr=%d\r\n", (int)fr);
        halt_forever();
    }
    xil_printf("sd=mounted\r\n");

    /* ---- packed weights: core 0 and core 1 ------------------------------ */
    rc = load_image(FILE_CORE0_LONG, FILE_CORE0_83, QWEN_CORE0_DDR,
                    QWEN_IMAGE_BYTES, &ms0);
    if (rc != 0) return fail("load_core0");
    rc = load_image(FILE_CORE1_LONG, FILE_CORE1_83, QWEN_CORE1_DDR,
                    QWEN_IMAGE_BYTES, &ms1);
    if (rc != 0) return fail("load_core1");
    Xil_DCacheFlush();   /* both images are consumed by the PL through HP0..3 */

    xil_printf("SD_LOAD_OK core0=%u core1=%u ms=%u\r\n",
               (unsigned)QWEN_IMAGE_BYTES, (unsigned)QWEN_IMAGE_BYTES,
               (unsigned)(ms0 + ms1));

    /* ---- embedding table: opened once, one row read per step ------------- */
    fr = open_either(&emb_fil, FILE_EMBED_LONG, FILE_EMBED_83);
    if (fr != FR_OK) {
        xil_printf("open %s failed fr=%d\r\n", FILE_EMBED_LONG, (int)fr);
        return fail("embed_open");
    }
    if ((u64)f_size(&emb_fil) != QWEN_EMBED_BYTES) {
        xil_printf("embed size=%u want=%u\r\n", (unsigned)f_size(&emb_fil),
                   (unsigned)QWEN_EMBED_BYTES);
        return fail("embed_size");
    }

    /* ---- tokenizer ------------------------------------------------------ */
    {
        FIL tz;
        UINT br = 0;
        UINT tz_size;
        fr = open_either(&tz, FILE_TOKZ_LONG, FILE_TOKZ_83);
        if (fr != FR_OK) {
            xil_printf("open %s failed fr=%d\r\n", FILE_TOKZ_LONG, (int)fr);
            return fail("tokenizer_open");
        }
        tz_size = (UINT)f_size(&tz);
        if (tz_size > TOKENIZER_MAX_BYTES) {
            f_close(&tz);
            return fail("tokenizer_too_big");
        }
        fr = f_read(&tz, tokz_blob, tz_size, &br);
        f_close(&tz);
        if (fr != FR_OK || br != tz_size) return fail("tokenizer_read");
        tokz_len = tz_size;
        {
            char err[64];
            if (qwen_tokenizer_init(&tokenizer, tokz_blob, br, err,
                                    sizeof(err)) != 0) {
                xil_printf("tokenizer: %s\r\n", err);
                return fail("tokenizer_init");
            }
        }
    }

    xil_printf("QWEN_RT_LOAD core0=%u core1=%u embed=%u tokz=%u ms=%u\r\n",
               (unsigned)QWEN_IMAGE_BYTES, (unsigned)QWEN_IMAGE_BYTES,
               (unsigned)QWEN_EMBED_BYTES, (unsigned)tokz_len,
               (unsigned)(ms0 + ms1));

    /* ---- prompt --------------------------------------------------------- */
    n_prompt = qwen_tokenizer_chat_prompt(&tokenizer, kPrompt,
                                          strlen(kPrompt), prompt_ids,
                                          sizeof(prompt_ids) / sizeof(prompt_ids[0]),
                                          tokz_scratch, sizeof(tokz_scratch));
    if (n_prompt <= 0) return fail("tokenize");
    xil_printf("prompt_tokens=%d\r\n", n_prompt);
    for (i = 0; i < n_prompt; ++i) {
        xil_printf("  p[%d]=%u\r\n", i, (unsigned)prompt_ids[i]);
    }

    /* ---- prefill -------------------------------------------------------- */
    {
        XTime tp0, tp1;

        XTime_GetTime(&tp0);

        for (i = 0; i < n_prompt; ++i) {
            u32 flags = (i == n_prompt - 1) ? TOK_FLAG_PREFILL_LAST
                                            : TOK_FLAG_PREFILL;
            if (!stage_embedding(prompt_ids[i])) return fail("stage_prefill");
            if (issue_token(prompt_ids[i], flags) != 0) return fail("issue_prefill");

            /* Do not overwrite the staging buffer until the token is consumed. */
            if (wait_token_cnt((u32)(i + 1)) != 0) {
                xil_printf("timeout tokenCnt after p[%d]\r\n", i);
                return fail("prefill_timeout");
            }
        }

        /* the last prefill token produces the first output token */
        if (wait_argmax(&tok, STEP_TIMEOUT_MS) != 0) return fail("prefill_argmax");

        XTime_GetTime(&tp1);
        ms = (u64)(((tp1 - tp0) * 1000u) / COUNTS_PER_SECOND);
        xil_printf("QWEN_RT_STEP n=0 token=%u ms=%u\r\n", (unsigned)tok,
                   (unsigned)ms);
        append_piece(tok);
        gen = 1;
    }

    /* ---- decode --------------------------------------------------------- */
    while (gen < QWEN_MAX_GEN_TOKENS) {
        XTime ta, tb;
        u32 next;

        if (tok == QWEN_EOS_TOKEN_ID) break;

        if (!stage_embedding(tok)) return fail("stage_decode");
        if (issue_token(tok, TOK_FLAG_DECODE) != 0) return fail("issue_decode");

        XTime_GetTime(&ta);
        if (wait_argmax(&next, STEP_TIMEOUT_MS) != 0) {
            xil_printf("timeout argmax at gen=%u tok=%u\r\n", (unsigned)gen,
                       (unsigned)tok);
            return fail("decode_timeout");
        }
        XTime_GetTime(&tb);
        ms = (u64)(((tb - ta) * 1000u) / COUNTS_PER_SECOND);

        tok = next;
        xil_printf("QWEN_RT_STEP n=%u token=%u ms=%u\r\n", (unsigned)gen,
                   (unsigned)tok, (unsigned)ms);
        append_piece(tok);
        gen++;
    }

    xil_printf("QWEN_RT_TEXT %s\r\n", (const char *)text);
    {
        XTime t;
        XTime_GetTime(&t);
        ms = (u64)(((t - t_boot) * 1000u) / COUNTS_PER_SECOND);
    }
    xil_printf("QWEN_RT_DONE tokens=%u ms=%u reason=%s\r\n", (unsigned)gen,
               (unsigned)ms,
               (tok == QWEN_EOS_TOKEN_ID) ? "eos" : "limit");

    f_close(&emb_fil);
    cleanup_platform();
    return 0;
}
