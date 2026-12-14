package cfgGen

import norm.{RMSLayerNorm, RmsNormPreShift, SquareSum}
import spinal.core._

// Standalone elaboration of the dim-4096 (attention / MLP) RMSNorm stage used
// by the numeric RTL test in build/qwen3-8b/sim_rmsnorm4096_zcu102.
// Run with: runMain cfgGen.RmsNorm4096Elab
// Generates SquareSum.v and RMSLayerNorm.v with the fixed preShift, plus the
// legacy preShift=6 pair under explicit names so tb_rmsnorm_lat.v can measure
// the latency the sqrSumScale multiplier adds. The testbench wires the squarer
// to the norm exactly as NormSubMod does.
object RmsNorm4096Elab extends App {
  val dim = 4096
  // Attention/MLP RMSNorm width: preShift 3, post-scale 2^-6.
  val preShift = RmsNormPreShift.Dim4096
  // Legacy value log2(dim)/2: post-scale 2^0, no scale multiplier.
  val legacyShift = log2Up(dim) / 2
  val tag = List((1, 1))

  val cfg = SpinalConfig(
    defaultConfigForClockDomains = new ClockDomainConfig(resetActiveLevel = LOW)
  )

  def squareSum(shift: Int) = new SquareSum(
    width = 16,
    dim = dim,
    numOfPort = 1,
    tagMap = tag,
    mul_func = util.fp16mul6.mul,
    acc_func = util.fp16acc16.acc,
    preShift = shift
  )

  def layerNorm(shift: Int) = new RMSLayerNorm(
    width = 16,
    dim = dim,
    numOfCore = 1,
    numOfInPort = 1,
    numOfSqrPort = 1,
    inputTagMap = tag,
    sqrSumTagMap = tag,
    mulLatency = 6,
    mul_func = util.fp16mul6.mul,
    mul_func_block = util.fp16mul7s.mul,
    rsqrt_func = util.fp16rsqrt4.rsqrt,
    preShift = shift
  )

  cfg.generateVerilog(squareSum(preShift))
  cfg.generateVerilog(layerNorm(preShift))
  cfg.generateVerilog(squareSum(legacyShift).setDefinitionName("SquareSumLegacy"))
  cfg.generateVerilog(layerNorm(legacyShift).setDefinitionName("RMSLayerNormLegacy"))
}
