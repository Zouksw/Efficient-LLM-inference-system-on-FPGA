package cfgGen

import norm.{QkNormHead, QkNormPair}
import spinal.core._

// Standalone elaboration check for the Qwen3 per-head QK-Norm stage.
// Run with: runMain cfgGen.QkNormElab
// Generates QkNormPair.v (Q/K pair + lossless merge) and QkNormHead.v.
object QkNormElab extends App {
  val clockCfg = new ClockDomainConfig(resetActiveLevel = LOW)
  val cfg = SpinalConfig(defaultConfigForClockDomains = clockCfg)

  // ATTN_Q_OUT = 5, ATTN_K_OUT = 6 in Qwen3_8B.tensor
  cfg.generateVerilog(new QkNormPair(width = 16, dim = 128, qTag = 5, kTag = 6))
  cfg.generateVerilog(new QkNormHead(width = 16, dim = 128, tagMap = List((5, 5), (6, 6))))
}
