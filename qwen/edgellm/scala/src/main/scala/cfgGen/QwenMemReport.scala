package cfgGen

// Host-side Qwen3-8B DDR budget report.
// Pure BigInt math from LLaMA2_7B_MMAP_Align; does not elaborate any RTL.
object QwenMemReport extends App {
  def report(numOfCore: BigInt): Unit = {
    val m = new LLaMA2_7B_MMAP_Align(
      dim = Qwen3_8B.modelCfg.dim,
      mlpDim = Qwen3_8B.modelCfg.mlpDim,
      predDim = Qwen3_8B.modelCfg.predDim,
      layer = Qwen3_8B.modelCfg.layer,
      head = Qwen3_8B.modelCfg.head,
      headKv = Qwen3_8B.modelCfg.headKv,
      vocabSize = Qwen3_8B.modelCfg.vocabSize,
      numOfCore = numOfCore,
      busWidth = 512,
      maxToken = 1024,
      pageSize = 8192
    )

    val members = m.getClass.getDeclaredMethods
      .filter(_.getParameterCount == 0)
      .filterNot(_.getName.contains("$"))
      .sortBy(_.getName)

    println(s"===== Qwen3-8B mmap numOfCore=$numOfCore =====")
    members.foreach { meth =>
      val n = meth.getName
      if (n.endsWith("_addr") || n.endsWith("_len") || n == "denseTotalMem" || n == "denseLayer_len" || n == "kvGroup") {
        val v = meth.invoke(m)
        println(f"$n%-28s $v%20s   ${v.toString.toLong}%14d B  ${v.toString.toLong / 1048576.0}%10.2f MiB")
      }
    }
    println(s"PER_CORE_TOTAL=${m.denseTotalMem}")
    println(s"TOTAL_${numOfCore}CORE=${m.denseTotalMem * numOfCore}")
    println()
  }

  report(1)
  report(2)
}
