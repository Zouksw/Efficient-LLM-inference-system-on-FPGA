// qwen3_8b_cp_probe.cpp —— 控制面吞吐探针（方案 §2.3 的 QB5、§3.7 的三个出口）
//
// 量四件事，每件只报数、不预设能过多快的线：
//   1. WC 映射的 DDR 环：自己申请并 mlock 的 2 MiB，经 /dev/mem 加 O_SYNC 按物理地址再映射一遍
//      （本板内核对 RAM 页帧带 O_SYNC 的映射给 MT_NORMAL_NC，出口 A 用的就是这种映射），量 1 MiB 的写、读吞吐
//   2. 普通可缓存映射上的 1 MiB 写、读，作对照
//   3. 出口 C：可缓存映射写完后做用户态 dc civac、读之前做 dc civac，各量一遍；顺带报告用户态 dc civac 能否执行
//      （不能执行就报 sigill/sigsegv，出口 C 在本板上不可用）
//   4. Device 映射（/dev/mem 不加 O_SYNC）读写 PL 上的 BRAM 1 MiB 的吞吐，以及 AXI-Lite 寄存器读、写一次的往返时间
//
// 用法（板上，root）：
//   qwen3_8b_cp_probe [--mib N] [--loops N] [--dev-base 0xA0xxxxxx --dev-bytes 0x100000] [--axilite-base 0xA0000000]
//      --dev-*      PL 上 BRAM 的地址与大小（探针比特流的 scratch BRAM）；不给就跳过第 4 项里 BRAM 的那两条
//      --axilite-base  v5 核 AXI-Lite 从口的基址；不给就跳过寄存器往返那两条
// 输出一行一个「KEY=value」，由 tools/qwen3_8b_board_facts.py 收进 QB5。只读 /proc，经 /dev/mem 只写自己的缓冲区
// 和明确给出的 PL 地址。交叉编译（静态 aarch64）见 scripts/qwen3_8b_bringup.sh 的 pack 子命令。
#include <errno.h>
#include <fcntl.h>
#include <setjmp.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <time.h>
#include <unistd.h>

static double now_s(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (double) ts.tv_sec + 1e-9 * (double) ts.tv_nsec;
}

// 逐行做 dc civac（cacheline 按 64 字节算；ARMv8 的 CTR_EL0 给的也是 64 或 128，多清几行无害）
static inline void civac_range(const void * p, size_t n) {
    const uintptr_t a = (uintptr_t) p & ~(uintptr_t) 63;
    const uintptr_t e = ((uintptr_t) p + n + 63) & ~(uintptr_t) 63;
    for (uintptr_t x = a; x < e; x += 64) {
        __asm__ volatile("dc civac, %0" : : "r"(x) : "memory");
    }
    __asm__ volatile("dsb ish" : : : "memory");
}

static sigjmp_buf g_jmp;
static volatile sig_atomic_t g_fault_sig;

static void on_fault(int sig) {
    g_fault_sig = sig;
    siglongjmp(g_jmp, 1);
}

// 信号兜底：非法指令、段错误、总线错误都跳到最近的 sigsetjmp 处（PL 没配置时读 PL 地址就是总线错误，不能让程序死掉）
static void install_fault_handlers(void) {
    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = on_fault;
    sigemptyset(&sa.sa_mask);
    sigaction(SIGILL, &sa, NULL);
    sigaction(SIGSEGV, &sa, NULL);
    sigaction(SIGBUS, &sa, NULL);
}

static const char * fault_name(void) {
    return (g_fault_sig == SIGILL) ? "sigill" : (g_fault_sig == SIGSEGV) ? "sigsegv" : "sigbus";
}

// 用户态 dc civac 能不能执行（内核的 SCTLR_EL1.UCI 位决定）：拿自己的一块普通内存试，信号兜底
static const char * try_civac(void * p, size_t n) {
    g_fault_sig = 0;
    const char * res = "ok";
    if (sigsetjmp(g_jmp, 1) == 0) {
        civac_range(p, n);
    } else {
        res = fault_name();
    }
    return res;
}

// pagemap：返回 start 起 n 个 4 KiB 页里第一个页的页帧号；中间有不连续或不在位的就报出来
static int first_pfn(const void * start, size_t n_pages, uint64_t * pfn_out, int * contiguous) {
    const int fd = open("/proc/self/pagemap", O_RDONLY);
    if (fd < 0) {
        return -1;
    }
    const uintptr_t va = (uintptr_t) start;
    uint64_t prev = 0;
    *contiguous = 1;
    for (size_t i = 0; i < n_pages; ++i) {
        uint64_t e = 0;
        if (pread(fd, &e, 8, (off_t) ((va / 4096 + i) * 8)) != 8 || !(e >> 63) || ((e & ((1ULL << 55) - 1)) == 0)) {
            close(fd);
            return -2;                                    // 页不在位，或者不是 root（页帧号全是 0）
        }
        const uint64_t f = e & ((1ULL << 55) - 1);
        if (i == 0) {
            *pfn_out = f;
        } else if (f != prev + 1) {
            *contiguous = 0;
        }
        prev = f;
    }
    close(fd);
    return 0;
}

// 吞吐：loops 次每次 bytes 字节；op 为 0 写（dst 是被测映射）、1 读（src 是被测映射）、2 写后 civac、3 civac 后读
static double throughput_mibps(char * mapped, char * scratch, size_t bytes, int loops, int op) {
    memset(scratch, 0x5A, bytes);
    for (int i = 0; i < 2; ++i) {                         // 预热
        if (op == 1 || op == 3) {
            memcpy(scratch, mapped, bytes);
        } else {
            memcpy(mapped, scratch, bytes);
        }
    }
    double best = 0.0;
    for (int i = 0; i < loops; ++i) {
        const double t0 = now_s();
        if (op == 1) {
            memcpy(scratch, mapped, bytes);
        } else if (op == 3) {
            civac_range(scratch, bytes);
            memcpy(scratch, mapped, bytes);
        } else if (op == 2) {
            memcpy(mapped, scratch, bytes);
            civac_range(mapped, bytes);
        } else {
            memcpy(mapped, scratch, bytes);
        }
        __asm__ volatile("dsb sy" : : : "memory");
        const double dt = now_s() - t0;
        if (dt > 0) {
            const double v = (double) bytes / (1048576.0 * dt);
            if (v > best) {
                best = v;
            }
        }
    }
    return best;
}

// Device 映射：逐 32 位字读/写，量 MB/s（不能用 memcpy：Device 映射上不能做非对齐或多字访问）
static double device_mibps(volatile uint32_t * p, size_t bytes, int loops, int write) {
    const size_t n = bytes / 4;
    double best = 0.0;
    uint32_t sum = 0;
    for (int i = 0; i < loops; ++i) {
        const double t0 = now_s();
        if (write) {
            for (size_t k = 0; k < n; ++k) {
                p[k] = (uint32_t) (k * 2654435761u);
            }
        } else {
            for (size_t k = 0; k < n; ++k) {
                sum += p[k];
            }
        }
        __asm__ volatile("dsb sy" : : : "memory");
        const double dt = now_s() - t0;
        if (dt > 0 && (double) bytes / (1048576.0 * dt) > best) {
            best = (double) bytes / (1048576.0 * dt);
        }
    }
    if (sum == 0xDEADBEEFu) {
        printf("# (读到的和 %08x)\n", sum);               // 不让编译器把读循环优化掉
    }
    return best;
}

int main(int argc, char ** argv) {
    // volatile：sigsetjmp 兜底之后还要用这些参数，不让编译器把它们留在被 longjmp 作废的寄存器里
    volatile size_t mib = 1, loops = 20;
    volatile unsigned long long dev_base = 0, dev_bytes = 0, axi_base = 0;
    for (int i = 1; i < argc; ++i) {
        if (!strcmp(argv[i], "--mib") && i + 1 < argc) {
            mib = strtoul(argv[++i], NULL, 0);
        } else if (!strcmp(argv[i], "--loops") && i + 1 < argc) {
            loops = strtoul(argv[++i], NULL, 0);
        } else if (!strcmp(argv[i], "--dev-base") && i + 1 < argc) {
            dev_base = strtoull(argv[++i], NULL, 0);
        } else if (!strcmp(argv[i], "--dev-bytes") && i + 1 < argc) {
            dev_bytes = strtoull(argv[++i], NULL, 0);
        } else if (!strcmp(argv[i], "--axilite-base") && i + 1 < argc) {
            axi_base = strtoull(argv[++i], NULL, 0);
        } else {
            fprintf(stderr, "用法：qwen3_8b_cp_probe [--mib N] [--loops N] [--dev-base A --dev-bytes N] [--axilite-base A]\n");
            return 2;
        }
    }
    const size_t bytes = mib << 20;
    install_fault_handlers();

    // 1. 申请 2 MiB、mlock、摸一遍；按 pagemap 找物理地址，要求前 mib MiB 物理连续
    const size_t alloc = 2u << 20;
    void * mem = NULL;
    if (posix_memalign(&mem, alloc, alloc) != 0) {
        printf("CP_PROBE status=nomem\n");
        return 1;
    }
    memset(mem, 0, alloc);
    if (mlock(mem, alloc) != 0) {
        printf("CP_PROBE mlock=failed errno=%d（要 root，或者 ulimit -l 不够）\n", errno);
    } else {
        printf("CP_PROBE mlock=ok\n");
    }
    char * scratch = (char *) malloc(bytes);
    uint64_t pfn = 0;
    int contig = 0;
    const int pr = first_pfn(mem, bytes / 4096, &pfn, &contig);
    if (pr != 0) {
        printf("CP_PROBE pagemap=%s\n", pr == -2 ? "unreadable_or_not_root_or_not_present" : "open_failed");
    } else {
        printf("CP_PROBE pagemap=ok contiguous=%d\n", contig);
    }

    // 2. 普通可缓存映射的对照，与出口 C
    printf("CP_PROBE cached_write_mbps=%.1f\n", throughput_mibps((char *) mem, scratch, bytes, (int) loops, 0));
    printf("CP_PROBE cached_read_mbps=%.1f\n", throughput_mibps((char *) mem, scratch, bytes, (int) loops, 1));
    const char * civ = try_civac(scratch, 4096);
    printf("CP_PROBE dc_civac=%s\n", civ);
    if (!strcmp(civ, "ok")) {
        printf("CP_PROBE civac_write_mbps=%.1f\n", throughput_mibps((char *) mem, scratch, bytes, (int) loops, 2));
        printf("CP_PROBE civac_read_mbps=%.1f\n", throughput_mibps((char *) mem, scratch, bytes, (int) loops, 3));
    }

    // 3. WC 映射的 DDR 环（/dev/mem + O_SYNC；只映射自己那块已经 mlock 的内存）
    const int memfd = open("/dev/mem", O_RDWR | O_SYNC);
    if (memfd < 0) {
        printf("CP_PROBE devmem=failed errno=%d\n", errno);
    } else {
        if (pr == 0 && contig) {
            void * wc = mmap(NULL, bytes, PROT_READ | PROT_WRITE, MAP_SHARED, memfd, (off_t) (pfn * 4096));
            if (wc == MAP_FAILED) {
                printf("CP_PROBE wc_map=failed errno=%d\n", errno);
            } else if (sigsetjmp(g_jmp, 1) == 0) {
                uint32_t * w32 = (uint32_t *) wc;
                volatile uint32_t * c32 = (volatile uint32_t *) mem;
                w32[0] = 0x11223344u;                     // 两块映射是同一片物理内存：互相看得见才说明映射对了
                printf("CP_PROBE wc_alias=%s\n", c32[0] == 0x11223344u ? "ok" : "mismatch");
                printf("CP_PROBE wc_write_mbps=%.1f\n", throughput_mibps((char *) wc, scratch, bytes, (int) loops, 0));
                printf("CP_PROBE wc_read_mbps=%.1f\n", throughput_mibps((char *) wc, scratch, bytes, (int) loops, 1));
                munmap(wc, bytes);
            } else {
                printf("CP_PROBE wc_access=fault_%s\n", fault_name());
            }
        } else {
            printf("CP_PROBE wc_map=skipped（没有拿到连续的物理地址）\n");
        }
        // 4. Device 映射：PL 上的 BRAM 与 AXI-Lite 寄存器（不加 O_SYNC）
        if (dev_base != 0 && dev_bytes != 0) {
            void * dev = mmap(NULL, dev_bytes, PROT_READ | PROT_WRITE, MAP_SHARED, memfd, (off_t) dev_base);
            if (dev == MAP_FAILED) {
                printf("CP_PROBE dev_map=failed errno=%d\n", errno);
            } else if (sigsetjmp(g_jmp, 1) == 0) {
                printf("CP_PROBE dev_write_mbps=%.1f\n", device_mibps((volatile uint32_t *) dev, dev_bytes, (int) loops, 1));
                printf("CP_PROBE dev_read_mbps=%.1f\n", device_mibps((volatile uint32_t *) dev, dev_bytes, (int) loops, 0));
                munmap(dev, dev_bytes);
            } else {
                printf("CP_PROBE dev_access=fault_%s（PL 上这个地址没有从口，或者比特流没加载）\n", fault_name());
            }
        }
        if (axi_base != 0) {
            volatile uint32_t * axi = (volatile uint32_t *) mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_SHARED, memfd,
                                                                 (off_t) axi_base);
            if (axi == MAP_FAILED) {
                printf("CP_PROBE axilite_map=failed errno=%d\n", errno);
            } else if (sigsetjmp(g_jmp, 1) == 0) {
                const int n = 10000;
                uint32_t sum = 0;
                double t0 = now_s();
                for (int i = 0; i < n; ++i) {
                    sum += axi[0];                        // CTRL 寄存器：只读
                }
                const double rd_ns = (now_s() - t0) / n * 1e9;
                t0 = now_s();
                for (int i = 0; i < n; ++i) {
                    axi[1] = 0;                          // GIER：中断总开关，写 0 没有副作用
                }
                const double wr_ns = (now_s() - t0) / n * 1e9;
                if (sum == 0xDEADBEEFu) {
                    printf("# %08x\n", sum);
                }
                printf("CP_PROBE axilite_read_ns=%.1f\n", rd_ns);
                printf("CP_PROBE axilite_write_ns=%.1f\n", wr_ns);
                munmap((void *) axi, 4096);
            } else {
                printf("CP_PROBE axilite_access=fault_%s（v5 核不在，或者比特流没加载）\n", fault_name());
            }
        }
        close(memfd);
    }
    printf("CP_PROBE status=done\n");
    free(scratch);
    munlock(mem, alloc);
    free(mem);
    return 0;
}
