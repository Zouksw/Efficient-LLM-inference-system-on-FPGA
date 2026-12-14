// hb_cpp.cpp -- standalone C++17 Qwen3-8B W4/INT8-KV decode loop.
//
// Mirrors repro/hummingbird/baremetal/token_loop.py (INT8 KV) but executes the
// Hummingbird W4 projection contract from hb_format.W4Tensor.linear:
//   * per-vector INT24 symmetric activation quantization (rtne),
//   * signed INT4 weights packed low-nibble = even k,
//   * one fp16 scale per group of 128 input elements,
//   * exact int64 group dot, fp32 scale multiply, fp32 group accumulation,
//   * final multiply by the activation scale.
//
// Weights are streamed one layer at a time; the 36 layers are never resident
// together. Host-only: this is not board or RTL performance.

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <sstream>
#include <string>
#include <thread>
#include <vector>

#ifdef _WIN32
#include <windows.h>
#include <psapi.h>
#endif

namespace {

constexpr int32_t INT24_MAX = (1 << 23) - 1;

constexpr uint8_t LAYER_MAGIC[8] = {'H', 'B', 'W', '4', 'L', '0', '1', 0};
constexpr uint8_t LM_MAGIC[8] = {'H', 'B', 'W', '4', 'L', 'M', '1', 0};
constexpr uint8_t EMB_MAGIC[8] = {'H', 'B', 'W', '4', 'E', 'M', 'B', 0};

// ---------------------------------------------------------------- utilities

static inline uint16_t ld16(const void *p) {
  uint16_t v;
  std::memcpy(&v, p, 2);
  return v;
}

static inline uint32_t ld32(const void *p) {
  uint32_t v;
  std::memcpy(&v, p, 4);
  return v;
}

static inline float half_to_float(uint16_t h) {
  uint32_t sign = (uint32_t)(h & 0x8000u) << 16;
  uint32_t exp = (h >> 10) & 0x1Fu;
  uint32_t man = h & 0x3FFu;
  uint32_t bits;
  if (exp == 0) {
    if (man == 0) {
      bits = sign;
    } else {
      exp = 127 - 15 + 1;
      while ((man & 0x400u) == 0) {
        man <<= 1;
        --exp;
      }
      man &= 0x3FFu;
      bits = sign | (exp << 23) | (man << 13);
    }
  } else if (exp == 31) {
    bits = sign | 0x7F800000u | (man << 13);
  } else {
    bits = sign | ((exp - 15 + 127) << 23) | (man << 13);
  }
  float out;
  std::memcpy(&out, &bits, 4);
  return out;
}

static bool read_file(const std::string &path, std::vector<uint8_t> &buf) {
  std::ifstream f(path, std::ios::binary | std::ios::ate);
  if (!f) return false;
  std::streamoff n = f.tellg();
  if (n < 0) return false;
  f.seekg(0, std::ios::beg);
  buf.resize((size_t)n);
  if (n > 0 && !f.read(reinterpret_cast<char *>(buf.data()), n)) return false;
  return true;
}

struct Reader {
  const uint8_t *p;
  const uint8_t *end;
  bool ok = true;
  explicit Reader(const std::vector<uint8_t> &b)
      : p(b.data()), end(b.data() + b.size()) {}
  template <typename T>
  T get() {
    T v{};
    if (!ok || (size_t)(end - p) < sizeof(T)) {
      ok = false;
      return v;
    }
    std::memcpy(&v, p, sizeof(T));
    p += sizeof(T);
    return v;
  }
  const uint8_t *take(size_t n) {
    if (!ok || (size_t)(end - p) < n) {
      ok = false;
      return nullptr;
    }
    const uint8_t *q = p;
    p += n;
    return q;
  }
};

// ---------------------------------------------------------------- W4 GEMV

struct W4Mat {
  int n = 0, k = 0, kp = 0, group = 0;
  const uint8_t *q = nullptr;  // n * kp/2 packed nibbles
  const uint8_t *s = nullptr;  // n * (kp/group) fp16 scales
};

// Quantize a float32 activation vector exactly like W4Tensor.linear:
// sx = max|x|/INT24_MAX (1 if zero), xq = clip(rint(x/sx), +-INT24_MAX).
static float quantize_act(const float *x, int k, int kp,
                          std::vector<int32_t> &xq) {
  float amax = 0.0f;
  for (int i = 0; i < k; ++i) {
    float a = std::fabs(x[i]);
    if (a > amax) amax = a;
  }
  float sx = amax / (float)INT24_MAX;
  if (sx == 0.0f) sx = 1.0f;
  xq.resize((size_t)kp);
  for (int i = 0; i < k; ++i) {
    float v = std::rint(x[i] / sx);  // rintf: round to nearest, ties to even
    if (v > (float)INT24_MAX) v = (float)INT24_MAX;
    if (v < -(float)INT24_MAX) v = -(float)INT24_MAX;
    xq[(size_t)i] = (int32_t)v;
  }
  for (int i = k; i < kp; ++i) xq[(size_t)i] = 0;
  return sx;
}

static void gemv_w4_rows(const W4Mat &m, const int32_t *xq, float sx, float *y,
                         int nthreads) {
  const int ng = m.kp / m.group;
  const int row_bytes = m.kp / 2;
  const int half_group = m.group / 2;
  auto work = [&](int t, int nt) {
    for (int r = t; r < m.n; r += nt) {
      const uint8_t *row = m.q + (size_t)r * row_bytes;
      const uint8_t *srow = m.s + (size_t)r * ng * 2;
      float acc = 0.0f;
      for (int g = 0; g < ng; ++g) {
        const uint8_t *qb = row + (size_t)g * half_group;
        const int32_t *xg = xq + (size_t)g * m.group;
        int64_t d = 0;
        for (int j = 0; j < half_group; ++j) {
          uint8_t b = qb[j];
          int lo = (int)(b & 0x0Fu);
          int hi = (int)(b >> 4);
          lo = (lo >= 8) ? lo - 16 : lo;
          hi = (hi >= 8) ? hi - 16 : hi;
          d += (int64_t)xg[2 * j] * lo + (int64_t)xg[2 * j + 1] * hi;
        }
        acc += (float)d * half_to_float(ld16(srow + 2 * g));
      }
      y[r] = acc * sx;
    }
  };
  if (nthreads <= 1) {
    work(0, 1);
  } else {
    std::vector<std::thread> pool;
    pool.reserve((size_t)nthreads);
    for (int t = 0; t < nthreads; ++t) pool.emplace_back(work, t, nthreads);
    for (auto &th : pool) th.join();
  }
}

// ---------------------------------------------------------------- model I/O

struct Config {
  int hidden = 0, layers = 36, q_heads = 0, kv_heads = 0, head_dim = 0;
  int intermediate = 0, vocab = 0, ctx = 8, group = 128;
  int q_dim = 0, kv_dim = 0;
  float eps = 1e-6f;
  float rope_theta = 1.0e6f;
};

struct LayerWeights {
  W4Mat w[7];
  const float *attn_norm = nullptr;
  const float *ffn_norm = nullptr;
  const float *q_norm = nullptr;
  const float *k_norm = nullptr;
};

static bool parse_layer(const std::vector<uint8_t> &buf, LayerWeights &L,
                        Config &cfg, bool set_dims) {
  Reader r(buf);
  const uint8_t *magic = r.take(8);
  if (!magic || std::memcmp(magic, LAYER_MAGIC, 8) != 0) return false;
  uint32_t version = r.get<uint32_t>();
  uint32_t ntensors = r.get<uint32_t>();
  int32_t hidden = r.get<int32_t>();
  int32_t head_dim = r.get<int32_t>();
  int32_t q_heads = r.get<int32_t>();
  int32_t kv_heads = r.get<int32_t>();
  (void)r.get<uint32_t>();  // reserved
  if (!r.ok || version != 1 || ntensors != 7) return false;
  if (set_dims) {
    cfg.hidden = hidden;
    cfg.head_dim = head_dim;
    cfg.q_heads = q_heads;
    cfg.kv_heads = kv_heads;
    cfg.q_dim = q_heads * head_dim;
    cfg.kv_dim = kv_heads * head_dim;
  } else if (cfg.hidden != hidden || cfg.head_dim != head_dim ||
             cfg.q_heads != q_heads || cfg.kv_heads != kv_heads) {
    return false;
  }
  for (int i = 0; i < 7; ++i) {
    int32_t n = r.get<int32_t>();
    int32_t k = r.get<int32_t>();
    int32_t kp = r.get<int32_t>();
    int32_t group = r.get<int32_t>();
    uint64_t qbytes = r.get<uint64_t>();
    uint64_t sbytes = r.get<uint64_t>();
    if (!r.ok || n <= 0 || k <= 0 || kp < k || group <= 0) return false;
    if (qbytes != (uint64_t)n * (uint64_t)kp / 2) return false;
    if (sbytes != (uint64_t)n * (uint64_t)(kp / group) * 2) return false;
    const uint8_t *q = r.take((size_t)qbytes);
    const uint8_t *s = r.take((size_t)sbytes);
    if (!r.ok) return false;
    L.w[i].n = n;
    L.w[i].k = k;
    L.w[i].kp = kp;
    L.w[i].group = group;
    L.w[i].q = q;
    L.w[i].s = s;
  }
  const float *n0 = reinterpret_cast<const float *>(r.take((size_t)hidden * 4));
  const float *n1 = reinterpret_cast<const float *>(r.take((size_t)hidden * 4));
  const float *n2 = reinterpret_cast<const float *>(r.take((size_t)head_dim * 4));
  const float *n3 = reinterpret_cast<const float *>(r.take((size_t)head_dim * 4));
  if (!r.ok) return false;
  // Payload is 4-byte aligned by construction; copy via memcpy if a compiler
  // ever decides otherwise.
  L.attn_norm = n0;
  L.ffn_norm = n1;
  L.q_norm = n2;
  L.k_norm = n3;
  return true;
}

struct LmHead {
  int n = 0, k = 0, kp = 0, group = 0;
  const uint8_t *q = nullptr;
  const uint8_t *s = nullptr;
};

static bool parse_lm(const std::vector<uint8_t> &buf, LmHead &m) {
  Reader r(buf);
  const uint8_t *magic = r.take(8);
  if (!magic || std::memcmp(magic, LM_MAGIC, 8) != 0) return false;
  uint32_t version = r.get<uint32_t>();
  int32_t n = r.get<int32_t>();
  int32_t k = r.get<int32_t>();
  int32_t kp = r.get<int32_t>();
  int32_t group = r.get<int32_t>();
  uint64_t qbytes = r.get<uint64_t>();
  uint64_t sbytes = r.get<uint64_t>();
  if (!r.ok || version != 1 || n <= 0 || k <= 0 || kp < k || group <= 0)
    return false;
  if (qbytes != (uint64_t)n * (uint64_t)kp / 2) return false;
  if (sbytes != (uint64_t)n * (uint64_t)(kp / group) * 2) return false;
  m.q = r.take((size_t)qbytes);
  m.s = r.take((size_t)sbytes);
  m.n = n;
  m.k = k;
  m.kp = kp;
  m.group = group;
  return r.ok;
}

static W4Mat lm_as_mat(const LmHead &m) {
  W4Mat w;
  w.n = m.n;
  w.k = m.k;
  w.kp = m.kp;
  w.group = m.group;
  w.q = m.q;
  w.s = m.s;
  return w;
}

struct EmbedTable {
  int count = 0, hidden = 0;
  std::vector<int32_t> tokens;
  const float *data = nullptr;
};

static bool parse_embed(const std::vector<uint8_t> &buf, EmbedTable &t) {
  Reader r(buf);
  const uint8_t *magic = r.take(8);
  if (!magic || std::memcmp(magic, EMB_MAGIC, 8) != 0) return false;
  uint32_t count = r.get<uint32_t>();
  uint32_t hidden = r.get<uint32_t>();
  if (!r.ok || count == 0 || hidden == 0) return false;
  const uint8_t *tok = r.take((size_t)count * 4);
  if (!r.ok) return false;
  t.tokens.resize(count);
  for (uint32_t i = 0; i < count; ++i) t.tokens[i] = (int32_t)ld32(tok + 4 * i);
  const uint8_t *rows = r.take((size_t)count * hidden * 4);
  if (!r.ok) return false;
  t.count = (int)count;
  t.hidden = (int)hidden;
  t.data = reinterpret_cast<const float *>(rows);
  return true;
}

// ---------------------------------------------------------------- numerics

static void rmsnorm_weight(const float *x, const float *w, int n, float eps,
                           float *out) {
  double ss = 0.0;
  for (int i = 0; i < n; ++i) {
    double v = (double)x[i];
    ss += v * v;
  }
  float mean = (float)(ss / (double)n);
  float denom = std::sqrt(mean + eps);
  for (int i = 0; i < n; ++i) out[i] = (x[i] / denom) * w[i];
}

static inline float silu_f(float x) {
  float c = x;
  if (c > 80.0f) c = 80.0f;
  if (c < -80.0f) c = -80.0f;
  return x / (1.0f + std::exp(-c));
}

struct KVCache {
  int layers = 0, kv_heads = 0, ctx = 0, head_dim = 0;
  std::vector<int8_t> k, v;
  std::vector<float> ks, vs;

  void init(const Config &c) {
    layers = c.layers;
    kv_heads = c.kv_heads;
    ctx = c.ctx;
    head_dim = c.head_dim;
    size_t elems = (size_t)layers * kv_heads * ctx * head_dim;
    k.assign(elems, 0);
    v.assign(elems, 0);
    size_t scales = (size_t)layers * kv_heads * ctx;
    ks.assign(scales, 0.0f);
    vs.assign(scales, 0.0f);
  }
  size_t nbytes() const {
    return k.size() + v.size() + ks.size() * 4 + vs.size() * 4;
  }
  size_t kbase(int layer, int head, int pos) const {
    return (((size_t)layer * kv_heads + head) * ctx + pos) * head_dim;
  }
  size_t sbase(int layer, int head, int pos) const {
    return ((size_t)layer * kv_heads + head) * ctx + pos;
  }
};

static void kv_append(KVCache &cache, int layer, int pos, int kv_heads,
                      int head_dim, const float *k, const float *v) {
  for (int h = 0; h < kv_heads; ++h) {
    const float *kh = k + (size_t)h * head_dim;
    const float *vh = v + (size_t)h * head_dim;
    float kmax = 0.0f, vmax = 0.0f;
    for (int d = 0; d < head_dim; ++d) {
      float a = std::fabs(kh[d]);
      if (a > kmax) kmax = a;
      float b = std::fabs(vh[d]);
      if (b > vmax) vmax = b;
    }
    float kscale = (kmax > 0.0f) ? (float)((double)kmax / 127.0) : 1.0f;
    float vscale = (vmax > 0.0f) ? (float)((double)vmax / 127.0) : 1.0f;
    size_t kb = cache.kbase(layer, h, pos);
    size_t sb = cache.sbase(layer, h, pos);
    for (int d = 0; d < head_dim; ++d) {
      float qk = std::rint(kh[d] / kscale);
      float qv = std::rint(vh[d] / vscale);
      qk = std::min(127.0f, std::max(-127.0f, qk));
      qv = std::min(127.0f, std::max(-127.0f, qv));
      cache.k[kb + d] = (int8_t)qk;
      cache.v[kb + d] = (int8_t)qv;
    }
    cache.ks[sb] = kscale;
    cache.vs[sb] = vscale;
  }
}

static void softmax_inplace(float *x, int n) {
  float mx = x[0];
  for (int i = 1; i < n; ++i)
    if (x[i] > mx) mx = x[i];
  float sum = 0.0f;
  for (int i = 0; i < n; ++i) {
    x[i] = std::exp(x[i] - mx);
    sum += x[i];
  }
  for (int i = 0; i < n; ++i) x[i] /= sum;
}

struct Buffers {
  std::vector<float> h, q, k, v, ctxv, y, gate, up, act, attn;
  std::vector<int32_t> xq;
  std::vector<float> scores;

  void init(const Config &c) {
    h.resize(c.hidden);
    q.resize(c.q_dim);
    k.resize(c.kv_dim);
    v.resize(c.kv_dim);
    ctxv.resize(c.q_dim);
    y.resize(std::max(std::max(c.q_dim, c.hidden), c.intermediate));
    gate.resize(c.intermediate);
    up.resize(c.intermediate);
    act.resize(c.intermediate);
    attn.resize(c.hidden);
    scores.resize(c.ctx);
  }
};

struct RopeTable {
  int ctx = 0, half = 0;
  std::vector<float> c, s;
  void init(int context, int head_dim, float theta) {
    ctx = context;
    half = head_dim / 2;
    c.resize((size_t)ctx * half);
    s.resize((size_t)ctx * half);
    for (int p = 0; p < ctx; ++p) {
      for (int i = 0; i < half; ++i) {
        float inv = std::pow(theta, -(float)i / (float)half);
        float ang = (float)p * inv;
        c[(size_t)p * half + i] = std::cos(ang);
        s[(size_t)p * half + i] = std::sin(ang);
      }
    }
  }
};

static void apply_rope(float *x, int heads, int head_dim, int pos,
                       const RopeTable &tab) {
  int half = head_dim / 2;
  const float *cc = &tab.c[(size_t)pos * half];
  const float *ss = &tab.s[(size_t)pos * half];
  for (int h = 0; h < heads; ++h) {
    float *x1 = x + (size_t)h * head_dim;
    float *x2 = x1 + half;
    for (int i = 0; i < half; ++i) {
      float a = x1[i], b = x2[i];
      x1[i] = a * cc[i] - b * ss[i];
      x2[i] = b * cc[i] + a * ss[i];
    }
  }
}

// ---------------------------------------------------------------- compare

struct Metrics {
  bool ok = false;
  int top1 = -1, ref_top1 = -1;
  bool top1_match = false;
  std::vector<std::pair<int, float>> top5, ref_top5;
  double cosine = 0.0, max_abs = 0.0, mean_abs = 0.0;
};

static std::vector<std::pair<int, float>> top5_of(const float *v, int n) {
  std::vector<int> idx((size_t)n);
  for (int i = 0; i < n; ++i) idx[(size_t)i] = i;
  std::partial_sort(idx.begin(), idx.begin() + 5, idx.end(),
                    [&](int a, int b) {
                      if (v[a] != v[b]) return v[a] > v[b];
                      return a < b;
                    });
  std::vector<std::pair<int, float>> out;
  for (int i = 0; i < 5; ++i)
    out.emplace_back(idx[(size_t)i], v[idx[(size_t)i]]);
  return out;
}

static Metrics compare_logits(const float *a, const float *b, int n) {
  Metrics m;
  m.top5 = top5_of(a, n);
  m.ref_top5 = top5_of(b, n);
  m.top1 = m.top5[0].first;
  m.ref_top1 = m.ref_top5[0].first;
  m.top1_match = (m.top1 == m.ref_top1);
  double dot = 0.0, na = 0.0, nb = 0.0, mx = 0.0, sum = 0.0;
  for (int i = 0; i < n; ++i) {
    double da = (double)a[i], db = (double)b[i];
    dot += da * db;
    na += da * da;
    nb += db * db;
    double e = std::fabs(da - db);
    if (e > mx) mx = e;
    sum += e;
  }
  double den = std::sqrt(na) * std::sqrt(nb);
  m.cosine = (den > 0.0) ? dot / den : 0.0;
  m.max_abs = mx;
  m.mean_abs = sum / (double)n;
  m.ok = true;
  return m;
}

static double peak_rss_mib() {
#ifdef _WIN32
  PROCESS_MEMORY_COUNTERS pmc;
  std::memset(&pmc, 0, sizeof(pmc));
  if (GetProcessMemoryInfo(GetCurrentProcess(), &pmc, sizeof(pmc))) {
    return (double)pmc.PeakWorkingSetSize / (1024.0 * 1024.0);
  }
#else
  std::ifstream f("/proc/self/status");
  std::string line;
  while (std::getline(f, line)) {
    if (line.rfind("VmHWM:", 0) == 0) {
      std::istringstream iss(line.substr(6));
      double kb;
      iss >> kb;
      return kb / 1024.0;
    }
  }
#endif
  return -1.0;
}

std::string json_escape(const std::string &s) {
  std::string o;
  for (char c : s) {
    if (c == '"' || c == '\\') o.push_back('\\');
    o.push_back(c);
  }
  return o;
}

std::string top5_json(const std::vector<std::pair<int, float>> &t) {
  std::ostringstream os;
  os << "[";
  for (size_t i = 0; i < t.size(); ++i) {
    if (i) os << ", ";
    os << "[" << t[i].first << ", " << std::setprecision(9) << t[i].second << "]";
  }
  os << "]";
  return os.str();
}

}  // namespace

// ---------------------------------------------------------------- main

struct Args {
  std::string data = "build/repro/hummingbird/cpp/data";
  std::string tokens = "151643,151644";
  std::string out = "build/repro/hummingbird/cpp/cpp36.json";
  std::string ref;
  int layers = 36;
  int ctx = 8;
  int threads = 0;
  bool debug = false;
};

static bool parse_args(int argc, char **argv, Args &a) {
  for (int i = 1; i < argc; ++i) {
    std::string s = argv[i];
    auto need = [&](const char *name) -> const char * {
      if (i + 1 >= argc) {
        std::cerr << "missing value for " << name << "\n";
        return nullptr;
      }
      return argv[++i];
    };
    if (s == "--data") {
      const char *v = need("--data");
      if (!v) return false;
      a.data = v;
    } else if (s == "--tokens") {
      const char *v = need("--tokens");
      if (!v) return false;
      a.tokens = v;
    } else if (s == "--layers") {
      const char *v = need("--layers");
      if (!v) return false;
      a.layers = std::atoi(v);
    } else if (s == "--ctx") {
      const char *v = need("--ctx");
      if (!v) return false;
      a.ctx = std::atoi(v);
    } else if (s == "--threads") {
      const char *v = need("--threads");
      if (!v) return false;
      a.threads = std::atoi(v);
    } else if (s == "--out") {
      const char *v = need("--out");
      if (!v) return false;
      a.out = v;
    } else if (s == "--ref") {
      const char *v = need("--ref");
      if (!v) return false;
      a.ref = v;
    } else if (s == "--debug") {
      a.debug = true;
    } else if (s == "--help" || s == "-h") {
      std::cout
          << "usage: hb_cpp [--data DIR] [--tokens 151643,151644] "
             "[--layers 36] [--ctx 8] [--threads N] [--ref FILE] [--out FILE]\n";
      return false;
    } else {
      std::cerr << "unknown argument: " << s << "\n";
      return false;
    }
  }
  return true;
}

int main(int argc, char **argv) {
  Args args;
  if (!parse_args(argc, argv, args)) return 2;
  if (args.layers < 1 || args.layers > 36) {
    std::cerr << "layers must be 1..36\n";
    return 2;
  }
  if (args.ref.empty()) args.ref = args.data + "/python_ref_logits.bin";

  std::vector<int> tokens;
  {
    std::stringstream ss(args.tokens);
    std::string item;
    while (std::getline(ss, item, ',')) {
      if (item.empty()) continue;
      tokens.push_back(std::atoi(item.c_str()));
    }
  }
  if (tokens.empty()) {
    std::cerr << "no tokens\n";
    return 2;
  }
  if ((int)tokens.size() > args.ctx) {
    std::cerr << "token count exceeds ctx\n";
    return 2;
  }

  int nthreads = args.threads;
  if (nthreads <= 0) {
    unsigned hw = std::thread::hardware_concurrency();
    nthreads = (hw == 0) ? 1 : (int)hw;
    if (nthreads > 32) nthreads = 32;
  }

  auto t_setup0 = std::chrono::steady_clock::now();

  Config cfg;
  cfg.layers = args.layers;
  cfg.ctx = args.ctx;

  // layer 0 also fixes hidden/heads/intermediate.
  std::vector<uint8_t> layer_buf;
  if (!read_file(args.data + "/layer00.bin", layer_buf)) {
    std::cerr << "cannot read " << args.data << "/layer00.bin\n";
    return 2;
  }
  LayerWeights L0;
  if (!parse_layer(layer_buf, L0, cfg, true)) {
    std::cerr << "bad layer00.bin header\n";
    return 2;
  }
  cfg.intermediate = L0.w[4].n;  // ffn_gate output rows

  std::vector<uint8_t> lm_buf;
  if (!read_file(args.data + "/lm_head.bin", lm_buf)) {
    std::cerr << "cannot read lm_head.bin\n";
    return 2;
  }
  LmHead lm;
  if (!parse_lm(lm_buf, lm)) {
    std::cerr << "bad lm_head.bin header\n";
    return 2;
  }
  cfg.vocab = lm.n;
  cfg.group = L0.w[0].group;

  std::vector<uint8_t> emb_buf;
  if (!read_file(args.data + "/embed_tokens.bin", emb_buf)) {
    std::cerr << "cannot read embed_tokens.bin\n";
    return 2;
  }
  EmbedTable emb;
  if (!parse_embed(emb_buf, emb) || emb.hidden != cfg.hidden) {
    std::cerr << "bad embed_tokens.bin header\n";
    return 2;
  }

  std::vector<uint8_t> final_buf;
  if (!read_file(args.data + "/final_norm.f32", final_buf) ||
      final_buf.size() != (size_t)cfg.hidden * 4) {
    std::cerr << "bad final_norm.f32\n";
    return 2;
  }
  const float *final_norm = reinterpret_cast<const float *>(final_buf.data());

  // Reference logits: [tokens, vocab] float32 from the Python baremetal run.
  std::vector<uint8_t> ref_buf;
  if (!read_file(args.ref, ref_buf)) {
    std::cerr << "cannot read reference logits: " << args.ref
              << " (run export_model.py)\n";
    return 2;
  }
  size_t need = (size_t)tokens.size() * cfg.vocab * 4;
  if (ref_buf.size() < need) {
    std::cerr << "reference logits too small: " << ref_buf.size() << " < "
              << need << "\n";
    return 2;
  }
  const float *ref_logits = reinterpret_cast<const float *>(ref_buf.data());

  // Sanity: dims used by the fixed tensor order.
  if (L0.w[0].n != cfg.q_dim || L0.w[1].n != cfg.kv_dim ||
      L0.w[2].n != cfg.kv_dim || L0.w[3].n != cfg.hidden ||
      L0.w[5].n != cfg.intermediate || L0.w[6].n != cfg.hidden) {
    std::cerr << "layer tensor shapes do not match the config\n";
    return 2;
  }

  Buffers bufs;
  bufs.init(cfg);
  KVCache cache;
  cache.init(cfg);
  RopeTable rope;
  rope.init(cfg.ctx, cfg.head_dim, cfg.rope_theta);

  auto t_setup1 = std::chrono::steady_clock::now();
  double setup_seconds =
      std::chrono::duration<double>(t_setup1 - t_setup0).count();

  const int hidden = cfg.hidden;
  const int hd = cfg.head_dim;
  const int group = cfg.q_heads / cfg.kv_heads;
  const float sd = std::sqrt((float)hd);

  std::vector<std::vector<float>> logits(
      tokens.size(), std::vector<float>((size_t)cfg.vocab, 0.0f));
  std::vector<double> token_seconds(tokens.size(), 0.0);

  auto t_loop0 = std::chrono::steady_clock::now();
  for (size_t tp = 0; tp < tokens.size(); ++tp) {
    auto t_tok0 = std::chrono::steady_clock::now();
    int pos = (int)tp;

    const float *row = nullptr;
    for (int i = 0; i < emb.count; ++i) {
      if (emb.tokens[(size_t)i] == tokens[tp]) {
        row = emb.data + (size_t)i * cfg.hidden;
        break;
      }
    }
    if (!row) {
      std::cerr << "token " << tokens[tp] << " not found in embed table\n";
      return 2;
    }
    std::memcpy(bufs.attn.data(), row, (size_t)hidden * 4);
    std::vector<float> *xp = &bufs.attn;

    for (int li = 0; li < args.layers; ++li) {
      char name[64];
      std::snprintf(name, sizeof(name), "/layer%02d.bin", li);
      if (!read_file(args.data + name, layer_buf)) {
        std::cerr << "cannot read layer " << li << "\n";
        return 2;
      }
      LayerWeights L;
      if (!parse_layer(layer_buf, L, cfg, false)) {
        std::cerr << "bad layer " << li << "\n";
        return 2;
      }
      std::vector<float> &xr = *xp;

      rmsnorm_weight(xr.data(), L.attn_norm, hidden, cfg.eps, bufs.h.data());
      float sx = quantize_act(bufs.h.data(), L.w[0].k, L.w[0].kp, bufs.xq);
      gemv_w4_rows(L.w[0], bufs.xq.data(), sx, bufs.q.data(), nthreads);
      sx = quantize_act(bufs.h.data(), L.w[1].k, L.w[1].kp, bufs.xq);
      gemv_w4_rows(L.w[1], bufs.xq.data(), sx, bufs.k.data(), nthreads);
      sx = quantize_act(bufs.h.data(), L.w[2].k, L.w[2].kp, bufs.xq);
      gemv_w4_rows(L.w[2], bufs.xq.data(), sx, bufs.v.data(), nthreads);

      for (int h = 0; h < cfg.q_heads; ++h)
        rmsnorm_weight(bufs.q.data() + (size_t)h * hd, L.q_norm, hd, cfg.eps,
                       bufs.q.data() + (size_t)h * hd);
      for (int h = 0; h < cfg.kv_heads; ++h)
        rmsnorm_weight(bufs.k.data() + (size_t)h * hd, L.k_norm, hd, cfg.eps,
                       bufs.k.data() + (size_t)h * hd);
      apply_rope(bufs.q.data(), cfg.q_heads, hd, pos, rope);
      apply_rope(bufs.k.data(), cfg.kv_heads, hd, pos, rope);
      kv_append(cache, li, pos, cfg.kv_heads, hd, bufs.k.data(),
                bufs.v.data());

      // GQA attention over [0, pos].
      for (int kh = 0; kh < cfg.kv_heads; ++kh) {
        const size_t kb0 = cache.kbase(li, kh, 0);
        for (int j = 0; j < group; ++j) {
          int qh = kh * group + j;
          const float *qv = bufs.q.data() + (size_t)qh * hd;
          int nt = pos + 1;
          for (int t = 0; t < nt; ++t) {
            const int8_t *kt = cache.k.data() + kb0 + (size_t)t * hd;
            float ks = cache.ks[cache.sbase(li, kh, t)];
            double acc = 0.0;
            for (int d = 0; d < hd; ++d)
              acc += (double)qv[d] * ((double)kt[d] * (double)ks);
            bufs.scores[(size_t)t] = (float)acc / sd;
          }
          softmax_inplace(bufs.scores.data(), nt);
          float *outv = bufs.ctxv.data() + (size_t)qh * hd;
          for (int d = 0; d < hd; ++d) outv[d] = 0.0f;
          for (int t = 0; t < nt; ++t) {
            float p = bufs.scores[(size_t)t];
            const int8_t *vt = cache.v.data() + cache.kbase(li, kh, t);
            float vs = cache.vs[cache.sbase(li, kh, t)];
            for (int d = 0; d < hd; ++d)
              outv[d] += p * ((float)vt[d] * vs);
          }
        }
      }

      sx = quantize_act(bufs.ctxv.data(), L.w[3].k, L.w[3].kp, bufs.xq);
      gemv_w4_rows(L.w[3], bufs.xq.data(), sx, bufs.y.data(), nthreads);
      for (int i = 0; i < hidden; ++i) xr[i] += bufs.y[(size_t)i];

      rmsnorm_weight(xr.data(), L.ffn_norm, hidden, cfg.eps, bufs.h.data());
      sx = quantize_act(bufs.h.data(), L.w[4].k, L.w[4].kp, bufs.xq);
      gemv_w4_rows(L.w[4], bufs.xq.data(), sx, bufs.gate.data(), nthreads);
      sx = quantize_act(bufs.h.data(), L.w[5].k, L.w[5].kp, bufs.xq);
      gemv_w4_rows(L.w[5], bufs.xq.data(), sx, bufs.up.data(), nthreads);
      for (int i = 0; i < cfg.intermediate; ++i)
        bufs.act[(size_t)i] = silu_f(bufs.gate[(size_t)i]) * bufs.up[(size_t)i];
      sx = quantize_act(bufs.act.data(), L.w[6].k, L.w[6].kp, bufs.xq);
      gemv_w4_rows(L.w[6], bufs.xq.data(), sx, bufs.y.data(), nthreads);
      for (int i = 0; i < hidden; ++i) xr[i] += bufs.y[(size_t)i];

      if (args.debug) {
        double ss = 0.0;
        bool ok = true;
        for (int i = 0; i < hidden; ++i) {
          double v = (double)xr[(size_t)i];
          ss += v * v;
          if (!std::isfinite(v)) ok = false;
        }
        std::fprintf(stderr, "  layer %d xnorm %.6f finite %d\n", li,
                     std::sqrt(ss), ok ? 1 : 0);
        if (!ok) return 2;
      }
    }

    rmsnorm_weight(xp->data(), final_norm, hidden, cfg.eps, bufs.h.data());
    float sx = quantize_act(bufs.h.data(), lm.k, lm.kp, bufs.xq);
    W4Mat lmw = lm_as_mat(lm);
    gemv_w4_rows(lmw, bufs.xq.data(), sx, logits[tp].data(), nthreads);
    if (args.debug) {
      double hn = 0.0;
      for (int i = 0; i < hidden; ++i) hn += (double)bufs.h[(size_t)i] * bufs.h[(size_t)i];
      int bad = 0;
      for (int i = 0; i < cfg.vocab; ++i)
        if (!std::isfinite(logits[tp][(size_t)i])) ++bad;
      std::fprintf(stderr,
                   "  final: hnorm %.6f sx %.9g lm(n=%d k=%d kp=%d g=%d) "
                   "first q %u first scale %.9g logits[0..3] %.6g %.6g %.6g "
                   "%.6g bad %d/%d\n",
                   std::sqrt(hn), sx, lm.n, lm.k, lm.kp, lm.group,
                   (unsigned)lm.q[0], (double)half_to_float(ld16(lm.s)),
                   logits[tp][0], logits[tp][1], logits[tp][2], logits[tp][3],
                   bad, cfg.vocab);
    }

    token_seconds[tp] =
        std::chrono::duration<double>(std::chrono::steady_clock::now() - t_tok0)
            .count();
    std::cerr << "pos " << pos << " token " << tokens[tp] << " done in "
              << std::fixed << std::setprecision(3) << token_seconds[tp] << "s\n";
  }
  double loop_seconds =
      std::chrono::duration<double>(std::chrono::steady_clock::now() - t_loop0)
          .count();

  // ---- checks
  bool finite = true;
  std::vector<Metrics> metrics;
  metrics.reserve(tokens.size());
  for (size_t i = 0; i < tokens.size(); ++i) {
    for (int k = 0; k < cfg.vocab; ++k)
      if (!std::isfinite(logits[i][(size_t)k])) finite = false;
    metrics.push_back(
        compare_logits(logits[i].data(), ref_logits + i * cfg.vocab, cfg.vocab));
  }

  bool top1_all = true;
  for (const auto &m : metrics) top1_all = top1_all && m.top1_match;
  bool cos0_ok = !metrics.empty() && metrics[0].cosine >= 0.9999;
  bool dims_ok = (args.layers == 36) && (tokens.size() == 2);
  bool pass = finite && top1_all && cos0_ok && dims_ok;

  // ---- JSON
  size_t kv_ctx4096 =
      (size_t)36 * 8 * 4096 * 128 * 2 + (size_t)36 * 8 * 4096 * 4 * 2;
  std::ostringstream js;
  js << std::setprecision(9);
  js << "{\n";
  js << "  \"status\": \"" << (pass ? "CPP36_PASS" : "CPP36_FAIL") << "\",\n";
  js << "  \"seconds\": " << loop_seconds << ",\n";
  js << "  \"setup_seconds\": " << setup_seconds << ",\n";
  js << "  \"token_seconds\": [";
  for (size_t i = 0; i < token_seconds.size(); ++i)
    js << (i ? ", " : "") << token_seconds[i];
  js << "],\n";
  js << "  \"tokens\": [";
  for (size_t i = 0; i < tokens.size(); ++i) js << (i ? ", " : "") << tokens[i];
  js << "],\n";
  js << "  \"layers\": " << args.layers << ",\n";
  js << "  \"ctx\": " << args.ctx << ",\n";
  js << "  \"threads\": " << nthreads << ",\n";
  js << "  \"kv_len\": " << (int)tokens.size() << ",\n";
  js << "  \"kv_bytes\": " << cache.nbytes() << ",\n";
  js << "  \"kv_bytes_ctx4096\": " << kv_ctx4096 << ",\n";
  js << "  \"logits_finite\": " << (finite ? "true" : "false") << ",\n";
  js << "  \"peak_rss_mib\": " << std::fixed << std::setprecision(1)
     << peak_rss_mib() << ",\n";
  js << "  \"reference\": \"" << json_escape(args.ref) << "\",\n";
  js << "  \"positions\": [\n";
  for (size_t i = 0; i < metrics.size(); ++i) {
    const Metrics &m = metrics[i];
    js << "    {\n";
    js << "      \"pos\": " << i << ",\n";
    js << "      \"top1\": " << m.top1 << ",\n";
    js << "      \"ref_top1\": " << m.ref_top1 << ",\n";
    js << "      \"top1_match\": " << (m.top1_match ? "true" : "false")
       << ",\n";
    js << "      \"top5\": " << top5_json(m.top5) << ",\n";
    js << "      \"ref_top5\": " << top5_json(m.ref_top5) << ",\n";
    js << "      \"cosine\": " << std::setprecision(12) << m.cosine << ",\n";
    js << "      \"max_abs\": " << m.max_abs << ",\n";
    js << "      \"mean_abs\": " << m.mean_abs << "\n";
    js << "    }" << (i + 1 < metrics.size() ? "," : "") << "\n";
  }
  js << "  ]\n";
  js << "}\n";

  {
    std::ofstream out(args.out, std::ios::binary | std::ios::trunc);
    if (!out) {
      std::cerr << "cannot write " << args.out << "\n";
      return 2;
    }
    out << js.str();
  }

  std::cout << std::setprecision(6);
  std::cout << "layers=" << args.layers << " tokens=" << tokens.size()
            << " kv_len=" << tokens.size() << " seconds=" << loop_seconds
            << " peak_rss_mib=" << peak_rss_mib() << "\n";
  for (size_t i = 0; i < metrics.size(); ++i) {
    const Metrics &m = metrics[i];
    std::cout << "pos " << i << ": cpp_top1=" << m.top1
              << " ref_top1=" << m.ref_top1
              << " match=" << (m.top1_match ? "yes" : "no")
              << " cosine=" << std::setprecision(10) << m.cosine
              << " max_abs=" << m.max_abs << " mean_abs=" << m.mean_abs
              << "\n";
    std::setprecision(6);
  }
  std::cout << "json: " << args.out << "\n";
  if (pass) {
    std::cout << "CPP36_PASS\n";
    return 0;
  }
  std::cout << "CPP36_FAIL";
  if (!finite) std::cout << " (non-finite logits)";
  if (!top1_all) std::cout << " (top1 mismatch)";
  if (!cos0_ok) std::cout << " (cosine pos0 < 0.9999)";
  if (!dims_ok) std::cout << " (expected 36 layers x 2 tokens)";
  std::cout << "\n";
  return 1;
}
