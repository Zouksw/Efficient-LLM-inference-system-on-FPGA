/******************************************************************************
 * zcu102_sdk.c
 *
 * ZCU102 (XCZU9EG) bare-metal PS application for the EdgeLLM LLaMA2-7B AWQ
 * 4-bit datapath.
 *
 * Derived from the KV260 application
 *   build/tmp/repos/llama-fpga/kv260/kv260_sdk.c
 * The application logic, tokenizer, control-register protocol and model
 * sizes are unchanged. Only the platform-specific parts are adapted:
 *
 *   - EDGELLM AXI-Lite aperture is 0x1_0000_0000 (64 KiB), driven by
 *     M_AXI_HPM0_FPD in the ZCU102 block design.
 *   - The PL fetches tokens/weights through HP0..HP3 (128-bit each).
 *   - llama0.bin (2,109,472,768 B) is loaded into high DDR at 0x8_0000_0000.
 *   - llama1.bin (1,915,437,056 B) is loaded into low DDR through the
 *     .region_0 BSS section (see lscript.ld).
 *   - Console is PS UART0 (MIO18/19, 115200 8N1), SD card is PS SD1.
 *
 * Memory map used here (ZCU102 has 4 GiB DDR4, 2 GiB low + 2 GiB high):
 *
 *   0x0000_0000 - 0x7FFF_FFFF  DDR low,  2 GiB : code/data/.region_0
 *   0x8_0000_0000 - 0x8_7FFF_FFFF DDR high, 2 GiB : llama0.bin (raw image)
 *   0x100_0000_0000 - ...+0xFFFF : EdgeLLM AXI-Lite control registers
 *
 * The high-DDR window is mapped Normal-WB by the standalone BSP
 * (translation_table.S, DDR_1_SIZE). No extra MMU setup is required, but the
 * startup probe below verifies it before the 2 GiB file read.
 ******************************************************************************/

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>
#include "platform.h"
#include "xil_printf.h"
#include "xil_types.h"
#include "xil_io.h"
#include "ff.h"
#include "xtime_l.h"
#include "xil_cache.h"
#include "sleep.h"

/* Model image sizes; must match the files on the SD card exactly. */
#define first_bank 2109472768
#define second_bank 1915437056
//#define first_bank 2099970048
//#define second_bank 1905930240

/* EdgeLLM AXI-Lite register aperture (S00_AXIL, M_AXI_HPM0_FPD). */
#define EDGELLM_BASE_ADDR 0x1000000000

/* CRL_APB PL0 reference clock; DIVISOR0=15 gives 99.99 MHz. */
#define PL0_REF_CTRL_ADDR 0xFF5E00C0

/* 1 = run the PL at ~225 MHz as a timing experiment; 0 = keep 300 MHz. */
#define ENABLE_PL_CLK_TEST 0

/* High DDR window used as the llama0.bin staging buffer. */
#define REGION_1_ADDR 0x800000000ULL

/*
 * The KV260 DataPath_xN AddressRemap maps the second flat model bank
 * (llama1.bin) to low DDR 0x36000:
 *
 *   newSecondAddr40 = (addr32 - 0x7DBC0000) + 0x36000
 *
 * The generic .bss layout placed region_0 at 0x34000, shifting every llama1
 * weight by 8 KiB.  The hardware then sampled token 0 (<unk>) repeatedly.
 * Load at the netlist base, not at the C symbol.
 */
#define SECOND_BANK_BASE 0x36000ULL

/*
 * targets -set -filter {name =~ "PSU"}
 * mwr 0xffca0010 0x0
 * mwr 0xff5e0200 0x0100
 * rst -system
 */

/*
 * 1,915,437,056 B (0x722B4000) plus 0x2000 of headroom. Plain .bss (NOBITS),
 * exactly like the KV260 build: the ELF carries no payload and the FSBL zeroes
 * it at boot. lscript.ld places .bss in low DDR and asserts that the image
 * still fits below 0x8000_0000 (high DDR stays reserved for llama0.bin).
 *
 * The actual llama1.bin destination is SECOND_BANK_BASE (0x36000), not
 * &region_0, because the netlist's AddressRemap fixes that base.  The check in
 * main() refuses to boot if a future linker change moves the array away.
 */
char region_0[second_bank + 0x2000] __attribute__((aligned(8192)));

u64 *region_1 = (u64 *)REGION_1_ADDR;

FIL fil;
FATFS fatfs;
FRESULT response;

u32 wr_tot;

XTime tEnd, tCur, tFirst;
u64 tUsed;

#define VOCAB_SIZE 32000

typedef struct {
    char *str;
    int id;
} TokenIndex;

typedef struct {
    char** vocab;
    float* vocab_scores;
    TokenIndex *sorted_vocab;
    int vocab_size;
    unsigned int max_token_length;
    unsigned char byte_pieces[512]; // stores all single-byte strings
} Tokenizer;

char *global_vocab[VOCAB_SIZE];
TokenIndex global_sort_vocab[VOCAB_SIZE];
float global_vocab_scores[VOCAB_SIZE];
char str_buffer[1024];
char vocab_space[177865+32000];
//int prompt_tokens[1024]={1,   518, 25580, 29962, 24948,   592,  1554, 1048, 12537, 14156, 518, 29914, 25580, 29962};
int prompt_tokens[4096];
int num_prompt_tokens = 14;

#define MAX_PROMPT_LEN 2048
#define MAX_DECODE_LEN 1000
#define NUM_TURN 16

char *tokenizer_path = "tkz.bin";
char prompt[MAX_PROMPT_LEN];
char rendered_prompt[4096];

int compare_tokens(const void *a, const void *b);
void build_tokenizer(Tokenizer* t, char* tokenizer_path, int vocab_size);
void free_tokenizer(Tokenizer* t);
int str_lookup(char *str, TokenIndex *sorted_vocab, int vocab_size);
void sort_vocab(Tokenizer* t);
void encode(Tokenizer* t, char *text, int bos, int eos, int *tokens, int *n_tokens);
char* decode(Tokenizer* t, int prev_token, int token);
void safe_printf(char *piece);

/*
 * Verify that the high DDR window is really writable before spending minutes
 * streaming 2 GiB into it. Uses 4 KiB of the .bss area as a scratch buffer so
 * nothing outside region_1 is disturbed; region_1 is then fully overwritten by
 * the llama0.bin read.
 */
static int region1_probe(void)
{
    volatile u64 *p = (volatile u64 *)REGION_1_ADDR;
    const u64 pattern = 0x5a5a0000c3c30000ULL;
    int i;

    for (i = 0; i < 64; i++) {
        p[i] = pattern ^ (u64)i;
    }
    for (i = 0; i < 64; i++) {
        if (p[i] != (pattern ^ (u64)i)) {
            return -1;
        }
    }
    return 0;
}

int main()
{
    init_platform();

    printf("PL0_REF_CTRL=0x%08x\r\n", (unsigned)Xil_In32(PL0_REF_CTRL_ADDR));
#if ENABLE_PL_CLK_TEST
    /*
     * Timing experiment: the 300 MHz build's worst setup path is the
     * szPacker K-scale FIFO at +0.014 ns.  Lower PL0 to 75 MHz (the clk_wiz
     * output follows to ~225 MHz) before touching the PL.  If tokens appear
     * here, the 300 MHz bitstream is failing on that path, not the model.
     */
    {
        u32 v = Xil_In32(PL0_REF_CTRL_ADDR);
        printf("PL0_REF_CTRL before=0x%08x\r\n", (unsigned)v);
        Xil_Out32(PL0_REF_CTRL_ADDR, (v & ~0x3F00u) | (20u << 8));
        sleep(2);
        printf("PL0_REF_CTRL after=0x%08x (PL ~225 MHz)\r\n",
               (unsigned)Xil_In32(PL0_REF_CTRL_ADDR));
    }
#endif

    /*
     * The DataPath_xN AddressRemap expects the second model bank at 0x36000.
     * Verify the staging array covers that absolute window before spending
     * minutes reading 1.9 GiB into it.
     */
    if ((u64)region_0 > SECOND_BANK_BASE ||
        (u64)region_0 + (u64)sizeof(region_0) < SECOND_BANK_BASE + (u64)second_bank) {
        printf("FATAL region_0 [0x%lx,0x%lx) does not cover netlist bank 0x%llx..0x%llx\r\n",
               (u64)region_0, (u64)region_0 + (u64)sizeof(region_0),
               (unsigned long long)SECOND_BANK_BASE,
               (unsigned long long)(SECOND_BANK_BASE + (u64)second_bank));
        return -1;
    }

    /*
     * Use the standard CRLF sequence so the startup message is displayed
     * correctly by serial terminals on every host platform.
     */
    print("Hello World\r\n");
    print("Successfully ran Hello World application\r\n");

    printf("EdgeLLM ZCU102: EDGELLM_BASE_ADDR = 0x%llx\r\n",
           (unsigned long long)EDGELLM_BASE_ADDR);
    printf("region_0: 0x%lx, %d B\r\n", (u64)(region_0), second_bank);
    printf("region_0 stage: 0x%llx, %d B (netlist bank base)\r\n",
           (unsigned long long)SECOND_BANK_BASE, second_bank);
    printf("region_1: 0x%llx, %d B\r\n",
           (unsigned long long)REGION_1_ADDR, first_bank);

    if (region1_probe() != 0) {
        printf("High DDR probe FAILED at 0x%llx\r\n",
               (unsigned long long)REGION_1_ADDR);
        cleanup_platform();
        return -1;
    }
    printf("High DDR probe OK\r\n");

	Xil_Out32(EDGELLM_BASE_ADDR+0x0c, 77);
	u32 ret = Xil_In32(EDGELLM_BASE_ADDR+0x0c);
	printf("%d\n", ret);

	Xil_Out32(EDGELLM_BASE_ADDR+0xC0, 1);
	sleep(1);
	ret = Xil_In32(EDGELLM_BASE_ADDR+0x0c);
	printf("%d\n", ret);
	Xil_Out32(EDGELLM_BASE_ADDR+0x0c, 77);
	ret = Xil_In32(EDGELLM_BASE_ADDR+0x0c);
	printf("%d\n", ret);

	u32 currTk;
	u32 decodeTk;

    response = f_mount(&fatfs, "0:", 0);
    if(response != FR_OK){
    	printf("FATFS Mount Failed!\n");
    	return 0;
    }

    printf("Loading LLama2-7B...\n");
    XTime_GetTime(&tCur);
    response = f_open(&fil, "llama0.bin", FA_OPEN_EXISTING|FA_READ);
    printf("%d\n", response);
    response = f_read(&fil, region_1, first_bank, &wr_tot);
    printf("LOAD0 fr=%d br=%u\n", response, wr_tot);
    if(response != FR_OK || wr_tot != first_bank){
        printf("LOAD_FAIL llama0 fr=%d br=%u want=%d\n", response, wr_tot, first_bank);
        return -1;
    }
    {
        volatile u32 *p = (volatile u32 *)REGION_1_ADDR;
        u64 s = 0;
        u32 n = (u32)(first_bank / 4);
        u32 i;
        printf("BANK0_HEAD %08x %08x %08x %08x\n",
               (unsigned)p[0], (unsigned)p[1], (unsigned)p[2], (unsigned)p[3]);
        for(i = 0; i < n; i++) s += p[i];
        printf("BANK0_SUM %08x\n", (unsigned)(s ^ (s >> 32)));
    }
    response = f_close(&fil);
    printf("%d\n", response);
    XTime_GetTime(&tEnd);
    tUsed = ((tEnd - tCur) * 1000000) / (COUNTS_PER_SECOND);
//    printf("Finish First Bank, %d %d\n", first_bank, wr_tot);
//    printf("Elapsed %ld us\n", tUsed);

    XTime_GetTime(&tCur);
    response = f_open(&fil, "llama1.bin", FA_OPEN_EXISTING|FA_READ);
    printf("%d\n", response);
    response = f_read(&fil, (void *)(UINTPTR)SECOND_BANK_BASE, second_bank, &wr_tot);
    printf("LOAD1 fr=%d br=%u\n", response, wr_tot);
    if(response != FR_OK || wr_tot != second_bank){
        printf("LOAD_FAIL llama1 fr=%d br=%u want=%d\n", response, wr_tot, second_bank);
        return -1;
    }
    {
        volatile u32 *p = (volatile u32 *)SECOND_BANK_BASE;
        u64 s = 0;
        u32 n = (u32)(second_bank / 4);
        u32 i;
        printf("BANK1_HEAD %08x %08x %08x %08x\n",
               (unsigned)p[0], (unsigned)p[1], (unsigned)p[2], (unsigned)p[3]);
        for(i = 0; i < n; i++) s += p[i];
        printf("BANK1_SUM %08x\n", (unsigned)(s ^ (s >> 32)));
    }
    response = f_close(&fil);
    printf("%d\n", response);
    XTime_GetTime(&tEnd);
    tUsed = ((tEnd - tCur) * 1000000) / (COUNTS_PER_SECOND);
//    printf("Finish Second Bank, %d %d\n", second_bank, wr_tot);
//    printf("Elapsed %ld us\n", tUsed);
    printf("Load Finish!\n");

    Xil_DCacheFlush();

    printf("Init tokenizer...\n");
    Tokenizer tokenizer;
    build_tokenizer(&tokenizer, tokenizer_path, VOCAB_SIZE);
    printf("Init Finish!\n");

    sort_vocab(&tokenizer);
    printf("Sort Finish!\n");

    int token_cnt = 0;
    int prev_token = 0;
    for(int t=0;t<NUM_TURN;t++){
    	Xil_Out32(EDGELLM_BASE_ADDR+0xC0, 1);
    	sleep(1);
		ret = Xil_In32(EDGELLM_BASE_ADDR+0x0c);
		printf("%d\n", ret);
		Xil_Out32(EDGELLM_BASE_ADDR+0x0c, 77);
		ret = Xil_In32(EDGELLM_BASE_ADDR+0x0c);
		printf("%d\n", ret);
		printf("Turn: %d, User Prompt:\n", t);

		/*
		 * Read directly from the UART instead of using fgets(). Serial
		 * terminals may send CR, LF, or CRLF when Enter is pressed; treating
		 * either character as a terminator prevents the prompt from blocking.
		 * An empty terminator is skipped, which also consumes the LF left by
		 * a CRLF sequence before the next prompt starts.
		 */
		size_t prompt_len = 0;
		char serial_char;
		while(1){
			serial_char = inbyte();
			if(serial_char == '\r' || serial_char == '\n'){
				if(prompt_len == 0){
					continue;
				}
				break;
			}
			if(prompt_len < MAX_PROMPT_LEN - 1){
				prompt[prompt_len++] = serial_char;
			}
		}
		prompt[prompt_len] = '\0';
		printf("%s\n", prompt);
		sprintf(rendered_prompt, "[INST] %s [/INST]", prompt);

		XTime_GetTime(&tCur);
		encode(&tokenizer, rendered_prompt, 1, 0, prompt_tokens, &num_prompt_tokens);
		XTime_GetTime(&tEnd);
		tUsed = ((tEnd - tCur) * 1000000) / (COUNTS_PER_SECOND);
		long enc_us = (long)tUsed;
		printf("Encoding Process Elapsed %ld us\n", tUsed);
		printf("LLM Response:\n");

		printf("[dbg prompt n=%d]", num_prompt_tokens);
		for(int i=0;i<num_prompt_tokens && i<16;i++) {
			printf(" %d", prompt_tokens[i]);
		}
		printf("\n");

		token_cnt = 0;
		XTime_GetTime(&tCur);
		/*
		 * Prefill write pacing. AxiLiteCtrl pulses io.tokenIndex (a Flow, no
		 * back-pressure) on every 0x00 write, and StateGen / GenCfg /
		 * KvScaleZeroPacker / VecOutBuf each queue it in a 64-deep FIFO that
		 * pops once per completed token (a 32-layer pass). Writing more than
		 * 64 prompt tokens back-to-back overflows those FIFOs silently and
		 * hangs the PL (seen at n=127 on 2026-12-15; n=25/55 worked).
		 * Wait for the token counter (reg04[15:0]) to advance after each
		 * write so at most one token is in flight; supports prompts > 64.
		 */
		for(int i=0;i<num_prompt_tokens;i++) {
			u32 before = Xil_In32(EDGELLM_BASE_ADDR+0x04) & 0xffffu;
			u32 spins = 0;
			token_cnt++;
			if(i == num_prompt_tokens-1)
				Xil_Out32(EDGELLM_BASE_ADDR, 0x00050000+prompt_tokens[i]);
			else
				Xil_Out32(EDGELLM_BASE_ADDR, 0x00030000+prompt_tokens[i]);
			while((((Xil_In32(EDGELLM_BASE_ADDR+0x04)) & 0xffffu) == before) && spins < 200000000u) {
				spins++;
			}
			if(spins >= 200000000u) {
				printf("[warn] prefill token %d timeout: tokenCnt=%u\r\n",
				       i, (unsigned)(Xil_In32(EDGELLM_BASE_ADDR+0x04) & 0xffffu));
				break;
			}
		}

		currTk = 0;
		prev_token = 0;
		/*
		 * Abort a failed generation after 20 consecutive <unk> tokens.
		 * This keeps the application responsive and allows the next
		 * conversation turn to start instead of decoding until the limit.
		 */
		int consecutive_unk = 0;
		u32 maxLayer = 0;
		for(int i=0;i<MAX_DECODE_LEN;i++){
			while(((currTk>>31) & 0x01) != 1){
				currTk = Xil_In32(EDGELLM_BASE_ADDR+0x04);
				{
					u32 lc = Xil_In32(EDGELLM_BASE_ADDR+0x20) & 0xff;
					if(lc > maxLayer) maxLayer = lc;
				}
			}
			if(i == 0){
				XTime_GetTime(&tFirst);
			}
			decodeTk = (currTk>>16) & 0x7fff;
			if(i == 0){
				printf("[dbg first reg04=0x%08x layerCnt=%u maxLayer=%u prefill=%u decodeTk=%u]\n",
				       (unsigned)currTk,
				       (unsigned)(Xil_In32(EDGELLM_BASE_ADDR+0x20) & 0xff),
				       (unsigned)maxLayer,
				       (unsigned)(Xil_In32(EDGELLM_BASE_ADDR+0x08) & 1),
				       (unsigned)decodeTk);
				printf("[dbg logits %04x %04x %04x %04x argmax=%04x]\n",
				       (unsigned)(Xil_In32(EDGELLM_BASE_ADDR+0x28) & 0xffff),
				       (unsigned)(Xil_In32(EDGELLM_BASE_ADDR+0x2c) & 0xffff),
				       (unsigned)(Xil_In32(EDGELLM_BASE_ADDR+0x30) & 0xffff),
				       (unsigned)(Xil_In32(EDGELLM_BASE_ADDR+0x34) & 0xffff),
				       (unsigned)(Xil_In32(EDGELLM_BASE_ADDR+0x38) & 0xffff));
			}
			token_cnt++;
			Xil_Out32(EDGELLM_BASE_ADDR, 0x00090000+decodeTk);
			Xil_Out32(EDGELLM_BASE_ADDR+0x80, 1);
			currTk = 0;
			char *piece = decode(&tokenizer, prev_token, decodeTk);
			safe_printf(piece);
			if(decodeTk == 0){
				consecutive_unk++;
			}else{
				consecutive_unk = 0;
			}
			if(consecutive_unk == 20){
				break;
			}
			if(decodeTk == 2){
				break;
			}
			prev_token = decodeTk;
		}
		XTime_GetTime(&tEnd);
		tUsed = ((tEnd - tCur) * 1000000) / (COUNTS_PER_SECOND);

		float ps_tps = 1000000.0 / ((float)(tUsed) / token_cnt);
		printf("\nElapsed PS %ld us, tps %f, total token: %d\n", tUsed, ps_tps, token_cnt);
		{
			/* Split wall-clock time: encode (tokenizer), prefill (prompt feed
			 * until first generated token ready), decode (remaining tokens). */
			u64 tPre = ((tFirst - tCur) * 1000000) / (COUNTS_PER_SECOND);
			u64 tDec = ((tEnd - tFirst) * 1000000) / (COUNTS_PER_SECOND);
			int gen_cnt = token_cnt - num_prompt_tokens;
			int dec_steps = (gen_cnt > 1) ? (gen_cnt - 1) : 0;
			float pre_tps = (tPre > 0) ? (1000000.0 * (float)num_prompt_tokens / (float)tPre) : 0.0f;
			float dec_tps = (tDec > 0 && dec_steps > 0) ? (1000000.0 * (float)dec_steps / (float)tDec) : 0.0f;
			printf("[timing] encode_us=%ld prefill_us=%ld decode_us=%ld prompt_tokens=%d gen_tokens=%d decode_steps=%d prefill_tps=%.3f decode_tps=%.3f\n",
			       enc_us, (long)tPre, (long)tDec, num_prompt_tokens, gen_cnt, dec_steps, pre_tps, dec_tps);
		}
		printf("Finish Decoding!\n");
		sleep(1);
    }

    free_tokenizer(&tokenizer);
    cleanup_platform();
    return 0;
}


int compare_tokens(const void *a, const void *b) {
    return strcmp(((TokenIndex*)a)->str, ((TokenIndex*)b)->str);
}

void build_tokenizer(Tokenizer* t, char* tokenizer_path, int vocab_size) {
    t->vocab_size = vocab_size;
    t->vocab = global_vocab;
    t->vocab_scores = global_vocab_scores;
    t->sorted_vocab = global_sort_vocab;

    for (int i = 0; i < 256; i++) {
        t->byte_pieces[i * 2] = (unsigned char)i;
        t->byte_pieces[i * 2 + 1] = '\0';
    }

    // FATFS structures and variables
    UINT read_tot;         // Variable to store the actual bytes read
    UINT current_offset = 0; // Track the current position in the file

    // Open the file with read access
    response = f_open(&fil, tokenizer_path, FA_OPEN_EXISTING | FA_READ);
    if (response != FR_OK) {
        printf("Couldn't open file %s, error code: %d\n", tokenizer_path, response);
        exit(EXIT_FAILURE);
    }

    // Read max_token_length
    response = f_read(&fil, &t->max_token_length, sizeof(int), &read_tot);
    if (response != FR_OK || read_tot != sizeof(int)) {
        printf("Failed to read max_token_length\n");
        f_close(&fil);
        exit(EXIT_FAILURE);
    }
    current_offset += sizeof(int); // Move file pointer forward by size of int

    int len;
    int vocab_space_index = 0;
    for (int i = 0; i < vocab_size; i++) {

        // Move file pointer to current offset before each read
        response = f_lseek(&fil, current_offset);
        if (response != FR_OK) {
            printf("Failed to seek to vocab_scores offset\n");
            f_close(&fil);
            exit(EXIT_FAILURE);
        }

        // Read vocab_scores
        response = f_read(&fil, t->vocab_scores + i, sizeof(float), &read_tot);
        if (response != FR_OK || read_tot != sizeof(float)) {
            printf("Failed to read vocab_scores\n");
            f_close(&fil);
            exit(EXIT_FAILURE);
        }
        current_offset += sizeof(float); // Update offset

        // Move file pointer to current offset before each read
        response = f_lseek(&fil, current_offset);
        if (response != FR_OK) {
            printf("Failed to seek to vocab length offset\n");
            f_close(&fil);
            exit(EXIT_FAILURE);
        }

        // Read length of the vocab word
        response = f_read(&fil, &len, sizeof(int), &read_tot);
        if (response != FR_OK || read_tot != sizeof(int)) {
            printf("Failed to read vocab length\n");
            f_close(&fil);
            exit(EXIT_FAILURE);
        }
        current_offset += sizeof(int); // Update offset

        // Allocate memory for vocab word and read the word itself
        // t->vocab[i] = (char *)malloc(len + 1);

        t->vocab[i] = vocab_space + vocab_space_index;
        vocab_space_index += len + 1;

        if (!t->vocab[i]) {
            printf("Memory allocation failed for vocab %d\n", i);
            f_close(&fil);
            exit(EXIT_FAILURE);
        }

        // Move file pointer to current offset before each read
        response = f_lseek(&fil, current_offset);
        if (response != FR_OK) {
            printf("Failed to seek to vocab word offset\n");
            f_close(&fil);
            exit(EXIT_FAILURE);
        }

        // Read the actual vocab word
        response = f_read(&fil, t->vocab[i], len, &read_tot);
        if (response != FR_OK || read_tot != len) {
            printf("Failed to read vocab word\n");
            f_close(&fil);
            exit(EXIT_FAILURE);
        }
        t->vocab[i][len] = '\0'; // Add the string terminating character
        current_offset += len; // Update offset
    }

    // Close the file
    response = f_close(&fil);
    if (response != FR_OK) {
        printf("Failed to close the file, error code: %d\n", response);
        exit(EXIT_FAILURE);
    }
}


void free_tokenizer(Tokenizer* t) {
    /* Vocab strings live in the static vocab_space, not on the heap. */
    (void)t;
}

int str_lookup(char *str, TokenIndex *sorted_vocab, int vocab_size) {
    // efficiently find the perfect match for str, return its index or -1 if not found
    TokenIndex tok = { .str = str }; // acts as the key to search for
    TokenIndex *res = bsearch(&tok, sorted_vocab, vocab_size, sizeof(TokenIndex), compare_tokens);
    return res != NULL ? res->id : -1;
}

void sort_vocab(Tokenizer* t) {
    for (int i = 0; i < t->vocab_size; i++) {
        t->sorted_vocab[i].str = t->vocab[i];
        t->sorted_vocab[i].id = i;
    }
    qsort(t->sorted_vocab, t->vocab_size, sizeof(TokenIndex), compare_tokens);
}

void encode(Tokenizer* t, char *text, int bos, int eos, int *tokens, int *n_tokens) {
    // encode the string text (input) into an upper-bound preallocated tokens[] array
    // bos != 0 means prepend the BOS token (=1), eos != 0 means append the EOS token (=2)
    if (text == NULL) {
    	printf("cannot encode NULL text\n");
    	exit(EXIT_FAILURE);
    }

    // create a temporary buffer that will store merge candidates of always two consecutive tokens
    // *2 for concat, +1 for null terminator +2 for UTF8 (in case max_token_length is 1)
    size_t str_len = 0;

    // start at 0 tokens
    *n_tokens = 0;

    // add optional BOS (=1) token, if desired
    if (bos) tokens[(*n_tokens)++] = 1;

    // add_dummy_prefix is true by default
    // so prepend a dummy prefix token to the input string, but only if text != ""
    // TODO: pretty sure this isn't correct in the general case but I don't have the
    // energy to read more of the sentencepiece code to figure out what it's doing
    if (text[0] != '\0') {
        int dummy_prefix = str_lookup(" ", t->sorted_vocab, t->vocab_size);
        tokens[(*n_tokens)++] = dummy_prefix;
    }

    // Okay UTF-8 time. This will get messy. Here is the reference from Wikipedia:
    // Code point ↔ UTF-8 conversion
    // First code point	Last code point	Byte 1	Byte 2	Byte 3	Byte 4
    // U+0000	U+007F	    0xxxxxxx
    // U+0080	U+07FF	    110xxxxx	10xxxxxx
    // U+0800	U+FFFF	    1110xxxx	10xxxxxx	10xxxxxx
    // U+10000	U+10FFFF    11110xxx	10xxxxxx	10xxxxxx	10xxxxxx

    // process the raw (UTF-8) byte sequence of the input string
    for (char *c = text; *c != '\0'; c++) {

        // reset buffer if the current byte is ASCII or a leading byte
        // 0xC0 is 11000000, so (*c & 0xC0) keeps the first 2 bits and zeros the rest
        // 0x80 is 10000000
        // in UTF-8, all continuation bytes start with "10" in first two bits
        // so in English this is: "if this byte is not a continuation byte"
        if ((*c & 0xC0) != 0x80) {
            // this byte must be either a leading byte (11...) or an ASCII char (0x...)
            // => reset our location, as we're starting a new UTF-8 codepoint
            str_len = 0;
        }

        // append the current byte to the buffer
        str_buffer[str_len++] = *c; // ++ is post-increment, incremented after this line
        str_buffer[str_len] = '\0';

        // while the next character is a continuation byte, continue appending
        // but if there are too many of them, just stop to avoid overruning str_buffer size.
        if ((*(c+1) & 0xC0) == 0x80 && str_len < 4) {
            continue;
        }

        // ok c+1 is not a continuation byte, so we've read in a full codepoint
        int id = str_lookup(str_buffer, t->sorted_vocab, t->vocab_size);

        if (id != -1) {
            // we found this codepoint in vocab, add it as a token
            tokens[(*n_tokens)++] = id;
        } else {
            // byte_fallback encoding: just encode each byte as a token
            // +3 is here because the first 3 vocab elements are <unk>, <s>, </s>
            // so the individual bytes only start at index 3
            for (int i=0; i < str_len; i++) {
                tokens[(*n_tokens)++] = (unsigned char)str_buffer[i] + 3;
            }
        }
        str_len = 0; // protect against a sequence of stray UTF8 continuation bytes
    }

    // merge the best consecutive pair each iteration, according the scores in vocab_scores
    while (1) {
        float best_score = -1e10;
        int best_id = -1;
        int best_idx = -1;

        for (int i=0; i < (*n_tokens-1); i++) {
            // check if we can merge the pair (tokens[i], tokens[i+1])
            sprintf(str_buffer, "%s%s", t->vocab[tokens[i]], t->vocab[tokens[i+1]]);
            int id = str_lookup(str_buffer, t->sorted_vocab, t->vocab_size);
            if (id != -1 && t->vocab_scores[id] > best_score) {
                // this merge pair exists in vocab! record its score and position
                best_score = t->vocab_scores[id];
                best_id = id;
                best_idx = i;
            }
        }

        if (best_idx == -1) {
            break; // we couldn't find any more pairs to merge, so we're done
        }

        // merge the consecutive pair (best_idx, best_idx+1) into new token best_id
        tokens[best_idx] = best_id;
        // delete token at position best_idx+1, shift the entire sequence back 1
        for (int i = best_idx+1; i < (*n_tokens-1); i++) {
            tokens[i] = tokens[i+1];
        }
        (*n_tokens)--; // token length decreased
    }

    // add optional EOS (=2) token, if desired
    if (eos) tokens[(*n_tokens)++] = 2;
}

char* decode(Tokenizer* t, int prev_token, int token) {
    char *piece = t->vocab[token];
    // following BOS (1) token, sentencepiece decoder strips any leading whitespace (see PR #89)
    if (prev_token == 1 && piece[0] == ' ') { piece++; }
    // careful, some tokens designate raw bytes, and look like e.g. '<0x01>'
    // parse this and convert and return the actual byte
    unsigned char byte_val;
    if (sscanf(piece, "<0x%02hhX>", &byte_val) == 1) {
        piece = (char*)t->byte_pieces + byte_val * 2;
    }
    return piece;
}

void safe_printf(char *piece) {
    // piece might be a raw byte token, and we only want to print printable chars or whitespace
    // because some of the other bytes can be various control codes, backspace, etc.
    if (piece == NULL) { return; }
    if (piece[0] == '\0') { return; }
    if (piece[1] == '\0') {
        unsigned char byte_val = piece[0];
        if (!(isprint(byte_val) || isspace(byte_val))) {
            return; // bad byte, don't print it
        }
    }
    printf("%s", piece);
    fflush(stdout);
}
