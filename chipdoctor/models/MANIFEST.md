# 等板期产物清单 MANIFEST（2026-10-23 终检）

> **终检口径**：`ls -l` 字节数 + `md5sum` 全量复算（非抽样，Windows Git Bash 侧执行）；GGUF 元数据（`general.architecture` / `<arch>.context_length`）在 WSL Ubuntu-22.04 用 gguf 自带 `gguf-dump`（pip gguf 0.19.0，清华源安装，numpy 2.2.6）读取；Q4_0_4_4 一件因 dtype 枚举缺口改用手写最小 GGUF v3 KV 解析器读取，其余 13 件双工具重叠结果**完全一致**（交叉验证通过）。二进制以 `file` + `md5sum` 核验并与 `BUILD-INFO.md` 逐项比对。
> 与 `.staging/manifest-qwen.json`、`manifest-llama.json`、`manifest-dpu.json` 三片段交叉核对：13 项模型条目 + 3 项 xmodel + 1 项镜像的字节数与 md5 **全部一致**。
> 结论：22 件产物无一损坏、无一条目失配；风险与勘误项见「缺口清单」。
> **2026-10-26 测试窗口收窄**：测试对象＝§一前 8 件 Qwen 家族 GGUF；其余 6 件 GGUF（TinyLlama、Llama-3.2 系）与 §三 DPU 镜像/.xmodel 仅作磁盘存档、不再上板（各表『用途档位』列已逐行标注收窄口径）；测试安排以 docs/archive/zcu102-edge-inference-test-plan-2026.md v2.3 为准；数据行保留作资产记录，本清单校验结论（22 件 0 缺口）不变。

## 一、GGUF 模型主表（chipdoctor/models/，14 件）

| 文件 | 字节数 | md5 | 来源 | 用途档位 | gguf arch | ctx |
|---|---|---|---|---|---|---|
| Qwen3-0.6B-Q4_K_M.gguf † | 396,705,472 | 45349ac9dec6a388775cbd720be5f8df | 等板期前已有（10-04，源见 §3.10.2：unsloth K-quant 约定） | G1 首测标定（§3.10.2「首测 0.6B 实测值即标定全表斜率」） | qwen3 | 40960 |
| Qwen3-0.6B-Q5_K_M.gguf | 444,415,680 | 4d5e032254295a0c307e4f213725fe09 | unsloth/Qwen3-0.6B-GGUF | 量化档对比（Q4/Q5/Q8 三连） | qwen3 | 40960 |
| Qwen3-0.6B-Q8_0.gguf | 639,446,688 | fcd6e70c809c010b283b3f6b4ecc91fe | Qwen/Qwen3-0.6B-GGUF（官方） | 量化档对比 | qwen3 | 40960 |
| Qwen3-1.7B-Q4_K_M.gguf | 1,107,409,472 | dc4836c71a28a136d2a5b782b8465b6f | unsloth/Qwen3-1.7B-GGUF | KV 对照件（「参数×3 而 KV 不变」，§3.10.2）+ 推测解码 draft 候选 | qwen3 | 40960 |
| Qwen3-4B-Instruct-2507-Q4_K_M.gguf | 2,497,281,120 | b0fb32ddfc96646b1f30a39349895a36 | unsloth/Qwen3-4B-Instruct-2507-GGUF | P2 上界探针（仅 Q4_K_M + `-c`≤2048 + `-b 256 -ub 128`） | qwen3 | 262144 |
| qwen2.5-0.5b-instruct-q4_k_m.gguf | 491,400,032 | a24e22d4ea0d9a6b3efd57936ecb127b | Qwen/Qwen2.5-0.5B-Instruct-GGUF | 全家族 KV 最省对照 + 3B+0.5B 双驻 draft（§3.10.3 最稳投机组合） | qwen2 | 32768 |
| qwen2.5-1.5b-instruct-q4_k_m.gguf | 1,117,320,736 | 8e5111fdbc5c150920d368ff802c4b5a | Qwen/Qwen2.5-1.5B-Instruct-GGUF | 代际对照组（vs Qwen3-1.7B，§3.7；原「跨家族对比对 vs Llama-3.2-1B」用途已随 2026-10-26 收窄移除） | qwen2 | 32768 |
| qwen2.5-3b-instruct-q4_k_m.gguf | 2,104,932,768 | 45fc4fbbb4e49a4da2d68fd372d1e6b5 | Qwen/Qwen2.5-3B-Instruct-GGUF | P2 上界探针 + 双驻组合主模型 | qwen2 | 32768 |
| TinyLlama-1.1B-Chat-v1.0-Q4_K_M.gguf | 668,788,096 | b30399b3b7f64bc3f34cab330e0900fc | TheBloke/TinyLlama-1.1B-Chat-v1.0-GGUF（bartowski 401 备选源） | 已移出测试范围（原 Llama-2 代际对照＋LlamaF 同板锚点用途随 2026-10-26 收窄移除；仅存档） | llama | 2048 |
| Llama-3.2-1B-Instruct-Q4_0_4_4.gguf ‡ | 770,928,768 | 50b75fc80285cb10e9bacc28df3625f6 | bartowski/Llama-3.2-1B-Instruct-GGUF | 已移出测试范围（原 ARM 专用量化档对比/加载探针用途随 2026-10-26 收窄移除；仅存档，dtype 风险见缺口清单 #1） | llama | 131072 |
| Llama-3.2-1B-Instruct-Q4_K_M.gguf | 807,694,464 | ed67c6a506f90c1f5284cdaa0fec3e13 | bartowski/Llama-3.2-1B-Instruct-GGUF | 已移出测试范围（原 Llama 侧主力/跨家族对比对用途随 2026-10-26 收窄移除；仅存档） | llama | 131072 |
| Llama-3.2-1B-Instruct-Q5_K_M.gguf | 911,503,488 | 229c8474eb271995468601cff13fcd57 | bartowski/Llama-3.2-1B-Instruct-GGUF | 已移出测试范围（原 Llama 侧量化档对比用途随 2026-10-26 收窄移除；仅存档） | llama | 131072 |
| Llama-3.2-1B-Instruct-Q8_0.gguf | 1,321,083,008 | 85cbddab190a86de3aa3907aeb9142fd | bartowski/Llama-3.2-1B-Instruct-GGUF | 已移出测试范围（原 Llama 侧量化档对比用途随 2026-10-26 收窄移除；仅存档） | llama | 131072 |
| Llama-3.2-3B-Instruct-Q4_K_M.gguf | 2,019,377,696 | 879ae97f5886c0b224211a3519df4193 | bartowski/Llama-3.2-3B-Instruct-GGUF | 已移出测试范围（原 P2 上界探针用途随 2026-10-26 收窄移除；仅存档） | llama | 131072 |

- **arch 全符预期**（ask 口径）：Qwen 家族 = qwen2/qwen3；TinyLlama/Llama-3.2 = llama。
- **ctx 与计划核对**（§3.10.2/3.10.3）：TinyLlama 2048 ✅（「ctx 硬上限 2048」）；Qwen3-4B-2507 = 262144 ✅（「256K 原生 ctx」）；Qwen2.5 = 32768（家族原生值）；Llama-3.2 = 131072（128K 原生值，计划未另列）；**Qwen3-0.6B/1.7B = 40960**（计划原记 32768 系勘误前口径，v2.1 R24 已勘误），见缺口清单 #2。
- † 清单外文件：未收录于 `.staging` 三片段（10-04 已有，早于本批下载），本次已补 md5/元数据核验；尺寸 396,705,472 B = 378.2 MiB 与 §3.10.2 表一致。
- ‡ 该文件全部 tensor 为 dtype 31（Q4_0_4_4），pip gguf 0.19.0 与仓库自带 gguf-py 的 `GGMLQuantizationType` 均已删该值，`gguf-dump` 崩溃（`ValueError: np.uint32(31)`）；元数据改用手写最小 GGUF v3 KV 解析器读出（仅遍历 KV 段，不触 tensor 段）。

## 二、板上二进制（chipdoctor/deploy/out/aarch64-master/，4 件）

`file` 输出四件均为 `ELF 64-bit LSB executable, ARM aarch64, version 1 (GNU/Linux), statically linked, ..., for GNU/Linux 3.7.0, not stripped`；字节数、md5、BuildID 与 `BUILD-INFO.md` **逐项一致**（构建：llama.cpp master `f5027fb`，2026-10-23，aarch64-linux-gnu-gcc 11.4.0 交叉，`-static`，`armv8-a`，适配 ZCU102 Cortex-A53）。

| 文件 | 字节数 | md5 | BuildID[sha1] |
|---|---|---|---|
| llama-cli | 19,892,872 | abdd9bb1d41e32b4b80a61fc8b24eb86 | d0fd7ae90d5e2b71649e9d67d3a0ebda2d2746a0 |
| llama-server | 19,762,576 | eae9302aa5755ebba384ed1971a783ba | 4d726329907ab882d8056e4493bfe9cd8b6cfe4e |
| llama-bench | 12,968,920 | e6c9663a3b74187e28b356f7d5bdcd69 | 5fb8fc6030d212e8f4b5b2fe74288445f8cd1557 |
| llama-quantize | 8,909,344 | cbf4459fb1e39fb8b5540266a9f1eaaa | c720fd22080b1ee563118fdde7903250d79164f4 |

## 三、xmodel 与板卡镜像

| 文件 | 字节数 | md5 | 来源 | 用途 |
|---|---|---|---|---|
| vitisai/xmodels/mobilenet_v2_1_0_224_tf.xmodel | 4,254,300 | 7fe96082b24949742b9c84e6b3aa5354 | Xilinx/Vitis-AI v3.0 model_zoo（target=DPUCZDX8G_ISA1_B4096；AMD Non-Commercial） | DPU 冒烟 / CNN 基准 |
| vitisai/xmodels/resnet_v1_50_tf.xmodel | 26,676,406 | 39daece1845d2bb9b8ebe502303ef2bb | 同上（ResNet50 v1.5，6.97G ops） | CNN 基准 |
| vitisai/xmodels/ssdlite_mobilenet_v2_coco_tf.xmodel | 5,705,263 | af3a57acdc288791906f4faa874a71f8 | 同上（Apache-2.0） | 检测基准 |
| vitisai/xilinx-zcu102-dpu-v2022.2-v3.0.0.img.gz（原在仓库根，2026-11-27 移入 vitisai/） | 3,429,816,507 | 94d419764c1cf16db49dcf485e9c0705 | 用户提供（Vitis AI 3.0 / 2022.2 官方 ZCU102 DPU 镜像） | 板卡系统镜像 |

## 四、缺口清单（风险 / 勘误 / skipped）

1. **【风险·高】Q4_0_4_4 档位板上大概率拒载**：`Llama-3.2-1B-Instruct-Q4_0_4_4.gguf` 的 tensor dtype=31（Q4_0_4_4），而本次板上二进制所构建的 llama.cpp master `f5027fb` 已**移除**该类型——`ggml.h:421` 注明「support has been removed from gguf files」；`ggml.c:905-910` 该项 `blck_size=0 / type_size=0 / is_quantized=false`，type_name 标注「REMOVED, use Q4_0 with runtime repacking」。测试计划 v2.1 已修订对齐：§3.10.3/R19（:220）现写明 Q4_0_4_4 亦被 master 移除、量化轴只用 Q4_K_M/Q5_K_M/Q8_0，不再有旧版「Q4_0_4_4 为唯一可用 ARM 专用档」表述。预案：宿主机 x86 `llama-quantize` 从 Q8_0 重打包 Q4_0（ARM 运行时 repack 路径生效）或改用 Q4_K_M 档；上板首验先拿该文件做加载探针，失败即走预案。（2026-10-26 收窄后该件不上板，原定加载探针已随矩阵取消——test-plan §8）
2. **【勘误·已闭环】Qwen3-0.6B / Qwen3-1.7B 原生 ctx 实测 40960**（GGUF `<arch>.context_length`），计划原记「模型自带 ctx=32768」有误，**v2.1 已勘误**（R24/§8 现记 40960）。操作结论不变且更强：不显式 `-c` 时 f16 KV 需 40960×112 KiB ≈ 4.4 GB 必 OOM（原按 32768 估 3.5 GB）。
3. **【清单外】Qwen3-0.6B-Q4_K_M.gguf** 未收录于 `.staging` 三片段（10-04 已有文件，非本批下载产物）；本次已补全核验并纳入主表（无 md5 失配）。
4. **【skipped】** img.gz 未重跑 `gzip -t`、xmodel 未复验原始 tar.gz 包 md5——本次终检口径为**落地文件**的 `ls -l` + `md5sum` 全量复算（原包/完整性校验记录沿用 manifest-dpu.json note，未重跑）。
5. **【环境备注】** pip 经清华源安装成功（gguf 0.19.0 + numpy 2.2.6），手写解析器兜底仅因 dtype 31 枚举缺口用于 1 件；WSL 中继会预展开 `$` 变量/命令替换，脚本已改全字面路径执行，不影响结果。
