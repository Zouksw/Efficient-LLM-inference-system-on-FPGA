# Hummingbird 复现记录

论文：*Hummingbird: Efficient and Flexible LLM Inference on FPGA*，arXiv:2507.03308v2（ICCAD 2025）。
原文与批判性笔记见 [`docs/archive/qwen3-8b/papers/hummingbird.md`](../archive/qwen3-8b/papers/hummingbird.md)。
Phase 2A 的 Qwen3-8B host 路径、内存账与 M3 范围见
[`hummingbird-8b-scope.md`](hummingbird-8b-scope.md)。

## 结论（先看）

- 复现级别：**L1 机制模型 + L2 RTL 原型（功能验证通过；softmax/attention 300 MHz 综合均达标）**。RTL 覆盖四口列对齐 MMU、
  128-lane INT24×INT8 VPU、16-URAM K/V 复用缓冲、双 scratch softmax（ZU7EV URAM / ZU9EG BRAM）、GQA
  attention 数据流和 AXPY GEMV；MMU 24/24、softmax 256/256、VPU 16 DOT + 8 AXPY、attention 512/512
  均已在 xsim 对拍通过。M3 还用真实 Qwen3-8B W4 layer 0 的**全部 8 个 KV
  head / 32 个 query head** 做了两位置联调（`M3_LAYER_PASS checked=8192`，
  valid_len=1/2）。softmax 加流水后
  ZU9EG 300 MHz 综合达标（WNS +0.192 ns）；
  attention 用同一版 softmax（含 `valid_len` 掩码）重跑也达标（WNS +0.192 ns；
  131 DSP、40,611 LUT、49,358 FF、134 块 BRAM）。8 个 KV head 的时分复用
  封装 `hb_attention_layer` 同样达标（WNS +0.192 ns；131 DSP、65,309 LUT、
  49,369 FF、134 块 BRAM）。没有上板、没有 tok/s。
- 另有 host 参考路径（`repro/hummingbird/host/`）：Qwen3-8B 36 层、RTN W4
  g128、INT8 KV、分块 lm_head，2 token 对 Q8 的 cosine 为 pos0 0.9755 /
  pos1 0.5563；它是格式与数值参考，不是论文 GPTQ，也不是 RTL。
- 2026-11-29 把 layer 0 的 **q/k/v + o_proj + gate、up、down 七个投影**接到
  `hb_gemv`（AXPY 模式，保留 g128）：两个 case 共 **3,014,656 个 group dot
  逐位通过**，整层 cosine 仍为 0.999965 / 0.999031。host 仍负责
  RMSNorm/RoPE/SiLU、per-group scale 乘加、残差和 36 层循环。`hb_gemv` 在
  ZU9EG 300 MHz 综合达标（WNS +1.742 ns；128 DSP、6,250 LUT、24,765 FF、
  0 BRAM；关键路径 `ob_reg→g_reg` 的 block 推进）。
- 2026-11-29 的 M3d 补了 **SPU 的四个 RTL 块**（Q16.16）：`hb_rmsnorm`、
  `hb_norm_rope`、`hb_silu` 和 `hb_scale_resid`。真实 layer0 上 RMSNorm 误差
  ≤5 LSB（cos 1.0），q/k norm+RoPE q ≤160 LSB / k ≤3838 LSB（cos 1.0），
  SiLU ≤2 LSB（cos 1.0），scale+residual ≤2 LSB（cos 1.0）。
- 2026-11-29 的 M3e 用**RTL SPU 激活**重跑了整条 layer0：RTL RMSNorm h →
  q/k/v GEMV → RTL norm+RoPE → RTL attention → o_proj GEMV → RTL
  scale+residual → RTL RMSNorm ffn → gate/up GEMV → RTL scale+residual →
  RTL SiLU → RTL SwiGLU → down GEMV → RTL scale+residual。
  q/k/v GEMV 196,608 dot/case 0 mismatch，attention 8192/8192 逐位通过，
  o_proj/gate/up/down 的 scale+residual 全部 0 LSB；SwiGLU 最大 4/2 LSB；
  整层 cosine 0.999964 / 0.999032，max_abs 0.013977 / 0.267647。layer 内
  已无 host 激活数学，只剩编排。SPU 五块已在 ZU9EG 综合（0 errors），但
  3.333 ns 均不收敛：rmsnorm -0.214、norm_rope -0.997、silu -1.831、
  swiglu -2.330、scale_resid G=32 -4.230 ns；G=96 占 872 BRAM（95.6%），
  WNS -4.349 ns。已有单一 hb_layer0_top，但并已在缩减几何 xsim 通过（INTEGRATED_PASS checked=13056 cos=1.0），也不能把整层写成 300 MHz。
- 36 层裸机数据流骨架（Python/numpy，`repro/hummingbird/baremetal/`）跑通
  2 token × 36 层：INT8 KV 容量 311,427,072 B（288 MiB），每 token 权重
  3.335 GiB，双缓冲峰值 0.475 GiB，4 GiB 可容纳；203.386 s，logits 有限，
  对 W4 参考 top1 2/2、top5 5/5、cosine 0.999998 / 0.983172。17.06 GB/s
  下 4.0578 tok/s 只是带宽估算。不是已部署裸机/PL 数据流，没有板级数据。
- 真实 C++17 数值路径（`repro/hummingbird/cpp/`）：同一 W4/INT24/g128 语义，
  36 层 × 2 token，ctx 8，32 线程；12.66 s，峰值 RSS 411.3 MiB。对
  Python/numpy 参考 pos0/pos1 top1 均一致，cosine 0.99999913 / 0.99950271，
  max_abs 0.01738 / 0.54678；`CPP36_PASS`。这是主机 C++，不是板级/RTL。
- 复现了论文 8–16 KB BTT 的列对齐访问机制：在 1 MiB 合成矩阵上，列对齐使每条命令的四个
  HP 端口访问同一 DDR row/bank；BTT ≤16 KB 时共享率 100%，32 KB 时降到 0，64 KB 以上
  与朴素布局无差别。这个“8–16 KB 甜点、32 KB 崩掉”的定性趋势与论文 Fig. 9B 一致。
- **没有复现**论文的 84%→95% 带宽利用率、4.8 tok/s、94% BW。地址模型只能证明访问顺序
  和 BTT 约束，不能替代 DDR 控制器/板级测量。
- 论文的 GQA 缓冲算术可以复现：K/V 生命周期不重叠，16 个 URAM 复用即可装一个 KV head
  的 4096×128 INT8（512 KiB），再加 2 个 softmax URAM，共 18 个；朴素 MHA 需要 32 个。
- PL 控制面（`repro/hummingbird/rtl/pl/`）已在 xsim 跑通：36×2 = 72 个 event、
  864 个 job、576 条 KV append、72 个完成中断；两缓冲 DMA 有真实 overlap，
  KV 地址在 ctx=4096 下无别名。边界：只有控制面，没有 compute datapath，
  没有接真实 DDR/驱动/板卡。

## PL 控制面（2026-12-03）

`repro/hummingbird/rtl/pl/` 把 `baremetal/pl_abi.h` 的 12 job/event 计划做成
可综合的 SystemVerilog 控制面，并用 xsim 自检：

| 模块 | 作用 | 证据 |
|---|---|---|
| `hb_pl_pkg.sv` | 32-bit DDR map、每层 tensor offset、`kv_cache.py` 地址函数 | 权重 3,581,411,328 B + K/V 各 150,994,944 B + scales + 256 KiB scratch，总 < 2^32 |
| `hb_dma_reader.sv` | 描述符驱动 AXI4 读，两缓冲 ping-pong | `TB_DMA_PASS checks=58 descriptors=14 overlap=1 integrity=1` |
| `hb_irq_ctrl.sv` | job/event 计数、level IRQ、W1C、mask | 72 event / 864 job pulse / 72 IRQ edge |
| `hb_token_loop.sv` | 36×2 event、12 descriptor/event、8 KV record/event、attention window | `TB_TOKEN_LOOP_PASS events=72 jobs=864 kv=576 checks=17787` |
| `hb_pl_top.sv` | loop → descriptor FIFO → DMA → completion → IRQ | `TB_PL_TOP_PASS events=72 jobs=864 kv=576 irq=72 checks=10512` |

`run_pl.ps1` 输出 `build/repro/hummingbird/pl/pl_report.json`，四项 `pass` 全为
true，`pl_pass=true`。综合只做到 `synth_design` 完成（0 errors、17 infos、
1 warning），没有布局布线后的时序/资源结论。边界：`compute_done` 由 TB 驱动，
GEMV/attention 数值不在这个 lane 里；这不是板上 DMA 驱动。

## 论文机制

### 列对齐多端口访问

论文 Fig. 9A 的 32 位地址字段：

```text
Row[31:16] | Bank[16:14] | Col[14:7] | BG[7:6] | Col[6:3] | Byte[3:0]
```

一条逻辑命令被拆到 4 个 HP 端口。朴素做法是四个端口各读矩阵的连续四分之一，端口之间的
地址会跨 row/bank，DDR 控制器要不断预充电/激活。列对齐做法是让四个端口读**同一 row/bank
的不同列**，并按列边界对齐命令基址，使一条命令的四个子访问不触发 row/bank 切换。

论文给出的约束：

- 命令基址按 column 边界对齐；
- BTT（burst transfer size）不超过一个 column 的大小；
- BTT 在 8 KB/16 KB 时最好，32 KB 开始变差。

### GQA 缓冲复用

以一个 KV head、4096 context、head_dim=128、INT8 为例：

```text
4096 × 128 × 1 B = 512 KiB
512 KiB / 36 KiB per URAM ≈ 15 → 16 URAM
```

K 和 V 不同时驻留：先装 K，算完所有 group 的 `q_i·K`，把 softmax 分数放进 2 个 URAM；
然后同一组 16 个 URAM 改装 V，算 `s_i·V`。总计 18 URAM，而朴素 MHA 同时保留 K/V 需要 32 个。
这部分是纯容量/生命周期算术，不依赖板卡。

## RTL 原型（2026-11-28/29）

在 L1 地址模型之外，新增一套可综合的 SystemVerilog 原型：

| 模块 | 文件 | 当前证据 |
|---|---|---|
| 四口列对齐命令/读取 | `repro/hummingbird/rtl/hb_cmd_split.sv`、`hb_axi4_reader.sv` | xsim 24/24 组与独立 Python 参考一致；BTT 1–16 KB 共享 row/bank 100%，32 KB 0% |
| DDR 统计模型 | `hb_ddr_model.sv` | 只用于仿真，按论文地址字段统计 row/bank 切换与共享 |
| DSP48E2 MAC 链 | `hb_dsp_mac4.sv` | 4 个 DSP48E2 组成一条链；VPU 共 32 条链 = 128 DSP，DOT/AXPY 两种 OPMODE |
| 128-lane VPU | `hb_vpu.sv` | 32 链 × 4 lane，DOT 加法树 + AXPY 累加；`VPU_PASS dot_rows=16 axpy_vecs=8 vec_checks=24 lane_checks=1024 mismatches=0`，DOT 延迟 17 拍，AXPY 5 拍 |
| KV URAM 缓冲 | `hb_kv_buffer.sv` | 16 bank × 4096×64，K/V 共用，同一时刻只允许一个 resident |
| softmax | `hb_softmax.sv`、`hb_prob_ram.sv` | 2 块 scratch 的容量口径（4096×48 + 4096×64）；xsim 4 组 × 64 点全部逐位通过（`SOFTMAX_PASS checked=256`）；BRAM→exp→累加拆成 RD/SUB/IDX/LUT/INTERP/WRITE 流水后，ZU9EG 300 MHz 综合达标：WNS +0.192 ns，14 块 BRAM（12 RAMB36 + 4 RAMB18）、3 DSP、494 FF、623 LUT；关键路径 `idx_q→exp_q_r` 3.076 ns |
| attention head | `hb_attention_head.sv` | GQA=4；K 阶段算完 4 个 query 的 softmax，再请求 V；xsim 512/512 逐位通过（`ATTN_PASS checked=512`）；`valid_len` 支持 M3 真实层两位置联调（`M3_ATTN_PASS checked=1024`）；ZU9EG 300 MHz 综合 131 DSP、40,611 LUT、49,358 FF、134 块 BRAM，WNS +0.192 ns，时序达标；关键路径仍是 `u_sm/idx_q→exp_q_r` |
| 8×KV head 封装 | `hb_attention_layer.sv` | 时分复用一个 attention head 覆盖 8 个 KV head；每换 head 重载 K；真实 layer0 两位置 `M3_LAYER_PASS checked=8192`；ZU9EG 300 MHz 综合 131 DSP、65,309 LUT、49,369 FF、134 块 BRAM，WNS +0.192 ns，时序达标 |
| AXPY GEMV | `hb_gemv.sv` | 一拍 1 个 INT24 激活 + 128 个 INT8 权重，128 拍累积一个 g128 dot；layer0 q/k/v + o_proj + FFN 共 3,014,656 个 dot 逐位通过；ZU9EG 300 MHz 综合 128 DSP、6,250 LUT、24,765 FF、0 BRAM，WNS +1.742 ns，时序达标 |

约束与取舍：

- 16 B AXI beat、每端口最多 4 KiB burst；BTT 按整条四口命令计。
- 激活 INT24、权重 INT8（INT4 由调用方符号扩展）、48 b 累加；没有做
  GPTQ group/scale 格式，因为论文没给。
- 地址字段按论文示意 `Row[31:16]|Bank[16:14]|Col[14:7]|BG[7:6]|Col[6:3]|Byte[3:0]`
  直接解码；它和真实 ZCU102 DDR 映射不一定一致，只用于机制对比。
- **ZU9EG（ZCU102）没有 UltraRAM**。论文的 16+2 URAM 容量口径对应
  ZCU104（ZU7EV）/KV260，在本仓库的 ZU9EG 上只能落 BRAM；RTL 用
  `HB_URAM` 宏切换 `ram_style`，ZU9EG 默认走 `block`，ZU7EV 综合才打开
  `ultra`。因此 ZU9EG 的资源数字不能直接对照论文的 URAM 数量。
- 没有板卡，也没有完整 LLaMA3-8B 的 token 循环；RTL 原型不能支撑 4.8 tok/s
  或 94% 带宽声明。

## M3 真实层联调（2026-11-28）

`repro/hummingbird/host/m3_layer_attention.py` 从真实 Qwen3-8B Q8_0 GGUF 取
layer 0，用 W4 `W4Tensor.linear` 算 q/k/v（INT24×INT4），再做 per-head
q/k RMSNorm 和 pos 0/1 的 RoPE。现在覆盖**全部 8 个 KV head / 32 个 query
head（每位置 4096 个输出）**，K/V 按每个 KV head 单独量化为 INT8：

| case | valid_len | 内容 |
|---|---:|---|
| 0 | 1 | 只有 position 0，第二个 K/V 槽补零并被屏蔽 |
| 1 | 2 | position 0 和 1，真实 KV cache 增长 |

q 用全局 INT24 scale 524288；每个 KV head 的 shift 为
`[22,22,22,23,22,23,23,22]`，K scale 为
`[0.7071,0.7071,0.7071,1.4142,0.7071,1.4142,1.4142,0.7071]`，V scale 为
`[1316.16,1777.94,1016.82,1470.50,1439.29,2800.56,1638.94,1987.43]`。
`hb_attention_layer` 时分复用一个 `hb_attention_head`，每换一个 KV head 都
重载 K（V 会覆盖共享 bank），用 `head_valid/head_ack` 交回 512 个输出。

xsim 结果：

```text
M3_LAYER_PASS checked=8192
```

逐 head 与 Python 整数参考逐位相等，两个 case 共 8192 个 48-bit 输出。
`hb_attention_layer` 在 ZU9EG 300 MHz 综合达标（WNS +0.192 ns，131 DSP、
65,309 LUT、49,369 FF、134 块 BRAM）。
attention 对真实浮点的误差：case0 max_abs 0.001466 / cosine 0.999870；
case1 max_abs 0.052459 / cosine 0.905039。case1 的差距来自 INT8 K 的灾难性
抵消（head0/p1 浮点 q·k=-14.233，量化后=-25.572，Σ|q·k|≈173.6），不是 RTL
与整数参考不一致。

把 RTL 输出按 per-head V scale 反量化后，host 端接真实 W4 `attn_output` +
残差 + FFN：case0 max_abs 0.012698 / cosine 0.999965；case1 max_abs
0.267758 / cosine 0.999031。2026-11-29 的 M3b/M3c 又把 o_proj、FFN 三个投影
和 q/k/v 三个投影接到 `hb_gemv`，这些 layer 数字保持不变；
RMSNorm/RoPE/SiLU、scale 和 36 层循环仍在 host，不能声明完整 layer/模型 RTL。

## M3b 全层 o_proj/FFN GEMV（2026-11-29）

`hb_gemv.sv` 把同一个 128-lane VPU 用在 AXPY 模式：一拍一个 INT24 标量
`s` 和 128 个 INT8 权重，`y[lane] += s*w[lane]`；128 拍累积出一个 group
的整数 dot。host/SPU 再乘 `scale[o,g]*sx` 并对 group 求和，和
`W4Tensor.linear` 完全一致，因此**不需要改 g128 权重格式**。这正是论文
“权重作为 AXPY 操作数”的路径，不是另起一套量化。

每拍权重流为 128 字节（lane 127 先写，lane 0 最后写，`$readmemh` 后
lane 0 落在 `w[7:0]`），`s` 在 beat 前一拍预装（`hb_vpu` 的 `load_s`
寄存器会晚一拍采样）。一个 block 是 128 拍 + 6 拍 drain + 1 拍 clear +
1 拍 prime。

与 Python 整数参考逐位对拍：

| 投影 | 形状 | 每 case dot 数 | 不一致 | layer cosine（case0/1） |
|---|---|---:|---:|---:|
| o_proj | 4096×4096 | 131,072 | 0 | 0.999965 / 0.999031 |
| ffn_gate | 12288×4096 | 393,216 | 0 | 同上 |
| ffn_up | 12288×4096 | 393,216 | 0 | 同上 |
| ffn_down | 4096×12288 | 393,216 | 0 | 同上 |

两个 case 合计 **2,621,440 个 group dot，0 个不一致**。o_proj 用 unisim
DSP48E2 链路跑过；FFN 用 `HB_SIM_BEHAV` 周期精确模型（`tb_vpu` 的 DOT/AXPY
和 o_proj 的 262,144 个 dot 在两种模型下逐位相同）。FFN 的整层结果与
“host o_proj + host FFN”完全相同（case0 max_abs 0.012698 / 0.999965；
case1 0.267758 / 0.999031）。

`hb_gemv` 在 ZU9EG 300 MHz 综合达标：WNS +1.742 ns，128 DSP48E2、6,250 LUT、
24,765 FF、0 BRAM；关键路径是 block 推进的 `ob_reg[7]→g_reg[0]/CE`
（1.742 ns 余量）。

边界：RMSNorm、RoPE、SiLU、per-group scale 乘加、残差和 36 层 token 循环
仍在 host；没有完整 layer/模型 RTL，也没有板级/tok/s 数据。

## M3c layer0 q/k/v GEMV（2026-11-29）

把 `attn_q`（4096×4096）、`attn_k`/`attn_v`（1024×4096）沿输出维拼成
6144×4096，一次 AXPY GEMV 同时产出 q/k/v。权重仍是 layer0 的 g128 W4，
host 只做 RMSNorm、q/k norm、RoPE、per-head scale 和最终量化；整数 dot
全部来自 `hb_gemv`。每个 case 48 个输出 block × 32 group，共 196,608 拍。

| 检查项 | case0 | case1 |
|---|---:|---:|
| GEMV dot 数 / 不一致 | 196,608 / 0 | 196,608 / 0 |
| raw q/k/v vs host `linear` | max_abs 0，cos 1.0 | max_abs 0，cos 1.0 |
| final q/k/v vs `pre_attn` | max_abs 0，cos 1.0 | max_abs 0，cos 1.0 |
| INT q/k/v vs 旧 `m3` 向量 | 0 / 0 / 0 | 0 / 0 / 0 |
| attention expected | 4096 / 4096 | 4096 / 4096 |
| attention vs 旧 RTL dump | 0 mismatch | 0 mismatch |

两个 case 的 q/k/v 共 **393,216 个 group dot，0 个不一致**；加上 M3b 的
2,621,440 个，layer0 七个投影合计 **3,014,656 个 group dot，0 个不一致**。
attention 仍为 `M3_LAYER_PASS checked=8192`，整层 cosine 仍为
0.999965 / 0.999031。q/k/v 用 `--behav` 跑；该模型已在 `tb_vpu` 和 o_proj
的 262,144 个 dot 上与 unisim 逐位一致，综合仍走 unisim。q/k/v 复用同一个
`hb_gemv`，没有新增综合；其 300 MHz 资源/时序数字与 M3b 相同。

边界：host 仍负责 RMSNorm、q/k norm、RoPE、SiLU、per-head scale 乘加、
残差和 36 层 token 循环；没有完整 layer/模型 RTL，也没有板级/tok/s 数据。

## M3d SPU 四个 RTL 块（2026-11-29）

新增 Q16.16 块，均用真实 layer0 向量在 xsim 对拍：

| 块 | 文件 | 作用 | 真实数据结果 |
|---|---|---|---|
| RMSNorm | `hb_rmsnorm.sv` | 4096/128 点，2^32 定点平方和，1536 项 rsqrt LUT | attn case0/1 ≤1 LSB，ffn case0/1 ≤5/4 LSB；cos 1.0 |
| q/k norm + RoPE | `hb_norm_rope.sv` | 128 点 RMSNorm + NeoX rotate-half，cos/sin Q16.16 | pos0 q ≤113、k ≤3838 LSB；pos1 q ≤160、k ≤1207 LSB；cos 1.0 |
| SiLU | `hb_silu.sv` | 4097 点 LUT + 线性插值，±8 外截断 | 2 × 12,288 点，≤2 LSB；cos 1.0 |
| scale + residual | `hb_scale_resid.sv` | 每 (o,g) 的 `scale_q` + 全局 E，64-bit 累加，Q16.16 残差 | o_proj ≤1 LSB，down ≤2 LSB；cos 1.0 |

`hb_scale_resid` 的 host 端把 `weight_scale * sx` 量化为
`scale_q = round(weight_scale * sx * 2^E)`，RTL 做
`(sum dot*scale_q) >>> (E-16) + residual`，保留现有 g128 格式；E 由 host
按每个 tensor 的最大 scale 选择（本轮的 o_proj/down 为 49/49/42/44）。

组合对拍 `m3_spu_layer.py` 读取 RTL 的 o_proj/down scale+residual dump，
整层 cosine 仍为 0.999965（case0）/ 0.999031（case1），max_abs
0.012665 / 0.267774。M3d 本身没有用 RTL SPU 激活重跑 GEMV；这一点由下面的
M3e 补上。SPU 五块已在 ZU9EG 综合（0 errors），但 3.333 ns 均不收敛，
实际 WNS/资源见下表；不能把 SPU 或整层写成 300 MHz。

| 块 | 参数 | WNS @3.333 ns | 估算 Fmax | LUT | FF | BRAM | DSP |
|---|---|---|---|---|---|---|---|
| `hb_rmsnorm` | N=4096 | -0.214 | ~282 MHz | 7,340 | 767 | 6 | 13 |
| `hb_norm_rope` | D=128 | -0.997 | ~231 MHz | 3,107 | 4,527 | 2 | 29 |
| `hb_silu` | 4097 LUT | -1.831 | ~194 MHz | 114 | 126 | 8 | 2 |
| `hb_swiglu` | 4097 LUT | -2.330 | ~176 MHz | 148 | 207 | 8 | 6 |
| `hb_scale_resid` | N=4096, G=32 | -4.230 | ~132 MHz | 1,680 | 310 | 296 | 6 |
| `hb_scale_resid` | N=4096, G=96 | -4.349 | ~135 MHz | 3,863 | 156 | 872 (95.6%) | 7 |

报告在 `build/repro/hummingbird/synth_spu/<job>/`。G=96 占 95.6% BRAM，
不能与整层其余块共存；本轮只用 G=32 的 o_proj/down 口径。

## M3e 全 RTL SPU 激活的 layer0 端到端（2026-11-29）

`m3_spu_full.py` 不再复用 host 的 norm/RoPE/SiLU/scale 结果，而是按下面的
数据流重新跑：

```text
RTL RMSNorm h
  -> hb_gemv q/k/v
  -> RTL q/k norm + RoPE
  -> RTL attention
  -> hb_gemv o_proj
  -> RTL scale + residual (x1)
  -> RTL RMSNorm ffn
  -> hb_gemv gate/up
  -> RTL scale + residual
  -> RTL SiLU
  -> host silu(gate)*up
  -> hb_gemv down
  -> RTL scale + residual (layer output)
```

证据（`build/repro/hummingbird/m3_spu/m3_spu_full.json`）：

| 检查项 | case0 | case1 |
|---|---:|---:|
| q/k/v GEMV dot / mismatch | 196,608 / 0 | 196,608 / 0 |
| attention RTL / expected | 4096 / 4096，0 mismatch | 4096 / 4096，0 mismatch |
| o_proj scale+residual | 0 LSB | 0 LSB |
| gate / up scale+residual | 0 / 0 LSB | 0 / 0 LSB |
| down scale+residual | 0 LSB | 0 LSB |
| layer cosine | 0.999964 | 0.999032 |
| layer max_abs | 0.013947 | 0.267738 |

q/k/v 的 INT 值与旧 host 向量相比有少量差异（q 4089/4088、k 1/0、v 23/25
个 LSB 不同），因为输入 h 现在是 RTL SPU 输出；attention 的 expected 由这些
新 q/k/v 重新生成，RTL 仍然 8192/8192 逐位通过。host 只剩
`silu(gate)*up` 这个逐元素乘法和编排。

**边界**：这是块组合 co-sim；另有单一 hb_layer0_top，已在缩减几何 xsim 通过，SPU 块已单独综合；
layer 都还没有综合；36 层 token 循环、层间调度和 KV cache 仍在 host。没有
板级/tok/s。

## M3f RTL SwiGLU（2026-11-29）

`hb_swiglu.sv` 复用 `hb_silu`，把 `up` 延迟 3 拍对齐，再用 64-bit 乘积做
`(silu(gate)*up)>>>16`。真实 layer0 gate/up 两个 case 各 12,288 点，最大
4/2 LSB Q16.16，cosine 1.0。`m3_spu_full.py --rtl-swiglu` 把 host 的
`silu(gate)*up` 换成 RTL 输出，重跑整层：layer cosine 0.999964 / 0.999032，
max_abs 0.013977 / 0.267647；q/k/v、attention、o_proj/gate/up/down
scale+residual 仍全部 0 mismatch。layer 内已经不再有 host 激活数学，只剩
编排；已有单一 hb_layer0_top，缩减几何 xsim 通过。SPU 五块已在 ZU9EG 综合（0 errors），但 3.333 ns
下 WNS 为 -0.214 ~ -4.349 ns，只有 rmsnorm 接近 300 MHz。

## 36 层裸机数据流模型（2026-11-29）

`repro/hummingbird/baremetal/` 新增一个可执行的 36 层 decode 数据流骨架：

- `kv_cache.py`：`Int8KVCache`，`[layer, kv_head, pos, dim]` int8 的 K/V
  加 per-(layer,head,pos) FP32 scale；4096 ctx 容量 311,427,072 B（约
  288 MiB）。
- `token_loop.py`：36 层逐层循环、层清单（七个投影的 W4 字节数）、
  INT8 KV append/read、每层事件；复用 `hb_full` 的 W4 反量化和
  RMSNorm/RoPE/SiLU/softmax。
- `dataflow.py`：每 token 权重 3,581,411,328 B（3.335 GiB）、KV
  311,427,072 B、双缓冲峰值 510,484,480 B（0.475 GiB），4 GiB 可容纳；
  17.06 GB/s 下纯带宽估算 4.0578 tok/s，明确标注 **估算**。
- `run_decode.py`：2 token（151643,151644）全 36 层跑通，203.386 s；
  logits 有限；对 `m2/logits_gguf_2tok.npz['w4']` 的 top1 两位置均匹配，
  top5 5/5，cosine 0.999998 / 0.983172，max_abs 0.030876 / 2.711906。
- `pl_abi.h` + `scheduler.cpp`：C++17 PS→PL job ABI 与调度骨架。2 token
  × 36 层生成 72 个 layer event / 864 个 job，按 3.335 GiB/token、
  288 MiB KV、0.475 GiB 峰值检查 4 GiB 预算；`g++ -std=c++17` 编译通过，
  `RUN_EXIT=0`。它只生成 job 计划，不执行 GEMV/attention；DMA/IRQ 由独立的
  PL 控制面 xsim 实现，尚未接真实 DDR。

**边界**：这是 Python/numpy 的可执行数据流模型加 C++ 控制骨架，不是已部署的 RTL 或
裸机程序；没有板级 DMA 驱动、板级测量或 tok/s 实测（PL 控制面只在 xsim
中验证）。它证明 36 层
循环、INT8 KV 容量/读写和 4 GiB 驻留账能闭合，不证明硬件性能。

## 本次实现（L1 地址模型）

`repro/hummingbird/addr_model.py`（纯标准库）：

- 解析论文的 32 位地址字段，生成 1 MiB 矩阵的地址轨迹；
- 两种布局：
  - `naive`：四个端口各读矩阵连续四分之一，端口锁步推进；
  - `aligned`：每条命令的四个端口读同一 row/bank 的四个列切片；
- 按真实发射顺序统计 row/bank 切换次数，以及“四个端口地址共享同一 (row,bank)”的命令比例；
- 扫描 BTT 1 KB … 256 KB，输出 Markdown 表和 JSON。

运行：

```powershell
uv run --python 3.12 --no-project python repro/hummingbird/addr_model.py
```

## 结果（1 MiB 合成矩阵）

| BTT | 列对齐切换/MB | 朴素切换/MB | 列对齐共享 row/bank | 朴素共享 |
|---:|---:|---:|---:|---:|
| 1 KB | 63 | 32,767 | 100% | 0% |
| 2 KB | 63 | 32,767 | 100% | 0% |
| 4 KB | 63 | 32,767 | 100% | 0% |
| 8 KB | 63 | 32,767 | 100% | 0% |
| 16 KB | 63 | 32,767 | 100% | 0% |
| 32 KB | 16,383 | 32,767 | 0% | 0% |
| 64 KB | 32,767 | 32,767 | 0% | 0% |
| 128 KB | 32,767 | 32,767 | 0% | 0% |
| 256 KB | 32,767 | 32,767 | 0% | 0% |

解读：

- 8–16 KB 是甜点：列对齐命令仍完全落在同一 row/bank 内；32 KB 时一条命令跨 row/bank，
  共享率直接归零；64 KB 以上与朴素布局没有区别。
- 63 vs 32,767 的切换次数差异**不能**换算成 520× 带宽。它只说明地址轨迹的 row/bank
  局部性，真实带宽取决于 DDR 控制器、刷新、bank 并行和 AXI 互联。
- 论文的 84%→95% 是板级带宽利用率；本次没有板上数据，不能声称复现。

## 与论文数字的差距

| 项目 | 论文 | 本次 |
|---|---|---|
| 列对齐 BTT 甜点 | 8–16 KB | 8–16 KB（定性一致） |
| 32 KB 崩塌 | Fig. 9B 变差 | 共享率 100%→0（一致） |
| 带宽利用率 | 84%→95% | 未测，只有地址模型 |
| GQA URAM | 16 + 2 | 容量算术一致 |
| tok/s | 4.8（KV260，94% BW） | 无 |

## 未复现 / 风险

- ZCU102 的 DDR row/column 几何与 KV260 不同，论文 Table V 给 ZCU102 写 19.2 GB/s，
  而本仓库主线假设 17.06 GB/s；两者都没有板上实测。
- 论文没有给出 BTT 是“整条命令”还是“每个端口子命令”的明确定义；本模型按整条命令处理。
- RTL 原型实现了 DSP48E2 32 链 × Len4 MAC 的 DOT/AXPY 数据通路、四口 MMU、
  KV 复用缓冲、softmax、单个 GQA attention head、8-head 时分复用封装，以及
  q/k/v、o_proj、FFN 的 AXPY GEMV；没有实现完整 LLaMA3-8B 的 token 循环、
  tensor parallel、lm_head 和板级驱动。
- 论文没有给 lm_head 位置、GPTQ group size/scale 格式和精度数据；host 路径只能用
  自定的 RTN W4 g128 + FP16 scale，并假设 lm_head 在 PS，不能当作论文精度复现。
  完整 8B RTL token 循环仍未实现。

## 复现命令（RTL）

```powershell
# 四口 MMU：xsim + 独立 Python 地址参考（期望 REF_ADDR: OK 24 cases match）
powershell -NoProfile -File repro\hummingbird\rtl\run_mem.ps1
# softmax：xsim（期望 SOFTMAX_PASS checked=256）
powershell -NoProfile -File repro\hummingbird\rtl\run_softmax.ps1
# VPU：xsim（期望 VPU_PASS ... mismatches=0）
powershell -NoProfile -File repro\hummingbird\rtl\run_vpu.ps1
# GQA attention：xsim（期望 ATTN_PASS checked=512）
powershell -NoProfile -File repro\hummingbird\rtl\run_attention.ps1
# M3 真实 W4 layer0 / KV head0 / 两位置：xsim（期望 M3_ATTN_PASS checked=1024）
powershell -NoProfile -File repro\hummingbird\rtl\run_m3.ps1
# M3 全部 8 个 KV head / 两位置：xsim（期望 M3_LAYER_PASS checked=8192）
powershell -NoProfile -File repro\hummingbird\rtl\run_m3_layer.ps1
# M3c：用 m3_qkv 里的 RTL q/k/v 跑同一 attention TB
powershell -NoProfile -File repro\hummingbird\rtl\run_m3_qkv.ps1
# RTL dump 接 host o_proj/FFN，输出 m3_layer_cosim.json
uv run --frozen --no-sync --project F:\FPGA\hls4ml python repro\hummingbird\host\m3_layer_cosim.py --dir build\repro\hummingbird\m3
# M3b：layer0 o_proj / FFN GEMV（AXPY，保留 g128；--behav 用周期精确 DSP 模型）
uv run --frozen --no-sync --project F:\FPGA\hls4ml python repro\hummingbird\host\m3_gemv_oproj.py --behav
uv run --frozen --no-sync --project F:\FPGA\hls4ml python repro\hummingbird\host\m3_gemv_ffn.py --behav
# M3c：layer0 q/k/v GEMV + 用 RTL q/k/v 重跑 attention（输出到 m3_qkv）
uv run --frozen --no-sync --project F:\FPGA\hls4ml python repro\hummingbird\host\m3_gemv_qkv.py --behav
# M3c：用 m3_qkv 的 RTL attention context 再跑 o_proj/FFN
uv run --frozen --no-sync --project F:\FPGA\hls4ml python repro\hummingbird\host\m3_layer_cosim.py --dir build\repro\hummingbird\m3_qkv
uv run --frozen --no-sync --project F:\FPGA\hls4ml python repro\hummingbird\host\m3_gemv_oproj.py --dir build\repro\hummingbird\m3_qkv --gemv-dir build\repro\hummingbird\gemv_qkv --behav
uv run --frozen --no-sync --project F:\FPGA\hls4ml python repro\hummingbird\host\m3_gemv_ffn.py --dir build\repro\hummingbird\m3_qkv --gemv-dir build\repro\hummingbird\gemv_qkv --behav
# M3d：SPU 四个块的 xsim 对拍（真实 layer0 向量）
uv run --frozen --no-sync --project F:\FPGA\hls4ml python repro\hummingbird\host\spu_rmsnorm.py
uv run --frozen --no-sync --project F:\FPGA\hls4ml python repro\hummingbird\host\spu_norm_rope.py
uv run --frozen --no-sync --project F:\FPGA\hls4ml python repro\hummingbird\host\spu_silu.py
uv run --frozen --no-sync --project F:\FPGA\hls4ml python repro\hummingbird\host\spu_scale_resid.py
# M3d：组合 RTL scale+residual 的整层对拍
uv run --frozen --no-sync --project F:\FPGA\hls4ml python repro\hummingbird\host\m3_spu_layer.py
# M3e：用 RTL SPU 激活重跑整条 layer0（输出到 m3_spu）
uv run --frozen --no-sync --project F:\FPGA\hls4ml python repro\hummingbird\host\m3_spu_full.py
# 综合：softmax / attention head / 8-head layer / GEMV（ZU9EG，3.333 ns）
cmd /c "call E:\Vivado\2026.1\Vivado\settings64.bat >nul 2>&1 && vivado -mode batch -source repro\hummingbird\rtl\synth_softmax.tcl"
cmd /c "call E:\Vivado\2026.1\Vivado\settings64.bat >nul 2>&1 && vivado -mode batch -source repro\hummingbird\rtl\synth.tcl"
cmd /c "call E:\Vivado\2026.1\Vivado\settings64.bat >nul 2>&1 && vivado -mode batch -source repro\hummingbird\rtl\synth_layer.tcl"
cmd /c "call E:\Vivado\2026.1\Vivado\settings64.bat >nul 2>&1 && vivado -mode batch -source repro\hummingbird\rtl\synth_gemv.tcl"
```

## 证据路径

- RTL：`repro/hummingbird/rtl/`、testbench：`repro/hummingbird/tb/`、接口契约：`repro/hummingbird/rtl/SPEC.md`
- GEMV：`rtl/hb_gemv.sv`、`tb/tb_gemv.sv`、`host/m3_gemv_oproj.py`、`host/m3_gemv_ffn.py`、`host/m3_gemv_qkv.py`、`rtl/run_m3_qkv.ps1`；结果 `build/repro/hummingbird/gemv/m3_gemv_{oproj,ffn}.json`、`build/repro/hummingbird/m3_qkv/m3_gemv_qkv.json`、`build/repro/hummingbird/gemv_qkv/m3_gemv_{oproj,ffn}.json`
- 综合：`rtl/synth_gemv.tcl` → `build/repro/hummingbird/synth_gemv/`
- 模型：`repro/hummingbird/addr_model.py`
- 结果 JSON：默认打印到 stdout；需要落盘时加 `--json --out <path>`
- 论文笔记：`docs/archive/qwen3-8b/papers/hummingbird.md`
