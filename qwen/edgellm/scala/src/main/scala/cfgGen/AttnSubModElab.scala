package cfgGen

import spinal.core._
import spinal.lib._

import scala.language.postfixOps

// Measurement harness around top.AttnSubMod.
//
// AttnSubMod cannot be elaborated as the *top* component on its own: its
// `exp` bundle (AttnSubMod.scala:84-87) is a pair of never-connected Flows
// (the exp/exp loop is commented out in AttnSubMod and in DataPath), so as a
// top level Spinal reports "NO DRIVER ON toplevel/exp_to_valid".  Inside
// DataPath those are sub-component ports, which Spinal does not check, which is
// why the production build never sees this.  This wrapper only terminates
// `exp`; the alignment probes are read through the Verilog hierarchy by
// tb_attn_align.v (Spinal forbids a parent from reading a child's input ports,
// xsim does not).
//
// `normLatency` is NOT touched here: the DUT is instantiated with the same
// arguments DataPath.scala:380-417 passes, so what is measured is what ships.
class AttnSubModAlignTop extends Component {

  // Constructor values that only EdgeLLMInst/DataPath supply (see the comment
  // block in AttnSubModElab): busWidth 512, head 32, numOfCore 2, headDim 128,
  // sqrtHeadDim 0x2da8, ropePoint 1<<14, ropeTheta 1e6, quantWidth 8,
  // quantMaxIntFP16Init 0x5bf8, maxToken 1024.
  val u = new top.AttnSubMod(
    busWidth = 512,
    head = cfgGen.Qwen3_8B.modelCfg.head,
    numOfCore = 2,
    headDim = cfgGen.Qwen3_8B.modelCfg.headDim,
    sqrtHeadDim = cfgGen.Qwen3_8B.modelCfg.sqrtHeadDim,
    ropePoint = 1 << 14,
    ropeTheta = cfgGen.Qwen3_8B.modelCfg.ropeTheta,
    quantWidth = 8,
    quantMaxIntFP16Init = 0x5bf8,
    maxToken = 1024,
    ropeTagMap = cfgGen.Qwen3_8B.tagMap.ropeTagMap,
    quantTagMap = cfgGen.Qwen3_8B.tagMap.quantTagMap,
    softmaxTag = cfgGen.Qwen3_8B.tagMap.softmaxTag,
    qkMulTag = cfgGen.Qwen3_8B.tag.qkMulTag,
    mul_func = util.fp16mul6.mul,
    add_func = util.fp16add6.add,
    sub_func = util.fp16sub8.sub,
    div_func = util.fp16div12.div,
    acc_func = util.fp16acc16.acc,
    highPcs_mul_func = util.fp32mul8.mul,
    toInt_func = util.fp32toint32d6.to,
    fromInt_func = util.fp32int16d4.from,
    lt_func = util.fp16lt0.lt_async,
    convert_func = util.fp16toint9d4.to,
    exp_func = util.fp16ex12.exp,
    mix_mul_func = util.fp16mulFp32.apply,
    add_conv_func = util.fp32add2Fp16.apply,
    fp32ToFp16Latency = util.fp32toFp16.latency,
    fp16ToFp32 = util.fp16toFp32.to,
    fp32ToFp16 = util.fp32toFp16.to,
    fp32_lt_func = util.fp32lt0.lt_async,
    fp32_sub_func = util.fp32sub11.sub,
    fp32_acc_func = util.fp32acc22.acc,
    fp32_div_func = util.fp32div28.div,
    fp32_exp_func = util.fp32exp20.exp,
    useQkNorm = true
  )

  val io = new Bundle {
    val dotOut = slave(Flow(util.AxiFrame(Bits(16 bits), userBit = 6)))
    val qkNorm = slave(Stream(Bits(16 bits)))
    val ropeOut = master(Flow(util.AxiFrame(Bits(16 bits), userBit = 6)))
    val softmaxOut = master(Flow(Fragment(util.AxiFrame(Bits(16 bits), userBit = 6))))
    val quantZero = master(Flow(Bits(8 bits)))
    val quantScale = master(Flow(Bits(16 bits)))
    val afterQuant = master(Flow(Fragment(Bits(8 bits))))
    val token = in UInt (10 bits)
  }

  u.io.dotOut << io.dotOut
  u.io.qkNorm << io.qkNorm
  u.io.ropeOut >> io.ropeOut
  u.io.softmaxOut >> io.softmaxOut
  u.io.quantZero >> io.quantZero
  u.io.quantScale >> io.quantScale
  u.io.afterQuant >> io.afterQuant
  u.status.token := io.token

  // `u.exp.to` / `u.exp.from` are left dangling exactly like DataPath does
  // (both sides of the loop are commented out there): they are sub-component
  // ports, so Spinal's top-level "NO DRIVER" check does not apply to them.
}

// Standalone elaboration of the Qwen3 attention sub-module, used to MEASURE the
// relative timing of its two parallel streams in RTL simulation:
//
//   io.dotOut -> QkNormPair -> SerialRoPE -> QKMul -> softmax.input(1)
//   io.dotOut -> Delay(64+normLatency)    -> quant.toBeQuant(1)
//   io.dotOut -> Delay(2*64+normLatency)  -> softmax.input(0)
//
// AttnSubMod compensates the qk branch with the constant `normLatency`, which
// was set to 170 (QK-Norm only) and therefore ignores SerialRoPE's 79 cycles.
// build/qwen3-8b/sim_attn_align reports the residue, so the constant can be set
// from measurement instead of from the assumption that RoPE is free.
//
// Run with: runMain cfgGen.AttnSubModElab
object AttnSubModElab extends App {
  val clockCfg = new ClockDomainConfig(resetActiveLevel = LOW)
  // Same config shape as top/EdgeLLMInst.scala: inlineRom turns the RoPE
  // cos/sin ROM into an inlined case statement instead of a $readmemb file, so
  // the elaborated module has no external .bin dependency during simulation.
  val cfg = SpinalConfig(
    defaultConfigForClockDomains = clockCfg,
    inlineRom = true,
    nameWhenByFile = false,
    anonymSignalPrefix = "t"
  )

  cfg.generateVerilog(new AttnSubModAlignTop())
}
