package top

import adapter.FlowMux
import quant.QuantWrapper
import rope._
import attn._
import spinal.core._
import spinal.lib._

import scala.language.postfixOps

class AttnSubMod(
                  busWidth: Int,
                  head: Int,
                  numOfCore: Int,
                  headDim: Int,
                  sqrtHeadDim: Int,
                  ropePoint: Int,
                  ropeTheta: Double = 10000.0,
                  quantWidth: Int,
                  quantMaxIntFP16Init: Int,
                  maxToken: Int,

                  ropeTagMap: List[(Int, Int)],
                  quantTagMap: List[(Int, Int)],
                  softmaxTag: (Int, Int, Int),
                  qkMulTag: (Int, Int, Int),

                  mul_func: (Flow[Bits], Flow[Bits]) => Flow[Bits],
                  add_func: (Flow[Bits], Flow[Bits]) => Flow[Bits],
                  sub_func: (Flow[Bits], Flow[Bits]) => Flow[Bits],
                  div_func: (Flow[Bits], Flow[Bits]) => Flow[Bits],
                  acc_func: Flow[Fragment[Bits]] => Flow[Fragment[Bits]],

                  highPcs_mul_func: (Flow[Bits], Flow[Bits]) => Flow[Bits],
                  toInt_func: Flow[Bits] => Flow[Bits],
                  fromInt_func: Flow[Bits] => Flow[Bits],
                  lt_func: (Flow[Bits], Flow[Bits]) => Flow[Bool],
                  convert_func: Flow[Bits] => Flow[Bits],
                  exp_func: Flow[Bits] => Flow[Bits],

                  mix_mul_func: (Flow[Bits], Flow[Bits]) => Flow[Bits],
                  add_conv_func: (Flow[Bits], Flow[Bits]) => Flow[Bits],

                  fp32ToFp16Latency: Int,
                  fp16ToFp32: Flow[Bits] => Flow[Bits],
                  fp32ToFp16: Flow[Bits] => Flow[Bits],
                  fp32_lt_func: (Flow[Bits], Flow[Bits]) => Flow[Bool],
                  fp32_sub_func: (Flow[Bits], Flow[Bits]) => Flow[Bits],
                  fp32_acc_func: Flow[Fragment[Bits]] => Flow[Fragment[Bits]],
                  fp32_div_func: (Flow[Bits], Flow[Bits]) => Flow[Bits],
                  fp32_exp_func: Flow[Bits] => Flow[Bits],
                  useQkNorm: Boolean = false,
                  normMulLatency: Int = 6
                ) extends Component {

  val width = 16
  val headPerCore = head / numOfCore
  // The qk branch costs 247 cycles from io.dotOut to quant.toBeQuant(0), both
  // stages measured in RTL on this module (build/qwen3-8b/sim_attn_align,
  // ATTN_STAGE norm_lat=170 rope_lat=77; identical for Q and K):
  //   QkNormPair 170 (128 deep FIFOs + SquareSum 128-beat block + 16-cycle
  //   accumulator + multiply/rsqrt stages) + SerialRoPE 77.
  // The parallel stream that feeds softmax port 0 and quant port 1 already
  // carries a hard-coded 64-cycle shift, so it needs 247 - 64 = 183 to stay
  // beat-aligned with the qk branch.  (The earlier RoPE-only sim reported 79
  // but its project never loaded the $readmemb ROMs; this module uses the
  // inlineRom form that the shipped bitstream is built from.)
  val normLatency = if (useQkNorm) 183 else 0

  val io = new Bundle {
    val dotOut = slave(Flow(util.AxiFrame(Bits(width bits), userBit = 6)))
    val qkNorm = slave(Stream(Bits(width bits)))
    val ropeOut = master(Flow(util.AxiFrame(Bits(width bits), userBit = 6)))
    val softmaxOut = master(Flow(Fragment(util.AxiFrame(Bits(width bits), userBit = 6))))
    val quantZero = master(Flow(Bits(quantWidth bits)))
    val quantScale = master(Flow(Bits(width bits)))
    val afterQuant = master(Flow(Fragment(Bits(quantWidth bits))))
  }

  // Default-ready.  The `if (useQkNorm)` block below consumes this stream as
  // one 128-beat Q burst followed by one 128-beat K burst per layer, then
  // replays the 128 weights for every head.  (This was a TODO comment long
  // after the implementation landed; do not read it as "QK-Norm is missing".)
  io.qkNorm.ready := True

  val status = new Bundle {
    val token = in UInt (log2Up(maxToken) bits)
  }

  val exp = new Bundle {
    val to = master(Flow(Bits(width bits)))
    val from = slave(Flow(Bits(width bits)))
  }

  val rope = new SerialRoPE(
    dim = headDim,
    points = ropePoint,
    numOfPort = 1,
    tagMap = ropeTagMap,
    lowPcs_mul_func = mul_func,
    highPcs_mul_func = highPcs_mul_func,
    add_func = add_func,
    toInt_func = toInt_func,
    fromInt_func = fromInt_func,
    theta = ropeTheta
  )

  //  val rope = new SerialRoPE32(
  //    dim = headDim,
  //    points = ropePoint,
  //    numOfPort = 1,
  //    tagMap = ropeTagMap,
  //    mix_mul_func = mix_mul_func,
  //    highPcs_mul_func = highPcs_mul_func,
  //    add_conv_func = add_conv_func,
  //    toInt_func = toInt_func,
  //    fromInt_func = fromInt_func
  //  )

  val quant = new QuantWrapper(
    busWidth = busWidth,
    quantWidth = quantWidth,
    headDim = headDim,
    maxIntFP16Init = quantMaxIntFP16Init,
    numOfPort = 2,
    tagMap = quantTagMap,
    lt_func = lt_func,
    sub_func = sub_func,
    div_func = div_func,
    convert_func = convert_func
  )

  val qk = new QKMul(
    width = width,
    dim = headDim,
    qkTag = qkMulTag,
    mul_func = mul_func,
    acc_func = acc_func,
    sqrtHeadDim = sqrtHeadDim
  )

  val softmax = new SerialSafeSoftmax(
    width = width,
    maxSeqLen = maxToken,
    numOfPort = 2,
    //    sqrtHeadDim = sqrtHeadDim,
    softmaxTag = softmaxTag,
    lt_func = lt_func,
    sub_func = sub_func,
    acc_func = acc_func,
    div_func = div_func,
    exp_func = exp_func
  )

  //  val softmax = new SerialSoftmaxFp32(
  //    maxSeqLen = maxToken,
  //    numOfPort = 2,
  //    softmaxTag = softmaxTag,
  //    fp32ToFp16Latency = fp32ToFp16Latency,
  //    fp16ToFp32 = fp16ToFp32,
  //    fp32ToFp16 = fp32ToFp16,
  //    lt_func = fp32_lt_func,
  //    sub_func = fp32_sub_func,
  //    acc_func = fp32_acc_func,
  //    div_func = fp32_div_func,
  //    exp_func = fp32_exp_func
  //  )

  val dotOutVldDly = Delay(io.dotOut.valid, 64 + normLatency, init = False)
  val dotOutDly = Delay(io.dotOut.payload, 64 + normLatency)

  val dotOutVldDly2 = Delay(dotOutVldDly, 64, init = False)
  val dotOutDly2 = Delay(dotOutDly, 64)

  quant.io.toBeQuant(0) << rope.io.output
  quant.io.toBeQuant(1).valid := dotOutVldDly
  quant.io.toBeQuant(1).payload := dotOutDly

  quant.io.quantZero >> io.quantZero
  quant.io.quantScale >> io.quantScale
  quant.io.afterQuant >> io.afterQuant

  softmax.io.input(0).valid := dotOutVldDly2
  softmax.io.input(0).payload := dotOutDly2

  softmax.io.input(1) << qk.io.output
  softmax.io.seqLen.valid.set()
  softmax.io.seqLen.payload := status.token.asBits
  softmax.io.output >> io.softmaxOut

  //  exp.to << softmax.exp.to
  //  exp.from >> softmax.exp.from

  val normOut = Flow(util.AxiFrame(Bits(width bits), userBit = 6))
  if (useQkNorm) {
    // One 256-value burst per layer: first 128 Q weights, next 128 K weights.
    val qW = Mem(Bits(width bits), 128)
    val kW = Mem(Bits(width bits), 128)
    // wCnt counts every qkNorm beat, including the 4096-beat LnScale burst that
    // precedes the Q/K weight bursts.  4096 % 256 == 0, so the Q burst starts
    // at wCnt(7)=0 and the K burst at wCnt(7)=1; keep the LnScale length a
    // multiple of 256 if it ever changes.
    val wCnt = UInt(8 bits).setAsReg().init(0)
    when(io.qkNorm.fire) {
      when(wCnt(7)) {
        kW.write(wCnt.resize(7), io.qkNorm.payload)
      } otherwise {
        qW.write(wCnt.resize(7), io.qkNorm.payload)
      }
      wCnt := wCnt + 1
    }

    def replay(mem: Mem[Bits], fifo: StreamFifo[Bits], tag: Int): Unit = {
      val cnt = UInt(7 bits).setAsReg().init(0)
      val loading = Bool().setAsReg().init(False)
      val addr = UInt(7 bits).setAsReg().init(0)
      when(io.dotOut.valid && io.dotOut.payload.tuser === tag) {
        cnt := cnt + 1
      }
      fifo.io.push.valid := loading
      fifo.io.push.payload := mem.readAsync(addr)
      when(loading && fifo.io.push.ready) {
        addr := addr + 1
        when(addr === 127) {
          loading.clear()
        }
      }
      when(io.dotOut.valid && io.dotOut.payload.tuser === tag && cnt === 0) {
        loading.set()
        addr.clearAll()
      }
    }

    val qFifo = StreamFifo(Bits(width bits), 128)
    val kFifo = StreamFifo(Bits(width bits), 128)
    replay(qW, qFifo, 5)
    replay(kW, kFifo, 6)

    // QkNormPair owns the tag gating and the lossless Q/K merge; a priority
    // Mux here dropped a beat whenever both norms were valid on the same cycle.
    val qkPair = new norm.QkNormPair(width = width, dim = headDim, mul_func = mul_func, acc_func = acc_func)
    qkPair.io.input << io.dotOut
    qkPair.io.qWeight << qFifo.io.pop
    qkPair.io.kWeight << kFifo.io.pop
    normOut << qkPair.io.output
  } else {
    normOut.valid := io.dotOut.valid
    normOut.payload := io.dotOut.payload
  }
  rope.io.input(0) << normOut
  rope.io.output >> qk.io.input
  rope.io.pos := status.token.resize(16).asBits
  //  rope.io.pos.clearAll()
  rope.io.output >> io.ropeOut
}
