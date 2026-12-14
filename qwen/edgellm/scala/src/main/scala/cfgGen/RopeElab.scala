package cfgGen

import rope.SerialRoPE
import spinal.core._

// Standalone elaboration of the Qwen3 RoPE stage, used to MEASURE its
// input->output latency in simulation.  AttnSubMod instantiates SerialRoPE with
// exactly these functions (DataPath.scala:380-417 passes mul_func/add_func/
// highPcs_mul_func/toInt_func/fromInt_func straight through), so the latency
// measured on this module is the latency the attention datapath actually sees.
// Run with: runMain cfgGen.RopeElab
object RopeElab extends App {
  val clockCfg = new ClockDomainConfig(resetActiveLevel = LOW)
  val cfg = SpinalConfig(defaultConfigForClockDomains = clockCfg)
  cfg.generateVerilog(
    new SerialRoPE(
      dim = 128,
      points = 1 << 14,
      numOfPort = 1,
      // ATTN_Q_OUT = 5 in Qwen3_8B.tensor
      tagMap = List((5, 5)),
      lowPcs_mul_func = util.fp16mul6.mul,
      highPcs_mul_func = util.fp32mul8.mul,
      add_func = util.fp16add8.add,
      toInt_func = util.fp32toint32d6.to,
      fromInt_func = util.fp32int16d4.from,
      theta = 1e6
    )
  )
}
