package norm

// Pre-shift applied by the fp16 SquareSum squarer and compensated by
// RMSLayerNorm (sqrSumPostExp = 2*preShift - log2(dim)).
//
// Fp16ScaleDown divides every input by 2^preShift with a pure exponent
// subtract, and the Xilinx fp16 multiplier flushes any product below the fp16
// normal minimum 2^-14 to zero.  A pre-shift of log2(dim)/2 therefore throws
// away the energy of every element whose square does not survive the flush:
//
//   dim 4096, preShift 6 -> products x^2/4096, |x| < 0.5 is flushed
//                           (3.1% of a unit-RMS Gaussian, +1.6% on r)
//   dim 4096, preShift 3 -> products x^2/64,   |x| < 0.0625 is flushed
//                           (0.004% of a unit-RMS Gaussian, +0.002% on r)
//
// The sum stays ~64 for a unit-RMS vector, 1000x below the fp16 maximum, so
// preShift 3 does not trade flush loss for overflow.  Evidence:
// qwen/edgellm/scripts/check_rmsnorm4096.py and the RTL test
// build/qwen3-8b/sim_rmsnorm4096_zcu102.
object RmsNormPreShift {
  /** Attention / MLP RMSNorm width. */
  val Dim4096 = 3
  /** Qwen3 per-head QK-Norm width. */
  val Dim128 = 0

  def forDim(dim: Int): Int = dim match {
    case 4096 => Dim4096
    case 128 => Dim128
    // No current instantiation hits this: dims up to 512 are safe at full
    // scale, wider ones use the dim-4096 regime.
    case _ => if (dim <= 512) Dim128 else Dim4096
  }
}
