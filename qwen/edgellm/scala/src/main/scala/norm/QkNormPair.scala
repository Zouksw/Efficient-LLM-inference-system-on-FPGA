package norm

import spinal.core._
import spinal.lib._

import scala.language.postfixOps

// Qwen3 QK-Norm pair: one RMSNorm per tag (Q = 5, K = 6), tag-gated inputs,
// then a lossless merge. The two norm blocks are pure pipelines with Flow
// outputs, so the merge cannot use a priority Mux: when Q's last beat and K's
// first beat are valid on the same cycle the Mux silently drops one of them.
// A small output FIFO per stream plus a round-robin arbiter preserves every
// beat and keeps per-tag ordering, which is what RoPE's head map needs.
class QkNormPair(
                  width: Int,
                  dim: Int,
                  qTag: Int = 5,
                  kTag: Int = 6,
                  fifoDepth: Int = 256,
                  mulLatency: Int = 6,
                  mul_func: (Flow[Bits], Flow[Bits]) => Flow[Bits] = util.fp16mul6.mul,
                  mul_func_block: (Stream[Bits], Stream[Bits]) => Stream[Bits] = util.fp16mul7s.mul,
                  acc_func: Flow[Fragment[Bits]] => Flow[Fragment[Bits]] = util.fp16acc16.acc,
                  rsqrt_func: Flow[Bits] => Flow[Bits] = util.fp16rsqrt4.rsqrt
                ) extends Component {

  val io = new Bundle {
    val input = slave(Flow(util.AxiFrame(Bits(width bits), userBit = 6)))
    val qWeight = slave(Stream(Bits(width bits)))
    val kWeight = slave(Stream(Bits(width bits)))
    val output = master(Flow(util.AxiFrame(Bits(width bits), userBit = 6)))
  }

  val qNorm = new QkNormHead(
    width = width, dim = dim, tagMap = List((qTag, qTag)),
    mulLatency = mulLatency, mul_func = mul_func, mul_func_block = mul_func_block,
    acc_func = acc_func, rsqrt_func = rsqrt_func
  )
  val kNorm = new QkNormHead(
    width = width, dim = dim, tagMap = List((kTag, kTag)),
    mulLatency = mulLatency, mul_func = mul_func, mul_func_block = mul_func_block,
    acc_func = acc_func, rsqrt_func = rsqrt_func
  )

  // Tag-gate instead of broadcasting the whole dotOut stream: each norm only
  // sees its own 128 beats, otherwise both blocks emit and the merge collides.
  qNorm.io.input.valid := io.input.valid && io.input.payload.tuser === qTag
  qNorm.io.input.payload := io.input.payload
  kNorm.io.input.valid := io.input.valid && io.input.payload.tuser === kTag
  kNorm.io.input.payload := io.input.payload
  qNorm.io.weight << io.qWeight
  kNorm.io.weight << io.kWeight

  // Up to 128 beats per block can be in flight while the other block drains,
  // so fifoDepth = 2 * dim makes the push side lossless without backpressure.
  val qOut = StreamFifo(util.AxiFrame(Bits(width bits), userBit = 6), fifoDepth)
  val kOut = StreamFifo(util.AxiFrame(Bits(width bits), userBit = 6), fifoDepth)
  qOut.io.push.valid := qNorm.io.output.valid
  qOut.io.push.payload := qNorm.io.output.payload.fragment
  kOut.io.push.valid := kNorm.io.output.valid
  kOut.io.push.payload := kNorm.io.output.payload.fragment

  val preferQ = Bool().setAsReg().init(True)
  val bothVld = qOut.io.pop.valid && kOut.io.pop.valid
  val takeQ = qOut.io.pop.valid && (!kOut.io.pop.valid || preferQ)
  io.output.valid := qOut.io.pop.valid || kOut.io.pop.valid
  io.output.payload := Mux(takeQ, qOut.io.pop.payload, kOut.io.pop.payload)
  qOut.io.pop.ready := takeQ
  kOut.io.pop.ready := !takeQ && kOut.io.pop.valid
  when(bothVld) {
    preferQ := !preferQ
  }
}
