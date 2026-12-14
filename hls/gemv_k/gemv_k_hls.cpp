// gemv_k_hls.cpp —— v5 K-quant GEMV 核的 Vitis HLS 实现
//
// 算法出处：hls/gemv_k/gemv_k.cpp（可移植 C 模型，与 llama.cpp 通用内核逐位相同）；设计出处：
// docs/archive/qwen3-8b/deployment-plan.md §3.4（通路表与 v5 设计规格）、§3.7（控制面三个出口）；
// 数据结构 ABI 见 gemv_k_abi.h；寄存器偏移以综合后生成的 gemv_k_regs.h 为准（run_hls.py 从工具的寄存器表抄出）。
//
// 一次启动（PS 写好描述符、置 START）处理描述符环里连续的 count 个描述符，每个描述符做一次 GEMV：
//   y[0..M) = W(M×K) · x(K)。q/k/v 这类互相独立的算子可以一次入队，少跑几趟 PS↔PL 的往返。
//   控制面   AXI-Lite 从口：first/count/exit_mode 三个寄存器；同一个从口上挂着三块存储：
//            描述符环（16 项 × 32 字节）、段表（4096 项 × 16 字节）、结果 RAM（151,936 个 float，出口 B 由 PS 经这里读）。
//   权重流   4 个 128 位主口。行数四等分，每个口读自己那一段（连续突发，最长 256 拍、不跨 4 KiB），各喂一个乘加单元。
//   环口     激活口 1 个 128 位主口：开头读 Q8_K 激活行（块在环里按 16 字节对齐存放，每块 304 字节）；
//            结果口 1 个 128 位主口：出口 A/C 在最后把结果从结果 RAM 搬到结果环。
//
// 每个乘加单元每拍处理 64 个权重（一个 256 权重块用 4 拍）。每块 8 条车道的整数部分和与 summs 跟通用内核逐位相同
// （整数加法与顺序无关）；浮点合成的每一步乘、加都照通用内核的顺序写、不融合成 FMA，所以行结果与可移植模型逐位相同。
//
// 一个描述符分两段，都在 run_desc 里：
//   ① 顺序代码（不在 DATAFLOW 区里）：plan 读段表、校验、算每口的配置与突发清单，出错码从这里出；校验通过才 load_act
//      读激活（环口 → Q8_K 块，四个乘加单元各一份）。校验不过时什么都不往流里写。
//   ② DATAFLOW 区（每条流只有一个写者一个读者）：
//      reader×4    按清单从主口读字
//      fill×4      字流 → 权重块（重新对齐到块边界，见 assembler_t）
//      repeat×4    每块重复 4 次（每拍送一次），后面的流水线才能每拍读一条、不带条件读
//      unit×4      每拍解码 64 个权重与 4 组 scale（按类型选好），做整数乘加，每块吐一组整数和与块首的浮点因子
//      accum×4     每拍处理一块的一条车道：d × 整数和，累到这条车道的浮点累加器上
//      basecalc×4  每块一次 base 的递推（Q2_K、Q4_K 用到）
//      rowsnap×4   行末把 8 条车道的累加结果与 base 凑成一份快照
//      finish×4    y = base，再依次加 8 条车道（通用内核的顺序），按出口凑结果字
//      store_out   收结果字写结果 RAM；出口 A/C 再搬到结果环；读回统计
//   流都声明在 run_desc 里：循环体里的流在 RTL 里是同一组物理 FIFO，哪个描述符留在流里的数据都会串到下一个描述符，
//   所以每个进程读走的条数必须与写进来的严格相等（没分到行的口也要把自己那份激活读完）。
//
// 写法上的约定（前两轮综合的教训，见 reports/）：
//   · 取字节、取位这些小函数都强制内联，否则工具把它们当成带存储口的子模块，一次取字节要两千多个 LUT；
//   · 循环里的流显式给深度并指定用 LUTRAM，否则默认落到 BRAM 上，超出方案的资源包络；
//   · 按运行期的拍号在几条车道里选一条，写成逐级二选一。写成一条链上的嵌套三目，工具会当成整条车道的桶形移位；
//   · 每块一次的浮点递推（base）放在每块一次的循环里（启动间隔 8 拍）。放进每拍一次的循环，就成了距离 8 拍的
//     循环携带依赖，浮点链要好几拍，工具只能把它压进一拍，时序差二十多纳秒；
//   · 权重 × Q8 的 64 个乘法器绑到 DSP48：落在 LUT 上每个乘法器要 40 个 LUT，DSP 还有的是。
//
// 对软件的要求（见 gemv_k_abi.h）：段地址 16 字节对齐；除最后一段外长度都是 16 的倍数；激活块按 16 字节对齐
// （每块占 19 个字）；行数是 4 的倍数（三个出口的结果都是 4 行凑一个 128 位字），不是就报 GEMV_K_ERR_ROWS。

// 组块器的车道寄存器是一个 1792 位的 ap_uint（按位段读写，保证综合成寄存器而不是存储器），
// 测试平台与协同仿真的测试代码用同一个值
#ifndef AP_INT_MAX_W
#define AP_INT_MAX_W 2048
#endif

#include <ap_int.h>
#include <hls_stream.h>
#include <hls_vector.h>
#include <string.h>

// C 仿真用的编译器是 clang：它默认允许把「乘再加」融合成 FMA，RTL 里没有这种融合。逐位对拍要求仿真与 RTL 同口径，
// 所以在这里关掉（GCC 不认这个 pragma，会忽略；GCC 构建的可移植模型用 gemv_k.hpp 里的函数属性做同样的事）
#if defined(__clang__)
#pragma clang fp contract(off)
#endif

#include "gemv_k.hpp"
#include "gemv_k_abi.h"

namespace {

typedef ap_uint<128> u128;
typedef ap_uint<64>  u64;
typedef ap_uint<32>  u32;
typedef ap_uint<16>  u16;
typedef ap_uint<8>   u8;

constexpr int QK           = 256;
constexpr int MAX_NB       = GEMV_K_MAX_K / QK;                  // 48
constexpr int NPORT        = 4;
constexpr int LANES        = 64;                                 // 每个乘加单元每拍的权重数
constexpr int CYC          = QK / LANES;                         // 4：一块分 4 拍
constexpr int NG           = LANES / 16;                         // 4：每拍 4 个 16 权重组
constexpr int BLK_LANES    = 210 / 16 + 1;                       // 14：权重块（最长 Q6_K 的 210 字节）按 16 字节一条车道存
constexpr int ACT_WORDS    = GEMV_K_ACT_BLOCK_BYTES / 16;        // 19：环里的一块 Q8_K
constexpr int BURST_BEATS  = 256;
// accum 里车道累加器轮转环的深度：一条车道 8 拍一轮，就是 8 格。循环携带的只有最后那次浮点加（加法器配 7 拍延迟），
// 前面的整数转浮点与乘法是前馈的，在流水线里爱走几拍走几拍。环再深也没用：相邻两块的同一条车道永远只隔 8 拍
constexpr int SR_DEPTH     = 8;
constexpr int RESULT_WORDS = GEMV_K_RESULT_FLOATS / 4;           // 37,984
constexpr int NDESC        = GEMV_K_DESC_RING_SIZE;              // 16
constexpr int DESC_W       = GEMV_K_DESC_BYTES / 4;              // 8
constexpr int NSEG         = GEMV_K_SEG_COUNT;                   // 4096
const u32  T_Q2_K = GEMV_K_Q2_K, T_Q3_K = GEMV_K_Q3_K, T_Q4_K = GEMV_K_Q4_K, T_Q6_K = GEMV_K_Q6_K;

// 每个口一条流水线上的进程，也是 plan 给各进程那份配置在 cfgs 里的序号
constexpr int C_FILL    = 0;
constexpr int C_REPEAT  = 1;
constexpr int C_UNIT    = 2;
constexpr int C_ACCUM   = 3;
constexpr int C_BASE    = 4;
constexpr int C_SNAP    = 5;
constexpr int C_FINISH  = 6;
constexpr int NCFG      = 7;

typedef hls::vector<u128, BLK_LANES> wblk_t;     // 权重块：车道 j 是块内字节 [16j, 16j+16)
typedef hls::vector<u128, ACT_WORDS> ablk_t;     // 环里的一块 Q8_K：19 个字，前 292 字节是 d（4 字节）、256 个 int8、16 个 int16

struct burst_t   { u64 addr; u16 beats; };        // 一条突发；beats 为 0 表示这个口的清单结束
struct cfg_t     { u32 blocks; u32 skip; u32 bs; u32 rows; u32 row0; u32 ok; };
//   ok：描述符没问题才为 1（出错的描述符块数为 0，各进程的循环都是 0 次，也不去读激活流）
//   plan 给每个口的配置：blocks＝块数（＝行数 × 每行块数）；skip、bs 给 fill（起点丢的字节数、块长）；
//   row0、rows 给 finish（本口首行号、行数）
struct isum_t    { float lane[8]; float d; bool first; bool last; };   // 整数和在块末就转成 float，accum 的 8 拍递推里不再做 int→float
//   一个块的整数和（8 条车道）＋浮点合成要用的 d（＝fp16(d)·激活块的 d）＋是不是一行里的首块/末块
struct msum_t    { float m; bool first; };
//   这一块给 base 加的那一项（Q2_K：d·isum − dmin·summs；Q4_K：−dmin·summs，号已经取好；Q3_K、Q6_K：0）＋是不是首块
struct lanev_t   { float value; bool last; };                 // accum → rowsnap：一条车道累加后的值、是不是一行的最后一条
struct rowsnap_t { float base; float lane[8]; };             // 行末累加器快照
struct resw_t    { u32 widx; u128 data; };                    // 结果 RAM 的一个字：连续 4 行的结果
struct stat_t    { u32 beats; u32 ars; };

//------------------------------------------------------------------------------------------
// 取字节、取位与 half → single。都带 INLINE：不内联的话工具把它们当成带存储口的子模块，一次取字节要两千多个 LUT
//------------------------------------------------------------------------------------------
// 第 i 个字节（i 来自完全展开的循环时，内联展开后是常数，纯连线）
inline u8 byte_at(const u128 ln, const int i) {
#pragma HLS INLINE
    return ln(8 * i + 7, 8 * i);
}

// 第 4·c + g 个字节（c 是拍号 0..3，运行期）：四个候选先各取出来，再按 c 选一次
inline u8 byte_at_c4(const u128 ln, const u32 c, const int g) {
#pragma HLS INLINE
    u8 v = byte_at(ln, g);
    if (c == 1) {
        v = byte_at(ln, 4 + g);
    } else if (c == 2) {
        v = byte_at(ln, 8 + g);
    } else if (c == 3) {
        v = byte_at(ln, 12 + g);
    }
    return v;
}

// 一个 256 权重块在 GGUF 里的字节数：Q2_K 84、Q3_K 110、Q4_K 144、Q6_K 210；其它类型 0
inline u32 block_bytes(const u32 type) {
#pragma HLS INLINE
    u32 n = 0;
    if (type == T_Q2_K) {
        n = 84;
    } else if (type == T_Q3_K) {
        n = 110;
    } else if (type == T_Q4_K) {
        n = 144;
    } else if (type == T_Q6_K) {
        n = 210;
    }
    return n;
}

// 浮点与位模式互转：一律经内建 unsigned。不能对 ap_uint 对象直接 memcpy（它不是按裸整数存的，C 仿真下读出来是 0）
inline float f32_from_bits(const unsigned bits) {
#pragma HLS INLINE
    float f;
    memcpy(&f, &bits, 4);
    return f;
}

inline unsigned f32_bits(const float f) {
#pragma HLS INLINE
    unsigned bits;
    memcpy(&bits, &f, 4);
    return bits;
}

// IEEE 754 half → single，逐位精确（与可移植模型同一写法）。次正规数的规格化写成固定 9 步、全部展开：
// 写成 while 循环的话综合出来是个变长延迟的小状态机，会卡住流水线
inline float f16_to_f32(const u16 h) {
#pragma HLS INLINE
    const u32 hv   = h;
    const u32 sign = (hv >> 15) << 31;
    const u32 exp  = (hv >> 10) & 0x1F;
    const u32 man  = hv & 0x3FF;
    u32 m = man;
    u32 e = 0;
    for (int b = 9; b >= 1; --b) {
#pragma HLS UNROLL
        if ((m & 0x400) == 0) {
            m <<= 1;
            e = e + 1;
        }
    }
    u32 bits = sign;
    if (exp == 0) {
        if (man != 0) {
            const u32 expo = 113 - e;                // 次正规数规格化后的指数域
            bits = sign | (expo << 23) | ((m & 0x3FF) << 13);
        }
    } else if (exp == 31) {
        bits = sign | 0x7F800000u | (man << 13);
    } else {
        bits = sign | ((exp + 112) << 23) | (man << 13);
    }
    return f32_from_bits(bits);
}

//------------------------------------------------------------------------------------------
// 块内第 j 个权重解出来的整数值（块内下标 = c·64 + j：j 是拍内道号 0..63，来自完全展开的循环，内联展开后是常数；
// c 是拍号 0..3，运行期）。块就是 GGUF 里的块，字节不动：权重流读到的字节直接进这里。
//   Q2_K 0..3；Q3_K −4..3；Q4_K 0..15；Q6_K −32..31。与可移植模型的 gemv_k_weight_at 同式
// （车道 16 字节一条，所以一个 32 字节组占两条车道；车道号里的 js、k、lb 只随 j 变，选车道只随 c 变）：
//     Q2_K  qs[(c>>1)·32 + jl] 的第 2·((c&1)<<1 | js) 位平面            → 车道 1 + 2·(c>>1) + k
//     Q3_K  同上的两位（车道 2 + 2·(c>>1) + k），再按 hmask[jl]（车道 k）的第 2·((c&1)<<1 | js) + 4·(c>>1) 位
//           决定要不要减 4
//     Q4_K  qs[c·32 + jl] 的低/高半字节（按 js）                          → 车道 1 + 2c + k
//     Q6_K  ql[(c>>1)·64 + js·32 + jl] 的低/高四位（按 c&1），拼上 qh[(c>>1)·32 + jl]
//           的两位（车道 8 + 2·(c>>1) + k），减 32
// 四种类型的取数、移位都先算出来再按 type 选一次，所以每种类型只付一次 4 选 1。
// 选车道不在这里做：按拍号在几条车道里选一条的那几个 128 位二选一，由调用方每拍算一次、64 个权重共用
// （写在里面的话工具不给共享，每个权重各拷一份）。
//------------------------------------------------------------------------------------------
// q2l、q3l、q4l、q6l、q6h：本拍要读的那条车道；hm：hmask 所在的车道 k（下标只随 j 变，不用选）
inline ap_int<8> weight_at(const u32 type, const u128 q2l, const u128 q3l, const u128 hm, const u128 q4l,
                           const u128 q6l, const u128 q6h, const u32 c, const int j) {
#pragma HLS INLINE
    const int js = j >> 5;                       // 拍内前半 0、后半 1
    const int jl = j & 31;                       // 32 字节组内的序号
    const int lb = jl & 15;                      // 车道内字节号
    const bool cl = (c & 1) != 0;
    const bool ch = (c >> 1) != 0;
    // Q2_K
    const u8 q2 = byte_at(q2l, lb);
    const u8 w2 = cl ? ((q2 >> (2 * js + 4)) & 3) : ((q2 >> (2 * js)) & 3);
    // Q3_K
    const u8 q3  = byte_at(q3l, lb);
    const u8 two = cl ? ((q3 >> (2 * js + 4)) & 3) : ((q3 >> (2 * js)) & 3);
    const u8 hmb = byte_at(hm, lb);
    const u8 hi3 = ch ? ((cl ? (hmb >> (js + 6)) : (hmb >> (js + 4))) & 1)
                      : ((cl ? (hmb >> (js + 2)) : (hmb >> js)) & 1);
    // Q4_K
    const u8 q4 = byte_at(q4l, lb);
    const u8 w4 = (js != 0) ? u8(q4 >> 4) : u8(q4 & 0xF);
    // Q6_K
    const u8 lowb = byte_at(q6l, lb);
    const u8 low  = cl ? u8(lowb >> 4) : u8(lowb & 0xF);
    const u8 hb   = byte_at(q6h, lb);
    const u8 hi6  = cl ? ((hb >> (2 * js + 4)) & 3) : ((hb >> (2 * js)) & 3);
    const u8 w6   = low | (hi6 << 4);

    // 化成带符号数，不用减法器：Q3_K「高位是 0 就减 4」就是把 4 位补码的最高两位置 1；Q6_K「减 32」就是把第 5 位取反。
    // 四种都先化成 6 位补码，按类型选一次，再统一按符号位扩展
    const u8 two_hi = two | u8(0xC);
    const ap_uint<4> b3 = (hi3 != 0) ? ap_uint<4>(two) : ap_uint<4>(two_hi);
    const ap_uint<6> b6 = ap_uint<6>(w6 ^ u8(0x20));
    ap_uint<6> v = b6;
    if (type == T_Q2_K) {
        v = ap_uint<6>(w2);
    } else if (type == T_Q3_K) {
        v = ap_uint<6>(ap_int<6>(ap_int<4>(b3)));
    } else if (type == T_Q4_K) {
        v = ap_uint<6>(w4);
    }
    return ap_int<8>(ap_int<6>(v));
}

// 本拍要读的那几条车道（见 weight_at 的表）。每拍调一次，结果给 64 个权重共用
struct lanes_t { u128 q2[2]; u128 q3[2]; u128 q6l[4]; u128 q6h[2]; u128 q4[2]; };

inline lanes_t lanes_at(const wblk_t b, const u32 c) {
#pragma HLS INLINE
    const bool cl = (c & 1) != 0;
    const bool ch = (c >> 1) != 0;
    lanes_t r;
    // 车道先各取成单独的变量再选。直接在 b[...] 上写三目，工具会把它当成「按 c 给整条车道做桶形移位」，
    // 一个二选一变成两千多个 LUT 的移位器
    const u128 b0 = b[0], b1 = b[1], b2 = b[2], b3 = b[3], b4 = b[4], b5 = b[5], b6 = b[6], b7 = b[7], b8 = b[8], b9 = b[9];
    const u128 b10 = b[10], b11 = b[11];
    r.q2[0]  = ch ? b3 : b1;                   // Q2_K：车道 1 + 2·(c>>1) + k
    r.q2[1]  = ch ? b4 : b2;
    r.q3[0]  = ch ? b4 : b2;                   // Q3_K：车道 2 + 2·(c>>1) + k
    r.q3[1]  = ch ? b5 : b3;
    r.q6h[0] = ch ? b10 : b8;                  // Q6_K：qh 在车道 8 + 2·(c>>1) + k
    r.q6h[1] = ch ? b11 : b9;
    r.q6l[0] = ch ? b4 : b0;                   // Q6_K：ql 在车道 4·(c>>1) + 2·js + k（下标 2·js + k）
    r.q6l[1] = ch ? b5 : b1;
    r.q6l[2] = ch ? b6 : b2;
    r.q6l[3] = ch ? b7 : b3;
    // Q4_K（车道 1 + 2c + k）：逐级二选一，先按 c 的第 2 位，再按第 1 位
    const bool c2 = (c & 2) != 0;
    r.q4[0] = cl ? (c2 ? b7 : b3) : (c2 ? b5 : b1);
    r.q4[1] = cl ? (c2 ? b8 : b4) : (c2 ? b6 : b2);
    return r;
}

// 第 g 组（g = 0..3，来自完全展开的循环）的整数 scale（乘到车道部分和上）与 summs 那一项里乘 bsums 的整数；
// 组号在块里是 4c + g。与可移植模型同式。
//   Q2_K：sc[4c+g] & 0xF，summs 用 sc[4c+g] >> 4（sc 在块首 16 字节＝车道 0）；
//   Q3_K：6 位 scale 减 32（scales 在块内 96 起＝车道 6）；
//   Q6_K：int8（块内 192 起＝车道 12）；
//   Q4_K：按 32 权重组（(4c+g)>>1 = 2c + (g>>1)）取 scale 与 min（块内 4 起的 12 字节＝车道 0 的 4..15）。
inline void scales_at(const u32 type, const wblk_t b, const u32 c, const int g, ap_int<8> & sc, ap_int<8> & ssc) {
#pragma HLS INLINE
    const bool cl = (c & 1) != 0;
    const bool ch = (c >> 1) != 0;
    const u128 s0 = b[0];
    const u128 s6 = b[6];
    // Q2_K
    const u8 v2 = byte_at_c4(s0, c, g);
    // Q3_K：低 4 位在 scales[4·(c&1) + g] 的第 4·(c>>1) 个半字节里，高 2 位在 scales[8+g] 的第 2c、2c+1 位
    const u8 lo3raw = cl ? byte_at(s6, 4 + g) : byte_at(s6, g);
    const u8 lo3    = ch ? ((lo3raw >> 4) & 0xF) : (lo3raw & 0xF);
    const u8 h3b    = byte_at(s6, 8 + g);
    const u8 hi3    = ch ? ((cl ? (h3b >> 6) : (h3b >> 4)) & 3) : ((cl ? (h3b >> 2) : h3b) & 3);
    // Q4_K：sc[i] 是块内第 4+i 字节。scale[j]：j<4 取 sc[j] 低 6 位，否则 sc[8+j−4] 低 4 位拼 sc[j−4] 的最高两位；
    //       min[j]：j<4 取 sc[4+j] 低 6 位，否则 sc[8+j−4] 的高半字节拼 sc[4+j−4] 的最高两位。
    //       四个拍各对应一个组，先把 4 个候选都算出来，再按 c 选
    u8 sc4 = 0;
    u8 mn4 = 0;
    for (int cc = 0; cc < 4; ++cc) {
#pragma HLS UNROLL
        const int j   = 2 * cc + (g >> 1);
        const u8 s_j  = byte_at(s0, 4 + j);      // sc[j]
        const u8 s_jm = byte_at(s0, j);          // sc[j − 4]
        const u8 s_8j = byte_at(s0, 8 + j);      // sc[4 + j]
        const u8 a = (j < 4) ? u8(s_j & 0x3F) : u8((s_8j & 0xF) | ((s_jm >> 6) << 4));
        const u8 m = (j < 4) ? u8(s_8j & 0x3F) : u8(((s_8j >> 4) & 0xF) | ((s_j >> 6) << 4));
        if (c == cc) {
            sc4 = a;
            mn4 = m;
        }
    }
    // Q6_K
    const u8 v6 = byte_at_c4(b[12], c, g);

    if (type == T_Q2_K) {
        sc  = ap_int<8>(v2 & 0xF);
        ssc = ap_int<8>(v2 >> 4);
    } else if (type == T_Q3_K) {
        // 6 位补码减 32 ＝ 把第 5 位取反，再按符号位扩展
        sc  = ap_int<8>(ap_int<6>((lo3 | (hi3 << 4)) ^ 0x20));
        ssc = 0;
    } else if (type == T_Q4_K) {
        sc  = ap_int<8>(sc4);
        ssc = ap_int<8>(mn4);
    } else {
        sc  = ap_int<8>(v6);                     // int8：位模式照抄
        ssc = 0;
    }
}

// 块首的 fp16 位模式：d 与 dmin（Q3_K、Q6_K 没有 dmin，返回 0）
inline u16 d_bits(const u32 type, const wblk_t b) {
#pragma HLS INLINE
    const u16 lo2 = byte_at(b[5], 0);      // Q2_K：块内 80、81
    const u16 hi2 = byte_at(b[5], 1);
    const u16 lo3 = byte_at(b[6], 12);     // Q3_K：块内 108、109
    const u16 hi3 = byte_at(b[6], 13);
    const u16 lo4 = byte_at(b[0], 0);      // Q4_K：块内 0、1
    const u16 hi4 = byte_at(b[0], 1);
    const u16 lo6 = byte_at(b[13], 0);     // Q6_K：块内 208、209
    const u16 hi6 = byte_at(b[13], 1);
    const u16 v2  = lo2 | (hi2 << 8);
    const u16 v3  = lo3 | (hi3 << 8);
    const u16 v4  = lo4 | (hi4 << 8);
    const u16 v6  = lo6 | (hi6 << 8);
    return type == T_Q2_K ? v2 : type == T_Q3_K ? v3 : type == T_Q4_K ? v4 : v6;
}

inline u16 dmin_bits(const u32 type, const wblk_t b) {
#pragma HLS INLINE
    const u16 lo2 = byte_at(b[5], 2);      // Q2_K：块内 82、83
    const u16 hi2 = byte_at(b[5], 3);
    const u16 lo4 = byte_at(b[0], 2);      // Q4_K：块内 2、3
    const u16 hi4 = byte_at(b[0], 3);
    const u16 v2  = lo2 | (hi2 << 8);
    const u16 v4  = lo4 | (hi4 << 8);
    return type == T_Q2_K ? v2 : type == T_Q4_K ? v4 : u16(0);
}

//------------------------------------------------------------------------------------------
// 组块：把 128 位的字流按 bs 字节一块重新对齐。块的起点可能落在字中间（行字节数不是 16 的倍数，
// 或者一个口的范围从某一行开始），所以不能直接按字切。
//
// 块按 16 字节一条车道存，车道 j 是块内字节 [16j, 16j+16)。一条车道以块内车道边界起头，跨在上一个字和
// 这个字上：等于把（上一个字，这个字）拼成 32 字节，从某一个字节起取 16 个（merge_rot）。
// 每个字里恰好有一个车道末尾：字的开头落在当前块的车道 j 里，车道 j 的 16 个字节就到齐了（j 由字的位置算出）。
//
// 块完成的判据是「这个字含有当前块的最后一个字节」，不是「最后一条车道到齐」：块长不是 16 的倍数时
// 最后一条车道的末端落在下一块里（或者根本不存在），等它就等不到了。所以发块的那一个字里：
//   · 末车道只取块长以内的字节（起点落在这个字里就从（0, 这个字）取，落在上一个字里就从（上一个字，这个字）取）；
//   · 其余车道取状态的值。
// skip：开头这个字里有 skip 个字节属于别的范围，先丢掉。发出去的块里，车道号 ≥ 每块车道数的那些是旧数据，
// 读的一方只按类型读块长以内的字节，不会碰到。
// 车道存在一个宽寄存器里（按位段读写，车道号是循环下标、展开后是常数），不让工具把它推成存储器。
// 状态只用「下一个字的开头在当前块里的位置」q（块首之前是负数）：要判断的三件事都只跟它有关——
// 这个字的开头落在哪条车道里（q ≥ 0 时是 q >> 4）、块是否完成（q + 16 ≥ bs）、末车道的起点在哪（16·(车道数−1) − q）。
//------------------------------------------------------------------------------------------
// 从（lo 在前、mid 在后）拼成的 256 字节里，取从 lo 的第 d 字节起的 16 字节。d 是 0..15 里的偶数：四种块长都是偶数，
// 口的起点（skip）也是偶数，车道起点永远落在偶数字节上。按 2、4、8 字节三级做桶形移位，每级是整段的一次二选一。
// （不写成逐字节的 16 选 1：那样综合出来每个字节一条 15 层的优先链，两个移位器就要三千八百个 LUT）
inline u128 merge_rot(const u128 mid, const u128 lo, const u32 d) {
#pragma HLS INLINE
    const ap_uint<256> cat = (ap_uint<256>(mid) << 128) | ap_uint<256>(lo);
    ap_uint<240> s1;                                   // 去掉开头 0 或 2 字节，留 30 字节
    if ((d & 2) != 0) {
        s1 = ap_uint<240>(cat >> 16);
    } else {
        s1 = cat(239, 0);
    }
    ap_uint<208> s2;                                   // 再去掉 0 或 4 字节，留 26 字节（后面还要能再去 8 字节）
    if ((d & 4) != 0) {
        s2 = ap_uint<208>(s1 >> 32);
    } else {
        s2 = s1(207, 0);
    }
    if ((d & 8) != 0) {                                // 再去掉 0 或 8 字节，取低 16 字节
        return u128(s2 >> 64);
    }
    return u128(s2(127, 0));
}

template <int NL>
struct assembler_t {
    static const int WB = NL * 128;
    ap_uint<WB> lane;         // 当前块已经凑齐的车道：车道 i 占位 [128i, 128i+128)
    u128 prev;                // 上一个字
    ap_int<12> q;             // 下一个字的开头在当前块里的位置（块首之前是负数）
    u32  emitted;

    void init(const u32 skip) {
#pragma HLS INLINE
        lane    = 0;
        prev    = 0;
        q       = ap_int<12>(-(int) skip);
        emitted = 0;
    }

    // 可能当末车道的是哪几条：块长 84、110、144、210 → 6、7、9、14 条车道 → 末车道是 5、6、8、13。
    // 发块时只有这几条车道要换成 rl，其余车道那个二选一不建
    static bool last_cand(const int i) {
#pragma HLS INLINE
        return i == 5 || i == 6 || i == 8 || i == 13;
    }

    // 喂一个字（bs 是块长）。这个字凑齐了一块就返回 true，块在 rec 里
    bool step(const u128 w, const u32 bs, hls::vector<u128, NL> & rec) {
#pragma HLS INLINE
        // 位置都收在 12 位里（块长至多 210，位置至多 225）：32 位的加法、比较一拍走不完，时序过不了
        const ap_int<12> bsq  = ap_int<12>(bs.to_int());
        const int   nlans = (int) ((bs + 15) >> 4);
        const bool  wr    = (q >= 0);                   // 这个字开头所在的车道，16 个字节到齐了
        const int   j     = wr ? (q >> 4).to_int() : 0;
        const bool  emit  = (q + 16 >= bsq);            // 这个字含有当前块的最后一个字节：块完成
        const u32   d     = wr ? (u32) (16 - (q & 15).to_int()) : u32(0);   // 车道 j 的起点到这个字开头的距离（2..16；16 表示从这个字开头取）
        const u32   dl    = (u32) (16 * (nlans - 1) - q.to_int() + 16);   // 末车道起点在（上一个字，这个字）里的偏移，再加 16
        const u128  r1    = (d == 16) ? w : merge_rot(w, prev, d);
        // 末车道：起点落在这个字里就是（这个字, 0），落在上一个字里就是（上一个字，这个字）；块长以外的字节是 0
        const bool hi_in_w = (dl & 16) != 0;
        const u128 rl     = merge_rot(hi_in_w ? u128(0) : w, hi_in_w ? w : prev, dl & 15);
        ap_uint<WB> nxt = lane;
        for (int i = 0; i < NL; ++i) {
#pragma HLS UNROLL
            const u128 li = lane(128 * i + 127, 128 * i);
            const u128 nv = (wr && i == j) ? r1 : li;         // 到齐的车道写入 r1
            nxt(128 * i + 127, 128 * i) = nv;
            rec[i] = (last_cand(i) && emit && i == nlans - 1) ? rl : nv;
        }
        lane = nxt;
        if (emit) {
            ++emitted;
            q += ap_int<12>(16) - bsq;
        } else {
            q += ap_int<12>(16);
        }
        prev = w;
        return emit;
    }
};

template <int NL>
void assemble(hls::stream<u128> & in, const u32 bs, const u32 skip, const u32 count,
              hls::stream<hls::vector<u128, NL>> & out) {
    assembler_t<NL> as;
    as.init(skip);
    // 最后一块的最后一个字节落在第 (skip + count·bs − 1) >> 4 个字里：读这么多字正好把最后一块发出去，
    // 一个不多一个不少（读口给的也就是这么多）。循环界先算好，不拿「已经发了几块」当退出条件：
    // 那是个 32 位的比较加自增，要在一拍里走完，时序过不了
    if (count == 0) {
        return;
    }
    const u32 nwords = (u32) ((((u64) skip + (u64) count * bs - 1) >> 4) + 1);
    for (u32 i = 0; i < nwords; ++i) {
#pragma HLS PIPELINE II=1
        const u128 w = in.read();
        hls::vector<u128, NL> rec;
        if (as.step(w, bs, rec)) {
            out.write(rec);
        }
    }
}

//------------------------------------------------------------------------------------------
// 规划：读段表、校验、算每个口的配置与突发清单。出错码从这里出；出错时配置里 ok=0、块数 0，清单只有收尾项
//------------------------------------------------------------------------------------------
void plan(u32 type, u32 k, u32 rows, u32 seg_start, u32 seg_count, u32 exit_mode, u64 act_addr, u64 res_addr,
          const u32 segments[NSEG * 4], hls::stream<burst_t> bursts[NPORT], hls::stream<cfg_t> cfgs[NPORT][NCFG],
          hls::stream<u32> & go_s, hls::stream<u32> & err_s) {
    const u32 bs = block_bytes(type);
    u32 err = GEMV_K_ERR_NONE;
    if (bs == 0) {
        err = GEMV_K_ERR_TYPE;
    } else if (k == 0 || k > GEMV_K_MAX_K || (k & 255) != 0) {
        err = GEMV_K_ERR_K;
    } else if (seg_count == 0 || seg_count > NSEG || seg_start >= NSEG || seg_start + seg_count > NSEG) {
        err = GEMV_K_ERR_SEGS;
    } else if (rows == 0 || rows > GEMV_K_RESULT_FLOATS || (rows & 3) != 0) {
        err = GEMV_K_ERR_ROWS;                  // 三个出口的结果都是 4 行凑一个 128 位字
    } else if ((act_addr & 15) != 0 || (res_addr & 15) != 0) {
        err = GEMV_K_ERR_ADDR;                    // 环上的地址都是按 128 位字访问的，要 16 字节对齐
    }
    const u32 nb        = k >> 8;
    const u32 row_bytes = nb * bs;
    u64 total = 0;
    if (err == GEMV_K_ERR_NONE) {
        for (u32 s = 0; s < seg_count; ++s) {
#pragma HLS PIPELINE II=2
            const u32 a0  = segments[(seg_start + s) * 4 + GEMV_K_S_ADDR_LO];
            const u32 len = segments[(seg_start + s) * 4 + GEMV_K_S_LEN];
            if ((a0 & 15) != 0 || (s + 1 < seg_count && (len & 15) != 0)) {
                err = GEMV_K_ERR_LEN;                  // 段地址要 16 字节对齐；除最后一段外长度是 16 的倍数
            }
            total += len;
        }
        if (total != (u64) rows * (u64) row_bytes) {
            err = GEMV_K_ERR_LEN;
        }
    }
    // 激活与出错码先交给后面的进程：load_act 看着 ok 决定读不读，store_out 最后把出错码送出去
    u32 ok = 1;
    if (err != GEMV_K_ERR_NONE) {
        ok = 0;
    }
    go_s.write(ok);
    err_s.write(err);

    // 行数四等分到 4 个口：按 4 行一个结果字来分，每个口的结果字才是对齐的
    u32 nu = 0;                                      // 总 unit 数
    if (err == GEMV_K_ERR_NONE) {
        nu = rows >> 2;
    }
    u32 start = 0;
    for (u32 p = 0; p < NPORT; ++p) {
        u32 np = nu >> 2;                            // 本口的 unit 数（每个 unit 是 4 行）
        if (p < (nu & 3)) {
            np = np + 1;
        }
        cfg_t cf;
        cf.blocks = np * 4 * nb;
        cf.rows   = np * 4;
        cf.row0   = start * 4;
        cf.bs     = bs;
        cf.ok     = ok;
        cf.skip   = (u32) (((u64) start * 4 * row_bytes) & 15);    // 起点落在字中间：头几个字节属于上一个口最后一行，丢掉
        for (int c = 0; c < NCFG; ++c) {
#pragma HLS UNROLL
            cfgs[p][c].write(cf);
        }
        const u64 b0 = (u64) start * 4 * row_bytes;                // 逻辑字节范围 [b0, b1)
        const u64 b1 = b0 + (u64) np * 4 * row_bytes;
        if (ok != 0 && b1 > b0) {
            const u64 beat0 = b0 >> 4;
            const u64 beat1 = (b1 + 15) >> 4;
            u64 off = 0;                                            // 段首在逻辑流里的字节位置
            for (u32 s = 0; s < seg_count; ++s) {
                const u64 s_addr = ((u64) segments[(seg_start + s) * 4 + GEMV_K_S_ADDR_HI] << 32)
                                 | (u64) segments[(seg_start + s) * 4 + GEMV_K_S_ADDR_LO];
                const u32 len    = segments[(seg_start + s) * 4 + GEMV_K_S_LEN];
                const u64 f0     = off >> 4;                        // 段首的逻辑拍（非末段的长度都是 16 的倍数）
                const u64 f1     = (off + len + 15) >> 4;
                const u64 a      = (beat0 > f0) ? beat0 : f0;       // 本口范围与这一段的交
                const u64 b      = (beat1 < f1) ? beat1 : f1;
                if (a < b) {
                    u64 addr = s_addr + ((a - f0) << 4);
                    u64 n    = b - a;
                    while (n > 0) {
                        // 每条突发不超过 256 拍，也不跨 4 KiB 边界
                        u64 m       = (n > (u64) BURST_BEATS) ? (u64) BURST_BEATS : n;
                        const u64 e = (u64) BURST_BEATS - ((addr >> 4) & (BURST_BEATS - 1));
                        if (m > e) {
                            m = e;
                        }
                        burst_t bu;
                        bu.addr  = addr;
                        bu.beats = m.range(15, 0);
                        bursts[p].write(bu);
                        addr += m << 4;
                        n    -= m;
                    }
                }
                off += len;
            }
        }
        burst_t end;
        end.addr  = 0;
        end.beats = 0;                                              // 清单结束
        bursts[p].write(end);
        start += np;
    }
}

//------------------------------------------------------------------------------------------
// 读口：按突发清单从一个主口读字
//------------------------------------------------------------------------------------------
void reader(hls::stream<burst_t> & bursts, u128 * port, hls::stream<u128> & out, hls::stream<stat_t> & stat) {
    stat_t st;
    st.beats = 0;
    st.ars   = 0;
    bool run = true;
    while (run) {
        const burst_t bu = bursts.read();
        if (bu.beats == 0) {
            run = false;
        } else {
            const u64 base = bu.addr >> 4;
            for (u32 i = 0; i < bu.beats.to_uint(); ++i) {
#pragma HLS PIPELINE II=1
                out.write(port[base + i]);
            }
            st.beats += bu.beats;
            ++st.ars;
        }
    }
    stat.write(st);
}

void fill(hls::stream<cfg_t> & cfgs, hls::stream<u128> & in, hls::stream<wblk_t> & out) {
    const cfg_t cf = cfgs.read();
    if (cf.ok != 0) {
        assemble<BLK_LANES>(in, cf.bs, cf.skip, cf.blocks, out);
    }
}

// 每块送 4 次（每拍一次）：后面的流水线才能做到「每拍读一条、不带条件读」。
// 记录在一个不流水的外层循环里装进寄存器、内层循环连着送：融进后面的拍循环就得「每四拍有条件地装一次」，
// 1792 位每位要多一个二选一
void repeat(hls::stream<cfg_t> & cfgs, hls::stream<wblk_t> & blkq, hls::stream<wblk_t> & recq) {
    const cfg_t cf = cfgs.read();
    for (u32 b = 0; b < cf.blocks; ++b) {
        const wblk_t blk = blkq.read();
        for (int c = 0; c < CYC; ++c) {
#pragma HLS PIPELINE II=1
            recq.write(blk);
        }
    }
}

//------------------------------------------------------------------------------------------
// 激活行：环口 → 块，四个乘加单元各一份。规划没报错（ok 为 1）才读；环口在 DATAFLOW 区里只归这一个进程。
// 块在环里按 16 字节对齐存放（每块 19 个字，前 292 字节有效），直通就行，不用组块
//------------------------------------------------------------------------------------------
void load_act(hls::stream<u32> & go_s, u32 k, u64 act_addr, u128 * ring, hls::stream<ablk_t> acts[NPORT]) {
    const u32 ok = go_s.read();
    if (ok != 0) {
        const u32 nb   = k >> 8;
        const u64 base = act_addr >> 4;
        for (u32 b = 0; b < nb; ++b) {
            ablk_t rec;
            // 19 个字在里层循环里一拍一个地读：合成一条 19 拍的突发。写在一个不流水的循环体里的话，
            // 工具按「一个读口、19 次访问」排，启动间隔成了 19 拍
            for (int i = 0; i < ACT_WORDS; ++i) {
#pragma HLS PIPELINE II=1
                rec[i] = ring[base + b * ACT_WORDS + i];
            }
            for (int p = 0; p < NPORT; ++p) {
#pragma HLS UNROLL
                acts[p].write(rec);
            }
        }
    }
}

//------------------------------------------------------------------------------------------
// 乘加单元：装激活，再逐拍解码、做整数乘加，每块吐一组整数和与浮点合成要用的两个量。
// 解码与乘加放在同一条拍流水线里（试过拆成两个进程：多出来的流寄存器和延迟线比省下的多）
//------------------------------------------------------------------------------------------
void unit(hls::stream<cfg_t> & cfgs, hls::stream<wblk_t> & recs, hls::stream<ablk_t> & acts, u32 type, u32 k,
          hls::stream<isum_t> & out, hls::stream<msum_t> & mout) {
    const cfg_t cf = cfgs.read();
    const u32   nb = k >> 8;

    ap_uint<512> act_qw[MAX_NB * CYC];     // 第 b 块第 c 拍的 64 个 Q8
    ap_uint<64>  act_bw[MAX_NB * CYC];     // 第 b 块第 c 拍那 4 组的 bsums（bsums[4c..4c+3]）
    float        act_d[MAX_NB];            // 第 b 块的 d
#pragma HLS BIND_STORAGE variable=act_qw type=ram_2p impl=lutram latency=1
#pragma HLS BIND_STORAGE variable=act_bw type=ram_2p impl=lutram latency=1
#pragma HLS BIND_STORAGE variable=act_d  type=ram_2p impl=lutram latency=1

    // 装激活。描述符没问题（ok）时四个口都要把自己那份读完：没分到行的口也一样，流里留下数据会串到下一个描述符
    if (cf.ok != 0) {
        for (u32 b = 0; b < nb; ++b) {
            const ablk_t a = acts.read();
            act_d[b] = f32_from_bits(a[0](31, 0).to_uint());            // d：字节 0..3
            for (int c = 0; c < CYC; ++c) {
#pragma HLS UNROLL
                ap_uint<512> qw = 0;
                ap_uint<64>  wb = 0;
                for (int i = 0; i < 64; ++i) {
#pragma HLS UNROLL
                    const int at = 4 + 64 * c + i;                      // qs[i]：字节 4 起
                    qw(8 * i + 7, 8 * i) = byte_at(a[at >> 4], at & 15);
                }
                for (int g = 0; g < NG; ++g) {
#pragma HLS UNROLL
                    const int at = 260 + 2 * (4 * c + g);               // bsums[4c+g]：字节 260+2·(4c+g) 起
                    const u16 lo = byte_at(a[at >> 4], at & 15);
                    const u16 hi = byte_at(a[(at + 1) >> 4], (at + 1) & 15);
                    wb(16 * g + 15, 16 * g) = lo | (hi << 8);
                }
                act_qw[b * CYC + c] = qw;
                act_bw[b * CYC + c] = wb;
            }
        }
    }

    ap_int<27> acc[8];       // 本块各车道的部分和：每拍累加一次，块末吐出累加后的值并归零
    ap_int<27> acc_s = 0;
    for (int l = 0; l < 8; ++l) {
#pragma HLS UNROLL
        acc[l] = 0;
    }
    ap_uint<7> bi = 0;        // 当前块在一行里的序号
    const ap_uint<7> nb7 = (ap_uint<7>) nb;   // 一行至多 48 块：序号用窄位宽，比较、自增一拍走得完
    for (u32 it = 0; it < cf.blocks * CYC; ++it) {
#pragma HLS PIPELINE II=1
        const u32          c    = it & (CYC - 1);
        const wblk_t       blk  = recs.read();
        const ap_uint<512> qw   = act_qw[bi * CYC + c];
        const ap_uint<64>  bw   = act_bw[bi * CYC + c];

        // 解码：本拍要读的车道先选好（一次），再给 64 个权重取字节、按类型选
        const lanes_t ln = lanes_at(blk, c);
        ap_int<8> w[LANES];
        ap_int<8> sc[NG];
        ap_int<8> ssc[NG];
        for (int j = 0; j < LANES; ++j) {
#pragma HLS UNROLL
            const int k  = (j >> 4) & 1;
            const int jk = (j >> 4) & 3;                             // 2·js + k
            w[j] = weight_at(type, ln.q2[k], ln.q3[k], blk[k], ln.q4[k], ln.q6l[jk], ln.q6h[k], c, j);
        }
        for (int g = 0; g < NG; ++g) {
#pragma HLS UNROLL
            scales_at(type, blk, c, g, sc[g], ssc[g]);
        }

        ap_int<16> a[NG][8];
        for (int g = 0; g < NG; ++g) {
#pragma HLS UNROLL
            for (int l = 0; l < 8; ++l) {
#pragma HLS UNROLL
                const int j0 = g * 16 + l;
                const int j1 = j0 + 8;
                const ap_int<8> q0(qw(8 * j0 + 7, 8 * j0));
                const ap_int<8> q1(qw(8 * j1 + 7, 8 * j1));
                ap_int<16> p0;
                ap_int<16> p1;
#pragma HLS BIND_OP variable=p0 op=mul impl=dsp
#pragma HLS BIND_OP variable=p1 op=mul impl=dsp
                p0 = w[j0] * q0;
                p1 = w[j1] * q1;
                a[g][l] = p0 + p1;
            }
        }
        ap_int<26> s[8];
        ap_int<26> ss = 0;
        for (int l = 0; l < 8; ++l) {
#pragma HLS UNROLL
            s[l] = a[0][l] * sc[0] + a[1][l] * sc[1] + a[2][l] * sc[2] + a[3][l] * sc[3];
        }
        for (int g = 0; g < NG; ++g) {
#pragma HLS UNROLL
            ss = ss + ap_int<16>(bw(16 * g + 15, 16 * g)) * ssc[g];
        }
        const bool last_beat = (c == CYC - 1);
        ap_int<27> sn[8];
        const ap_int<27> ssn = acc_s + ss;
        for (int l = 0; l < 8; ++l) {
#pragma HLS UNROLL
            sn[l]  = acc[l] + s[l];
            acc[l] = last_beat ? ap_int<27>(0) : sn[l];
        }
        acc_s = last_beat ? ap_int<27>(0) : ssn;
        if (last_beat) {
            const float d    = f16_to_f32(d_bits(type, blk)) * act_d[bi];    // 可移植模型：d = fp16(d) · 激活块的 d
            const float dmin = f16_to_f32(dmin_bits(type, blk)) * act_d[bi]; // Q3_K、Q6_K 没有 dmin，是 0
            isum_t r;
            for (int l = 0; l < 8; ++l) {
#pragma HLS UNROLL
                r.lane[l] = (float) ap_int<26>(sn[l]);
            }
            r.d     = d;
            r.first = (bi == 0);
            r.last  = (bi == nb7 - 1);
            out.write(r);
            msum_t mr;
            mr.m     = 0.0f;                          // 这一块给 base 加的那一项，顺序同通用内核
            mr.first = (bi == 0);
            if (type == T_Q2_K) {
                const int isum = sn[0].to_int() + sn[1].to_int() + sn[2].to_int() + sn[3].to_int() + sn[4].to_int()
                               + sn[5].to_int() + sn[6].to_int() + sn[7].to_int();   // 通用内核里的 isum
                mr.m = d * (float) isum - dmin * (float) ssn.to_int();
            } else if (type == T_Q4_K) {
                mr.m = -(dmin * (float) ssn.to_int()); // 通用内核：base −= dmin·summs；取负是精确的，并进 base 的加法里
            }
            mout.write(mr);
            if (bi == nb7 - 1) {
                bi = 0;
            } else {
                bi = bi + 1;
            }
        }
    }
}

//------------------------------------------------------------------------------------------
// 浮点合成，车道：每拍处理一块的一条车道（块 b 的车道 l 在第 8b + l 拍），II=1。
//   每一拍：车道累加器 lane[l] = lane[l] + d × 整数和（首块是 0 + d × 整数和，与可移植模型的初值 0 一致；Q2_K 不用车道，记 0）
// 乘、加照通用内核的顺序写、不融合。base 的递推不在这里：它每块才做一次，在 basecalc 里。
// 8 条车道的累加器与当前块的 8 个整数和都存成每拍移一位的移位寄存器：这一拍轮到的车道在第 0 格，更新后放到第 7 格，
// 8 拍后再次轮到（循环携带的依赖有 8 拍余量）。不用运行期下标的数组：那样综合出来是一堆多路选择。
//------------------------------------------------------------------------------------------
void accum(hls::stream<cfg_t> & cfgs, hls::stream<isum_t> & in, u32 type, hls::stream<lanev_t> & out) {
    const cfg_t cf = cfgs.read();
    float     sr[SR_DEPTH];  // 车道累加器的轮转环：第 0 格是这一拍的车道，更新后放到最后一格
    float     is[8];          // 当前块的整数和（块末已转 float）：块首装进来，每拍移一位
    for (int l = 0; l < SR_DEPTH; ++l) {
#pragma HLS UNROLL
        sr[l] = 0.0f;
    }
    for (int l = 0; l < 8; ++l) {
#pragma HLS UNROLL
        is[l] = 0.0f;
    }
    isum_t cur;
    cur.d     = 0.0f;
    cur.first = true;
    cur.last  = false;
    for (int l = 0; l < 8; ++l) {
#pragma HLS UNROLL
        cur.lane[l] = 0.0f;
    }
    for (u32 it = 0; it < cf.blocks * 8; ++it) {
#pragma HLS PIPELINE II=1
        const u32 l = it & 7;
        if (l == 0) {
            cur = in.read();                         // 一块进来一次，接下来 8 拍都用它
        }
        for (int i = 0; i < 8; ++i) {
#pragma HLS UNROLL
            is[i] = (l == 0) ? cur.lane[i] : (i < 7 ? is[i + 1] : 0.0f);   // 先装当前块的整数和
        }
        float prod;
#pragma HLS BIND_OP variable=prod op=fmul impl=fulldsp latency=4
        prod = cur.d * is[0];
        float nv;
#pragma HLS BIND_OP variable=nv op=fadd impl=fulldsp latency=4
        nv = (cur.first ? 0.0f : sr[0]) + prod;
        for (int i = 0; i < SR_DEPTH; ++i) {
#pragma HLS UNROLL
            sr[i] = (i == SR_DEPTH - 1) ? nv : sr[i + 1];                           // 再更新这一拍的车道
        }
        lanev_t e;
        e.value = (type == T_Q2_K) ? 0.0f : nv;
        e.last  = (l == 7 && cur.last);
        out.write(e);
    }
}

//------------------------------------------------------------------------------------------
// 浮点合成，base：每块递推一次，base += m（可移植模型里累加器初值是 0，首块那一次加照做，结果相同）。
// 这是个每块一次的循环，启动间隔 8 拍：上一次的浮点加有 8 拍余量（加法器配成 7 拍延迟，够上 300 MHz）
//------------------------------------------------------------------------------------------
void basecalc(hls::stream<cfg_t> & cfgs, hls::stream<msum_t> & in, hls::stream<float> & out) {
    const cfg_t cf = cfgs.read();
    float base = 0.0f;
    for (u32 b = 0; b < cf.blocks; ++b) {
#pragma HLS PIPELINE II=8
        const msum_t r = in.read();
        float nb;
#pragma HLS BIND_OP variable=nb op=fadd impl=fulldsp latency=4
        nb = (r.first ? 0.0f : base) + r.m;         // 一行的首块归零（可移植模型的累加器每行从 0 起）
        base = nb;
        out.write(base);
    }
}

//------------------------------------------------------------------------------------------
// 浮点合成，第二级：把一行里 8 条车道的累加结果凑成快照。结果按（块，车道）的顺序到，
// 每拍移一位地存着最近 7 拍的值；末块的第 7 条车道那一拍发快照：移位之后 8 格正好是车道 0..7。
// 每块的 base 由 basecalc 送来，块首那一拍读一次
//------------------------------------------------------------------------------------------
void rowsnap(hls::stream<cfg_t> & cfgs, hls::stream<lanev_t> & in, hls::stream<float> & bases, hls::stream<rowsnap_t> & out) {
    const cfg_t cf = cfgs.read();
    float v[8];
    float base = 0.0f;
    for (int l = 0; l < 8; ++l) {
#pragma HLS UNROLL
        v[l] = 0.0f;
    }
    for (u32 it = 0; it < cf.blocks * 8; ++it) {
#pragma HLS PIPELINE II=1
        const lanev_t e = in.read();
        const u32    l = it & 7;
        if (l == 0) {
            base = bases.read();
        }
        for (int i = 0; i < 8; ++i) {
#pragma HLS UNROLL
            v[i] = (i == 7) ? e.value : v[i + 1];
        }
        if (l == 7 && e.last) {
            rowsnap_t s;
            s.base = base;
            for (int i = 0; i < 8; ++i) {
#pragma HLS UNROLL
                s.lane[i] = v[i];
            }
            out.write(s);
        }
    }
}

//------------------------------------------------------------------------------------------
// 行末：y = base，再依次加 8 条车道（通用内核的顺序）；连续 4 行凑一个结果字（三个出口都一样，
// 结果 RAM 是 37,984 个 128 位字，正好放 151,936 个 float）
//------------------------------------------------------------------------------------------
void finish(hls::stream<cfg_t> & cfgs, hls::stream<rowsnap_t> & in, u32 type, hls::stream<resw_t> & out) {
    const cfg_t cf = cfgs.read();
    float last_y[3];                // 最近三行的结果。行末求和那串加法在流水线里很靠后，结果从那里直接进延迟线，
    last_y[0] = 0.0f;               // 不回头读寄存器（一个结果字是连续 4 行：前三行加当前行）
    last_y[1] = 0.0f;
    last_y[2] = 0.0f;
    u32   row = 0;
    while (row < cf.rows) {
#pragma HLS PIPELINE II=8
        const rowsnap_t s = in.read();
        float y = s.base;
        if (type != T_Q2_K) {       // Q2_K 的行结果就是 base（通用内核如此，不多加 8 次零）
            for (int l = 0; l < 8; ++l) {
#pragma HLS UNROLL
                y = y + s.lane[l];
            }
        }
        if ((row & 3) == 3) {
            resw_t r;
            r.widx        = (cf.row0 >> 2) + (row >> 2);
            r.data(31, 0) = f32_bits(last_y[2]);
            r.data(63, 32) = f32_bits(last_y[1]);
            r.data(95, 64) = f32_bits(last_y[0]);
            r.data(127, 96) = f32_bits(y);
            out.write(r);
        }
        last_y[2] = last_y[1];
        last_y[1] = last_y[0];
        last_y[0] = y;
        ++row;
    }
}

//------------------------------------------------------------------------------------------
// 结果：4 个单元的结果字写进结果 RAM（到达次序任意，按下标写）；出口 A/C 再按顺序搬到结果环；
// 最后读回统计与出错码。DATAFLOW 区里结果 RAM 与结果环口只归这一个进程
//------------------------------------------------------------------------------------------
void store_out(u32 rows, u32 exit_mode, u64 res_addr, hls::stream<resw_t> resq[NPORT],
               u128 result_ram[RESULT_WORDS], u128 * rout, hls::stream<stat_t> stats[NPORT],
               hls::stream<u32> & err_s, u32 &err, u32 &ar_cnt, u32 &beat_cnt) {
    err = err_s.read();
    const u32 nwords    = rows >> 2;                // 行数是 4 的倍数（plan 查过）
    const u64 res_base  = res_addr >> 4;

    if (err == GEMV_K_ERR_NONE) {
        // 每个口出多少个结果字是定死的（行数四等分、4 行一个字，跟 plan 同一个分法）：按「轮」收，每一轮从还有字的口
        // 各读一个。全是阻塞读，不用非阻塞探测（协同仿真对数据流里的非阻塞读支持得不好，会挂或者对不上）。
        // 四个口出字的节奏一样（同样的 K，行数至多差一个字），等到某个口的第 r 个字时，别的口至多领先几拍，
        // 不会把谁堵死
        u32 np[NPORT];
        u32 nmax = 0;
        const u32 nu = rows >> 2;
        for (int p = 0; p < NPORT; ++p) {
#pragma HLS UNROLL
            np[p] = (nu >> 2) + ((p < (nu & 3)) ? 1u : 0u);
            if (np[p] > nmax) {
                nmax = np[p];
            }
        }
        for (u32 r = 0; r < nmax; ++r) {
#pragma HLS PIPELINE II=1
            for (int p = 0; p < NPORT; ++p) {
#pragma HLS UNROLL
                if (r < np[p]) {
                    const resw_t t = resq[p].read();
                    result_ram[t.widx] = t.data;
                }
            }
        }
        if (exit_mode != GEMV_K_EXIT_B) {
            for (u32 i = 0; i < nwords; ++i) {
#pragma HLS PIPELINE II=1
                rout[res_base + i] = result_ram[i];
            }
        }
    }
    u32 beats = 0;
    u32 ars   = 0;
    for (int p = 0; p < NPORT; ++p) {
        const stat_t s = stats[p].read();
        beats += s.beats;
        ars   += s.ars;
    }
    ar_cnt   = ars;
    beat_cnt = beats;
}

//------------------------------------------------------------------------------------------
// 一个描述符：规划 → 读激活 → 流水线 → 收结果。
// 流都声明在这个函数里，DATAFLOW 区里只有函数调用（规范形式）。
// 每条流写进去的条数与读走的严格相等，描述符处理完流都是空的，下一个描述符接着用同一组物理 FIFO：
//   出错时 plan 照样给每个口写 NCFG 份配置（ok=0、块数 0）与 1 个清单收尾项；load_act 不读激活；unit 看到 ok=0
//   也不读激活流；各级的循环都是 0 次。
//------------------------------------------------------------------------------------------
void run_desc(u32 type, u32 k, u32 rows, u32 seg_start, u32 seg_count, u32 exit_mode, u64 act_addr, u64 res_addr,
              const u32 segments[NSEG * 4], u128 result_ram[RESULT_WORDS],
              u128 *w0, u128 *w1, u128 *w2, u128 *w3, u128 *ring, u128 *rout,
              u32 &err, u32 &ar_cnt, u32 &beat_cnt) {
    hls::stream<burst_t>   bursts[NPORT];
    hls::stream<cfg_t>     cfgs[NPORT][NCFG];
    hls::stream<ablk_t>    acts[NPORT];
    hls::stream<u32>       go_s;
    hls::stream<u32>       err_s;
    hls::stream<u128>      words[NPORT];
    hls::stream<wblk_t>    blkq[NPORT];
    hls::stream<wblk_t>    recq[NPORT];
    hls::stream<isum_t>    isums[NPORT];
    hls::stream<msum_t>    msums[NPORT];
    hls::stream<lanev_t>   lanes[NPORT];
    hls::stream<float>     bases[NPORT];
    hls::stream<rowsnap_t> snaps[NPORT];
    hls::stream<resw_t>    resq[NPORT];
    hls::stream<stat_t>    stats[NPORT];
    // 深 2 的流工具默认用移位寄存器实现；更深的要显式指定实现方式，否则默认落到 BRAM 上、超出方案的资源包络
#pragma HLS STREAM variable=bursts depth=64
#pragma HLS BIND_STORAGE variable=bursts type=fifo impl=lutram
#pragma HLS STREAM variable=cfgs   depth=2
#pragma HLS STREAM variable=acts   depth=2
#pragma HLS STREAM variable=go_s   depth=2
#pragma HLS STREAM variable=err_s  depth=2
#pragma HLS STREAM variable=words  depth=32
#pragma HLS BIND_STORAGE variable=words  type=fifo impl=lutram
#pragma HLS STREAM variable=blkq   depth=2
#pragma HLS STREAM variable=recq   depth=4
#pragma HLS BIND_STORAGE variable=recq   type=fifo impl=lutram
#pragma HLS STREAM variable=isums  depth=2
#pragma HLS STREAM variable=msums  depth=2
#pragma HLS STREAM variable=lanes  depth=2
#pragma HLS STREAM variable=bases  depth=2
#pragma HLS STREAM variable=snaps  depth=2
#pragma HLS STREAM variable=resq   depth=4
#pragma HLS BIND_STORAGE variable=resq   type=fifo impl=lutram
#pragma HLS STREAM variable=stats  depth=2



#pragma HLS DATAFLOW
    plan(type, k, rows, seg_start, seg_count, exit_mode, act_addr, res_addr, segments, bursts, cfgs, go_s, err_s);
    load_act(go_s, k, act_addr, ring, acts);
    reader(bursts[0], w0, words[0], stats[0]);
    reader(bursts[1], w1, words[1], stats[1]);
    reader(bursts[2], w2, words[2], stats[2]);
    reader(bursts[3], w3, words[3], stats[3]);
    fill(cfgs[0][C_FILL], words[0], blkq[0]);
    repeat(cfgs[0][C_REPEAT], blkq[0], recq[0]);
    unit(cfgs[0][C_UNIT], recq[0], acts[0], type, k, isums[0], msums[0]);
    accum(cfgs[0][C_ACCUM], isums[0], type, lanes[0]);
    basecalc(cfgs[0][C_BASE], msums[0], bases[0]);
    rowsnap(cfgs[0][C_SNAP], lanes[0], bases[0], snaps[0]);
    finish(cfgs[0][C_FINISH], snaps[0], type, resq[0]);
    fill(cfgs[1][C_FILL], words[1], blkq[1]);
    repeat(cfgs[1][C_REPEAT], blkq[1], recq[1]);
    unit(cfgs[1][C_UNIT], recq[1], acts[1], type, k, isums[1], msums[1]);
    accum(cfgs[1][C_ACCUM], isums[1], type, lanes[1]);
    basecalc(cfgs[1][C_BASE], msums[1], bases[1]);
    rowsnap(cfgs[1][C_SNAP], lanes[1], bases[1], snaps[1]);
    finish(cfgs[1][C_FINISH], snaps[1], type, resq[1]);
    fill(cfgs[2][C_FILL], words[2], blkq[2]);
    repeat(cfgs[2][C_REPEAT], blkq[2], recq[2]);
    unit(cfgs[2][C_UNIT], recq[2], acts[2], type, k, isums[2], msums[2]);
    accum(cfgs[2][C_ACCUM], isums[2], type, lanes[2]);
    basecalc(cfgs[2][C_BASE], msums[2], bases[2]);
    rowsnap(cfgs[2][C_SNAP], lanes[2], bases[2], snaps[2]);
    finish(cfgs[2][C_FINISH], snaps[2], type, resq[2]);
    fill(cfgs[3][C_FILL], words[3], blkq[3]);
    repeat(cfgs[3][C_REPEAT], blkq[3], recq[3]);
    unit(cfgs[3][C_UNIT], recq[3], acts[3], type, k, isums[3], msums[3]);
    accum(cfgs[3][C_ACCUM], isums[3], type, lanes[3]);
    basecalc(cfgs[3][C_BASE], msums[3], bases[3]);
    rowsnap(cfgs[3][C_SNAP], lanes[3], bases[3], snaps[3]);
    finish(cfgs[3][C_FINISH], snaps[3], type, resq[3]);
    store_out(rows, exit_mode, res_addr, resq, result_ram, rout, stats, err_s, err, ar_cnt, beat_cnt);
}

}  // namespace

//------------------------------------------------------------------------------------------
// 顶层：一次启动处理描述符环里连续的 count 个描述符
//------------------------------------------------------------------------------------------
// 输出都按引用传参，而且只在函数末尾各写一次：工具给只写的引用形参各生成一个输出寄存器，偏移就是 ABI 头里的那些。
// 要是在顶层里把它们当输入读回来（比如拿 AR_CNT 累加），工具会多生成一个输入寄存器（AR_CNT_I），后面的偏移跟着挪。
// 跨调度的累加在顶层自己的局部变量里做
void gemv_k(u32 first, u32 count, u32 exit_mode,
            u32 descs[NDESC * DESC_W], u32 segments[NSEG * 4], u128 result_ram[RESULT_WORDS],
            u128 *w0, u128 *w1, u128 *w2, u128 *w3, u128 *ring, u128 *rout,
            u32 &id, u32 &err, u32 &ar_cnt, u32 &beat_cnt, u32 &mul_cnt, u32 &sync_cnt, u32 &done_cnt) {
#pragma HLS INTERFACE s_axilite port=first
#pragma HLS INTERFACE s_axilite port=count
#pragma HLS INTERFACE s_axilite port=exit_mode
#pragma HLS INTERFACE s_axilite port=descs      offset=GEMV_K_DESC_RING
#pragma HLS INTERFACE s_axilite port=segments   offset=GEMV_K_SEG_TABLE
#pragma HLS INTERFACE s_axilite port=result_ram offset=GEMV_K_RESULT_RAM
#pragma HLS INTERFACE s_axilite port=id
#pragma HLS INTERFACE s_axilite port=err
#pragma HLS INTERFACE s_axilite port=ar_cnt
#pragma HLS INTERFACE s_axilite port=beat_cnt
#pragma HLS INTERFACE s_axilite port=mul_cnt
#pragma HLS INTERFACE s_axilite port=sync_cnt
#pragma HLS INTERFACE s_axilite port=done_cnt
#pragma HLS INTERFACE s_axilite port=return
#pragma HLS INTERFACE m_axi port=w0   offset=off depth=65536 num_read_outstanding=2 max_read_burst_length=256
#pragma HLS INTERFACE m_axi port=w1   offset=off depth=65536 num_read_outstanding=2 max_read_burst_length=256
#pragma HLS INTERFACE m_axi port=w2   offset=off depth=65536 num_read_outstanding=2 max_read_burst_length=256
#pragma HLS INTERFACE m_axi port=w3   offset=off depth=65536 num_read_outstanding=2 max_read_burst_length=256
#pragma HLS INTERFACE m_axi port=ring offset=off depth=65536 num_read_outstanding=2  max_read_burst_length=256
#pragma HLS INTERFACE m_axi port=rout offset=off depth=65536 num_write_outstanding=2 max_write_burst_length=256

    static u32 s_mul_cnt = 0;      // 跨调用累计：只在上电复位时清零
    static u32 s_sync_cnt = 0;

    id = GEMV_K_ID_VALUE;

    u32 n = count;
    if (n > NDESC) {
        n = NDESC;                 // 环里最多 16 项
    }
    u32 err_all = GEMV_K_ERR_NONE;
    u32 n_done  = 0;
    u32 beats   = 0;
    u32 ars     = 0;
    u32 err_d   = GEMV_K_ERR_NONE;    // 当前描述符的出错码与读回的统计
    u32 ar_d    = 0;
    u32 beat_d  = 0;
    for (u32 d = 0; d < n; ++d) {
        const u32 slot = ((first + d) & (NDESC - 1)) * DESC_W;      // 环内槽位：队列序号对环大小取模
        const u32 d_type = descs[slot + GEMV_K_D_TYPE];
        const u32 d_k    = descs[slot + GEMV_K_D_K];
        const u32 d_rows = descs[slot + GEMV_K_D_ROWS];
        const u32 d_segs = descs[slot + GEMV_K_D_SEGS];
        const u64 act_hi = descs[slot + GEMV_K_D_ACT_HI];
        const u64 act_lo = descs[slot + GEMV_K_D_ACT_LO];
        const u64 res_hi = descs[slot + GEMV_K_D_RES_HI];
        const u64 res_lo = descs[slot + GEMV_K_D_RES_LO];
        const u64 d_act  = (act_hi << 32) | act_lo;
        const u64 d_res  = (res_hi << 32) | res_lo;

        run_desc(d_type, d_k, d_rows, d_segs & 0xFFFF, d_segs >> 16, exit_mode, d_act, d_res, segments, result_ram,
                 w0, w1, w2, w3, ring, rout, err_d, ar_d, beat_d);
        if (err_d == GEMV_K_ERR_NONE) {
            ++s_mul_cnt;           // MUL_CNT：每完成一个描述符加一
            ++n_done;
            beats += beat_d;
            ars   += ar_d;
        } else {
            err_all = err_d;       // 出错停机：后面的描述符不再处理
            break;
        }
    }
    if (n > 0) {
        ++s_sync_cnt;              // SYNC_CNT：每启动一次加一
    }
    err      = err_all;            // 输出只在末尾各写一次（见函数头的说明）
    ar_cnt   = ars;
    beat_cnt = beats;
    mul_cnt  = s_mul_cnt;
    sync_cnt = s_sync_cnt;
    done_cnt = n_done;
}
