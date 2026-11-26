# 仓库勘察报告：Qwen3-8B on ZCU102 的起点盘点（2026-11-24）

> 读者：接下来写「Qwen3-8B 在 ZCU102 上的优化部署方案」的人，默认没读过本仓库。性质：只读勘察快照，不新增权威记录——字节数与 md5 仍以 `chipdoctor/models/MANIFEST.md`、`chipdoctor/deploy/out/aarch64-master/BUILD-INFO.md`、`scripts/make_sd.sh` 内嵌表为准。
> 标注：🟢＝本次会话实跑命令所得；📖＝引自仓库文件（附 `path:line`，本次未复验）；🟡＝本报告推断，仓库无记录。行号为 2026-11-24 现值，文件改动后会漂移（先例 `docs/archive/zcu102-board-materials-readiness-2026-10-26.md:6`）。
> 别名：`survey`＝`docs/archive/survey-2026.md`；`test-plan`＝`docs/archive/zcu102-edge-inference-test-plan-2026.md`；`bringup`＝`docs/archive/zcu102-board-bringup-guide.md`；`quickstart`＝`docs/archive/zcu102-os-quickstart-2026.md`；`hummingbird`＝`docs/archive/hummingbird-zcu102-llm-deployment.md`；`rpt`＝`hls/gemv/reports/csynth_v4.rpt`。

## 0. 现状一句话

仓库的结论、算子和脚本都围绕「Qwen3-0.6B 主选型、上界 4B」成立；Qwen3-8B 在既有文档中零记录（🟢 首轮全仓 `grep` 无 `qwen3-8b` 命中；复测时的 6 处命中全部在同一工作流并行新建的 `docs/archive/qwen3-8b/papers/llamaf.md`，非既有口径）。离「跑起来」差：① 8B 模型文件及其字节数、md5（§2-G）；② 板上 MemTotal、MemAvailable、DDR 实测带宽数值（WP0 仍是空模板，§2-I）；③ 任何带 PL 算子的上板比特流（M1 停在 csynth，§2-A、§2-B）；④ 文档所述 WSL Ubuntu-22.04＋PetaLinux 构建环境在本机已不可达（§2-K）；⑤ 🟡 推断：8B 的 Q4_K_M 单文件会超过 FAT32 单文件 4GiB 上限（§4「内存门与硬件事实」末条）。另有「≥7B 全排除」等既有结论，新方案必须正面回答（§4）。

## 1. 书写约定（新文档必须遵守）

| # | 约定 | 规则 | 出处 |
|---|---|---|---|
| 1.1 | 三色标注（语义） | 每个数字标明是实测值（本板本会话）、官方值（注明来源与硬件口径）还是估算值（注明推导）；写结论逐条对照，文献值不得冒充实测 | `test-plan:215`、`:289`、`:355` |
| 1.2 | 三色标注（符号） | 🟢＝实测/命令级证据；📖＝官方/仓库文档；🟡＝估算/推断。早期四份（survey、test-plan、bringup、hummingbird）只写括注「（估算）」「（官方口径）」，不用符号（🟢 计数：四份 🟢 均为 0；quickstart 26 处、react README 14 处） | `quickstart:4`、`react/zcu102/README.md:7-8`、`react/zcu102/deploy/deploy_board.md:3` |
| 1.3 | 仿真与综合口径不是实测 | csynth、协同仿真、他机折算值必须写明口径（文献陷阱清单） | `survey:28`、`:211` |
| 1.4 | 术语 | Llama 家族＝Meta 的模型；llama.cpp＝ggml-org 的推理框架，二者无绑定；GGUF 元数据 `arch=llama` 只是架构标签；LlamaF 是加速器研究，与 llama.cpp 无关；「官方工具加速 LLM」指 Vitis HLS，不是 Vitis AI DPU；引其它实现的数字须标实现口径 | `README.md:67`、`survey:98`、`test-plan:18`、`:145` |
| 1.5 | 路径引用 | 代码与数字出处写 `path:line`；章节写「文件 §x.y」；本地 PDF 写 `docs/ug1182-zcu102-eval-bd.pdf#page:24`；正文路径用正斜杠，只有 README 目录表用反斜杠；被他文引用的文档在文首起别名（「计划」「基线方案」「bringup 手册」） | `test-plan:14`、`:23`、`README.md:22-30`、`bringup:4` |
| 1.6 | 文件头与文件尾 | 文首写日期与版本流水、「当前状态一句话」、分工范围、撰写依据或信息源、与既有文档的关系（只引用不重复定义）；文末一行斜体的引用口径声明 | `test-plan:3-5`、`:355`、`hummingbird:3-4`、`:113`、`docs/archive/react-zcu102-reproduction-plan-2026.md:3-4` |
| 1.7 | 数据权威归属 | 字节数与 md5 以 MANIFEST 为准，「本文不复抄」；构建旗标以 BUILD-INFO 为准；结果回填 `docs/archive/RESULTS-WP0-template.md` 与计划 §5.2、A.2，「不许留空」，未执行项写「窗口未执行＋原因」，「不得留空或事后补写」 | `bringup:4`、`test-plan:230`、`:252`、`:335` |
| 1.8 | 编号不复用 | 「删节后节号/条号/R 号/日程锚点号一律不复用」 | `test-plan:3`、`:117` |
| 1.9 | 勘误写法 | 不静默改写：在原处加带日期与实测证据的「⚠️ 勘误」框，或在文首列「旧口径尚未回填」清单 | `bringup:99-104`、`:122-124`、`:127`、`quickstart:6-8` |
| 1.10 | 计量纪律 | prefill 与 decode 分开报，禁止 wall-clock 总时长除以总 token；预热 1 次，每点重复 3 次取中位数并记 min/max；环境元组（时间戳、镜像与模型 MD5、版本串、MemAvailable、温度）随行；Qwen3 必须显式 `-c` | `test-plan:210-216`、`README.md:56-57` |
| 1.11 | 单位与状态符号 | 十进制 MB 与 MiB 分写；✅ 已完成、⬜ 未做、🔶 部分完成 | `bringup:55`、`chipdoctor/models/MANIFEST.md:29`、`test-plan:275`、`PROGRESS.md:46` |
| 1.12 | 编号体系 | M0–M4 里程碑、WP0–WP3 工作包、E1–E5 等板期任务、R1–R24 风险、判据门 G1–G4、档位 P1–P3、日程 D0–D15、排障 T1–T7、复现阶梯 H0–H4；ReAct 线另起 RR、RG 前缀。撞车情况见 §5-O | `survey:48-51`、`:217-221`、`test-plan:20-44`、`:149-153`、`:262-269`、`bringup:349-357`、`hummingbird:93-97`、`docs/archive/react-zcu102-reproduction-plan-2026.md:95`、`:286` |

## 2. 可复用资产清单

| # | 资产 | 路径 | 现在的状态（证据） |
|---|---|---|---|
| 2-A | M1 GEMV v4 算子：INT8、固定 1024×1024、无缩放与反量化 | `hls/gemv/`（`gemv_int8.cpp`、`gemv_int8.hpp`、`gemv_tb.cpp`、`run_hls.py`、`gemv.cfg`、`RESULTS.md`、`reports/`） | 接口：`extern "C" void gemv_1024(const w_t *W0, const w_t *W1, const w_t *x, acc_t *y)`（`gemv_int8.cpp:76-77`；w_t＝int8、acc_t＝int32，`gemv_int8.hpp:4-5`）。实例化写死 `gemv_core<1024, 1024, 32>`（`:87`），行号与段号靠 `s >> 5`、`s & (SEGS - 1)`（`:55-56`），换维度要改源码。W1＝W0＋16 字节，行内奇偶 128bit 字交错（`:62-64`）。AXI 主口有 **3 个** bundle：gmem0＝W0、gmem2＝W1、gmem1＝x 与 y（`:78-81`）；指针全挂 s_axilite（`:82-86`）。数字（📖 csynth 口径）：目标 4.00ns、估计 2.92ns（`rpt:23`）；32,877 cycles＝0.132ms（`rpt:32`）；等效 7.95 GB/s＝2×128bit@250MHz 的 99.4%（`hls/gemv/RESULTS.md:14-16`）；全设计 LUT 9,161、FF 8,020、DSP 17、BRAM_18K 24、URAM 0（`rpt:64`）。状态：C 仿真逐位一致是 2026-10-15 的记录（`hls/gemv/RESULTS.md:20`），🟢 本次未重跑；勘察期间另有进程在 2026-11-24 13:07–13:08 重跑过一遍（工作区 `build/hls_ws_130728`）：csim「CSIM PASSED: 1024x1024 GEMV 全部精确一致」（`build/hls_ws_130728/gemv/gemv/logs/hls_run_csim.log:54`），csynth 数字与存档报告逐项相同（`build/hls_ws_130728/gemv/gemv/hls/syn/report/gemv_1024_csynth.rpt:32`、`:64`），🟢 本报告只读了这两份文件，没有运行。cosim、BD 集成、上板实测都没做（`hls/gemv/RESULTS.md:44-49`）。测试平台是 LCG 确定性数据的精确比对（`gemv_tb.cpp:13`、`:23-31`）；`run_hls.py` 只跑 C_SIMULATION 与 SYNTHESIS（`run_hls.py:21-25`）；器件 `xczu9eg-ffvb1156-2-e`、时钟 4ns（`gemv.cfg:1-6`） |
| 2-B | BD 平台底座（纯 PS） | `scripts/create_bd_llm_top.tcl`、`build/export/llm_platform.xsa` | 脚本只放 zynq_ultra_ps_e 板卡预设（`:31-34`），只开 M_AXI_GP0 作控制面（`:37-39`）；HP 口「板卡预设已含默认 HP 配置，此处不改动」（`:42-43`）；出 bitstream 与 XSA（`:64`、`:74`）。🟢 XSA 在盘（1,041,401 B，2026-10-05）；工程目录 `build/llm_platform` 已不在盘（`ls -d` 报不存在）。现役 BOOT.BIN 仍是 2026-10-05 的件，含清理前的 hw_health 比特流，「M1 集成后重出」（`PROGRESS.md:23`）。🟢 本次未运行脚本 |
| 2-C | regio 寄存器读写库 | `chipdoctor/tools/regio.py` | `DevMemBackend`（`/dev/mem`＋mmap，按白名单区间，`:25-71`）、`FakeBackend`（离线，`:74-98`）、`RegIO`（base＋offset，强制 4 字节对齐，`:101-119`）；只有 32 位小端读写。单测 4 条在 `chipdoctor/tests/test_offline.py:78-101`。板上访问需 root（`bringup:300`）；仓库内没找到板上实跑记录（🟡 未见）。🟢 本次单测没跑成：`wsl.exe -d Ubuntu-22.04 -- … python3 tests/test_offline.py` 报 `WSL_E_DISTRO_NOT_FOUND` |
| 2-D | llama.cpp 静态四件 | `chipdoctor/deploy/out/aarch64-master/`（llama-cli、llama-server、llama-bench、llama-quantize）＋`BUILD-INFO.md` | master `f5027fb`（`BUILD-INFO.md:5`）。🟢 本次 `md5sum` 四件与 `BUILD-INFO.md:35-38` 逐一相同。源码树 `chipdoctor/deploy/src/llama.cpp` 🟢 `git rev-parse HEAD`＝`f5027fb21307…`、工作区干净，架构表含 `LLM_ARCH_QWEN3 "qwen3"`（`src/llama-arch.cpp:37`）。旗标：`-DGGML_NATIVE=OFF -DGGML_CPU_ARM_ARCH=armv8-a -DBUILD_SHARED_LIBS=OFF -DGGML_OPENMP=OFF -DCMAKE_EXE_LINKER_FLAGS=-static`，另有 `LLAMA_BUILD_TESTS=OFF`、`LLAMA_BUILD_EXAMPLES=OFF`、`LLAMA_BUILD_SERVER=ON`、`LLAMA_CURL=OFF`（`BUILD-INFO.md:15-21`）。口径：A53 是 ARMv8.0，无 dotprod 与 SVE（`:29`），量化轴只有 Q4_K_M、Q5_K_M、Q8_0（`bringup:379`）；llama-server 默认端口 9931、禁 HTTPS（`bringup:381`）。缺口：源码 `tools/` 下有 gguf-split、perplexity、imatrix，但一件都没产出（🟢 `ls` 源码 tools；产物清单只有四件）。旧动态双件在 `out/aarch64/`（2026-10-05，仅 cli 与 server） |
| 2-E | 启动三件（自制 PetaLinux 2026.1） | `build/sdcard/BOOT.BIN`、`image.ub`、`extlinux/extlinux.conf` | 🟢 本次 `md5sum`：BOOT.BIN 28,475,568 B、`99e90c77…`；image.ub 62,254,935 B、`feed0633…`（2026-11-12 网络版）；extlinux.conf 49 B、`a99b84e2…`——均与 `scripts/make_sd.sh:32-34` 一致。系统是 initramfs：根文件系统在内存、重启即丢，唯一持久层是 SD 卡 FAT32 单分区（`quickstart:14`）。网络静态 IP `192.168.137.50`，ssh 22 端口（`PROGRESS.md:108-111`） |
| 2-F | SD 制卡脚本 | `scripts/make_sd.sh` | 只拷不格式化（`:4`）；四档 冒烟、p1、p1p2、全量（`:70-76`）；内嵌 15 件 md5 期望表（`:31-47`），拷前与拷后各复核一遍（`:95-104`、`:118-125`）。🟢 本次未运行；期望表与盘上件一致（2-D、2-E、2-G 的 md5）。表与档位写死，加新模型必须改脚本（`:30` 注释要求同步） |
| 2-G | 模型清单 | `chipdoctor/models/MANIFEST.md`、`chipdoctor/models/*.gguf` | Qwen 家族 8 件（`MANIFEST.md:12-19`），🟢 本次 `md5sum` 八件逐一相同（命令与输出见下）；另 6 件非 Qwen 只存档（`:20-25`）。**没有任何 8B 模型**。所有 `.gguf` 命中 `.gitignore:19`，只在本机磁盘 |
| 2-H | 板上测量与连接 | `scripts/bench_sweep_board.sh`、`tools/board_ssh.sh`、`bringup` §6–§8 | sweep 脚本跑 8 个模型，口径 `-n 128 -c 2048 -t 4 -st --simple-io`，Qwen3-4B 加 `-b 256 -ub 128`（`bench_sweep_board.sh:4`、`:21-36`），产物 `/mnt/sd/bench-sweep-v2-<时间戳>.log`（`:19`）。`board_ssh.sh` 封装 `root@192.168.137.50` 空密码 ssh（`:18-35`），传文件走 tar-over-ssh（`:13-14`）。状态：🟢 仓库内没有任何 `bench-sweep-v2-*.log`；仅有的板上吞吐数据在 `bench/board/bench-sweep-20261027.log`——Qwen3-0.6B-Q4_K_M 为 prompt 8.5 t/s、generation 4.8 t/s（`:43`），Qwen3-4B-Instruct-2507-Q4_K_M 为 1.1 t/s、0.9 t/s（`:76`），build `b1-f5027fb`（`:19`）；该日志没记 ctx 与线程数，0.6B 那次还在思考模式（`:35`）。2026-11-12 板上 llama-server 健康检查返回 200（`react/runs/overnight-record-20261112.log:6-7`）。🟢 本次没连板，两个脚本都没运行 |
| 2-I | 判据、计时纪律与结果模板 | `test-plan` §1.2、§4.2、§5.2、附录 A.3；`docs/archive/RESULTS-WP0-template.md` | 四道门 G1–G4（`:20-44`）、计时纪律七条（`:208-216`）、每模型分表模板（`:232-246`）、十条固定 prompt（`:349-351`）。🟢 `docs/archive/RESULTS-WP0-template.md` 通读一遍：各格全空 |
| 2-J | 主机工具 | `E:\Vivado\2026.1`、`scripts/vivado_env.bat`、`hls4ml/.venv`、`tools/`、`docs/ug1182-zcu102-eval-bd.pdf` | 🟢 `vivado.bat` 与 `vitis.bat` 在，`vitis_hls.bat` 缺（与 `README.md:35` 一致）；uv 环境 `hls4ml/.venv` 在（`README.md:38`）；镜像核验脚本 `tools/verify_fit_python3.py`、`tools/verify_net_image.py`；串口终端 `tools/putty.exe`。F 盘剩 44G（🟢 `df -h /f`） |
| 2-K | WSL 与 PetaLinux 构建环境 | 文档口径：WSL `Ubuntu-22.04`、`~/petalinux/2026.1`、`~/plnx/zcu102_llm`、`~/build-arm-master` | 🟢 本次实测与文档不符：`wsl.exe -l -v` 只有 `archlinux`；`wsl.exe -d Ubuntu-22.04` 报 `WSL_E_DISTRO_NOT_FOUND`；archlinux 内上述四个目录逐个测 `[ -e ]` 均不存在，`aarch64-linux-gnu-gcc` 未安装；`G:\Ubuntu-22.04\` 不存在（`PROGRESS.md:94` 记 VHDX 在此）。结论：重出镜像与交叉编译在本机当前做不到。VHDX 是否在别处，本会话无法判断 |

🟢 2-D、2-E、2-G 的命令：`cd chipdoctor/deploy/out/aarch64-master && md5sum llama-cli llama-server llama-bench llama-quantize`；`cd build/sdcard && md5sum BOOT.BIN image.ub extlinux/extlinux.conf`；`cd chipdoctor/models && md5sum <Qwen 家族 8 件>`（12:41:16–12:41:33）。
输出依次为 `abdd9bb1…`、`eae9302a…`、`e6c9663a…`、`cbf4459f…`；`99e90c77…`、`feed0633…`、`a99b84e2…`；`45349ac9…`、`4d5e0322…`、`fcd6e70c…`、`dc4836c7…`、`b0fb32dd…`、`a24e22d4…`、`8e5111fd…`、`45fc4fbb…`，与各自表逐字一致。

## 3. 既有路线图与当前进度

| 阶段 | 计划与验收（出处） | 文档所记状态 | 本次核实 |
|---|---|---|---|
| M0 / WP0 基线 | PetaLinux 上板＋WP0 四项＋零成本算法开关；验收「基线数据表 + roofline 校准图」（`survey:217`） | README 记 ✅「待上板」（`README.md:11`） | 板子早已到手并启动（`bringup:102`「10-27 首板实测」、`:34-35`、`:104`；`PROGRESS.md:100-111` 记 2026-11-12 网络打通），但 WP0 四项无一回填（🟢 见 2-I） |
| M1 / WP1 算子 | 「验收线 GEMV ≥8 GB/s；**v4 已达 7.95 GB/s＝双 HP 口理论上限 99.4%**」（`survey:218`） | ✅ v4 定稿（`README.md:12`） | 停在 csynth；cosim、BD 集成、上板实测未开始（`hls/gemv/RESULTS.md:44-49`） |
| E1–E5 等板期 | 见 `PROGRESS.md:41-47` | E2、E5 完成；E1、E3 移出；E4 单测 16/16、备卡待办 | 本次未复核（单测没跑成，见 2-C） |
| M2 / WP2 引擎 | 自写 decode 循环，「端到端 decode >8 tok/s（超 CPU）」（`survey:219`） | ⬜ 计划中（`README.md:14`） | 没有代码 |
| M3 调优 | 「decode ≥15 tok/s（roofline 50%+）」（`survey:220`） | ⬜ 计划中（`README.md:15`） | 未开始 |
| M4 / WP3 论文 | 评估＋论文＋演示（`survey:221`） | ⬜ 计划中（`README.md:15`） | 未开始 |
| 并行线 | ReAct 端侧复现（`README.md:78`）；Hummingbird 的 8B 部署方案（`README.md:79`） | ReAct：代码在 `react/zcu102/`，2026-11-12 板上首跑并修了思考模式问题（`react/zcu102/PORT_NOTES.md:136-141`）。Hummingbird：只有文档，资产清单五行全 ⬜（`hummingbird:103-109`） | — |
| 版本管理 | — | — | 🟢 最近提交 `8279cf2`；`docs/` 下七份 .md 以及 `scripts/make_sd.sh`、`scripts/bench_sweep_board.sh`、`tools/` 全部未提交（`git status --short`）；test-plan 自述「本文件从未 git 提交」（`test-plan:322`） |

## 4. 与「部署 8B 级模型」直接相关的既有结论（原句摘录；`…` 表示节引，表格竖线写作「｜」）

**排除性结论——新方案必须正面回答**
- `survey:75`：「DDR4（PS 侧）｜4 GB（板上 MemTotal ~3.9GB 是硬门，低于先修系统再测）｜权重+KV+系统 ≤ ~3.5 GB → Q4 下参数量 ≤ ~4B，**≥7B 全排除**」
- `survey:115`：「排除：一切 ≥7B（MiniCPM4-8B、Llama-3.1-8B、Qwen3.5-Plus 大 MoE 等——Q4 权重即超 4GB DDR）。」
- `survey:111`：「端侧 SOTA 新贵（**8B 档超内存，勿选**）」
- `survey:231`：「≥7B 模型超 4GB｜已排除；任何新候选先算 Q4 体积」
- `survey:5`：「**2026-10-26 计划收窄（用户决定）**：本测试窗口只测 Qwen 家族 LLM——已入库 8 件 GGUF 为唯一测试对象」
- `PROGRESS.md:60-61`：「Hummingbird 复现对象 Llama-3-8B 部署方案维持原状（复现对象为论文部署目标，非测试模型选择…）」；`README.md:79` 把该文档标为「（并行研究，非测试计划成员）」

**资源预算表 §2.1、roofline 与路线决策**
- `survey:76`：「PL 访存带宽（M1 csynth 综合，待上板实测）｜7.95 GB/s（双 HP 口，端口理论上限 99.4%）｜解码访存受限：tok/s ≈ 带宽 ÷ 每 token 权重读量」
- `survey:77`：「DSP48E2｜2520｜INT8 约 3–4 TOPS 量级，覆盖 ≤4B 模型足够」
- `survey:78`：「BRAM / URAM｜32.1Mb / 27.6Mb｜KV 放 PS DDR，片上只做行缓冲」
- `survey:79`：「工具链｜llama.cpp 已交叉编译（GGUF）｜**优先有 GGUF 生态的工作**，基线零成本」
- `survey:28`：「PL 侧（csynth 综合口径，板上实测数据暂为零，待上板验证）：M1 GEMV v4 双 HP 口 **7.95 GB/s**（端口理论上限 99.4%）→ PL 参考线 INT8 596MB→13.3 tok/s、Q4 397MB→~20 tok/s（由 7.95 GB/s 推导）。」
- `survey:239`：「HLS INT4 支持弱，反量化吃 DSP｜权重以 INT8 流入做保底，INT4 作优化项；或 DMA 侧查表展开」
- `survey:241`：「AXI HP 实际带宽上不去｜v4 双 HP 口并发 csynth 综合 7.95 GB/s（99.4% 上限），待上板实测验证」
- `survey:242`：「llama.cpp 基线比预期好（差距小）｜本身是有效实验结果；转向 prefill 加速与能效叙事」
- `survey:50`：「**关键决策：不改 llama.cpp 内核，自写只支持 Qwen3-0.6B 结构的 decode 循环。**」
- `survey:12`：「一句话贡献：在 ZCU102 上实现权重流式（weight-streaming）的 INT4/INT8 解码加速引擎，把 0.6B 模型解码速度从 CPU 基线（预期 2–8 tok/s）提升到 **15–25 tok/s**（带宽 roofline 的 50–80%），并给出完整 roofline/能效分析。」
- `survey:143`：「LLM in a Flash（Apple, ICLR'24）｜激活稀疏感知、按需从慢介质加载权重｜移植思想：权重放慢介质+PL 按需搬运；把 M1 升维为"算法感知存储分层"｜P3」

**内存门与硬件事实**
- `test-plan:23`：「LLM：峰值内存 = 权重 + KV cache + 计算缓冲 + 运行时 ≤ **3.5 GB**（`docs/archive/survey-2026.md:75` 预算口径）。实测门：模型加载后 `MemAvailable ≥ 512MB`，且 256 token 长生成不 OOM（`dmesg | tail` 无 oom-killer）。」
- `test-plan:93`：「**MemTotal 是硬门**：正常应见 ~3.9GB（物理 4GB，UG1182 p24 裁决）；<3.9GB 触发 R4 修复阶梯，**修好之前不启动 Qwen3-1.7B 与 3B/4B 相关实验**。」
- `test-plan:308`：「板上 MemTotal 未知（旧文档预期 ~2GB vs 物理 4GB）｜D0 首查 `/proc/meminfo`（R4 阶梯）｜⬜ 板上项」
- `test-plan:293`：「R20｜PetaLinux OS 驻留内存未知（估 0.3–0.8GB），3B/4B「临界」受其摆布」
- `test-plan:64`：「PL DDR4｜独立 512MB（Micron MT40A256M16，16bit，PL bank 64）｜bringup-guide 附录 A.3（本窗口不用，M3 备选带宽池）」
- `bringup:415`：「**4GB 中仅低 2GB 位于 32 位地址空间**（Xilinx Wiki: 64-bit Addressing）——R4 修复阶梯第④级依据。」
- `bringup:416`：「与 PS DDR 为**两个独立控制器**，可作第二带宽池（M3 备选）；焊死不可扩容。」
- `bringup:411`：「NVMe SSD｜PCIe 插槽 P1（Gen2 x4，物理 x8 座，供电 ≤25W）｜…≈2GB/s 实测适合放模型文件；启用 PCIe x4 时 USB3/DP/SATA 失效（串口不受影响）」
- `quickstart:14`：「根文件系统是 **initramfs**——整个系统在内存中运行，**掉电/重启即丢**：…唯一持久层是 **SD 卡 FAT32 单分区**（板上挂载点 `/mnt/sd`）」
- `bringup:89`：「单文件最大 2.5GB（Qwen3-4B）＜ FAT32 单文件上限 4GiB，不构成约束。」🟡 这句只对 ≤4B 成立：按 `hummingbird:93` 的「8B Q4_K_M≈4.9GB」量级，8B 单文件会超过 4GiB，而 `make_sd.sh` 是整文件平拷到 FAT32（`scripts/make_sd.sh:114`），仓库没有分卷或第二分区的做法。

**Hummingbird 部署方案：内存账与缺口 G1–G4**
- `hummingbird:4`：「本文只回答一个问题：复现这项工作，大模型（LLaMA3-8B）在 ZCU102 上怎样部署」
- `hummingbird:93`：「8B Q4_K_M≈4.9GB **超出 CPU 路线 3.5GB 预算装不下**（基线方案 G1），CPU 形态只做小模型功能对照，8B 必须走论文式卸载。」
- `hummingbird:13`：「**GPTQ 对称 INT4**（论文未给 group size 与校准集——复现缺口 G1，需自定如 w4-g128 并做敏感性对照）」
- `hummingbird:14`：「**FP16 保留**，整表卸载到 **SD 卡 Flash**（128,256 词表 × 4096 维 × 2B ≈ **1.05GB** 裸二进制）；解码每步只需 1 个向量，用「SD 簇链快速寻址＋SD→PL 直通 FIFO（绕开 PS DDR 与 DMA）」取数，单向量 152ms→**1.5ms**」
- `hummingbird:15`：「**INT8 线性量化**；上下文 **4096**（前作仅 1024；Llama3 原生 8K 仍装不下）。每 token 8 KV 头×128 维×32 层×2(K+V)＝**64KiB**，4096 ctx ≈ **256MiB**」
- `hummingbird:16`：「论文 Table II：单次推理 **3690MB**（与推算一致：非嵌入参数 6.98B×0.5B≈3.49GB＋KV/缓冲）；lm_head（Llama3 不绑定嵌入，另有 1.05GB）论文**未说明去向**——复现缺口 G2，见 §3.3」
- `hummingbird:31`：「**4GB @17.06GB/s**（PC4-2133，UG1182 p24 口径，以 WP0-2 实测为准）｜4GB 预算与 KV260 同；带宽低 ~11%」
- `hummingbird:32`：「**512MB 16-bit（Micron MT40A256M16）**，带宽窄（~4.8GB/s 量级，估）｜可复刻 ZCU104 双存储形态，但 16-bit 口窄——**更适合放嵌入/lm_head 或 KV，不宜承担权重主流**」
- `hummingbird:34`：「**≈4.5 tok/s**（17.06×93%÷3.49，估算）；双存储形态可上探 ~8 tok/s｜单存储略低于 KV260（DDR 代差），双存储看齐 ZCU104」
- `hummingbird:40-43`（内存预算表）：INT4 权重「3.49GB」＋「KV cache INT8 @4096 ctx｜0.25GB」＋「激活/乒乓缓冲＋运行时｜~0.15GB」，合计「**≈3.9GB ≤ 3.9GB MemTotal 临界**——须用 devicetree `reserved-memory` 给数据面留出（PetaLinux 工程自控，R4 修复阶梯同思路）」
- `hummingbird:63`：「`embed_fp16.bin` 常驻 SD 卡**不进 DDR**——复刻论文直通路径（SD→PL FIFO）。首版可先做简化路径（PS 读 SD→DDR→PL，论文数据：152ms/向量，decode 掉到 ~6 tok/h 量级**不可接受**，只作调试态）」
- `hummingbird:70`（G1）：「GPTQ group size/校准集｜未说明｜自定 w4-sym-g128 ＋ g64/g128 对照，登记口径」
- `hummingbird:71`（G2）：「lm_head（1.05GB，untied）去向｜未说明｜…**每 token 读全表 1.05GB 不可行**！…**待 RTL 设计时与论文作者确认/自行决策**，这是内存账 3690MB 与 3.49GB 差额的疑点，复现第一周必须闭合」
- `hummingbird:72`（G3）：「采样/tokenizer 在 PS 的实现｜未描述｜A53 跑 BPE tokenizer＋greedy/top-p（C++，复用 llama.cpp 词法代码）；INT4 logits 反量化在 PS」
- `hummingbird:73`（G4）：「8B 版本（3.0 vs 3.1）与 Instruct/Base｜未注明｜Llama-3.1-8B-Instruct（现获取性最好），登记偏差」
- `hummingbird:75`：「若 lm_head 驻 DDR INT4（525MB）→ DDR 总账 3.49+0.25+0.15+0.53 ≈ 4.4GB **超 4GB**」「**结论：8B 单 4GB 板全功能 4096 ctx 本就贴极限，ZCU102 复现建议默认走双存储形态（lm_head/嵌入进 PL DDR 512MB：INT4 lm_head 525MB 恰好贴线放 PL DDR）**。此账必须在 RTL 动工前算死，列为本方案第一优先验证项。」
- `hummingbird:20`：「代码｜**未开源**（全文无仓库链接）——复现＝按论文自研」
- `hummingbird:94`：「**H1 GEMV 扩容**：M1 v4 GEMV → INT4 权重布局 + 四 HP 口（目标 ≥14GB/s 实测）。」

## 5. 文档之间互相矛盾或已经过期的口径

| # | 旧口径（出处） | 现行口径或本次核实（出处） | 影响 |
|---|---|---|---|
| A | 「板上实测数据为零」「板卡尚未到手」「待上板」（`test-plan:4`、`:307`；`bringup:5`、`:222`；`README.md:11`；`PROGRESS.md:6`） | 板子 10-27 已启动（`bringup:102`），10-29 登录通过（`bringup:34-35`、`:104`），11-12 网络打通（`PROGRESS.md:100-111`），另有板上吞吐日志（2-H） | 「待上板」类表述一律当过期 |
| B | image.ub 校验值三版并存：`bringup:14` 记 62,254,727 B、`5db1f54f…`（`:29-36` 自称「上表当前值」）；`test-plan:86` 记 `2d778420…42`；`README.md:11` 记「2026-10-26 重出」 | 🟢 实测 62,254,935 B、`feed0633…`，等于 `scripts/make_sd.sh:33` 与 `quickstart:126` | 以 make_sd.sh 内嵌表为准 |
| C | `quickstart:6-8` 称手册有三处旧口径未回填 | 只剩第 ② 处（image.ub）仍成立：密码（`bringup:122-124`）与 extlinux.conf（`bringup:95`、`:99-104`）已回填 | 连板操作照 quickstart 与 bringup 现文 |
| D | 「root/root」「J2 串口」（`README.md:64`、`survey:91`、`test-plan:66`、`tools/README.md:5`、`docs/archive/zcu102-board-materials-readiness-2026-10-26.md:84`） | 控制台在 J83（CP2108），root 空密码（`bringup:119`、`:122-124`、`:127`；`quickstart:41-42`、`:48`） | J2 是纯 JTAG，插上黑屏 |
| E | README 目录表列 `sw\`、`petalinux\`（`README.md:26-27`）；文档索引「全仓 12 份」（`README.md:69`） | 🟢 `ls -d sw petalinux` 均不存在；`docs/` 现有 7 份 .md，quickstart 与 readiness 报告不在索引里 | README 不能当完整导航 |
| F | `PROGRESS.md:4`「更新：2026-10-27」，`:29` 仍把「上板」列为下一步第 1 条 | `PROGRESS.md:100` 有「2026-11-12 记录」 | 看板日期不可信 |
| G | `quickstart:52`「首次上板若登不进」、`:60`「待验证剧本」、`:51`、`:88`「勘误待回填」 | `bringup:104`「10-29 全量重拷上卡后板端自动引导+登录一次通过」 | quickstart §4、§5 部分表述落后于事实 |
| H | `hls/gemv/RESULTS.md:24`「资源：DSP 17（0.7%）、LUT 5.1k（1.9%）、FF 4.6k、BRAM/URAM 0」；`test-plan:68`、`PROGRESS.md:88` 沿用 | 存档报告全设计 LUT 9,161（3%）、FF 8,020、BRAM_18K 24（`rpt:64-68`）；核内 LUT 5,890、FF 5,029（`rpt:77`）。另 `rpt:66` 写「Available URAM = 0」，与「27.6Mb URAM」（`test-plan:62`）不符，原因未查 | 资源余量要按全设计数重算 |
| I | 7.95 GB/s 被写成实测：`hummingbird:33`「M1 已实测双 128-bit 口 7.95GB/s」、`:91`；`test-plan:18`「M1 已实测 7.95 GB/s」 | `hls/gemv/RESULTS.md:3-4`「综合口径；最终以上板实测为准」；`survey:28`「板上实测数据暂为零」 | 违反三色标注；新方案只能写「csynth 估算」 |
| J | 「双 HP 口」（`hls/gemv/RESULTS.md:25-26`、`PROGRESS.md:32`、`bringup:309-311`） | 3 个 AXI 主口（`hls/gemv/gemv_int8.cpp:78-81`、`rpt:78-80`） | BD 集成时 x 与 y 还要第三个口 |
| K | WP1 数据通路「AXI DMA 突发读 → URAM 行缓冲 → DSP MAC 阵列」（`survey:49`） | v4 没有 DMA，也没有 URAM（`hls/gemv/gemv_int8.cpp`；`rpt:77`） | 设计描述不等于实现 |
| L | M1 标 ✅（`README.md:12`） | 验收线「GEMV ≥8 GB/s」，v4 是 7.95 且为综合口径（`survey:218`；`hls/gemv/RESULTS.md:51`「完成 99.4%」） | M1 实为未验收 |
| M | DDR 理论带宽两说：19.2 与 ≈17.1 GB/s（`survey:21`）；`hummingbird:31-34` 按 17.06 推出 ≈4.5 tok/s | WP0-2 实测格仍空（`docs/archive/RESULTS-WP0-template.md:19-22`），仓库无任何板上带宽数 | 8B 的 tok/s 上限目前只能标估算 |
| N | roofline 分母「≈ 0.379 GB（Q4_K_M 378MB）」（`bringup:216`、`docs/archive/RESULTS-WP0-template.md:37`、`survey:23`） | `chipdoctor/models/MANIFEST.md:29`「396,705,472 B = 378.2 MiB」，即十进制 0.3967 GB | 旧分母偏小约 4.5%；8B 需重算 |
| O | 编号撞车：G1–G4 既是判据门（`test-plan:20-44`）又是 Hummingbird 缺口（`hummingbird:70-73`），`hummingbird:93` 的「基线方案 G1」指前者；P0–P3 既是成本分级（`survey:96`）又是排期档位（`test-plan:149-153`）；T1、T2 既是排障条目（`bringup:351-352`）又是 ReAct 任务（`PROGRESS.md:75-77`） | — | 新文档引用必须带限定词 |
| P | `hummingbird:22`、`test-plan:14` 引 `hls/gemv/RESULTS.md:44-52` 作「立项假设」依据 | 该区间现文是「M1 剩余工作」（`hls/gemv/RESULTS.md:44-49`） | 行号引用有漂移先例 |
| Q | `chipdoctor/deploy/install.sh:8`、`:38-40` 把二进制与模型拷进 `/opt/chipdoctor`；`README.md:58`、`chipdoctor/README.md:60-66` 以此为示例 | 根文件系统在内存、重启即丢（`quickstart:14`、`tools/board_ssh.sh:15`）；实际测量从 `/mnt/sd` 直跑（`bringup:174-176`、`scripts/bench_sweep_board.sh:35`）。`install.sh:28-34` 的兜底分支会现拉 master 现编、不锁版本。仓库内没找到 install.sh 板上执行记录 | 大模型不能走「拷进 /opt」 |
| R | 唯一板上吞吐数据存在 `.log` 里 | 🟢 `git check-ignore -v`：`bench/board/bench-sweep-20261027.log` 命中 `.gitignore:4` 的 `*.log`；`build/`（`:2`）、gguf（`:19`）、`deploy/out/`（`:20`）、`deploy/src/`（`:21`）同样不入库 | 证据与大件都只在本机，需另行备份 |
| S | 文档以 WSL `Ubuntu-22.04`＋PetaLinux 2026.1 为前提（`bringup` §10、`PROGRESS.md:116-122`） | 🟢 本机现只有 `archlinux`，构建目录与交叉编译器都不在（2-K） | 需要重出镜像或交叉编译的步骤当前被阻塞 |
| T | 0.6B 预期 decode「5.0–10.1」（`test-plan:161`） | 唯一实测点 4.8 t/s（`bench/board/bench-sweep-20261027.log:43`），但没记 ctx 与线程数、开了思考模式 | 不能直接当基线；🟡 该点折合有效带宽约 1.9 GB/s，只作量级参考 |

## 6. 新增代码与文档放在哪里、怎么命名

1. **文档**放 `docs/archive/qwen3-8b/`（本报告所在目录，工作流已定）。文件名沿用 `docs/` 的英文小写 kebab-case（先例 `docs/archive/react-zcu102-reproduction-plan-2026.md`、`docs/archive/hummingbird-zcu102-llm-deployment.md`）。论文笔记放 `docs/archive/qwen3-8b/papers/`（并行子代理已建，内有 `llamaf.md`），仓库类调查放 `docs/archive/qwen3-8b/surveys/`。每篇按 §1 的 1.6 写文件头，按 1.1、1.2 标三色。
2. **方案定位**最接近 `hummingbird`（某篇论文 → 8B 部署方案、并行研究线）。建议明文登记为「并行研究线，不改 Qwen 家族测试矩阵」，并在 `survey:5`、`test-plan:4` 的收窄口径旁加一行指向——否则与「已入库 8 件 GGUF 为唯一测试对象」字面冲突。
3. **结果数据**放 `bench/`，命名 `RESULTS-<大写代号>.md`（先例 `docs/archive/RESULTS-WP0-template.md`；ReAct 线预留 `bench/RESULTS-REACT.md`，`docs/archive/react-zcu102-reproduction-plan-2026.md:368`），建议 `bench/RESULTS-QWEN3-8B.md`，列沿用 `test-plan:232-246` 的分表模板。原始日志别用 `.log` 后缀直接入库（被 `.gitignore:4` 吞），改 `.txt` 或请仓库所有者加例外规则。
4. **导航**：在 `README.md:69-84` 文档索引表与 `PROGRESS.md:27-39`「下一步」各加一行，这是仓库做入口的固定位置。
5. **HLS 算子**放 `hls/<算子名>/`，文件套用 `<名>.cpp`、`<名>_tb.cpp`、`<名>.cfg`、`run_hls.py`、`RESULTS.md`、`reports/`（先例 `hls/gemv/`）。在 GEMV 上做 INT4 或可变维度演进时建议另开目录，不覆盖 v4：`hls/gemv/reports/` 里只留了 v1 与 v4 两份报告，v4 源码是唯一存档。
6. **Vivado 与板上脚本**：BD 脚本放 `scripts/`，命名 `create_bd_<名>.tcl`；不要改 `scripts/create_bd_llm_top.tcl`，现役 BOOT.BIN 的复现依赖它。其它脚本用「动词_名词.sh」（先例 `scripts/make_sd.sh`、`scripts/bench_sweep_board.sh`）；主机小工具放 `tools/`（先例 `tools/board_ssh.sh`、`tools/verify_net_image.py`）。`.sh`、`.py`、`.tcl` 必须 LF，`.bat`、`.ps1` 必须 CRLF（`.gitattributes:3-11`）。
7. **模型与制卡**：新模型登记进 `chipdoctor/models/MANIFEST.md`，同步改 `scripts/make_sd.sh:31-47` 的 md5 表与 `:70-76` 的档位（`:30` 注释明令同步）。
8. **板端软件与偏差登记**：控制面沿用 `chipdoctor/tools/regio.py`，离线单测加进 `chipdoctor/tests/test_offline.py`。参照 `react/zcu102/` 的做法：代码目录配 `README.md`，部署步骤写 `deploy/`，与原论文的偏差逐条写进偏差表（`hummingbird:66`「必须裁决并写进偏差表」）。
9. **编号**：新风险与缺口不要裸用 R、G、P、T、H，统一加前缀（先例：ReAct 线用 RR、RG，`docs/archive/react-zcu102-reproduction-plan-2026.md:286`、`:95`）。

## 7. 本次没做与读不到的

- 🟢 没连板：`tools/board_ssh.sh` 没运行；板上 MemTotal、MemAvailable、DDR 带宽、XADC、HP 口带宽都没测。
- 🟢 没跑：Vitis HLS（`hls/gemv/run_hls.py`）、Vivado（`scripts/create_bd_llm_top.tcl`）、`scripts/make_sd.sh`；chipdoctor 离线单测 16/16 没复跑成（命令与报错见 2-C）。
- 没读：`专业实践文件/` 与全部 `.docx`（禁入）；`docs/archive/react-zcu102-reproduction-plan-2026.md` 只读了开头与三行；`hls4ml/`、`vitisai/`、`react/` 的代码没通读；未跟踪的草稿区 `.zcode/`、`tmp/` 没读（只看了目录名）。
- 既有文档里没有、需另行取得的：Qwen3-8B 的 GGUF 字节数与 md5、层数、KV 头数、嵌入是否绑定、Q4_K_M 单文件大小。并行新建的 `docs/archive/qwen3-8b/papers/llamaf.md:124` 自称形状取自 HuggingFace config（36 层、hidden 4096、intermediate 12288、32 个 Q 头、8 个 KV 头），本报告没核实。
- WSL 的 Ubuntu-22.04 VHDX 是否在别处、PetaLinux 工程能否恢复，本会话判断不了。WSL 与 F 盘的核验时点：2026-11-24 本报告撰写前测过一次，18:23 复查一次，结果相同。
- 勘察期间（13:07 起）仓库里出现了别的进程产生的文件，本报告没核读：`build/qwen3-8b/toolchain-probe/`（HLS 与 WSL 探针脚本和日志）、`build/hls_ws_130728/`（见 2-A）、`docs/archive/qwen3-8b/papers/llamaf.md`。`build/` 不入库（`.gitignore:2`）。另：`hls/gemv/gemv.cfg` 的修改时间变成了 2026-11-24 13:07，但 🟢 `git diff --stat -- hls/gemv` 无输出，内容与 HEAD 一致。
