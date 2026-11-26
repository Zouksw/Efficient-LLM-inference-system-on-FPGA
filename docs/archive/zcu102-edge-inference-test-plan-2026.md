# ZCU102 端侧模型推理测试实验方案（2026）

> 日期：2026-10-24（v2.1 精简重写并修订引用）；2026-10-26 v2.2：测试模型矩阵收敛为 Qwen 家族（GGUF×8），非 Qwen 模型不再作为测试对象（文件仅存档，§2.5）；2026-10-26 v2.3：测试窗口收窄为 Qwen 家族 LLM 单路线——DPU CNN 路线（镜像烧写/MobileNetV2/ResNet-50/SSDLite/分层计时阶梯）与 hls4ml Jet-Tagger、FINN KWS-MLP 移出测试范围，Llama 家族相关内容（TinyLlama、Q4_0_4_4 加载探针、LlamaF 同板对照、跨家族矩阵）一并移除；磁盘文件全部保留；删节后节号/条号/R 号/日程锚点号一律不复用。v1.x 过程记录（原 A.4/A.6/A.7）与《hls4ml Jet-Tagger 主机侧报告》已删除，存活事实曾并入本文原 §3.1（v2.3 随收窄移出，工程与日志仍留盘 `F:\FPGA\hls4ml\`；原文件存 `.zcode/docs-backup-2026-10-24.tar.gz` 备份）。撰写依据：仓库现行文档（引用处标 `path:line`）+ 三层路线调研、18 项优先级排序与逐项核实结论（下文简称「路线调研」「优先级排序」「核实材料·<候选名>」）。
> **当前状态一句话**：板卡尚未到手，一切板上实测数据为零（`docs/archive/RESULTS-WP0-template.md` 仍为空模板）；等板期材料已全部备齐——GGUF×8（Qwen 家族测试对象，另 6 件非 Qwen GGUF 仅存档）＋ llama.cpp 静态四件（§2.5，`chipdoctor/models/MANIFEST.md` 终检 0 缺口）；DPU 镜像/xmodel 与 hls4ml 工程磁盘保留但已移出测试范围（2026-10-26 v2.3 收窄）。文中全部性能预期值均为**文献值/官方口径/估算**，实测前一律视为待校准。
> **分工**：本文只管「测什么、怎么判、结果记哪」。上板操作（材料清点、SD 制作、SW6/串口、家族矩阵与推测解码全套命令模板——原 §3.10.5 正文）见唯一操作手册《docs/archive/zcu102-board-bringup-guide.md》。

---

## 1. 实验目标与「能端侧推理」判定标准

### 1.1 实验目标

1. **回答主问题**：哪些模型能在这块 ZCU102（XCZU9EG：PS 4×A53 + 4GB DDR4；PL 2520 DSP / 32.1Mb BRAM）上做端侧推理？以统一判据对 Qwen 家族 8 件测试对象（P1–P3 档，附录 A.1）逐一给出 通过 / 有条件通过 / 不通过 结论。
2. **建立单一 LLM 基线**：llama.cpp + GGUF Q4 的 prefill/decode tok/s 基线（WP0）并校准 roofline，是 M1/M2 自研加速器立项依据（`hls/gemv/RESULTS.md:44-52`）。2026-10-26 收窄：原「三类基线」（LLM／官方 DPU／HLS dataflow 三条正交路线，`docs/archive/survey-2026.md:53-60` 三层框架）随 DPU CNN 与 hls4ml/FINN 路线移出本窗口而收敛为单一 LLM 基线；「与 M1 GEMV 7.95 GB/s（`hls/gemv/RESULTS.md:14`）带宽互证」任务随 DPU 路线取消，M1 带宽对标改由 WP0-2 板上实测承担。
3. **产出可复现数据包**：每项有 命令、环境元组（镜像/模型 MD5、版本串）、原始输出摘录、判定结论，统一回填（WP0 → `docs/archive/RESULTS-WP0-template.md`，其余 → 附录 A.2 与 §5.x 分表）。

**FAQ：LLM 为什么不走 Vitis AI/DPU？（2026-10-23 双重核实，结论：此路不通而非优劣问题）**
① ZCU102 的 Vitis AI 路径＝DPUCZDX8G DPU IP，官方分类即「DPU CNN」，无 transformer/LLM 算子，不支持的层全部回退 CPU（2025-11 AMD 论坛实例：ZCU102 上加速 ViT 因「DPUCZDX8G 为 CNN 取向」失败）；模型库无任何 LLM 产物（BERT 条目仅 CPU 可跑，核实材料·BERT）。② **MPSoC/Kria 的 Vitis AI 支持冻结于 3.0**（AMD 官方 info post），3.5+ 仅面向 Versal AI Edge/VEK280/Alveo V70，新特性不向 MPSoC 移植。③ Vitis AI 的 LLM flow 面向数据中心/Versal AI 卡（VCK5000/V70/VEK280/VEK385，带 HBM/AIE），与本板无关。**分工决策记录：CNN 用 Vitis AI 的对照基线已随 2026-10-26 收窄移出本窗口（镜像与 .xmodel 材料保留在库，见 §2.5）；LLM 的 FPGA 加速用自研 M1/M2 GEMV——「官方工具加速 LLM」由 Vitis HLS 承担（M1 已实测 7.95 GB/s），非 Vitis AI DPU**（`docs/archive/survey-2026.md §1.1` 工具链分工决策）。

### 1.2 判定标准：四道门

**G1 内存装得下**
- LLM：峰值内存 = 权重 + KV cache + 计算缓冲 + 运行时 ≤ **3.5 GB**（`docs/archive/survey-2026.md:75` 预算口径）。实测门：模型加载后 `MemAvailable ≥ 512MB`，且 256 token 长生成不 OOM（`dmesg | tail` 无 oom-killer）。前置硬门：**上板首查 `cat /proc/meminfo`**——物理 4GB 已由 UG1182 v1.3 裁决（`docs/ug1182-zcu102-eval-bd.pdf#page:24` 实读：Kingston KVR21SE15S8/4 4GB SODIMM），若 MemTotal < 3.9GB 属镜像/设备树配置问题，必须先修（R4）。
  （原 CNN/DPU 与 HLS dataflow 两支 G1 口径已随 2026-10-26 收窄移出本窗口。）

**G2 时延/吞吐达标（分族阈值，全部「实测对照预期」）**

| 族 | 指标 | 通过线 | 参考锚点（口径注明） |
|---|---|---|---|
| LLM 交互 | decode tok/s | **≥2 tok/s**（调研总纲 CPU 基线预期下限，`docs/archive/survey-2026.md §1.2` 预期 2–8） | KV260 论文 PS 基线 2.8 tok/s（Qwen2.5-0.5B，llama2.c 型实现，arXiv:2504.17376）；Arm Pi5 A76 25.26 tok/s 按 3–4× 折算 6–8（估算） |
| LLM 演示可用 | decode tok/s | ≥1 tok/s = 跑得通、可演示（记录但不判通过） | 无同板公开值——WP0 将产出 stock llama.cpp 在 ZCU102 上的首个公开实测（路线调研·路线2 pitfalls：检索确认为零） |
| LLM 加速验收（后续 M2/M3，非本窗口） | decode tok/s | >8（M2）/ ≥15（M3） | PL roofline：INT8 596MB → 13.3 tok/s；Q4 397MB → ~20 tok/s（由 M1 综合 7.95 GB/s 推导） |
| LLM 首 token | prefill tok/s / 首 token ms | 只记录不设门（roofline 输入） | 预估 10–45 tok/s（估算） |

（2026-10-26 收窄：原 CNN 分类／CNN 检测（DPU）与 dataflow 三行已随对应路线移出本窗口，本表仅存 LLM 四行。）

**G3 精度损失可控**
- LLM：本窗口不跑标准 benchmark（板上成本过高）。用 **10 条固定中文 prompt 集**（附录 A.3）×3 维定性评分：①输出格式合法率（无乱码/截断/无限重复）②中文流畅（0-2 分）③简单事实/算术抽检对错。**格式合法率三段判据（全模型统一）**：≥80% = G3 通过；**50–79% = G3 有条件通过**（必须归因——量化档/采样温度/特定 prompt 重复退化——并留存全部原始样例）；<50% = G3 不通过。另可选：交叉编译 `llama-perplexity` 跑 ctx512 PPL（预计 30–60 分钟/次，非门槛，视余量）。
  （原 CNN（.xmodel 官方口径＋top-5 抽检＋INT8 70.13/74.36/mAP20.9）一支已随 DPU 路线移出。）
- 推测解码：算法上无损（分布不变）；实测验「同 prompt 开/关输出语义等价」抽样 ≥8/10，并记录 draft 接受率。

**G4 稳定性与热**
- 同参数连续 3 次完整生成无崩溃、无 OOM。
- XADC 温度：空闲基线 vs 满载后立即读（bringup-guide §6.3），记录 ΔT；观察线先取 **ΔT ≤ 30°C 且无降频异常**（结温上限等级待查 DS891，标「待验证」；保守观察线 80°C）。iio 节点不存在则跳过，功耗精确测量留给 M4。

### 1.3 判定分级

- **通过**：G1+G3+G4 全过，G2 达通过线。
- **有条件通过**：G1/G4 过，且下列之一：① G2 未达线但差距可归因（如 llama.cpp 版本差异）；② G3 落在灰带 50–79%（须归因＋留存样例）——两种情形都记录归因证据。
- **不通过**：G1 失败（装不下/OOM 不可绕）或 G3 失败（格式合法率 <50%）；每项结论必须落到附录 A.2 总控矩阵并写一句归因。

---

## 2. 环境准备

### 2.1 硬件与板卡资源（官方口径，本会话已核对）

| 项 | 值 | 出处 |
|---|---|---|
| 器件 | XCZU9EG-2FFVB1156E（PS 4×A53 + 2×R5 + Mali-400；PL 侧 FPGA） | bringup-guide 附录 A.1 |
| 逻辑单元 / CLB FF / BRAM / DSP | 599,550 / 548,160 / 32.1Mb / 2,520 | UG1182 v1.3 Table 1-1 摘译（bringup-guide 附录 A.1） |
| LUT / URAM | 274,080 / 27.6Mb | DS891（本地 PDF 未列此两行，两次独立搜索一致） |
| PS DDR4 | **4GB** SODIMM Kingston KVR21SE15S8/4，64bit+ECC，**PC4-2133** | UG1182 v1.3 p24 实读原文；理论峰值 ≈17.1 GB/s——与调研总纲 `docs/archive/survey-2026.md §1.2` 的 19.2 GB/s（按 DDR4-2400 假设）不一致，**以 WP0-2 实测为准**（R17） |
| PL DDR4 | 独立 512MB（Micron MT40A256M16，16bit，PL bank 64） | bringup-guide 附录 A.3（本窗口不用，M3 备选带宽池） |
| 启动模式 SW6 | **SD 启动 = Mode[3:0] 1110 = SW6[4:1] = off, off, off, on（仅 1 号拨 ON）** | UG1182 v1.3 p19 Table 2-4 实读原文。旧文档「1 号 OFF、2/3/4 ON」为勘误对象（该组合=Mode 0001 非任何启动项）；操作口径唯一承载＝bringup-guide §3 |
| 串口 | J2（USB-JTAG/UART 二合一）115200；登录 root/root（自制镜像） | bringup-guide §4 |

**PL 资源非全局约束**：本窗口单路线（LLM，CPU 推理）不占 PL；自研 M1 GEMV 为唯一 PL 用户，仅 LUT 1.9%/DSP 0.7%（`hls/gemv/RESULTS.md:24`）。（原「三条路线各刷各的比特流」口径已随 DPU/dataflow 路线移出。）

### 2.2 主机侧工具版本

| 工具 | 版本/位置 | 状态 |
|---|---|---|
| Vivado / Vitis / Vitis HLS | 2026.1，`E:\Vivado\2026.1`，许可经 `XILINXD_LICENSE_FILE`。⚠️ Windows 缺 `bin\vitis_hls.bat`（仅影响已移出的 hls4ml 工程，不再追修；M1 走 vitis.bat 不受影响） | ✅ 已装 |
| PetaLinux | 2026.1，WSL `~/petalinux/2026.1`（与 gcc-multilib 互斥） | ✅ 已装 |
| llama.cpp 交叉构建 | **master `f5027fb`（2026-10-23）静态四件**：`chipdoctor/deploy/out/aarch64-master/` 下 llama-cli / llama-server / llama-bench / llama-quantize，均 `ELF ARM aarch64, statically linked, not stripped`。交叉 aarch64-linux-gnu-gcc 11.4.0（WSL），关键旗标 `-DGGML_NATIVE=OFF -DGGML_CPU_ARM_ARCH=armv8-a -DCMAKE_EXE_LINKER_FLAGS=-static`（另需 `-DBUILD_SHARED_LIBS=OFF -DGGML_OPENMP=OFF` 方可全静态）；源码 `chipdoctor/deploy/src/llama.cpp`，构建目录 WSL `~/build-arm-master`；字节数/md5/BuildID 全表见同目录 `BUILD-INFO.md` 与 MANIFEST §二。旧 10-05 动态双件留 `out/aarch64/` 备用 | ✅ 携静态四件上板（R2/R21/R22 关闭） |
| Python（Windows） | **已全部收敛到 uv 0.13.5 管理**：`~\.local\bin\uv.exe`（已入用户 PATH）；uv 自管 CPython 3.12.15（`%APPDATA%\uv\python\`）；项目环境 `F:\FPGA\hls4ml\.venv` 由 `pyproject.toml`+`uv.lock` 锁定，**项目名 `zcu102-host`**（`uv init` 默认取目录名 `hls4ml` 会与要装的包重名报 self-dependency，改名解决）；依赖锁定含 **pyparsing<4**。python.org 3.12.10 与 Anaconda 残留已于 10-24 彻底卸载，uv 为唯一入口。日常 `cd F:\FPGA\hls4ml && uv run python <脚本>`；增删依赖 `uv add/remove`；重建 `uv sync`；装包走 `UV_DEFAULT_INDEX` 清华镜像；react 主机侧脚本亦用此环境 | ✅ 迁移完成 |
| Python（WSL） | 3.10（板端控制面）。单测：WSL 内 `cd /mnt/f/FPGA/chipdoctor && python3 tests/test_offline.py`（即 `chipdoctor/tests/test_offline.py`）→ 16/16 OK（10-23 实跑） | ✅ |

> 注（2026-10-26 收窄）：原 hls4ml（0.8.1 + QKeras 0.9.0）与 FINN docker / Vitis AI（X86）两行已随 hls4ml/FINN、DPU 路线移出测试范围；hls4ml 工程与 csim 记录保留于 `F:\FPGA\hls4ml\`（`logs/csim_summary.json` 实存在盘，本次已核），不再追修。

### 2.3 镜像/运行时（LLM 主线）

| 路线 | 镜像 | 状态 |
|---|---|---|
| LLM（主线） | 自制 PetaLinux 2026.1：`build/sdcard/` BOOT.BIN(28MB) + image.ub(62MB，2026-10-26 重出加入 python3 3.12.12，RR6 补齐，旧件留档 image.ub.wp0-nopython3-20261005.bak)，md5 `99e90c77…69` / `2d778420…42` 已复核，与 bringup-guide §1.1 一致 | ✅ 就绪（镜像侧已核验 python3；板上 sys.version 实测待 D0） |

2026-10-26 收窄：原 DPU 行（Vitis AI 3.0 预编译镜像烧写）与 HLS dataflow 行及「版本锁定警告」随对应路线移出本窗口，DPU 镜像文件保留在库（md5 见 MANIFEST）；「Vitis AI 冻结 3.0」事实口径保留于 §1.1 FAQ。

### 2.4 上板通用流程（操作全文＝bringup-guide，本方案立三条口径）

1. **SW6**：SD 启动＝仅 1 号 ON（UG1182 p19，§2.1 表）；bringup-guide §3 为唯一操作口径，旧「2/3/4 ON」口诀作废。
2. **MemTotal 是硬门**：正常应见 ~3.9GB（物理 4GB，UG1182 p24 裁决）；<3.9GB 触发 R4 修复阶梯，**修好之前不启动 Qwen3-1.7B 与 3B/4B 相关实验**。
3. **环境元组**（时间戳、镜像/模型 MD5、`llama-cli --version` 串、CPU 核频如可读）随每次数据一并记录。

### 2.5 模型与产物清单（等板期已全部备齐）

唯一权威清单＝`chipdoctor/models/MANIFEST.md`（2026-10-23 终检：22 件产物 `ls -l`+`md5sum` 全量复算、GGUF 元数据双工具交叉验证，0 缺口）：

| 资产 | 内容 |
|---|---|
| GGUF ×8（`chipdoctor/models/`，Qwen 家族测试对象） | **Qwen3**：0.6B Q4_K_M/Q5_K_M/Q8_0、1.7B Q4_K_M、4B-Instruct-2507 Q4_K_M；**Qwen2.5**：0.5B/1.5B/3B 各 Q4_K_M（官方仓小写文件名）。字节数/md5/arch/ctx 全表见 MANIFEST §一（另 6 件非 Qwen GGUF 保留在库、仅存档不入测试矩阵） |
| 存档件（已移出测试范围，2026-10-26 收窄） | DPU .xmodel×3（`vitisai/xmodels/`）＋ DPU 镜像——磁盘保留不删，不再上板；字节数/md5 一律以 MANIFEST §三为准（镜像 md5 同） |
| 板上二进制 | 静态四件 `chipdoctor/deploy/out/aarch64-master/`（§2.2）；旧 10-05 动态双件 `out/aarch64/` 备用（动态链接风险 R2 仅对旧件成立） |

**量化轴说明 + ctx 勘误（MANIFEST 缺口 #1/#2）**：**量化对比轴实际＝Q4_K_M / Q5_K_M / Q8_0**——除 R19（A53 无 dotprod/i8mm，ARM 专用量化档全灭）外，Q4_0_4_4 dtype 亦已从 llama.cpp master `f5027fb` 移除（`ggml.h:421` 注明 support removed，type_name 标注「use Q4_0 with runtime repacking」）；该档仅存在于不再测试的非 Qwen 存档件，缺口 #1 的上板加载探针随矩阵收敛取消（§8）。另：Qwen3-0.6B/1.7B 原生 ctx 实测 40960（GGUF `<arch>.context_length`），原记 32768 有误；操作结论更强——不显式 `-c` 时 f16 KV ≈4.4GB 必 OOM。

**SD 卡**：LLM 多模型同卡建议 **8GB+**；全量（P1 一件 ~1.1GB + P2 两件 ~4.4GB）建议 **16GB+** 或网线 scp 轮换（bringup-guide §11 T6）。

**网络与代理执行口径（2026-10-23 本会话实测）**：主机直连 `huggingface.co`/`raw.githubusercontent.com` 超时（WebFetch 工具同样不走系统代理），`api.github.com`/`www.xilinx.com` 可直连；系统代理 **`http://127.0.0.1:7897`**（注册表 ProxyEnable=1），**git 已全局配置**，shell 无代理环境变量。执行口径（后续一切联网命令）：①curl/wget 一律显式 `-x http://127.0.0.1:7897` 或行内 `https_proxy=http://127.0.0.1:7897`（shell 环境变量不跨命令持久）；②HF 亦可走 `HF_ENDPOINT=https://hf-mirror.com`；③WebFetch 仅用于可达站点，HF/raw.githubusercontent 一律 Bash curl 走代理。已验证：代理下 HF API 与 raw.githubusercontent 均 200；**官方 `Qwen/Qwen3-4B-Instruct-2507-GGUF` 经代理仍 401（仓库不匿名开放，非网络问题）→ 2507 GGUF 下载源锁定 unsloth**（原版 `Qwen/Qwen3-4B-GGUF` 200 正常，全档齐全）。

---

## 3. 逐模型实验步骤

> 每项含：定位与获取部署 / 测试输入与结果记录 / 通过判据。档位以 Qwen 家族矩阵 P1/P2/P3（§3.10.1）为准——原「优先级排序」（跑通成功率 ＞ 三路线代表性 ＞ 两三周窗口）口径随 2026-10-26 收窄作废。
> 2026-10-26 收窄：原 §3.1（hls4ml Jet-Tagger）、§3.3（MobileNetV2 DPU）、§3.5（ResNet-50 DPU）、§3.8（FINN KWS-MLP）、§3.9（SSDLite DPU）已随 DPU CNN 与 hls4ml/FINN 路线移出本窗口（磁盘文件保留，见 §2.2/§2.5），节号保留不复用。

### 3.2 必测｜Qwen3-0.6B Q4_K_M llama.cpp 基线（= WP0，板卡首日）

- **定位/获取/部署**：仓库主选型（`docs/archive/survey-2026.md:104`，模型层候选表 §3）；✅ 官方 GGUF Q4_K_M 已入库 + 静态四件，零成本。按 bringup-guide 第 1–4 步（拷件、SW6 仅 1 号 ON、串口 115200、挂载 + `llama-cli --version` 自检）。
- **测试输入/结果记录**：固定 prompt `"请用一句话介绍你自己"`，三组 ctx（128/1024/2048）`-n 128`（bringup-guide §6.1 命令，与 WP0 模板对齐）；**P-long 长输入点**：A.3 十条 prompt 去序号拼接为一段（~300–500 token，以 prompt eval 行为准），`-c 2048 -n 128` 记 prefill tok/s 与首 token ms——短 prompt（≈10 token）样本过小噪声大，P-long 是 M2「prefill 异构决策」（`docs/archive/survey-2026.md §1.3`）的输入；另 A.3 十条集做 G3（ctx=1024，`-n 64`，`/no_think`）。每组记 prefill/decode tok/s、首 token ms（bringup-guide §6.1 读法表）+ WP0-2 DDR + WP0-4 XADC + roofline 四数（bringup-guide §6.4），回填 `docs/archive/RESULTS-WP0-template.md`，**×3 取中位**（§4.2）。预期 decode 2–8 tok/s（估算），跑出别的数更有价值；交互态无计时输出加 `-no-cnv`（以板上 `--help` 为准，「待验证」）。
- **判据**：G1（加载后 MemAvailable ≥512MB，峰值 ~1.0GB 预估）；G2 decode ≥2 tok/s；G3 格式合法率 ≥80%；G4 三组×3 稳定。实测远低于 2 时先排查线程数/版本再下结论。

### 3.4 必测｜Qwen2.5-0.5B-Instruct Q4_K_M（同芯片族文献校准件）

- **定位/获取/部署**：唯一有同芯片族（Zynq US+ MPSoC 4×A53+4GB DDR4）公开实测的量化 LLM——复现它即可校准测量方法学并给 M2 一条现成对标线；✅ 已入库（官方仓小写文件名 `qwen2.5-0.5b-instruct-q4_k_m.gguf`，491,400,032B）。与 3.2 同一张 LLM SD 卡加拷（或 scp），llama-cli 直接跑（Qwen2 架构，llama.cpp 一等公民）。
- **测试输入/结果记录**：**与 3.2 完全相同的三组 ctx + 同 prompt + 十条集（方法学对齐是本项核心价值）**，同 WP0-1 表格式。对标：KV260 论文 PS 基线 2.8 tok/s（Qwen2.5-0.5B AWQ INT4 443.81MB，llama2.c 型 C 实现 -Ofast+SIMD 4×A53 全核，arXiv:2504.17376）；其 PL 加速 5.1 tok/s 为**协同仿真口径非上板**（论文脚注，引用必须注明）。**本项实测 vs KV260 2.8 tok/s 的比值 ＝ 我们基线的可信度校准系数（方法学定义）**。内存锚点：权重 ~400MB + KV 12KiB/token（ctx4096 仅 48MB）+ 峰值 ~0.8–0.9GB。
- **判据**：实测 decode 落在 3–6 tok/s 区间（估算）或 ≥2.8（文献下限）即 通过；显著低于 2.8 → 触发方法学复查（线程/频率/版本），不急于下结论。

### 3.6 可选（前置门）｜Qwen3-1.7B Q4_K_M + 0.6B draft 推测解码

- **定位**：P0 算法实验（`docs/archive/survey-2026.md §4.1`：1.7B 目标 + 0.6B draft 同 tokenizer 教科书搭配；词表均 151936）；规模轴上端点。**前置门（不满足则整项跳过）**：①板上 MemTotal ≥ 2.5GB（双驻峰值 2.3–2.5GB：1.11GB 权重 + 224MB KV@ctx2048 + 0.4GB draft + 运行时，以 D0 实测为准）；②0.6B/0.5B 基线已完成。
- **获取/部署/测试输入**：✅ 均已入库（unsloth Q4_K_M 1,107,409,472B + 0.6B）；同卡加拷，长上下文先开 KV 量化。`./llama-cli -m Qwen3-1.7B-Q4_K_M.gguf -md Qwen3-0.6B-Q4_K_M.gguf --spec-type draft-simple --spec-draft-n-max 3 -c 2048 -n 128 -p "..."`（**master 口径（§2.2）：`-md` 必须配 `--spec-type draft-simple`**，普通小模型 GGUF 不自动识别；`--spec-draft-n-max` 默认 3；**`-cd`/`--ctx-size-draft` 已不存在**，draft 上下文随主 `-c` 走）。携静态四件上板即与 master 旗标一致；误用 10-05 旧件先 `--help | grep -iE "spec|draft"` 对眼（R22）。输入同 3.2 三组 ctx + 十条集，另做「同 prompt 开/关推测解码」配对对比。
- **结果记录/判据**：单驻 1.7B decode（预估 1.5–2.7 tok/s，估算）；推测解码 decode + draft 接受统计（字段名以上板版本输出为准）；KV 量化对照 `-ctk q8_0`（K 量化 CPU 可用；`-ctv` 需 FA 先实测、负优化退守 `-ctk`，`docs/archive/survey-2026.md:134`）。预估开推测解码 3–6 tok/s（按接受率 2–3×，估算）。判据：G1 双驻不 OOM；G2 加速比 ≥1.5×（否则记录为有价值负结果）；G3 开/关输出语义等价抽样 ≥8/10。

### 3.7 可选（P1 家族件）｜Qwen2.5-1.5B-Instruct Q4_K_M（近邻规模代际对照组）

- **定位/获取/部署**：Qwen 家族代际对照核心件（2026-10-26 矩阵收敛为 Qwen 家族后顶替原跨家族对照组档位）；与 Qwen3-1.7B 构成「不同代际的近邻规模」对照——1.5B（Qwen2.5，2024）vs 1.7B（Qwen3，2025）：层数均 28、词表均 151936，权重 1.07 vs 1.11GB，KV 28 vs 112KiB/tok（约 1/4）。KV 28KiB/tok 为 Qwen 家族次省档（仅高于 0.5B 的 12KiB），长上下文实验优选。✅ 官方仓小写文件名 `qwen2.5-1.5b-instruct-q4_k_m.gguf` 已入库；同 3.2，追加 **ctx=4096** 一组（KV ≈112MB，峰值 ≈1.6GiB 预估，估算）。
- **结果记录/判据**：同 WP0-1 表 + ctx4096 行；规模轴（0.49B→0.6B→1.5B→1.7B）tok/s 曲线一行。同 3.2 判据；预期 1.9–3.7 tok/s（§3.10.2 带宽模型估算）。

### 3.10 家族扩展实验：Qwen 家族内 Qwen2.5 × Qwen3 两代际部署对比矩阵

> **目的与依据**：把 §3.2/§3.4/§3.6/§3.7 的四个 LLM 单点扩展为 Qwen 家族两代际系统性对比——规模阶梯（0.5B→4B；0.5 与 0.6、1.5 与 1.7 为不同代际的近邻规模档）、量化档（Q4_K_M/Q5_K_M/Q8_0）、KV 策略与家族内推测解码，产出「tok/s–权重字节数」散点与内存结构账，为 M2 立项提供代际对比证据（依据＝2026-10-23 三路并行专项调研，下称「家族调研」；GGUF 尺寸为 HF 文件表/API 实读值；峰值内存 = 权重 + KV(f16) + 运行开销 ≈0.46GiB——唯一硬锚点：Arm 官方 Pi5 实测 Qwen3-0.6B 峰值 946MB，反推非权重非 KV 开销 ≈460MB，均标「估算」，以板上加载日志 compute buffer 行实测为准）。
> **术语约定（防混淆，全文档适用）**：**llama.cpp**＝ggml-org 的 C/C++ 推理框架（工具 llama-cli/llama-bench/llama-server/llama-quantize），支持 qwen2/qwen3/llama 等几十种模型架构，**与 Meta 的 Llama 模型无绑定**（仅历史得名）；本计划测试矩阵自 2026-10-26 起仅含 Qwen 家族（Qwen2.5/Qwen3），Llama 系模型不再作为测试对象（GGUF 文件仅存档，§2.5）；**LlamaF**（arXiv:2409.11424）是一个 FPGA 加速器研究工作，与 llama.cpp 框架无关，本计划不引用其同板数字（已随 2026-10-26 收窄移除）；文献条目见调研总纲（`docs/archive/survey-2026.md`）§10。本节实验设计＝**推理框架恒定（llama.cpp CPU 路线）× 模型代际为变量（Qwen2.5 ↔ Qwen3）**；凡引用其它实现的数字（如 KV260 论文 llama2.c 型实现），必须标注实现口径（§4.2 第 6 条）。

#### 3.10.1 实验矩阵（三档优先级）

| 档 | 排期 | 内容 | 模型（Q4_K_M 为主档） |
|---|---|---|---|
| **P1 代际对照核心** | D1–D7（§6 日程，同卡同法） | 规模阶梯 + 近邻规模代际对照 | Qwen3-0.6B ✅ / Qwen2.5-0.5B ✅ / **Qwen2.5-1.5B** ✅ / Qwen3-1.7B ✅——0.5↔0.6、1.5↔1.7 两组「不同代际近邻规模」对照 |
| **P2 规模上界探针** | D8–D10（§6 日程，较原 D11–D13 前移） | 「4GB 塞得下的最大模型」两种形态 | **Qwen3-4B-Instruct-2507**（权重大+KV 重形态 ≈3.07GiB）/ **Qwen2.5-3B**（权重次大+KV 省形态 ≈2.49GiB）——两件均已备料 ✅ |
| **P3 进阶** | 视余量，不挤占必测档 | 量化轴全档（0.6B）、家族内推测解码矩阵、Qwen3.5 新架构试水 | 见 3.10.3；量化轴实际＝Q4_K_M/Q5_K_M/Q8_0（§2.5 说明） |

每个新增模型复用 §5.2 分表模板与 §4.2 计时纪律；结果并入附录 A.2 矩阵。**P2 探针的定位是内存边界与 roofline 数据点**：速度判据按「LLM 演示可用 ≥1 tok/s」线记录，不作 ≥2 交互线要求——上界模型 tok/s 低本身就是「为什么需要 FPGA 加速」的动机数据。

#### 3.10.2 Qwen 家族部署设置（qwen2/qwen3 架构，llama.cpp 原生支持）

| 模型 | Q4_K_M | Q5_K_M | Q8_0 | KV f16/tok（q8_0） | ctx2048 峰值 | 预期 decode tok/s* | 部署要点 |
|---|---|---|---|---|---|---|---|
| Qwen3-0.6B | 378.2MiB ✅ | 423.8MiB ✅ | 609.8MiB ✅ | 112KiB（59.5KiB） | ≈1.05GiB | 5.0–10.1 | **必须显式 `-c`**（原生 ctx 40960，KV 账与勘误见 §2.5）；测速加 `/no_think`；官方仓只有 Q8_0，K-quant 用 unsloth |
| Qwen2.5-0.5B-Instruct | 468.6MiB ✅ | 497.9MiB | 644.2MiB | **12KiB**（6.4KiB） | ≈0.94GiB | 4.3–8.5 | 全家族 KV 最省；官方 GGUF 文件名**全小写** |
| Qwen2.5-1.5B-Instruct（±Coder） | 1,065.3MiB ✅ | 1,225.9MiB | 1,806.3MiB | 28KiB（14.9KiB） | ≈1.55GiB | 1.9–3.7 | Coder 与 Instruct 字节级同尺寸，任选其一；Coder 模板含 FIM（`--jinja`） |
| Qwen3-1.7B | 1,056.1MiB ✅ | 1,199.6MiB | 1,748.5MiB | 112KiB（59.5KiB） | ≈1.71GiB | 1.9–3.8 | KV 与 0.6B 完全同重（28 层×8KV 头×128）——「参数×3 而 KV 不变」对照件；/no_think |
| Qwen2.5-3B-Instruct | 2,007.9MiB ✅ | 2,325.8MiB | 3,448.6MiB | 36KiB（19.1KiB） | ≈2.49GiB | 1.0–2.0 | KV 仅为 Qwen3-4B 的 1/4，可加测 ctx4096 与 Q5 对照；Q8 ≈3.38GiB 贴线不建议 |
| Qwen3-4B-Instruct-2507 | 2,381.7MiB ✅ | 2,755.2MiB | **超 4GB 物理内存** | 144KiB（76.5KiB） | ≈3.07GiB **临界** | 0.8–1.7 | 仅 Q4_K_M + ctx≤2048 + `-b 256 -ub 128`；选 2507 版（非思考，免 /no_think）；256K 原生 ctx 板上无意义，务必 `-c` |

下载源（HF API 实读，2026-10-23）：Qwen2.5 全系 `Qwen/Qwen2.5-*-Instruct-GGUF`（文件名小写）；Qwen3 K-quant 用 `unsloth/Qwen3-*-GGUF`——**比 bartowski 同档小 60–230MB**（bartowski 把嵌入按 Q8_0 存，4GB 板优选 unsloth）；4B-2507 用 `unsloth/Qwen3-4B-Instruct-2507-GGUF`（官方 2507 GGUF 仓经代理仍 401＝不匿名开放，§2.5；原版 `Qwen/Qwen3-4B-GGUF` 可匿名访问且全档齐全）。

\* 预期 decode 口径：带宽模型估算（tg 阶段 tok/s ≈ 有效带宽 ÷ 每 token 权重读取字节，有效带宽按 2–4GB/s 两档；Pi5 A76 锚点 25.26 tok/s 折算，A53 无 SDOT/FMLA 故取宽带）。与 §3.2/§3.4 既有区间（2–8 / 3–6）重叠不矛盾；**首测 0.6B 实测值即标定全表斜率**（tok/s 对权重字节数线性），实测散点产出后取代全部估算。判定门不变（G2 ≥2 tok/s；P2 探针按 ≥1 记录）。（原 3.10.3「Llama 家族部署设置」表已随 2026-10-26 矩阵收敛为 Qwen 家族而移除，非 Qwen 件部署信息见 MANIFEST。）

#### 3.10.3 Qwen 家族代际对比分析与推测解码设计

**对比对（回答「近邻规模选哪代」）**

| 对比对 | 对照变量 | 看点 |
|---|---|---|
| Qwen2.5-0.5B vs Qwen3-0.6B | 权重 0.47 vs 0.38GB；KV 12 vs 112KiB/tok | 最小规模代际火力：Qwen3 用 ~9× KV 成本换新架构小权重——带宽受限板上谁划算由散点裁决 |
| Qwen2.5-1.5B vs Qwen3-1.7B | 权重 1.07 vs 1.11GB；KV 28 vs 112KiB/tok；词表均 151936 | 近邻规模代际对照（不同代际近邻档）：层数均 28，KV 4× 差是主要内存结构变量与 tok/s 差来源 |
| Qwen2.5-3B vs Qwen3-4B-2507 | 权重 2.0 vs 2.4GB × KV 36 vs 144KiB/tok | 上界两形态（KV 省 vs 权重+KV 双大）：同 4GB 预算下 ctx 扩展性与 tok/s 取舍 |

分析维度：① tok/s–权重字节数散点（带宽模型验证）；② KV 内存/token 与 ctx 扩展成本曲线；③ G3 十条集质量（Qwen3 记得 `/no_think`）；④ 峰值内存实测 vs 本表估算（校准 0.46GiB 开销锚点）。

**Qwen 家族内推测解码配对表（tokenizer.json sha256 逐字节实核，家族调研·Qwen，2026-10-23）**

| 配对 | 可行性 | 备注 |
|---|---|---|
| Qwen3-0.6B → 1.7B / 4B / 4B-2507 | ✅ 四成员 tokenizer 哈希完全一致（vocab 151936） | 4B 主模型加 draft（0.4–0.6GiB）逼近预算上限——draft 用 Q4_K_M 且主 `-c` ≤2048 |
| Qwen2.5-0.5B → 1.5B / 3B / Coder-1.5B | ✅ 四成员一致 | **本板最稳投机组合：3B+0.5B 双驻总峰值 ≈3.0GiB**，预算内余量最大 |
| Qwen3 ↔ Qwen2.5（跨代） | ❌ vocab 同为 151936 但 tokenizer 哈希不同 | llama.cpp 启动校验直接报错——**vocab 相同 ≠ tokenizer 相同**；近邻规模代际对照（§3.7）只能各自单驻对比，不能用推测解码连通 |
| Qwen3.5 ↔ 任何 | ❌ vocab 248320 | 硬不同；其 MTP 版 GGUF 自带 draft 层（单文件投机），列 P3 |

执行序：先 **ngram-simple 零内存自推测**（无需 draft，增量 ~16MB）→ 再 draft-simple 配对（master 需显式 `--spec-type draft-simple`）→ 同模型自推测对照组（隔离机制固定开销，预期 ≤0 收益）。CPU 收益无官方保证（社区 2.5× 至负收益均有），全部当实验记录加速比与接受率，不设通过门。

#### 3.10.4 命令模板与上板首验（命令正文已移交 bringup-guide，本节留口径）

- 全套命令模板（线程扫描、量化档对比、长 prefill 梯度、KV 量化三连、推测解码、VmHWM 内存采样、cpufreq 固频）见《docs/archive/zcu102-board-bringup-guide.md》。本方案保留口径（master 源码级核实，版本见 §2.2）：`--no-mmap`/`--mlock` 已废弃 → `-lm/--load-mode`；`-fa` 三态默认 auto；KV 量化 K 无需 FA、V 强制 FA、CPU 走通用路径（可能省内存不省时间，实测裁决）；llama-server 默认端口已改 **9931**；量化档自制在宿主机 x86 跑 `llama-quantize`，再量化一律需 `--allow-requantize`（优先从官方 F16/Q8_0 出发，从 Q4_K_M 再量化须标注双重量化）。
- **上板首验清单（D6 起随测随关）**：① `--version` + `--help | grep -iE "spec|draft|load-mode|fit"`（携静态四件即与 master 一致，R22 消解）；② governor 固频与实际频率记录（A53 官方上限 1.5GHz，以 DVFS opp 表为准）；③ `-t 1,2,3,4` 扫描定全局线程数（带宽受限下 -t 3 胜 -t 4 有公开先例）；④ KV 量化三连实测「省内存是否省时间」；⑤ VmHWM 采样与加载日志 compute buffer 行互证（校准 0.46GiB 锚点）；⑥ ngram-simple 自推测单点（先于任何 draft 配对）。

---

## 4. 指标与测量方法

### 4.1 指标与测量方法（与 G1–G4、§5 模板一一对应，不另立指标表）

LLM 分相 tok/s 与首 token ms（`llama_print_timings` 两行输出，bringup-guide §6.1 读法表）；DDR 带宽 tmpfs dd 粗测（读/写分开、先 `drop_caches`，比裸带宽低 20–40%，精确值留 M1 DMA 回环）；精度按 §1.2 G3；内存 `/proc/meminfo` 加载前后各读一次 + 启动日志内存行 + `dmesg` 查 OOM；PL 资源取综合报告（`hls/gemv/reports/csynth_v4.rpt`）；温度 XADC 空闲 vs 满载立即读（bringup-guide §6.3 sysfs/iio 节点），精确功耗（PMBus J84/INA226）留 M4。（dataflow/DPU 计量口径已随 2026-10-26 收窄移出。）

### 4.2 「正确计时」纪律（防口径污染，全部实验适用）

1. **预热 1 次**：正式测量前同参数先跑一次（页缓存/频率稳定），数据从第 2 次起取；**每点重复 3 次取中位数**，记录 min/max。
2. **LLM 分相计时**：prefill 与 decode 必须分开报（两行输出），禁止 wall-clock 总时长 ÷ 总 token 混算；记录 `n_threads` 行与终端回显参数串。prefill 除三组短 prompt 外**必须加测 P-long 长输入点**（§3.2；P-long 是 M2 prefill 异构决策的输入）。
3. **DPU 分层计时**：已随 2026-10-26 收窄移出本窗口（DPU 路线不再测试），条号保留不复用。
4. **带宽与温度**：dd 前后 `echo 3 > /proc/sys/vm/drop_caches`，结果标注「tmpfs 内核路径口径」；温度满载结束**立即**读，与空闲基线同节点同单位（raw + scale）。
5. **环境元组随行**：时间戳 / 镜像与模型 MD5 / `llama-cli --version` / MemAvailable / 温度基线；CPU 实际频率如可读（`/sys/devices/system/cpu/cpu*/cpufreq/cpuinfo_cur_freq`，存在性「待验证」）一并记录（A53 1.3GHz 属 DS891 口径，「待验证」）。
6. **引用口径三色标注**：实测值（本板本会话）/ 官方值（注明来源与硬件口径）/ 估算值（注明推导）。文献陷阱清单：KV260 5.1 tok/s=协同仿真；Arm 25.26 tok/s=A76 四线程（A53 折算 3–4× 为估算）；「未检索到任何 stock llama.cpp ZCU102 公开实测」（路线调研·路线2 pitfalls）。
7. **llama-bench 使用口径**：无 `-c` 参数（n_ctx 自动按 p+n 推导）；`-r N` 重复取均值±std 且自带 1 次 warmup；`-t` 支持逗号列表一次扫描；`-fit` 默认 on 会自动收缩未显式给的参数——**测量一律显式 `-c`**（Qwen3 不显式 `-c` 必 OOM，R24）。

### 4.3 roofline 现场计算（WP0 收尾必做）

（2026-10-26 收窄：原 DPU 分层计时阶梯 L1–L3 已随 DPU 路线移出，节号保留不复用；本节仅保留原第 4 条。）

**roofline 现场计算（WP0 收尾必做）**：按 bringup-guide §6.4——每 token 权重读取 ≈0.379GB（Q4_K_M 378MB）→ tok/s 上限 = 实测 DDR 带宽 ÷ 0.379 → CPU 效率 = 实测 decode ÷ 上限 → 加速空间 = 上限 ÷ decode。四数回填 `docs/archive/RESULTS-WP0-template.md` 并写结论段。PL 侧参考线（推导值）：INT8 权重 596MB → 13.3 tok/s；Q4 397MB → ~20 tok/s（7.95 GB/s 综合口径÷体积）。

---

## 5. 结果记录模板与通过判据

### 5.1 回填位置

WP0 全部数据 → `docs/archive/RESULTS-WP0-template.md`（空模板逐格填）；其余模型 → 附录 A.2 总控矩阵 + 下列分表（复制到 `bench/` 下新结果文件由执行者决定）。

### 5.2 LLM 分表模板（每模型一张，0.6B/0.5B/1.5B/1.7B/家族扩展件各复制）

```markdown
## <模型名> Q4_K_M（MD5：____；llama.cpp 构建版本串：____）
| ctx | prefill tok/s (×3 中位) | decode tok/s (×3 中位) | 首 token ms | KV 量化 | MemAvailable 加载后 | 备注 |
|-----|--------|--------|------|------|------|------|
| 128  | | | | f16 | | |
| 1024 | | | | f16 | | |
| 2048 | | | | f16 | | |
| 4096 | | | | （仅 KV 省的模型做） | | |
| 2048＋P-long 长输入（__tok） | | | | f16 | | （prefill 稳定测量，M2 决策输入） |
十条集：格式合法 __/10，流畅均分 __，事实抽检 __/10
roofline 行（0.6B）：上限 __ tok/s｜效率 __%｜加速空间 ×__
判定：G1 __ G2 __ G3 __ G4 __ →（通过/有条件/不通过）＋一句归因
```

（2026-10-26 收窄：原 §5.3 DPU 分表与 §5.4 dataflow 分表模板已随对应路线移出，节号保留不复用；LLM 分表见 §5.2。）

### 5.5 总判据（窗口收口）

**窗口成功标准**：两项必测（0.6B WP0、0.5B 校准）全部出判定结论；P1 家族四件全部出结论；WP0 四数回填完成；A.2 矩阵无空行；8 件 Qwen 测试对象＋P3 档逐件有「测了/没测＋原因」。可选档按余量推进，未执行项标「窗口未执行＋原因」，不得留空或事后补写。

---

## 6. 两到三周日程表

> 锚点：**D0 = 板卡到货日**（未定则整体平移），每天预留 20% 机动。2026-10-26 收窄：DPU/hls4ml/FINN 日程全部释放，原 DPU 换卡日（D2–D3）让给 Qwen2.5-0.5B、后续项整体前移，全程单张 LLM 卡。等板期待办仅剩：E4 备卡 8GB+/16GB×1（原 ×2 因 DPU 卡取消改单张），WSL 复跑 `cd /mnt/f/FPGA/chipdoctor && python3 tests/test_offline.py`（10-23 已 16/16 PASS）确认无回归。

| 日 | 内容 → 产出 |
|---|---|
| D0 | 首次上板（bringup-guide 全文）：SD 制作→串口→自检→**MemTotal 硬门** → shell 可用；环境元组；G1 前置裁决 |
| D1 | WP0 全套（0.6B）：三组 ctx（×3）＋十条集＋P-long＋WP0-2 DDR＋WP0-4 XADC＋roofline 四数 → 必测（§3.2）；M1/M2 立项数据 |
| D2–D3 | Qwen2.5-0.5B 全套同法（§3.4），对标 KV260 2.8 tok/s 出**可信度校准系数**；异常复测 → 必测（0.5B 校准） |
| D4–D5 | Qwen2.5-1.5B 基线（含 ctx4096，＝§3.7＝P1 家族件）同卡同法；上板首验清单（§3.10.4）起步；KV 量化曲线开跑（0.6B/1.5B `-ctk q8_0/q4_0` × ctx 档，`docs/archive/survey-2026.md §4.2`；`-ctv` 单点负优化退守）；两项必测判定入 A.2、异常复测收口 → **D5＝必测档全部判定/WP0 收口**；P1 家族件 |
| D6–D7 | （过内存门）Qwen3-1.7B 单驻 + 0.6B draft 推测解码 + `-ctkd q8_0` 变体；接受率/加速比扫描 + 夜跑长序列配对等价抽样；KV 量化曲线（0.6B/1.5B）收尾 → 可选（前置门，§3.6）；KV 内存-tok/s 曲线 |
| D8–D10 | P2 两探针（Qwen2.5-3B／Qwen3-4B-2507，依赖 D0 MemTotal 裁决，R20）＋ llama-perplexity 可选（ctx512，非门槛）→ P2 数据 |
| D11–D13 | P3 量化轴横评（0.6B Q4_K_M/Q5_K_M/Q8_0）＋ ngram-simple/draft 配对补点＋异常复测与夜跑补数据 → P3 量化轴数据 |
| D14–D15 | 全部回填 A.2/A.1 定稿（8 件 Qwen 测试对象＋P3 档逐件「测了/没测＋原因」）；复盘进入 M1 cosim/BD 集成输入齐备性（`PROGRESS.md:31`）→ 数据包收口 / 下阶段开工单 |

依赖：D8（P2 探针）依赖 D0 MemTotal 裁决；P3 视余量不挤占必测档。

---

## 7. 风险与回退（R1–R24 一句话版；✅＝已消解、🔶＝半关闭）

| # | 风险（检测） | 回退/处置 |
|---|---|---|
| R1 | 板卡持续未到（全局阻塞） | 等板期任务已全部前置完成；窗口平移；「官方值+文献对照表」先行成文 |
| R2 ✅ | llama 动态链接缺 glibc/libstdc++（`--version` 报 not found） | 静态四件已消解；若仍用 10-05 旧件则拷库 `export LD_LIBRARY_PATH=/mnt/sd/lib`，仍败回机重编（源码 `chipdoctor/deploy/src/llama.cpp`，约 10 分钟） |
| R3 | SW6 拨错无法 SD 启动 | 按 §2.1 仅 1 号 ON 重拨＋对照丝印；仍败走 bringup-guide T1/T2 |
| R4 | MemTotal < 3.9GB（镜像/设备树配置问题，非物理） | 五级修复阶梯（每级 0.5–1 天）：①U-Boot DDR 容量/位宽打印 → ②`dmesg \| grep -i memory` 与 `/proc/device-tree/memory*/` → ③改 WSL `~/plnx/zcu102_llm` 工程 `system-user.dtsi` memory 节点增量 `petalinux-build` 重出 image.ub → ④UG1182 特性：4GB 仅低 2GB 在 32 位地址空间（bringup-guide 附录 A.3），卡 2GB 恰为配置问题 → ⑤修复期间不停摆先测 <1.5GB 模型；极端接受 2GB 档（1.7B/3B/4B 判 G1 不通过） |
| R8 | `-ctv` 不支持或负优化 | D7 单点试测，退守 `-ctk`（`docs/archive/survey-2026.md:134`） |
| R9 | 1.7B+0.6B 双驻 OOM | 依次：降主 `-c`（2048→1024，draft 随之）→ `-ctk q8_0 -ctkd q8_0` → 放弃双驻只报单驻＋文献接受率推算（标估算） |
| R12 | 模型下载失败/慢 | bartowski/unsloth/官方双源互换（2507 锁 unsloth，§2.5） |
| R13 | SD 卡容量/质量不足 | 换 8GB+；或网线 `udhcpc` + scp 轮换（bringup-guide §11 T6） |
| R14 | XADC iio 节点缺失 | 跳过温度项（G4 降为稳定性单项）；精确功耗留 M4 |
| R15 | 满载温度异常升高 | 查风扇（MSP430 风扇控制）；结温等级查 DS891 后定阈值（暂用观察线 80°C） |
| R16 | 文献值误引（协同仿真当实测、A76 折算当实测） | 写结论逐条对照 §4.2 第 6 条三色标注，引用处强制注明口径 |
| R17 | roofline 带宽基准混乱（19.2 vs 17.1 GB/s 理论） | 一律以 WP0-2 实测为准；理论值引用注明假设（DDR4-2400 vs 出厂 PC4-2133，UG1182 p24） |
| R18 | 控制面框架回归 | 上板前 WSL 复跑 `cd /mnt/f/FPGA/chipdoctor && python3 tests/test_offline.py`（10-23 16/16 PASS）；失败修复后再上板（regio 是 M1 控制面基础） |
| R19 | A53 无 dotprod/i8mm/SVE（ARMv8.0） | ARM 专用量化档全灭（Q4_0_4_8/Q4_0_8_8 不可用、Q4_0_4_4 已移除，§2.5）→ **量化轴只用 Q4_K_M/Q5_K_M/Q8_0**，勿手选错误档 |
| R20 | PetaLinux OS 驻留内存未知（估 0.3–0.8GB），3B/4B「临界」受其摆布 | D0 记 MemTotal/MemAvailable、先跑全部 <1.5GB 模型；余量不足则探针降 ctx512/KV 量化或收档「内存门未过+证据」 |
| R21 ✅ | llama-bench 未随拷 | 静态四件已含 bench（`aarch64-master/`） |
| R22 | 板上二进制与 master 旗标差 | 携静态四件（版本见 §2.2）即无版本差；误用 10-05 旧件则 `--help` 对眼后回 WSL 重编 |
| R23 | Qwen3.5（qwen35 架构）需 2026-03 后 llama.cpp；mmproj 误加载多占 0.2–1.3GB | 仅 P3 触发；P1/P2 顺利且已重编才试 0.8B/2B；加载只给主 GGUF 不给 mmproj |
| R24 | Qwen3 模型原生 ctx 超大：不显式 `-c` 时 f16 KV 必 OOM | 全部命令显式 `-c`（0.6B/1.7B 实测 40960，f16 KV ≈4.4GB；`-fit` 默认会自动缩但测量不依赖它） |

> 2026-10-26 收窄：R5（DPU 核数两说）、R6（Vitis AI 3.0 链接失效）、R7（精度口径 71.85/76.10）、R10（FINN docker 磁盘）、R11（hls4ml 不在 2026.1 官方矩阵）随 DPU CNN 与 hls4ml/FINN 路线移出本窗口，编号保留不复用；其余 R 编号不变，R20/R24 等既有外部引用（react 方案 R20 内存门等）仍有效。

---

## 8. 未决项与材料缺口（执行时逐项关闭；✅＝已关闭）

| 缺口 | 关闭动作 | 状态 |
|---|---|---|
| 板卡未到手；板上实测数据为零 | D0 上板；WP0 全套 | ⬜ 全局阻塞（R1） |
| 板上 MemTotal 未知（旧文档预期 ~2GB vs 物理 4GB） | D0 首查 `/proc/meminfo`（R4 阶梯） | ⬜ 板上项 |
| Q4_0_4_4 档（仅存在于非 Qwen 存档件，§2.5） | 随矩阵收敛为 Qwen 家族，该件不再上板测载，原定加载探针取消 | ✅ 不再适用（MANIFEST 缺口 #1 仅涉存档件） |
| Qwen3 原生 ctx 勘误（40960 ≠ 原记 32768） | 已勘误（§2.5 / R24） | ✅（MANIFEST 缺口 #2） |
| A53 实际核频（1.3GHz 属 DS891 口径）、XCZU9EG 结温上限等级（暂用观察线 80°C）、XADC iio 节点存在性 | 上板读 cpufreq 节点 / 查 DS891 / bringup-guide §6.3 探测 | ⬜ 板上项/待查 |
| llama.cpp 构建版本 + 模型/工具下载（原 E2/E3/E5）+ chipdoctor 16/16 单测 | 10-23/24 全部完成：静态四件（BUILD-INFO.md / MANIFEST §二）+ GGUF 14 件（Qwen 家族 8 件为测试对象，另 6 件仅存档）+ xmodel 3 件 + DPU 镜像入库（MANIFEST 终检 0 缺口）；单测 WSL 实跑 16/16 PASS（exit 0），上板前 E4 复跑 | ✅ 已关闭 |

> 2026-10-26 收窄：原「DPU 镜像三核两说/预装探测」「hls4ml 综合未启动＋三条重试路径」「Jet-Tagger/KWS 板端驱动形态（D12）」三行随对应路线移出本窗口（其关闭动作引用的 §4.3 L1/L2、§3.1 已删）；上行「xmodel 3 件＋DPU 镜像入库」字样为备料史实，原样保留。

---

## 附录

### A.1 测试对象一览（Qwen 家族 8 件）

原 18 项三路线全景表（含 DPU/hls4ml/FINN/Llama 档）已随 2026-10-26 收窄移出；磁盘文件全部保留（MANIFEST）。档位 P1/P2/P3 定义见 §3.10.1。该表 v2.2 终版**无存档可查**——本文件从未 git 提交（untracked），`.zcode/docs-backup-2026-10-24.tar.gz` 内 test-plan 副本为 v1.2（2026-10-23，其 A.1 是 18 项表的早期形态，与 v2.2 终版已有出入）；被删内容的口径以本文各收窄注为准。

| # | 测试对象 | 档 | 定位 | 判据/步骤 |
|---|---|---|---|---|
| 1 | Qwen3-0.6B Q4_K_M | P1 | WP0 基线（板卡首日），roofline 标定点 | §3.2 |
| 2 | Qwen2.5-0.5B-Instruct Q4_K_M | P1 | 同芯片族文献校准件（可信度校准系数＝实测÷2.8） | §3.4 |
| 3 | Qwen2.5-1.5B-Instruct Q4_K_M | P1 | 近邻规模代际对照组（vs Qwen3-1.7B） | §3.7 |
| 4 | Qwen3-1.7B Q4_K_M（+0.6B draft） | P1 | 规模轴上端点＋推测解码（前置门 MemTotal≥2.5GB） | §3.6 |
| 5 | Qwen2.5-3B-Instruct Q4_K_M | P2 | 规模上界探针（权重次大+KV 省形态 ≈2.49GiB） | §3.10 |
| 6 | Qwen3-4B-Instruct-2507 Q4_K_M | P2 | 规模上界探针（权重+KV 双大形态 ≈3.07GiB 临界）；agent 栈主模型＋上界探针一鱼两吃（`docs/archive/survey-2026.md §5`） | §3.10 |
| 7 | Qwen3-0.6B Q5_K_M | P3 | 量化轴横评（视余量） | §3.10.1/§3.10.2 |
| 8 | Qwen3-0.6B Q8_0 | P3 | 量化轴横评（视余量） | §3.10.1/§3.10.2 |

### A.2 总控结果矩阵（窗口收口时回填，不许留空；F1–F2＝家族扩展行）

| # | 候选 | 执行（日） | G1 | G2 | G3 | G4 | 判定 | 归因/备注 |
|---|---|---|---|---|---|---|---|---|
| 3 | Qwen3-0.6B | | | | | | | WP0；roofline 四数另存 RESULTS-WP0 |
| 4 | Qwen2.5-0.5B | | | | | | | 校准系数＝实测÷2.8（§3.4） |
| 6 | Qwen3-1.7B（+draft） | | | | | | | 前置 MemTotal≥2.5GB |
| 7 | Qwen2.5-1.5B | | | | | | | 代际对照组（§3.7；2026-10-26 顶替原跨家族对照档） |
| F1–F2 | Qwen2.5-3B / Qwen3-4B-2507 | | | | | | | P2 探针（§3.10） |
| P3 | Qwen3-0.6B Q5_K_M / Q8_0 | | | | | | | 量化轴横评（视余量，§3.10.2） |
| 存档 | 非 Qwen GGUF×6＋DPU 镜像与 xmodel×3 | — | — | — | — | — | 不执行 | 2026-10-26 收窄；磁盘保留见 MANIFEST |

注：本表 # 列沿用 v2.2 旧全景表编号（删行编号 1/2/5/8/9 与「10–18」随收窄移出、不复用），与 A.1 新表序号不一一对应；新 A.1 的 8 件即本窗口全部测试对象，逐件须有判定或「没测＋原因」。

### A.3 LLM 定性评测十条固定 prompt（G3 用，本方案定义；每条 `-n 64` 生成——格式合法（无乱码/无限重复/截断）计合法，流畅 0-2 分，事实/算术（第 3/7/10 条）按对错计；三段判据见 §1.2 G3）

1. 请用一句话介绍你自己。2. 把「今天天气很好」翻译成英文。3. 计算 23×17 并给出结果。4. 列出三个中国省份的名称。5. 用一句话解释什么是内存带宽。6. 写一个四行的中文短诗，主题是秋天。7. 1 公里等于多少米？8. 请按 JSON 格式输出 {"name":"ZCU102","type":"FPGA"}。9. 把这句话改写成更礼貌的说法：「把文件发我」。10. 从 1 数到 10，逗号分隔。

---

*本方案为执行文档：随实验推进，A.2 矩阵与 5.x 分表为唯一权威结果载体；结论引用一律按 §4.2 第 6 条三色标注口径。*
