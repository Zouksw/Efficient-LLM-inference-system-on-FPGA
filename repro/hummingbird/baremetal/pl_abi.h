#pragma once
#include <cstdint>

namespace hb {

// PS -> PL job contract for the 36-layer decode loop.  Addresses are byte
// offsets in the shared DDR window; the host-sim scheduler only validates the
// plan, it does not execute the accelerators.
enum class Op : uint8_t {
  RmsnormAttn,
  QkvGemv,
  QkNormRope,
  Attention,
  OprojGemv,
  OprojScaleResid,
  RmsnormFfn,
  GateUpGemv,
  GateUpScaleResid,
  SwiGlu,
  DownGemv,
  DownScaleResid,
};

struct Job {
  Op op;
  uint16_t layer;
  uint8_t token;
  uint64_t src;
  uint64_t dst;
  uint32_t bytes;
  uint32_t flags;
};

constexpr uint32_t kLayers = 36;
constexpr uint32_t kTokens = 2;
constexpr uint32_t kCtx = 8;
constexpr uint32_t kHidden = 4096;
constexpr uint32_t kQHeads = 32;
constexpr uint32_t kKvHeads = 8;
constexpr uint32_t kHeadDim = 128;
constexpr uint32_t kIntermediate = 12288;

// From the verified Python/numpy budget (full36.json).
constexpr uint64_t kLayerWeightBytes = 99'483'648;
constexpr uint64_t kWeightBytesPerToken = 3'581'411'328;
constexpr uint64_t kKvBytes = 311'427'072;
constexpr uint64_t kActivationBytes = 90'112;
constexpr uint64_t kPeakResident = 510'484'480;
constexpr uint64_t kFourGiB = 4ULL * 1024 * 1024 * 1024;

}  // namespace hb
