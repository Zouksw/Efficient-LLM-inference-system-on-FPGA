package norm

import spinal.core._
import spinal.lib._

import scala.language.postfixOps

// Qwen3 applies a per-head RMSNorm to Q and K before RoPE:
//   q = q * rsqrt(mean(q^2) + eps) * attn_q_norm.weight
// This wrapper reuses SquareSum + RMSLayerNorm over one head (dim = headDim).
// Input and output keep the same tag so the downstream RoPE tag map still
// matches; Q and K use separate instances and separate weight streams.
class QkNormHead(
                  width: Int,
                  dim: Int,
                  tagMap: List[(Int, Int)],
                  mulLatency: Int = 6,
                  mul_func: (Flow[Bits], Flow[Bits]) => Flow[Bits] = util.fp16mul6.mul,
                  mul_func_block: (Stream[Bits], Stream[Bits]) => Stream[Bits] = util.fp16mul7s.mul,
                  acc_func: Flow[Fragment[Bits]] => Flow[Fragment[Bits]] = util.fp16acc16.acc,
                  rsqrt_func: Flow[Bits] => Flow[Bits] = util.fp16rsqrt4.rsqrt
                ) extends Component {

  val io = new Bundle {
    val input = slave(Flow(util.AxiFrame(Bits(width bits), userBit = 6)))
    val weight = slave(Stream(Bits(width bits)))
    val output = master(Flow(Fragment(util.AxiFrame(Bits(width bits), userBit = 6))))
  }

  // dim 128: keep the squarer at full scale (preShift 0). The legacy split
  // log2(dim)/2 = 3 divides every product by 64, pushing typical Qwen
  // activations below the fp16 normal minimum, where the multiplier flushes
  // them to zero and the mean collapses.
  val sqr = new SquareSum(width, dim, 1, tagMap, mul_func, acc_func, preShift = 0)
  val ln = new RMSLayerNorm(
    width = width,
    dim = dim,
    numOfCore = 1,
    numOfInPort = 1,
    numOfSqrPort = 1,
    inputTagMap = tagMap,
    sqrSumTagMap = tagMap,
    mulLatency = mulLatency,
    mul_func = mul_func,
    mul_func_block = mul_func_block,
    rsqrt_func = rsqrt_func,
    preShift = 0
  )

  sqr.io.input(0) << io.input
  ln.io.input(0) << io.input
  ln.io.squareSum(0) << sqr.io.sqrSum
  ln.io.scale << io.weight

  io.output << ln.io.output
}
