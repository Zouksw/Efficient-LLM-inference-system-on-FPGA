// PS-side 36-layer decode scheduler skeleton.
// Emits one PL job per pipeline stage and checks the layer/KV byte budget.
// It does not execute GEMV/attention; numerical evidence is the Python model.
#include "pl_abi.h"

#include <cstdio>
#include <vector>

using namespace hb;

int main() {
  std::vector<Job> jobs;
  jobs.reserve(kLayers * kTokens * 12);
  uint64_t addr = 0;
  for (uint8_t token = 0; token < kTokens; ++token) {
    for (uint16_t layer = 0; layer < kLayers; ++layer) {
      const uint64_t base = addr;
      auto emit = [&](Op op, uint32_t bytes) {
        jobs.push_back(Job{op, layer, token, addr, addr, bytes, 0});
        addr += bytes;
      };
      emit(Op::RmsnormAttn, kHidden * 4);
      emit(Op::QkvGemv, kLayerWeightBytes);
      emit(Op::QkNormRope, (kQHeads + kKvHeads) * kHeadDim * 4);
      emit(Op::Attention, kKvBytes / (kLayers * kTokens));
      emit(Op::OprojGemv, kHidden * kHidden / 2);
      emit(Op::OprojScaleResid, kHidden * 4);
      emit(Op::RmsnormFfn, kHidden * 4);
      emit(Op::GateUpGemv, 2ULL * kIntermediate * kHidden / 2);
      emit(Op::GateUpScaleResid, kIntermediate * 4);
      emit(Op::SwiGlu, kIntermediate * 4);
      emit(Op::DownGemv, kHidden * kIntermediate / 2);
      emit(Op::DownScaleResid, kHidden * 4);
      (void)base;
    }
  }
  const uint64_t weight_bytes = kWeightBytesPerToken * kTokens;
  const uint64_t peak = kPeakResident;
  std::printf("{\n");
  std::printf("  \"layers\": %u,\n", kLayers);
  std::printf("  \"tokens\": %u,\n", kTokens);
  std::printf("  \"events\": %u,\n", kLayers * kTokens);
  std::printf("  \"jobs\": %zu,\n", jobs.size());
  std::printf("  \"weight_bytes_per_token\": %llu,\n", (unsigned long long)kWeightBytesPerToken);
  std::printf("  \"weight_bytes_two_tokens\": %llu,\n", (unsigned long long)weight_bytes);
  std::printf("  \"kv_bytes\": %llu,\n", (unsigned long long)kKvBytes);
  std::printf("  \"peak_resident\": %llu,\n", (unsigned long long)peak);
  std::printf("  \"fits_4gib\": %s\n", peak <= kFourGiB ? "true" : "false");
  std::printf("}\n");
  const bool ok = jobs.size() == static_cast<size_t>(kLayers) * kTokens * 12 &&
                  weight_bytes == 2 * kWeightBytesPerToken &&
                  kKvBytes == 311'427'072ULL &&
                  peak <= kFourGiB;
  return ok ? 0 : 1;
}
