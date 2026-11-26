/* fpga_board.cpp —— ggml-fpga 的板上执行路径：按 gemv_k_abi.h 的寄存器 ABI 驱动 PL 里的 v5 核
 *
 * 🟡 状态：代码按 ABI 写成，到 2026-11-26 为止只做过交叉编译检查，没有在真板上执行过
 * （板卡 192.168.137.50 ping 不通，方案 §6.2 的 S12–S18 全部未跑）。上板第一次用它之前，
 * 先做方案 S15 的单算子对拍（chipdoctor/tools/regio.py 读 ID，逐类型比对块整数和与行结果）。
 *
 * 一次调用做的事（出口 A，方案 §3.4 的数据通路）：
 *   1. 权重的虚拟地址范围经 /proc/self/pagemap 翻成物理段，写进 PL 的段表（每张量只做一次，每步解码复核首尾页帧）
 *   2. F32 激活行量化成 Q8_K，写进 DDR 环（PS 侧经 /dev/mem 映射，非缓存）
 *   3. 写描述符、敲门铃，轮询 STATUS 直到 DONE 或 ERROR
 *   4. 从结果环读回 M 个 float
 * 出口 B：结果在片上结果 RAM 里，经 AXI-Lite 逐字读。出口 C：环是自己分配的可缓存内存，读写前后做缓存维护。
 *
 * 要 root：/dev/mem 与 /proc/self/pagemap（非 root 读到的页帧号是 0）。
 * 环境变量：GGML_FPGA_AXI_BASE（AXI-Lite 基址，默认 0xA0000000）、GGML_FPGA_EXIT（A/B/C，默认 A）、
 *           GGML_FPGA_RING_PHYS（出口 A 的 DDR 环物理基址，必须给）、GGML_FPGA_RING_BYTES（默认 4 MiB）。
 */
#include "fpga_engine.h"
#include "gemv_k.hpp"
#include "gemv_k_abi.h"

#include <algorithm>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

#if defined(__linux__) && defined(__aarch64__)
#include <fcntl.h>
#include <sys/mman.h>
#include <unistd.h>
#define GEMV_K_BOARD 1
#else
#define GEMV_K_BOARD 0
#endif

namespace {

constexpr size_t   kPage       = 4096;
constexpr size_t   kTwoMiB     = 2ull << 20;
constexpr size_t   kActOff     = 0;        // 激活环在环里的偏移；最大一行是 48 × 292 = 14,016 字节
constexpr size_t   kResOff     = 0x10000;  // 结果环偏移 64 KiB；最大是 lm_head 的 151,936 × 4 = 607,744 字节
constexpr size_t   kRingBytes  = 4ull << 20;
constexpr uint32_t kTimeoutSec = 30;

// 64 位地址拆成两个 32 位字
inline uint32_t lo32(uint64_t v) { return (uint32_t) (v & 0xFFFFFFFFu); }
inline uint32_t hi32(uint64_t v) { return (uint32_t) (v >> 32); }

inline float bits_to_float(uint32_t bits) {
    float f;
    memcpy(&f, &bits, 4);
    return f;
}

}  // namespace

#if GEMV_K_BOARD

// 一段连续的物理内存：虚拟地址 va 起 len 字节，对应物理地址 pa
struct fpga_seg {
    uint64_t pa;
    uint64_t va;
    size_t   len;
};

// 一张量权重的段表缓存：段在 PL 段表里的起始项 start
struct fpga_seg_cache {
    const void *          w = nullptr;   // 权重虚拟地址；空表示这一项没在用
    size_t                bytes = 0;     // 权重总字节数
    std::vector<fpga_seg> segs;
    uint32_t              start = 0;
};

class fpga_engine_board : public fpga_engine {
    int                  mem_fd_     = -1;
    volatile uint32_t *  regs_       = nullptr;
    int                  pagemap_fd_ = -1;
    int                  exit_       = GEMV_K_EXIT_A;
    std::string          why_;
    fpga_quantize_fn     quantize_   = nullptr;
    std::vector<float>   act_;        // 量化后的 Q8_K 行（按 float 对齐分配）
    uint8_t *            ring_       = nullptr;     // 环的读写地址（出口 A：/dev/mem 的非缓存映射；出口 C：可缓存内存）
    void *               ring_base_  = MAP_FAILED;  // mmap 的起始地址与长度，只为解除映射用
    size_t               ring_map_   = 0;
    uint64_t             ring_phys_  = 0;            // 环的物理基址（PL 经 HP 口访问）
    uint64_t             tail_       = 0;
    uint32_t             slot_next_  = 0;
    std::vector<fpga_seg_cache> cache_;

    inline void     wr(uint32_t off, uint32_t val) { regs_[off >> 2] = val; }
    inline uint32_t rd(uint32_t off) { return regs_[off >> 2]; }

    static inline void dmb_sy() { asm volatile("dmb sy" ::: "memory"); }

    // 清并失效覆盖 [addr, addr+len) 的缓存行。Cortex-A53 的缓存行是 64 字节。
    static void cache_civac(const void * addr, size_t len) {
        const uintptr_t end = (uintptr_t) addr + len;
        for (uintptr_t p = (uintptr_t) addr & ~(uintptr_t) 63; p < end; p += 64) {
            asm volatile("dc civac, %0" :: "r"(p) : "memory");
        }
        asm volatile("dsb sy" ::: "memory");
    }

    bool fail(const char * msg) {
        if (why_.empty()) {
            why_ = msg;
        }
        return false;
    }

    // 读 vaddr 起连续 n_pages 页的页帧号（一次 pread；n_pages ≤ 512，即最多 2 MiB）
    bool read_frames(uint64_t vaddr, size_t n_pages, std::vector<uint64_t> & frames) {
        frames.resize(n_pages);
        const off_t off = (off_t) ((vaddr / kPage) * 8);
        if (pread(pagemap_fd_, frames.data(), n_pages * 8, off) != (ssize_t) (n_pages * 8)) {
            return fail("读 /proc/self/pagemap 失败");
        }
        for (size_t i = 0; i < n_pages; ++i) {
            const uint64_t ent = frames[i];
            if (!(ent >> 63)) {
                return fail("权重所在的页不在内存里");
            }
            frames[i] = ent & ((1ull << 55) - 1);
            if (frames[i] == 0) {
                return fail("/proc/self/pagemap 不给页帧号（要 root）");
            }
        }
        return true;
    }

    // 把 [vaddr, vaddr+bytes) 翻成物理段：按 2 MiB 对齐的块批量读页表，物理连续的页并成一段。
    // 段按顺序拼起来必须正好是这 bytes 个字节（PL 核对总长，不符报 GEMV_K_ERR_LEN）。
    bool translate(uint64_t vaddr, size_t bytes, std::vector<fpga_seg> & out) {
        out.clear();
        if (bytes == 0) {
            return fail("权重范围是空的");
        }
        const uint64_t start = vaddr;
        const uint64_t end   = vaddr + bytes;
        std::vector<uint64_t> frames;
        uint64_t pa  = 0;   // 当前段的物理首地址
        uint64_t va  = 0;   // 当前段的虚拟首地址
        size_t   run = 0;   // 当前段的字节数
        for (uint64_t a = start & ~(uint64_t) (kPage - 1); a < end; a += kTwoMiB) {
            const uint64_t chunk = std::min<uint64_t>(end - a, kTwoMiB);
            const size_t   n     = (size_t) ((chunk + kPage - 1) / kPage);
            if (!read_frames(a, n, frames)) {
                return false;
            }
            for (size_t i = 0; i < n; ++i) {
                const uint64_t page_pa = frames[i] << 12;
                if (run > 0 && page_pa == pa + run) {
                    run += kPage;
                    continue;
                }
                if (run > 0) {
                    out.push_back({ pa, va, run });
                }
                pa  = page_pa;
                va  = a + i * kPage;
                run = kPage;
            }
        }
        out.push_back({ pa, va, run });
        // 头尾两段裁到请求的范围（GGUF 里张量首地址至少 16 字节对齐）
        const uint64_t head = start & (uint64_t) (kPage - 1);
        out.front().pa  += head;
        out.front().va  += head;
        out.front().len -= head;
        size_t total = 0;
        for (const auto & s : out) {
            total += s.len;
        }
        out.back().len -= total - bytes;
        return true;
    }

    void write_segments(const fpga_seg_cache & c) {
        for (size_t i = 0; i < c.segs.size(); ++i) {
            const uint32_t off = GEMV_K_SEG_TABLE + (uint32_t) ((c.start + i) * GEMV_K_SEG_BYTES);
            wr(off + 4 * GEMV_K_S_ADDR_LO, lo32(c.segs[i].pa));
            wr(off + 4 * GEMV_K_S_ADDR_HI, hi32(c.segs[i].pa));
            wr(off + 4 * GEMV_K_S_LEN,     (uint32_t) c.segs[i].len);
            wr(off + 4 * GEMV_K_S_RSVD,    0);
        }
    }

    // 给所有在用的张量在段表里顺次编号并重写（某张量的段数变了、或者顺着放放不下的时候用）
    bool layout_table() {
        size_t total = 0;
        for (const auto & c : cache_) {
            if (c.w) {
                total += c.segs.size();
            }
        }
        if (total > GEMV_K_SEG_COUNT) {
            return fail("全部权重的物理段数加起来超过段表容量 4096（透明大页没折叠？）");
        }
        slot_next_ = 0;
        for (auto & c : cache_) {
            if (c.w) {
                c.start = slot_next_;
                slot_next_ += (uint32_t) c.segs.size();
                write_segments(c);
            }
        }
        return true;
    }

    // 一张量的段在段表里接着放；放不下就整体重排
    bool place(fpga_seg_cache & c) {
        if (slot_next_ + c.segs.size() > GEMV_K_SEG_COUNT) {
            return layout_table();
        }
        c.start = slot_next_;
        slot_next_ += (uint32_t) c.segs.size();
        write_segments(c);
        return true;
    }

    // 每步解码的复核（方案 §3.6）：每段首尾两页的页帧号有没有变
    bool segments_intact(const fpga_seg_cache & c) {
        std::vector<uint64_t> frames;
        for (const auto & s : c.segs) {
            if (!read_frames(s.va, 1, frames) || (frames[0] << 12) != (s.pa & ~(uint64_t) (kPage - 1))) {
                return false;
            }
            if (!read_frames(s.va + s.len - 1, 1, frames) ||
                (frames[0] << 12) != ((s.pa + s.len - 1) & ~(uint64_t) (kPage - 1))) {
                return false;
            }
        }
        return true;
    }

    // 等核心报完成或出错；返回 STATUS，出错或超时返回 0（原因在 why_ 里）
    uint32_t wait_done() {
        const auto t0 = std::chrono::steady_clock::now();
        for (uint32_t spin = 0;; ++spin) {
            const uint32_t st = rd(GEMV_K_REG_STATUS);
            if (st & GEMV_K_ST_ERROR) {
                const std::string msg = "PL 报错停机，ERR=" + std::to_string(rd(GEMV_K_REG_ERR));
                fail(msg.c_str());
                return 0;
            }
            if (st & GEMV_K_ST_DONE) {
                return st;
            }
            if ((spin & 0x3FFF) == 0 && std::chrono::steady_clock::now() - t0 > std::chrono::seconds(kTimeoutSec)) {
                fail("等 PL 完成超时");
                return 0;
            }
        }
    }

    // 出口 C：自己分配一块内存，在里面找一段物理连续的 2 MiB 当环
    bool setup_ring_c() {
        const size_t alloc = 6ull << 20;
        void * p = mmap(nullptr, alloc, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (p == MAP_FAILED) {
            return fail("出口 C 分配环失败");
        }
        ring_base_ = p;
        ring_map_  = alloc;
#ifdef MADV_HUGEPAGE
        madvise(p, alloc, MADV_HUGEPAGE);
#endif
        memset(p, 0, alloc);   // 先把页都摸出来
#ifdef MADV_COLLAPSE
        madvise(p, alloc, MADV_COLLAPSE);   // 内核 6.1 起才有；没有也不要紧，下面按页帧号找
#endif
        if (mlock(p, alloc) != 0) {
            return fail("出口 C 的环 mlock 失败（ulimit -l 太小？）");
        }
        std::vector<fpga_seg> segs;
        for (uint64_t va = ((uint64_t) p + kTwoMiB - 1) & ~(uint64_t) (kTwoMiB - 1);
             va + kTwoMiB <= (uint64_t) p + alloc; va += kTwoMiB) {
            if (!translate(va, kTwoMiB, segs)) {
                return false;
            }
            if (segs.size() == 1 && segs[0].len == kTwoMiB) {   // 整块 2 MiB 物理连续
                ring_       = (uint8_t *) va;   // 只用这一块；解除映射时仍按整块分配来
                ring_phys_  = segs[0].pa;
                return true;
            }
        }
        return fail("出口 C 需要一块物理连续的 2 MiB（透明大页没折叠）");
    }

    void init() {
        const char *   base_env = getenv("GGML_FPGA_AXI_BASE");
        const uint64_t base     = base_env ? strtoull(base_env, nullptr, 0) : GEMV_K_AXI_BASE;

        mem_fd_ = open("/dev/mem", O_RDWR | O_SYNC);
        if (mem_fd_ < 0) {
            fail("打不开 /dev/mem（要 root）");
            return;
        }
        void * r = mmap(nullptr, GEMV_K_ADDR_SPAN, PROT_READ | PROT_WRITE, MAP_SHARED, mem_fd_, (off_t) base);
        if (r == MAP_FAILED) {
            fail("映射 PL 控制面失败（mmap /dev/mem）");
            return;
        }
        regs_ = (volatile uint32_t *) r;
        if (rd(GEMV_K_REG_ID) != GEMV_K_ID_VALUE) {
            fail("AXI-Lite 基址上的 ID 寄存器不是 GKV5：比特流没加载，或者基址不对");
            return;
        }
        if (rd(GEMV_K_REG_VERSION) != GEMV_K_VERSION_VALUE) {
            fail("v5 核的 ABI 版本与本后端不一致");
            return;
        }

        const char * exit_env = getenv("GGML_FPGA_EXIT");
        exit_ = (exit_env && (exit_env[0] == 'B' || exit_env[0] == 'b')) ? GEMV_K_EXIT_B
              : (exit_env && (exit_env[0] == 'C' || exit_env[0] == 'c')) ? GEMV_K_EXIT_C
              :                                                              GEMV_K_EXIT_A;

        pagemap_fd_ = open("/proc/self/pagemap", O_RDONLY);
        if (pagemap_fd_ < 0) {
            fail("打不开 /proc/self/pagemap");
            return;
        }

        if (exit_ == GEMV_K_EXIT_C) {
            if (!setup_ring_c()) {
                return;
            }
        } else {
            const char * rp = getenv("GGML_FPGA_RING_PHYS");
            if (!rp || rp[0] == '\0') {
                fail("出口 A 要用 GGML_FPGA_RING_PHYS 给出 DDR 环的物理基址（Linux 不用的一段内存）");
                return;
            }
            ring_phys_ = strtoull(rp, nullptr, 0);
            const char * sz = getenv("GGML_FPGA_RING_BYTES");
            uint64_t bytes = sz ? strtoull(sz, nullptr, 0) : kRingBytes;
            if (bytes < kResOff + GEMV_K_RESULT_FLOATS * 4) {
                fail("DDR 环小于 672 KiB（激活 64 KiB + 结果 608 KiB）");
                return;
            }
            if (exit_ == GEMV_K_EXIT_A) {
                void * w = mmap(NULL, bytes, PROT_READ | PROT_WRITE, MAP_SHARED, mem_fd_, (off_t) ring_phys_);
                if (w == MAP_FAILED) {
                    fail("映射 DDR 环失败（mmap /dev/mem）");
                    return;
                }
                ring_base_ = w;
                ring_map_  = bytes;
                ring_      = (uint8_t *) w;
            }
        }

        // 软复位清掉上一次留下的状态，再设出口、开跑
        wr(GEMV_K_REG_CTRL, GEMV_K_CTRL_RESET);
        wr(GEMV_K_REG_EXIT, (uint32_t) exit_);
        wr(GEMV_K_REG_CTRL, GEMV_K_CTRL_START);
        tail_ = 0;
    }

    void cleanup() {
        if (regs_) {
            munmap((void *) regs_, GEMV_K_ADDR_SPAN);
            regs_ = nullptr;
        }
        if (ring_base_ != MAP_FAILED) {
            munmap(ring_base_, ring_map_);
            ring_base_ = MAP_FAILED;
            ring_      = nullptr;
        }
        if (pagemap_fd_ >= 0) {
            close(pagemap_fd_);
            pagemap_fd_ = -1;
        }
        if (mem_fd_ >= 0) {
            close(mem_fd_);
            mem_fd_ = -1;
        }
    }

public:
    fpga_engine_board() { init(); }
    ~fpga_engine_board() override { cleanup(); }

    const char * name() const override { return "board"; }
    const std::string & why_unavailable() const override { return why_; }
    void set_quantizer(fpga_quantize_fn q) override { quantize_ = q; }

    bool begin_step() override {
        if (!why_.empty()) {
            return false;
        }
        bool changed = false;
        for (auto & c : cache_) {
            if (!c.w || segments_intact(c)) {
                continue;
            }
            // 页帧变了（khugepaged 折叠、迁移、压缩都会挪页）：这张量的段重算
            fprintf(stderr, "[ggml-fpga] 段表变化：权重 %p 的物理页帧变了，重建\n", (const void *) c.w);
            std::vector<fpga_seg> segs;
            if (!translate((uint64_t) c.w, c.bytes, segs)) {
                return false;
            }
            c.segs.swap(segs);
            changed = true;
        }
        return !changed || layout_table();
    }

    bool run(const fpga_job & job) override {
        if (!why_.empty()) {
            return false;
        }
        if (job.m > GEMV_K_MAX_ROWS || job.k > GEMV_K_MAX_K) {
            return fail("行数或收缩维超过 v5 核的上限");
        }
        const size_t nb        = (size_t) (job.k / GEMV_K_QK);
        const size_t act_bytes = nb * GEMV_K_Q8K_BLOCK_BYTES;
        const size_t res_bytes = (size_t) job.m * sizeof(float);
        const int    wtype     = fpga_gemv_type(job.wtype);
        const size_t row_bytes = nb * gemv_k_block_bytes(wtype);
        const size_t w_bytes   = (size_t) job.m * row_bytes;

        // 1. 段表：这张量的权重第一次用才建
        fpga_seg_cache * c = nullptr;
        for (auto & e : cache_) {
            if (e.w == job.w) {
                c = &e;
                break;
            }
        }
        if (!c) {
            cache_.emplace_back();
            c = &cache_.back();
            if (!translate((uint64_t) job.w, w_bytes, c->segs)) {
                cache_.pop_back();
                return false;
            }
            c->w     = job.w;
            c->bytes = w_bytes;
            if (!place(*c)) {
                c->w = nullptr;
                return false;
            }
        }

        // 2. 激活行量化成 Q8_K，写进环
        act_.resize((nb * GEMV_K_Q8K_BLOCK_BYTES + sizeof(float) - 1) / sizeof(float));
        gemv_k_q8k * q8 = (gemv_k_q8k *) act_.data();
        if (quantize_) {
            quantize_(job.x, q8, job.k);
        } else {
            gemv_k_quantize_row_q8k(job.x, q8, (int) job.k);
        }
        memcpy(ring_ + kActOff, act_.data(), act_bytes);

        // 3. 描述符
        const uint32_t slot = (uint32_t) (tail_ % GEMV_K_DESC_RING_SIZE);
        uint32_t d[8];
        d[GEMV_K_D_TYPE]   = (uint32_t) job.wtype;
        d[GEMV_K_D_K]      = (uint32_t) job.k;
        d[GEMV_K_D_ROWS]   = (uint32_t) job.m;
        d[GEMV_K_D_SEGS]   = ((uint32_t) c->segs.size() << 16) | c->start;
        d[GEMV_K_D_ACT_LO] = lo32(ring_phys_ + kActOff);
        d[GEMV_K_D_ACT_HI] = hi32(ring_phys_ + kActOff);
        d[GEMV_K_D_RES_LO] = lo32(ring_phys_ + kResOff);
        d[GEMV_K_D_RES_HI] = hi32(ring_phys_ + kResOff);
        for (int i = 0; i < 8; ++i) {
            wr(GEMV_K_DESC_RING + slot * GEMV_K_DESC_BYTES + 4 * i, d[i]);
        }

        // 4. 数据先落 DDR，再敲门铃：出口 A 是普通非缓存写 → Device 写，要 DMB；出口 C 是缓存写，要清缓存
        if (exit_ == GEMV_K_EXIT_C) {
            cache_civac(ring_ + kActOff, act_bytes);
            cache_civac(ring_ + kResOff, res_bytes);   // 结果区里可能还留着上一步的旧缓存行
        } else {
            dmb_sy();
        }
        ++tail_;
        wr(GEMV_K_REG_DESC_TAIL, (uint32_t) tail_);

        // 5. 等完成
        if (wait_done() == 0) {
            return false;
        }

        // 6. 读结果
        if (exit_ == GEMV_K_EXIT_B) {
            for (int64_t i = 0; i < job.m; ++i) {
                job.y[i] = bits_to_float(rd(GEMV_K_RESULT_RAM + (uint32_t) (4 * i)));
            }
        } else {
            if (exit_ == GEMV_K_EXIT_C) {
                cache_civac(ring_ + kResOff, res_bytes);   // 丢掉计算期间可能预取进来的旧行
            } else {
                dmb_sy();
            }
            memcpy(job.y, ring_ + kResOff, res_bytes);
        }
        return true;
    }
};

#else   // 没有 /dev/mem 的平台：给出原因，后端注册成功但不接算子

class fpga_engine_board : public fpga_engine {
    std::string why_ = "本平台没有板上路径（只有 Linux/aarch64 编了它）；主机上请用 GGML_FPGA_EMULATE=1";

public:
    const char * name() const override { return "board"; }
    const std::string & why_unavailable() const override { return why_; }
    void set_quantizer(fpga_quantize_fn) override {}
    bool run(const fpga_job &) override { return false; }
};

#endif  // GEMV_K_BOARD

fpga_engine * fpga_make_engine_board() {
    return new fpga_engine_board();
}
