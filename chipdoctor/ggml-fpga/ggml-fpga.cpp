/* ggml-fpga.cpp —— llama.cpp 的 ggml-fpga 后端本体：设备、注册、supports_op、执行计数与逐算子计时
 *
 * 挂法（方案 §3.3）：设备类型 GGML_BACKEND_DEVICE_TYPE_ACCEL（与 BLAS 同款），llama-context 会把所有 ACCEL
 * 后端加进调度器，排在 CPU 前面。默认缓冲类型就是 CPU 的缓冲类型，权重照旧放在主机内存里。
 * 抢哪些算子（方案 §3.2）：decode 阶段的 MUL_MAT，条件是 src0 是权重（缓冲 usage 为 WEIGHTS）、类型 ∈
 * {Q2_K, Q3_K, Q4_K, Q6_K}、src1 是 F32 且只有 1 行。其余算子 supports_op 返回假，调度器自动留给 CPU。
 *
 * 环境变量：
 *   GGML_FPGA=0        关掉后端（注册照常，supports_op 恒假）。同一个二进制靠它切换「CPU 路径」与「PL 路径」。
 *   GGML_FPGA_EMULATE=1 仿真模式：在进程内调用 v5 核的可移植 C 模型，不碰硬件。
 *   GGML_FPGA_STATS=1  随进程退出打印执行计数（步数、每步执行数与同步点的直方图、落回数）与逐算子墙钟；
 *   GGML_FPGA_STATS=2  再加头几步的算子名清单。
 * 没有硬件时注册照样成功、只打一行警告：llama-context.cpp 对初始化失败的 ACCEL 后端直接抛异常，
 * 不能靠初始化失败来表达「没有硬件」。
 *
 * 执行计数怎么数（验收的准入条件，方案 §4.3 的 Q-G3 ①）。两条调度器的实际行为决定了数法：
 *   调度器把张量的后端归属缓存在哈希表里（ggml-backend.cpp 的 hv_tensor_backend_ids，只在
 *   ggml_backend_sched_reset 时清空），多数 decode step 根本不再问 supports_op。所以：
 *   · 一步的边界不能靠 supports_op 认。decode 图里每张权重一步只被用一次，所以「同一张权重又被用到」就是新的一步。
 *   · 「候选数」没法按步数：能数的是 supports_op 上静态条件成立的 MUL_MAT 被问、被应、被拒的次数。
 *     被拒 0 次就说明没有静默落回 CPU（没被问到的节点，归属是先前被应下时缓存的）。
 *   同步点 = graph_compute 被调用的次数（调度器每遇到一次后端切换就调一次）。
 *
 * 执行路径出错时的兜底：先试 CPU 后端自己的内核（ggml_get_type_traits_cpu 的 from_float + vec_dot，
 * 结果与 CPU 路径逐位相同），拿不到再用可移植模型。兜底次数记进「落回」。
 */
#include "ggml.h"
#include "ggml-impl.h"
#include "ggml-cpu.h"
#include "ggml-backend-impl.h"
#include "ggml-fpga.h"
#include "fpga_engine.h"
#include "gemv_k.hpp"
#include "gemv_k_abi.h"
#define GGML_COMMON_DECL_C      // 只要 ggml-common.h 里的块声明（block_q8_K）
#include "ggml-common.h"

#include <algorithm>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <map>
#include <memory>
#include <set>
#include <string>
#include <vector>

// llama.cpp 的 block_q8_K 与可移植模型的 gemv_k_q8k 必须同布局：后端把 CPU 量化函数的输出直接交给模型
static_assert(sizeof(block_q8_K) == sizeof(gemv_k_q8k), "block_q8_K 与 gemv_k_q8k 的字节数不一致");
static_assert(sizeof(block_q8_K) == GEMV_K_Q8K_BLOCK_BYTES, "block_q8_K 不是 292 字节");

#ifdef GGML_FPGA_HAVE_CPU_QUANT
// CPU 后端现用的量化函数（ggml-cpu 里不是 static，C 链接）。声明成弱符号：库没导出它时这里是空指针
extern "C" __attribute__((weak)) void quantize_row_q8_K(const float * x, void * y, int64_t k);
#endif

int fpga_gemv_type(int ggml_type) {
    switch (ggml_type) {
        case GGML_TYPE_Q2_K: return GEMV_K_Q2_K;
        case GGML_TYPE_Q3_K: return GEMV_K_Q3_K;
        case GGML_TYPE_Q4_K: return GEMV_K_Q4_K;
        case GGML_TYPE_Q6_K: return GEMV_K_Q6_K;
        default:             return 0;
    }
}

size_t fpga_q8k_block_bytes() {
    return sizeof(gemv_k_q8k);
}

namespace {

using fpga_clock = std::chrono::steady_clock;

inline double micros_since(fpga_clock::time_point t0) {
    return std::chrono::duration<double, std::micro>(fpga_clock::now() - t0).count();
}

bool env_is_off(const char * v) {
    // 大小写不敏感地判断 "0" / "off" / "false" / "no"（自己写，免得依赖 strcasecmp）
    static const char * words[] = { "0", "off", "false", "no" };
    for (const char * w : words) {
        size_t i = 0;
        for (; v[i] && w[i]; ++i) {
            char a = v[i], b = w[i];
            if (a >= 'A' && a <= 'Z') a = (char) (a + 32);
            if (b >= 'A' && b <= 'Z') b = (char) (b + 32);
            if (a != b) {
                break;
            }
        }
        if (v[i] == '\0' && w[i] == '\0') {
            return true;
        }
    }
    return false;
}

bool env_flag(const char * name, bool def) {
    const char * v = getenv(name);
    if (v == nullptr || v[0] == '\0') {
        return def;
    }
    return !env_is_off(v);
}

int env_int(const char * name, int def) {
    const char * v = getenv(name);
    return (v == nullptr || v[0] == '\0') ? def : atoi(v);
}

// 一类算子（张量名里的层号归并后）的计时汇总
struct fpga_op_group {
    int64_t n      = 0;
    double  us     = 0;
    double  us_max = 0;
    int64_t bytes  = 0;
};

struct fpga_state {
    // 配置，读一次环境变量
    bool enabled   = false;
    int  stats     = 0;      // 0 关；1 打印计数与计时；2 再加头几步的算子名
    bool init_done = false;

    // 执行路径：engine 是选中的那条（仿真或板上），model 是可移植模型（兜底）
    std::unique_ptr<fpga_engine> engine;
    std::unique_ptr<fpga_engine> model;
    fpga_quantize_fn cpu_q = nullptr;   // CPU 后端现用的 Q8_K 量化函数；空表示用模型自带的那份
    std::string why;             // 不接算子的原因；空表示接
    bool step_ok             = true;    // 这一步解码里执行路径还能用
    bool engine_step_pending = true;    // 这一步还没让执行路径做开头的复核

    // supports_op 上的问、应、拒（静态条件成立的 MUL_MAT）
    int64_t asked    = 0;
    int64_t accepted = 0;
    int64_t rejected = 0;

    // 执行计数；一步的边界＝同一张权重再次出现
    int64_t executed       = 0;
    int64_t fallback       = 0;
    int64_t steps          = 0;
    int64_t step_exec      = 0;
    int64_t step_gc        = 0;
    int64_t graph_computes = 0;
    int64_t syncs          = 0;
    int64_t bytes          = 0;
    int64_t by_type[4]     = { 0, 0, 0, 0 };   // Q2_K、Q3_K、Q4_K、Q6_K
    std::set<const void *> step_w;             // 本步用过的权重
    std::map<int64_t, int64_t> hist_exec;      // 每步执行数 → 步数
    std::map<int64_t, int64_t> hist_gc;        // 每步同步点数 → 步数
    std::vector<std::string> step_names;
    std::string trace;

    // 逐算子墙钟
    double us_total = 0;
    double us_max   = 0;
    std::map<std::string, fpga_op_group> by_name;
};

fpga_state g_state;

int fpga_type_slot(int ggml_type) {
    return ggml_type == GGML_TYPE_Q2_K ? 0 : ggml_type == GGML_TYPE_Q3_K ? 1 : ggml_type == GGML_TYPE_Q4_K ? 2 : 3;
}

// 取 CPU 后端现用的 Q8_K 量化函数
fpga_quantize_fn fpga_cpu_quantizer() {
#ifdef GGML_FPGA_HAVE_CPU_QUANT
    if (quantize_row_q8_K) {
        return (fpga_quantize_fn) quantize_row_q8_K;
    }
    // 兜底：类型表里的（要在 CPU 后端初始化之后才填得上，所以是第一次用时才取）
    const struct ggml_type_traits_cpu * tt = ggml_get_type_traits_cpu(GGML_TYPE_Q8_K);
    if (tt && tt->from_float) {
        return tt->from_float;
    }
#endif
    return nullptr;
}

// 量化器一致性自检：CPU 后端现用的 quantize_row_q8_K 与通用参考实现 quantize_row_q8_K_ref（模型里照抄了一份）
// 在随机行上是否逐位相同。两边不同的话，PL 路径与 CPU 路径看到的 Q8_K 行就不一样，等价性无从谈起。
int fpga_selfcheck(fpga_quantize_fn cpu_q) {
    const int k  = 4096;
    const int nb = k / GEMV_K_QK;
    std::vector<float> x(k);
    std::vector<uint8_t> a(nb * sizeof(gemv_k_q8k));
    std::vector<uint8_t> b(nb * sizeof(gemv_k_q8k));
    uint32_t s = 12345u;
    int diff = 0;
    const int rows = 256;
    for (int r = 0; r < rows; ++r) {
        const float scale = (r % 8 == 0) ? 1e-3f : (r % 8 == 1) ? 1e3f : 1.0f;   // 量程各异
        for (int i = 0; i < k; ++i) {
            s = s * 1664525u + 1013904223u;
            x[i] = ((int) (s >> 8) / 8388608.0f - 1.0f) * scale;
        }
        cpu_q(x.data(), a.data(), k);
        gemv_k_quantize_row_q8k(x.data(), (gemv_k_q8k *) b.data(), k);
        if (memcmp(a.data(), b.data(), a.size()) != 0) {
            ++diff;
        }
    }
    return diff;
}

// 一步算完：记直方图；STATS=2 时把头几步的算子名留一份
void fpga_close_step() {
    fpga_state & st = g_state;
    if (st.step_exec == 0) {
        return;
    }
    ++st.hist_exec[st.step_exec];
    ++st.hist_gc[st.step_gc];
    if (st.stats >= 2 && st.trace.size() < 20000) {
        std::string line = "第 " + std::to_string(st.steps) + " 步（" + std::to_string(st.step_exec) + " 个）:";
        for (const std::string & n : st.step_names) {
            line += " " + n;
        }
        st.trace += line + "\n";
    }
    st.step_names.clear();
}

std::string fpga_hist_text(const std::map<int64_t, int64_t> & h) {
    std::string out;
    for (const auto & kv : h) {
        out += (out.empty() ? "" : "，") + std::to_string(kv.first) + " ×" + std::to_string(kv.second) + " 步";
    }
    return out.empty() ? "（无）" : out;
}

// 张量名里的数字归并成 N：Qcur_3 → Qcur_N
std::string fpga_group_name(const char * name) {
    std::string out;
    bool in_digits = false;
    for (const char * p = name ? name : ""; *p; ++p) {
        if (*p >= '0' && *p <= '9') {
            if (!in_digits) {
                out += 'N';
            }
            in_digits = true;
        } else {
            in_digits = false;
            out += *p;
        }
    }
    return out.empty() ? "(无名)" : out;
}

void fpga_print_stats() {
    fpga_state & st = g_state;
    fpga_close_step();

    fprintf(stderr, "[ggml-fpga] 路径：%s；%s\n",
            st.engine ? st.engine->name() : "无",
            st.enabled ? "接算子" : st.why.c_str());
    fprintf(stderr, "[ggml-fpga] supports_op：静态候选被问 %lld 次，应 %lld，拒 %lld\n",
            (long long) st.asked, (long long) st.accepted, (long long) st.rejected);
    fprintf(stderr, "[ggml-fpga] 执行计数：步数 %lld，执行 %lld，落回 %lld；graph_compute %lld 次，synchronize %lld 次\n",
            (long long) st.steps, (long long) st.executed, (long long) st.fallback,
            (long long) st.graph_computes, (long long) st.syncs);
    if (st.steps > 0) {
        fprintf(stderr, "[ggml-fpga] 每步直方图：执行数 %s；同步点 %s\n",
                fpga_hist_text(st.hist_exec).c_str(), fpga_hist_text(st.hist_gc).c_str());
    }
    fprintf(stderr, "[ggml-fpga] 按类型：Q2_K %lld，Q3_K %lld，Q4_K %lld，Q6_K %lld；权重字节 %lld（%.3f GiB）\n",
            (long long) st.by_type[0], (long long) st.by_type[1], (long long) st.by_type[2], (long long) st.by_type[3],
            (long long) st.bytes, st.bytes / 1073741824.0);
    if (st.executed > 0) {
        fprintf(stderr, "[ggml-fpga] 算子墙钟：合计 %.3f ms，均值 %.1f us，最大 %.1f us；按权重字节算 %.3f GB/s\n",
                st.us_total / 1000.0, st.us_total / st.executed, st.us_max,
                st.us_total > 0 ? st.bytes / st.us_total / 1000.0 : 0.0);
    }
    fprintf(stderr, "[ggml-fpga] 量化器：%s\n", st.cpu_q ? "用 CPU 后端现用的 quantize_row_q8_K" : "用模型自带的参考实现（拿不到 CPU 后端的）");

    // 逐算子：张量名里的层号归并成 N，按合计时间排序
    if (st.stats && !st.by_name.empty()) {
        std::vector<std::pair<std::string, fpga_op_group>> items(st.by_name.begin(), st.by_name.end());
        std::sort(items.begin(), items.end(),
                  [](const std::pair<std::string, fpga_op_group> & a, const std::pair<std::string, fpga_op_group> & b) {
                      return a.second.us > b.second.us;
                  });
        fprintf(stderr, "[ggml-fpga] 逐算子墙钟（张量名里的数字归并成 N；共 %zu 类）：\n", items.size());
        for (size_t i = 0; i < items.size() && i < 24; ++i) {
            const fpga_op_group & g = items[i].second;
            fprintf(stderr, "[ggml-fpga]   %-28s × %-5lld  合计 %9.3f ms  均值 %8.1f us  最大 %8.1f us  权重 %8.1f MiB/次\n",
                    items[i].first.c_str(), (long long) g.n, g.us / 1000.0,
                    g.n ? g.us / g.n : 0.0, g.us_max, g.n ? g.bytes / g.n / 1048576.0 : 0.0);
        }
    }
    if (!st.trace.empty()) {
        fprintf(stderr, "[ggml-fpga] 头几步的算子（一步＝同一张权重再次出现之前）：\n%s", st.trace.c_str());
    }
    fflush(stderr);
}

void fpga_init_once() {
    fpga_state & st = g_state;
    if (st.init_done) {
        return;
    }
    st.init_done = true;
    st.enabled   = env_flag("GGML_FPGA", true);
    st.stats     = env_int("GGML_FPGA_STATS", 0);
    if (!env_flag("GGML_FPGA_STATS", false)) {
        st.stats = 0;
    }

    // 量化函数用 llama.cpp 自己的：CPU 内核算同一个 MUL_MAT 时就是这样量化的，两边看到的 Q8_K 行才会逐位相同。
    st.cpu_q = fpga_cpu_quantizer();

    st.model.reset(fpga_make_engine_emulate());
    if (st.cpu_q) {
        st.model->set_quantizer(st.cpu_q);
    }

    if (!st.enabled) {
        st.why = "GGML_FPGA=0，后端关着，算子全部走 CPU";
    } else if (env_flag("GGML_FPGA_EMULATE", false)) {
        st.engine.reset(fpga_make_engine_emulate());
        if (st.cpu_q) {
            st.engine->set_quantizer(st.cpu_q);
        }
        GGML_LOG_INFO("%s: 仿真模式（GGML_FPGA_EMULATE=1）：在进程内调用 v5 核的可移植 C 模型，不碰硬件\n", __func__);
    } else {
        st.engine.reset(fpga_make_engine_board());
        if (!st.engine->why_unavailable().empty()) {
            st.why = st.engine->why_unavailable();
        }
    }

    if (!st.why.empty()) {
        st.enabled = false;
        GGML_LOG_WARN("%s: ggml-fpga 后端不接算子：%s\n", __func__, st.why.c_str());
    }

    if (st.stats) {
        if (st.cpu_q) {
            const int diff = fpga_selfcheck(st.cpu_q);
            if (diff == 0) {
                GGML_LOG_INFO("%s: 量化器一致性自检：256 行 × 16 块，CPU 后端的 quantize_row_q8_K 与参考实现逐位相同\n", __func__);
            } else {
                GGML_LOG_WARN("%s: 量化器一致性自检：256 行里有 %d 行，CPU 后端的 quantize_row_q8_K 与参考实现不逐位相同"
                              "（两路看到的 Q8_K 行不同，等价性测试要连这个一起看）\n", __func__, diff);
            }
        }
        std::atexit(fpga_print_stats);
    }
}

// 静态条件：是不是本后端想接的 MUL_MAT（不看运行期状态）
bool fpga_is_candidate(const ggml_tensor * op) {
    if (op->op != GGML_OP_MUL_MAT) {
        return false;
    }
    const ggml_tensor * src0 = op->src[0];
    const ggml_tensor * src1 = op->src[1];
    if (src0 == nullptr || src1 == nullptr || fpga_gemv_type(src0->type) == 0) {
        return false;
    }
    // 激活只有一行
    if (src1->ne[1] != 1 || src1->ne[2] != 1 || src1->ne[3] != 1) {
        return false;
    }
    // 累加精度是默认的、没有 Hadamard 提示（GGML_OP_MUL_MAT 的 op 参数：[0] 精度，[1] 提示）
    if (ggml_get_op_params_i32(op, 0) != GGML_PREC_DEFAULT || ggml_get_op_params_i32(op, 1) != GGML_HINT_NONE) {
        return false;
    }
    const int64_t ne00 = src0->ne[0];
    const int64_t rows = src0->ne[1];
    if (ne00 < GEMV_K_QK || ne00 % GEMV_K_QK != 0 || ne00 > GEMV_K_MAX_K || src1->ne[0] != ne00) {
        return false;
    }
    if (rows < 1 || rows > GEMV_K_MAX_ROWS || src0->ne[2] != 1 || src0->ne[3] != 1) {
        return false;
    }
    if (op->ne[0] != rows || op->ne[1] != 1 || op->ne[2] != 1 || op->ne[3] != 1 || op->type != GGML_TYPE_F32) {
        return false;
    }
    // 布局：权重行优先连续、激活行内元素连续、结果是连续的 float
    if (!ggml_is_contiguous(src0) || src1->nb[0] != sizeof(float) || op->nb[0] != sizeof(float)) {
        return false;
    }
    return true;
}

bool fpga_supports_op(const ggml_tensor * op) {
    fpga_state & st = g_state;
    switch (op->op) {
        case GGML_OP_NONE:
        case GGML_OP_RESHAPE:
        case GGML_OP_VIEW:
        case GGML_OP_PERMUTE:
        case GGML_OP_TRANSPOSE:
            return true;
        case GGML_OP_MUL_MAT: {
            if (!fpga_is_candidate(op)) {
                return false;
            }
            ++st.asked;
            if (!st.enabled) {
                return false;   // 后端关着：不计拒
            }
            // 权重：缓冲的 usage 是 WEIGHTS，且在主机内存里（本后端的缓冲类型就是 CPU 的缓冲类型）。
            // 调度器在节点还没有缓冲时也会来问，所以只看 src0。
            const ggml_tensor * src0 = op->src[0];
            const bool ok = st.step_ok && src0->buffer != nullptr &&
                            src0->buffer->usage == GGML_BACKEND_BUFFER_USAGE_WEIGHTS &&
                            ggml_backend_buft_is_host(src0->buffer->buft);
            if (ok) {
                ++st.accepted;
            } else {
                ++st.rejected;
            }
            return ok;
        }
        default:
            return false;
    }
}

// 兜底：用 CPU 后端自己的内核算这一个 MUL_MAT（结果与 CPU 路径逐位相同）；拿不到内核就用可移植模型
void fpga_fallback(const fpga_job & job) {
    fpga_state & st = g_state;
#ifdef GGML_FPGA_HAVE_CPU_QUANT
    const struct ggml_type_traits_cpu * tq = ggml_get_type_traits_cpu(GGML_TYPE_Q8_K);
    const struct ggml_type_traits_cpu * tw = ggml_get_type_traits_cpu((enum ggml_type) job.wtype);
    if (tq && tw && tq->from_float && tw->vec_dot) {
        const size_t nb        = (size_t) (job.k / GEMV_K_QK);
        const size_t row_bytes = nb * gemv_k_block_bytes(fpga_gemv_type(job.wtype));
        std::vector<uint8_t> q8(nb * sizeof(gemv_k_q8k));
        tq->from_float(job.x, q8.data(), job.k);
        for (int64_t i = 0; i < job.m; ++i) {
            tw->vec_dot((int) job.k, job.y + i, sizeof(float),
                        (const char *) job.w + i * row_bytes, row_bytes,
                        q8.data(), nb * sizeof(gemv_k_q8k), 1);
        }
        return;
    }
#endif
    st.model->run(job);
}

void fpga_mul_mat(ggml_tensor * dst) {
    fpga_state & st = g_state;
    const ggml_tensor * src0 = dst->src[0];
    const ggml_tensor * src1 = dst->src[1];

    fpga_job job;
    job.wtype = (int) src0->type;
    job.m     = src0->ne[1];
    job.k     = src0->ne[0];
    job.w     = src0->data;
    job.x     = (const float *) ((const char *) src1->data);
    job.y     = (float *) dst->data;
    job.name  = dst->name;
    const size_t nb        = (size_t) (job.k / GEMV_K_QK);
    const size_t row_bytes = nb * gemv_k_block_bytes(fpga_gemv_type(job.wtype));
    const size_t w_bytes   = (size_t) job.m * row_bytes;

    // 一步的边界：这张权重本步已经用过（decode 图里每张权重一步只用一次）
    if (!st.step_w.insert(job.w).second) {
        fpga_close_step();
        ++st.steps;
        st.step_exec = 0;
        st.step_gc   = 0;
        st.step_w.clear();
        st.step_w.insert(job.w);
        st.engine_step_pending = true;
        st.step_ok             = true;
    } else if (st.step_exec == 0) {
        ++st.steps;
    }
    if (st.engine_step_pending) {   // 一步里的第一个算子：让执行路径做这一步开头的复核
        st.engine_step_pending = false;
        st.step_ok = st.engine ? st.engine->begin_step() : false;
        if (!st.step_ok) {
            st.why = st.engine ? st.engine->why_unavailable() : "没有执行路径";
            GGML_LOG_WARN("%s: 这一步不能走执行路径，改用兜底：%s\n", __func__, st.why.c_str());
        }
    }
    ++st.step_exec;

    const fpga_clock::time_point t0 = fpga_clock::now();
    if (!st.step_ok || !st.engine->run(job)) {
        if (st.step_ok) {   // 不是开头就知道不行，是执行路径中途出错：此后新节点不再接，已缓存的走兜底
            const bool was_enabled = st.enabled;
            st.why     = st.engine->why_unavailable();
            st.step_ok = false;
            st.enabled = false;
            if (was_enabled) {
                GGML_LOG_WARN("%s: 执行路径出错（%s），此后改用兜底：%s\n", __func__, dst->name, st.why.c_str());
            }
        }
        ++st.fallback;
        fpga_fallback(job);
    }
    const double us = micros_since(t0);

    ++st.executed;
    st.bytes += (int64_t) w_bytes;
    st.us_total += us;
    st.us_max = std::max(st.us_max, us);
    ++st.by_type[fpga_type_slot(src0->type)];
    if (st.stats) {
        fpga_op_group & g = st.by_name[fpga_group_name(dst->name)];
        g.n++;
        g.us += us;
        g.us_max = std::max(g.us_max, us);
        g.bytes += (int64_t) w_bytes;
        if (st.stats >= 2) {
            st.step_names.push_back(dst->name);
        }
    }
}

// backend interface

const char * fpga_get_name(ggml_backend_t backend) {
    return "FPGA";

    GGML_UNUSED(backend);
}

void fpga_free(ggml_backend_t backend) {
    delete backend;   // 没有每实例的状态：执行路径与计数都在进程级的 g_state 里
}

enum ggml_status fpga_graph_compute(ggml_backend_t backend, ggml_cgraph * cgraph) {
    fpga_state & st = g_state;
    ++st.graph_computes;
    ++st.step_gc;

    for (int i = 0; i < cgraph->n_nodes; i++) {
        ggml_tensor * node = cgraph->nodes[i];
        if ((node->flags & GGML_TENSOR_FLAG_COMPUTE) == 0) {
            continue;
        }
        switch (node->op) {
            case GGML_OP_MUL_MAT:
                fpga_mul_mat(node);
                break;
            case GGML_OP_NONE:
            case GGML_OP_RESHAPE:
            case GGML_OP_VIEW:
            case GGML_OP_PERMUTE:
            case GGML_OP_TRANSPOSE:
                break;
            default:
                GGML_ABORT("%s: unsupported op %s\n", __func__, ggml_op_desc(node));
        }
    }
    return GGML_STATUS_SUCCESS;

    GGML_UNUSED(backend);
}

void fpga_synchronize(ggml_backend_t backend) {
    ++g_state.syncs;   // 本后端的 graph_compute 是同步完成的，这里只为数同步点

    GGML_UNUSED(backend);
}

const struct ggml_backend_i fpga_backend_i = {
    /* .get_name                = */ fpga_get_name,
    /* .free                    = */ fpga_free,
    /* .set_tensor_async        = */ nullptr,
    /* .get_tensor_async        = */ nullptr,
    /* .set_tensor_2d_async     = */ nullptr,
    /* .get_tensor_2d_async     = */ nullptr,
    /* .cpy_tensor_async        = */ nullptr,
    /* .synchronize             = */ fpga_synchronize,
    /* .graph_plan_create       = */ nullptr,
    /* .graph_plan_free         = */ nullptr,
    /* .graph_plan_update       = */ nullptr,
    /* .graph_plan_compute      = */ nullptr,
    /* .graph_compute           = */ fpga_graph_compute,
    /* .event_record            = */ nullptr,
    /* .event_wait              = */ nullptr,
    /* .graph_optimize          = */ nullptr,
};

ggml_guid_t fpga_guid() {
    static ggml_guid guid = { 0x7a, 0x31, 0x0c, 0x5e, 0x9b, 0x42, 0x4d, 0x17, 0xa6, 0x53, 0x2f, 0x88, 0xe1, 0x0d, 0x67, 0x24 };
    return &guid;
}

// device interface

const char * fpga_device_get_name(ggml_backend_dev_t dev) {
    return "FPGA";

    GGML_UNUSED(dev);
}

const char * fpga_device_get_description(ggml_backend_dev_t dev) {
    return "K-quant GEMV in the PL (v5 core)";

    GGML_UNUSED(dev);
}

void fpga_device_get_memory(ggml_backend_dev_t dev, size_t * free, size_t * total) {
    *free  = 0;   // 权重在主机内存里，没有自己的显存可报
    *total = 0;

    GGML_UNUSED(dev);
}

enum ggml_backend_dev_type fpga_device_get_type(ggml_backend_dev_t dev) {
    return GGML_BACKEND_DEVICE_TYPE_ACCEL;

    GGML_UNUSED(dev);
}

void fpga_device_get_props(ggml_backend_dev_t dev, struct ggml_backend_dev_props * props) {
    props->name        = fpga_device_get_name(dev);
    props->description = fpga_device_get_description(dev);
    props->type        = fpga_device_get_type(dev);
    fpga_device_get_memory(dev, &props->memory_free, &props->memory_total);
    props->caps = {
        /* .async                 = */ false,
        /* .host_buffer           = */ false,
        /* .buffer_from_host_ptr  = */ true,
        /* .events                = */ false,
        /* .mmap_support          = */ true,
    };
}

ggml_backend_t fpga_device_init_backend(ggml_backend_dev_t dev, const char * params) {
    fpga_init_once();

    ggml_backend_t backend = new ggml_backend {
        /* .guid    = */ fpga_guid(),
        /* .iface   = */ fpga_backend_i,
        /* .device  = */ dev,
        /* .context = */ nullptr,
    };
    return backend;

    GGML_UNUSED(params);
}

ggml_backend_buffer_type_t fpga_device_get_buffer_type(ggml_backend_dev_t dev) {
    // 与 BLAS 一样：权重就在 CPU 的缓冲类型里（llama-model.cpp 对这种 ACCEL 后端不另建缓冲类型）
    return ggml_backend_cpu_buffer_type();

    GGML_UNUSED(dev);
}

ggml_backend_buffer_t fpga_device_buffer_from_host_ptr(ggml_backend_dev_t dev, void * ptr, size_t size, size_t max_tensor_size) {
    return ggml_backend_cpu_buffer_from_ptr(ptr, size);

    GGML_UNUSED(dev);
    GGML_UNUSED(max_tensor_size);
}

bool fpga_device_supports_op(ggml_backend_dev_t dev, const ggml_tensor * op) {
    fpga_init_once();
    return fpga_supports_op(op);

    GGML_UNUSED(dev);
}

bool fpga_device_supports_buft(ggml_backend_dev_t dev, ggml_backend_buffer_type_t buft) {
    return ggml_backend_buft_is_host(buft);

    GGML_UNUSED(dev);
}

const struct ggml_backend_device_i fpga_device_i = {
    /* .get_name             = */ fpga_device_get_name,
    /* .get_description      = */ fpga_device_get_description,
    /* .get_memory           = */ fpga_device_get_memory,
    /* .get_type             = */ fpga_device_get_type,
    /* .get_props            = */ fpga_device_get_props,
    /* .init_backend         = */ fpga_device_init_backend,
    /* .get_buffer_type      = */ fpga_device_get_buffer_type,
    /* .get_host_buffer_type = */ nullptr,
    /* .buffer_from_host_ptr = */ fpga_device_buffer_from_host_ptr,
    /* .supports_op          = */ fpga_device_supports_op,
    /* .supports_buft        = */ fpga_device_supports_buft,
    /* .offload_op           = */ nullptr,
    /* .event_new            = */ nullptr,
    /* .event_free           = */ nullptr,
    /* .event_synchronize    = */ nullptr,
};

// backend reg interface

const char * fpga_reg_get_name(ggml_backend_reg_t reg) {
    return "FPGA";

    GGML_UNUSED(reg);
}

size_t fpga_reg_get_device_count(ggml_backend_reg_t reg) {
    return 1;

    GGML_UNUSED(reg);
}

ggml_backend_dev_t fpga_reg_get_device(ggml_backend_reg_t reg, size_t index) {
    GGML_ASSERT(index == 0);

    static ggml_backend_device fpga_device = {
        /* .iface   = */ fpga_device_i,
        /* .reg     = */ reg,
        /* .context = */ nullptr,
    };
    return &fpga_device;

    GGML_UNUSED(index);
}

void * fpga_reg_get_proc_address(ggml_backend_reg_t reg, const char * name) {
    if (strcmp(name, "ggml_backend_fpga_print_stats") == 0) {
        return (void *) fpga_print_stats;
    }
    return nullptr;

    GGML_UNUSED(reg);
}

const struct ggml_backend_reg_i fpga_reg_i = {
    /* .get_name         = */ fpga_reg_get_name,
    /* .get_device_count = */ fpga_reg_get_device_count,
    /* .get_device       = */ fpga_reg_get_device,
    /* .get_proc_address = */ fpga_reg_get_proc_address,
};

}  // namespace

ggml_backend_reg_t ggml_backend_fpga_reg(void) {
    static struct ggml_backend_reg fpga_reg = {
        /* .api_version = */ GGML_BACKEND_API_VERSION,
        /* .iface       = */ fpga_reg_i,
        /* .context     = */ nullptr,
    };
    return &fpga_reg;
}

GGML_BACKEND_DL_IMPL(ggml_backend_fpga_reg)
