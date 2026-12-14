package norm

import adapter.{FlowGate, TagMap}
import spinal.core._
import spinal.lib._

import scala.language.postfixOps

class RMSLayerNorm(
                    width: Int,
                    dim: Int,
                    numOfCore: Int,
                    numOfInPort: Int,
                    numOfSqrPort: Int,
                    inputTagMap: List[(Int, Int)],
                    sqrSumTagMap: List[(Int, Int)],
                    mulLatency: Int,
                    mul_func: (Flow[Bits], Flow[Bits]) => Flow[Bits],
                    mul_func_block: (Stream[Bits], Stream[Bits]) => Stream[Bits],
                    rsqrt_func: Flow[Bits] => Flow[Bits],
                    // Must match the preShift given to the SquareSum feeding this
                    // block. Negative derives the width-dependent value from
                    // RmsNormPreShift, which is also what SquareSum defaults to.
                    preShift: Int = -1
                  ) extends Component {

  val fullDim = dim
  val partialDim = fullDim / numOfCore
  // SquareSum already divided every product by 2^(2*preShift), so the remaining
  // factor that turns the sum into the mean is 2^(2*preShift - log2(dim)).
  val sqrSumPreShift = if (preShift >= 0) preShift else RmsNormPreShift.forDim(fullDim)
  val sqrSumPostExp = 2 * sqrSumPreShift - log2Up(fullDim)
  val sqrSumNeedScale = sqrSumPostExp != 0

  val io = new Bundle {
    val input = Vec(slave(Flow(util.AxiFrame(Bits(width bits), userBit = 6))), numOfInPort)
    val squareSum = Vec(slave(Flow(util.AxiFrame(Bits(width bits), userBit = 6))), numOfSqrPort)
    val scale = slave(Stream(Bits(width bits)))
    val output = master(Flow(Fragment(util.AxiFrame(Bits(width bits), userBit = 6))))
  }

  val sqrSumScale = Flow(Bits(width bits))
  sqrSumScale.valid.set()
  // fp16 encoding of 2^sqrSumPostExp (exact power of two).
  sqrSumScale.payload := (((15 + sqrSumPostExp) << 10) & 0xFFFF)

  val (inTgM, inErr) = TagMap(io.input, inputTagMap)
  val input = inTgM.m2sPipe()

  //  input.valid.addAttribute("mark_debug")
  //  io.output.valid.addAttribute("mark_debug")
  //  io.output.last.addAttribute("mark_debug")

  val (sqrTgM, sqrErr) = TagMap(io.squareSum, sqrSumTagMap)
  val squareSumIn = sqrTgM.m2sPipe()

  val squareSumInFlow = squareSumIn.translateWith(squareSumIn.tdata)

  val squareSum = Flow(Bits(width bits))
  util.AxiStreamSpecRenamer(squareSum)

  if (sqrSumNeedScale) {
    val scaled = mul_func(squareSumInFlow, sqrSumScale)
    squareSum << scaled
  }
  else {
    squareSum << squareSumInFlow
  }

  val cntBound = U(partialDim - 1)
  val inCnt = UInt(log2Up(dim) bits).setAsReg().init(0)
  val inCntOvf = inCnt === cntBound
  val inCntZero = inCnt === 0
  when(input.valid) {
    inCnt := inCnt + 1
    when(inCntOvf) {
      inCnt.clearAll()
    }
  }

  //  inCntOvf.addAttribute("mark_debug", "true")

  val outCnt = UInt(log2Up(dim) bits).setAsReg().init(0)
  val outCntOvf = outCnt === cntBound
  when(io.output.valid) {
    outCnt := outCnt + 1
    when(outCntOvf) {
      outCnt.clearAll()
    }
  }

  val userStream = Stream(Bits(6 bits))
  val userStreamPipe = userStream.stage()
  userStream.valid := inCntZero & input.valid
  userStream.payload := input.tuser
  userStreamPipe.ready := outCntOvf & io.output.valid
  io.output.tuser := userStreamPipe.payload

  val fifo = StreamFifo(Bits(width bits), dim)

  val rsqrtOut = rsqrt_func(squareSum)
  val rsqrtOutLock = Flow(Bits(width bits))
  rsqrtOutLock.valid.setAsReg().init(False)
  rsqrtOutLock.payload.setAsReg()
  when(rsqrtOut.valid) {
    rsqrtOutLock.valid := True
    rsqrtOutLock.payload := rsqrtOut.payload
  }

  val enRsqrtCnt = Bool()
  val rsqrtCnt = UInt(16 bits).setAsReg().init(0)
  val rsqrtCntOvf = rsqrtCnt === cntBound
  when(enRsqrtCnt) {
    rsqrtCnt := rsqrtCnt + 1
    when(rsqrtCntOvf) {
      rsqrtCnt.clearAll()
    }
  }

  // rsqrtOutLock.valid drives both the scale multiplier's b-valid and its
  // m_axis tready. Clearing it on the last accepted operand would drop the
  // product that is still inside the multiplier pipeline, losing one beat per
  // 128-value block. Hold the lock until that product has been accepted.
  val lastRsqrtFire = enRsqrtCnt && rsqrtCntOvf
  val rsqrtLockClear = Delay(lastRsqrtFire, mulLatency + 1, init = False)
  when(rsqrtLockClear) {
    rsqrtOutLock.valid.clear()
  }

  fifo.io.push.valid := input.valid
  fifo.io.push.payload := input.tdata

  // Pre-fetch the 128 scale values, then present a and b to the multiplier
  // with a joint handshake so neither operand can be consumed alone.
  val scaleFifo = StreamFifo(Bits(width bits), dim)
  scaleFifo.io.push << io.scale
  val aJoint = Stream(Bits(width bits))
  val bJoint = Stream(Bits(width bits))
  val bothValid = fifo.io.pop.valid & scaleFifo.io.pop.valid
  aJoint.valid := bothValid & bJoint.ready
  aJoint.payload := fifo.io.pop.payload
  bJoint.valid := bothValid & aJoint.ready
  bJoint.payload := scaleFifo.io.pop.payload
  // Both sources may pop only when both operands are actually presented and
  // the multiplier accepts this cycle. Without bothValid a lone tready high
  // would pop one FIFO while the other is empty and silently lose a beat.
  val jointFire = bothValid & aJoint.ready & bJoint.ready
  fifo.io.pop.ready := jointFire
  scaleFifo.io.pop.ready := jointFire
  val scaledOut = mul_func_block(aJoint, bJoint)
  val scaledOutFlow = Flow(Bits(width bits))
  // fp16mul6 has no tready ports: it is a free-running stream IP, so its a and
  // b channels advance independently. Feeding the block-constant rsqrt as a
  // level makes b run ahead of the pulsed a channel and the last beat of every
  // 128-value block is dropped. Present b as a per-beat pulse aligned with a.
  val rsqrtBeat = Flow(Bits(width bits))
  rsqrtBeat.valid := scaledOut.fire
  rsqrtBeat.payload := rsqrtOutLock.payload
  val normOut = mul_func(scaledOutFlow, rsqrtBeat)
  val scaledOutFire = scaledOut.fire
  scaledOutFlow.valid := scaledOutFire
  scaledOutFlow.payload := scaledOut.payload
  scaledOut.ready := rsqrtOutLock.valid
  enRsqrtCnt := scaledOutFire

  //  scaledOut.valid.addAttribute("mark_debug", "true")
  //  scaledOut.ready.addAttribute("mark_debug", "true")

  io.output.valid := normOut.valid
  io.output.tdata := normOut.payload
  io.output.last := outCntOvf

  //  val last = rsqrtOutLock.valid & rsqrtCntOvf
  //  val normOut = mul_func(fifo.io.pop.toFlow, rsqrtOutLock)
  //  fifo.io.pop.ready.removeAssignments()
  //  fifo.io.pop.ready := rsqrtOutLock.valid
  //
  //  val lastDly = Delay(last, mulLatency * 2 + 1, init = False)
  //  val scaleFlow = Flow(Bits(width bits))
  //  val scaleOut = mul_func(normOut.m2sPipe, scaleFlow.m2sPipe)
  //  scaleFlow.valid := io.scale.valid
  //  scaleFlow.payload := io.scale.payload
  //  io.scale.ready := normOut.valid
  //
  //  scaleFlow.valid.addAttribute("mark_debug", "true")
  //  normOut.valid.addAttribute("mark_debug", "true")
  //
  //  io.output.valid := scaleOut.valid
  //  io.output.tdata := scaleOut.payload
  //  io.output.last := lastDly

  //  val lastDly = Delay(last, mulLatency, init = False)
  //  io.scale.ready.set()
  //  io.output.valid := normOut.valid
  //  io.output.tdata := normOut.payload
  //  io.output.last := lastDly
}

object RMSLayerNorm extends App {
  SpinalVerilog(
    new RMSLayerNorm(
      16,
      4096,
      2,
      2,
      2,
      List((1, 2), (2, 3)),
      List((1, 2), (2, 3)),
      mulLatency = 6,
      util.fp16mul6.mul,
      util.fp16mul7s.mul,
      util.fp16rsqrt4.rsqrt,
      preShift = RmsNormPreShift.Dim4096
    )
  )
}
