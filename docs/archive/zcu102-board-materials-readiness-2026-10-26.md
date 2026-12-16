# ZCU102 上板材料就绪核验报告（2026-10-26）

- **核验时点**：2026-10-26（会话内执行修复 2 轮；最晚证据时间戳 `image.ub` 2026-10-26 23:59）
- **报告落盘**：2026-10-27。落盘前对本报告涉及的一处门失配（`build/sdcard/image.ub`）做了独立复算（`ls -la` + `md5sum`，记录见 §1.3 与 §4.2 末段），其余结论均引自 2026-10-26 核验会话的逐项核验记录（下称「核验记录」）与题设给定的机器门结果。
- **核验对象**：上板 13 项材料（逐项状态/证据/下一步见 §2；各项**完整判据**出自核验脚本给定的材料清单，本报告不复抄，可执行判据项散见 §2「证据摘要／下一步」与 §4.3——如 board-python3 的板上 `python3 -c` 判据命令即录于 §4.3 第 2 条；来源＝核验脚本给定的材料清单＋逐项结论）。
- **行号口径**：guide（docs/archive/zcu102-board-bringup-guide.md）因 :18-26 RR6 段插入整体下移约 10 行，核验记录各轮所引 guide 行号（如 :91/:312/:389-391）为其执行时点的实测值、现已偏移；**本报告正文所引 guide 行号除注明「核验时点」外，均为 2026-10-27 当前文件 `grep -n`/`sed -n` 实测现值**（复测清单见 §4.2 末段）。
- **代号口径**：R1–R24＝计划 §7「风险与回退（R1–R24 一句话版）」风险编号（计划:275；R2=:280、R4=:282、R13=:286、R18=:291、R20=:293、R22=:295，2026-10-27 实测）；RR 前缀＝react 方案 §11「风险表（RR；沿用基线方案编号体系另起 RR 前缀）」编号（docs/archive/react-zcu102-reproduction-plan-2026.md:286），本会话修复所引 RR6＝「板上无 python3／T1 不可用」（同文件 :295）。
- **性质**：只读核验记录。哈希/清单数据的权威归属见 §5，本报告不新增权威记录。

---

## 1. 结论先行

### 1.1 材料是否全部就绪

**13 项中 8 项就绪、3 项需用户线下准备、2 项为设计内待办；没有一项是资产缺口或阻塞项。**

| 状态 | 数量 | 项 |
|---|---|---|
| 就绪 | 8 | 启动件 BOOT.BIN/image.ub、llama.cpp 静态四件、Qwen 家族 8 模型、ReAct 采样数据、主机 uv/Python、WSL 构建环境、板上 python3 运行时、结果模板与判据文档 |
| 需用户 | 3 | SD 卡与读卡器（16GB 口径）、12V 电源套件与 micro-USB 线、串口/网络工具的实体件与上板日动作 |
| 设计内待办 | 2 | wiki_cache 预录库录全（依赖板卡可达后的 T2 首跑）、ReAct 部署包重打包 |

**还差什么**（全部为线下实体或文档既定流程步骤，非资产缺口）：

1. 用户备妥 **16GB microSD×1＋读卡器**，格 FAT32 单分区（bringup §2.2；计划 §6 E4 可加备 8GB+/16GB×1）。
2. 用户线下确认 **12V 电源套件（适配器＋ATX 转接线）与 micro-USB 数据线**，按 bringup §4（:101）接线（micro-USB→J2、12V→J52、SW1 上电，勿接 J83）。
3. **上板日动作**：网线连主机与板 PS 网口、设备管理器确认 COMx、`F:\FPGA\tools\putty.exe` 登录（Serial/115200、root/root）、T6 `udhcpc` 取 IP 后 Git Bash scp 传包/取回 runs。
4. **板卡可达后**（T2 首跑顺带）：`--cache-mode auto` 录全 wiki_cache 100 题实体 → `pack_board.sh --with-model` 重打包 → 板上 md5sum 对照 → T1 正式 replay（deploy_board.md §2.2/§2.3/§3）。

### 1.2 是否需要重新编译（点名问题，明确回答）

**不需要重新编译任何二进制。** 依据（汇总各 recompileNote）：

| 对象 | 结论 | 依据 |
|---|---|---|
| llama.cpp 板上四件（aarch64-master） | **无需重编** | 即计划所需 master `f5027fb` 交叉构建产物：md5 与 MANIFEST §二/BUILD-INFO 逐项一致（首门 14/14）；计划引用的全部功能旗标（`--spec-type draft-simple`、`-md`、`-b/-ub`、三态 `-fa`、`-lm --load-mode`、Q4_K_M/Q5_K_M/Q8_0、qwen2/qwen3）经二进制 strings 抽查全部在场；全静态免 T3；源码树 `chipdoctor/deploy/src/llama.cpp` 实测 `git rev-parse HEAD`＝f5027fb，与产物同版本、无陈旧；R22 版本差已由该 master 版关闭 |
| 镜像 image.ub | **无需重编（已重出完毕）** | 本会话 RR6 修复已重出：rootfs 加入 python3 组（manifest 3.12.12）、增量 `petalinux-build`（10 分钟、6352 任务全过），44,589,055 B → 62,254,567 B；重出后经独立 FIT→cpio 解析复核（§2 第 12 项），旧件留档 `.bak`。这是已完成动作，不是待办 |
| ReAct 部署包 | **无需编译（需重打包）** | 重跑 `pack_board.sh --with-model` 是重打 tar（打包动作，非编译），且仅在 wiki_cache 录全后执行；模型包内 `bin/llama-server`（19,762,576 B）与源 `aarch64-master/llama-server` 同字节且 md5 门一致，无需重建 |
| 回退路径（当前均不触发） | 仅 contingency | bringup §10.4（:309，cmake 块 :311-320）llama.cpp 静态重编（约 10 分钟，R2/R22 回退；WSL `~/build-arm-master` 构建树存活，增量更快）；bringup §10.2（:280）R4 内存修复增量 `petalinux-build`（约 0.5–1h，仅板上内存门不过时触发） |

**注意**：`chipdoctor/deploy/build_llama_wsl.sh` 是 10-05 动态版（脚本:2-3 产物 `out/aarch64`、:18 `git clone --depth 1` 不锁 f5027fb、:24-34 无 `-static`；guide:322 现句明示——「旧脚本 `bash /mnt/f/FPGA/chipdoctor/deploy/build_llama_wsl.sh` 对应 10-05 动态版」，2026-10-27 实测），**勿用于静态重编**。

### 1.3 收尾门 image.ub 失配的定性（证据与门结果的冲突，如实记录）

- **首门（修复前）**：校验和 14/14 一致——彼时 `image.ub` 仍为旧件 44,589,055 B / md5 `bfdca579…57`，与彼时 guide §1.1 表一致（boot-files 项当轮补算 md5 对上）。
- **会话中**：RR6 修复重出 `image.ub`（补板上 python3 运行时，guide:18-26）。
- **收尾门**：13/14，唯一失配 `build/sdcard/image.ub`——失配文件恰为本会话有意重出之件。
- **两次独立复核均对上现表**：① 核验记录 board-python3 项当轮实算：`image.ub`＝62,254,567 B / `2d778420c7f38866340fe24826fe9442`，与更新后的 guide:13-14 逐字一致（未依赖指南自验自述）；② 本报告落盘前（2026-10-27）复跑 `md5sum`＋`ls -la`，同值，`.bak` 旧件 44,589,055 B 在档。
- **定性**：该失配是「有意重出导致门期望值（旧 md5）与盘上新件的时间差失配」，**不是文件损坏的证据**。若需消门，须先把收尾校验和门读取的期望 md5（现仍为旧值 `bfdca579…`）刷新为 `2d778420…` 再复跑——**该期望值的存放位置（门脚本或其引用的清单文件）未在核验材料中给出，本报告无法指路，如实注明**；替代口径是按 bringup §1.1 现表手工复跑 `md5sum` 对照（§4.2 末段落盘前复算即此做法）。拷卡后按 bringup §5③（:116-120）在板上 md5sum 复核照常执行。

---

## 2. 逐项核验表（13 项）

| # | 材料（id） | 状态 | 证据摘要 | 下一步 |
|---|---|---|---|---|
| 1 | 启动件 BOOT.BIN 与 image.ub（`boot-files`） | 就绪 | 两件齐。BOOT.BIN 28,475,568 B / `99e90c77…`（10-05 至今未变）；image.ub 经 RR6 重出为 62,254,567 B / `2d778420…`（10-26 23:59），旧件留档 `image.ub.wp0-nopython3-20261005.bak`。核验记录按两个时点分别实算 md5，与 guide:13-14 各自时点表格逐字一致（冲突定性见 §1.3） | 拷卡（bringup §2.2）；板上 bringup §5③ md5sum 复核（:116-120） |
| 2 | llama.cpp 板上静态四件（`llama-binaries`） | 就绪 | 四件齐（cli 19,892,872B / server 19,762,576B / bench 12,968,920B / quantize 8,909,344B，均 10-23），字节数对 MANIFEST §二+BUILD-INFO:35-38，md5 由机器门证得；`od` ELF 头四件均 AArch64/ET_EXEC、`strings` 无动态 interpreter（全静态）；源码树实测 `f5027fb`；旗标 strings 全中（§1.2）；旧目录 `out/aarch64`（10-05 动态版）勿取 | 无（拷卡 bringup §2.2 时取 `aarch64-master`） |
| 3 | Qwen 家族 8 件 GGUF（`qwen-gguf-models`） | 就绪 | 8 件在盘，字节数与 MANIFEST §一逐件全等；`head -c 4`×8 均输出 `GGUF` 魔数；MANIFEST:5 记 2026-10-23 终检 22 件 0 缺口（22 的构成见表下注①）；P1/P2/P3 档位与计划 §3.10.1/A.1、bringup §1.3（:43）/§2.2（:85）一致 | D0 至少 0.6B-Q4 随卡；P1 建议首日齐拷；P2 过内存门再上（R20） |
| 4 | ReAct 官方采样数据（`react-datasets`） | 就绪 | 条数实测：fever `wc -l`=500、hotpot question/answer 键各计 500（json.load 亦 500）、夹具各 3；两源 sha256 与 react/data/MANIFEST.md:6/:13 逐字一致；uv run 重现官方洗牌前 3 idx=[3687,6238,5388] 且 500 行与源逐行相等（all True）。采样件自身哈希无权威记录可对，实测留档 `28ffb60e…`/`d13fa905…`（就绪口径＝条数＋源哈希链，README §2.1） | 无（随包上板） |
| 5 | wiki_cache 预录库（`react-wiki-cache`） | 设计内待办 | 现仅夹具级 2 条（data/ 1 条 Paramore 47,994B@10-25＋fixtures_smoke 1 条，README §8/:258 所记一致）；无 10-24 保真度修复前旧条目残留（现存 mtime 均 10-25）；replay 缺条目抛 WikiCacheMissError（env.py:447-452，该题记 error 不中断 run_react.py:381-384）；现部署包不含 `data/wiki_cache/` | 板卡可达后 T2 首跑 auto 模式录全 100 题（命令见 §3.2），随后重打包再上 T1 |
| 6 | ReAct 板上部署包（`react-deploy-packages`） | 设计内待办 | 两件 20261024-232444 在 out/（代码包 173,188B＋模型包 395,232,429B）；模型包内容（llama-server＋0.6B-Q4）与源同字节、不陈旧；代码包内 env.py/run_react.py/test_env.py/test_protocol.py/deploy_board.md 五文件旧于源、缺 PORT_NOTES.md 与 wiki_cache——重打包是文档明文安排（react README:118、deploy_board.md §2.2(b) :47-49「缓存自动累积进 react/data/wiki_cache/，随后重打包 §2.3 再上板 replay」），非缺口 | wiki_cache 录全后重跑 `pack_board.sh --with-model`，记下脚本打印的 sha256/md5 供板上 deploy_board.md §3.1 md5sum 对照（:73；门槛句 :82） |
| 7 | 主机侧 uv/Python（`host-uv-python`） | 就绪 | 全实跑通过：uv 0.13.5、自管 CPython 3.12.15、`.venv` 由 pyproject+uv.lock 锁定（zcu102-host、pyparsing 3.3.3＜4）；README §2 三步——数据核验、`run_tests.py` ran=105 failures=0 errors=0 skipped=2（exit=0）、桩冒烟 EM=1/1（exit=0） | 无（T2 直接用） |
| 8 | WSL 构建环境（`wsl-build-env`） | 就绪 | WSL2 Ubuntu-22.04.5、PetaLinux 2026.1（~/petalinux＋settings.sh）、aarch64-gcc/g++ 11.4.0；源码 f5027fb 工作区干净；`~/build-arm-master` 构建树存活（`file` 判 statically linked）；`~/plnx/zcu102_llm` 增量构建可行（images/linux 四件在）；离线单测本会话 WSL 实跑 16/16 OK（EXIT=0） | 无需动作；回退路径见 bringup §10.4（llama 静态重编）/bringup §10.2（R4 镜像增量），R 编号出处见报告头部「代号口径」 |
| 9 | SD 卡与读卡器（`sd-card-reader`） | 需用户 | 容量账独立核实：本机 `ls --block-size=M`+`du -sm` 实测 8 测试模型共 8395MB、最大单件 Qwen3-4B 2382MiB≈2.5GB，与 bringup §2.1/§12 的 ≈8.9GB/56%、单件＜4GiB 口径自洽；计划:258 E4 待办＝备卡 8GB+/16GB×1 | 用户备 16GB microSD×1（可加备一张）＋读卡器，格 FAT32 单分区（bringup §2.2:83） |
| 10 | 12V 电源套件与 micro-USB 线（`power-usb-cable`） | 需用户 | 文档口径核实（2026-10-27 现文件实测）：guide §4 连线行 :101（micro-USB→**J2** 勿接 J83、12V→**J52** 先不开 SW1）；附录 A.4 表 :397-402（J2=:399「串口控制台＋Vivado JTAG，D0 主入口」、J83=:400「备用串口」、J52/SW1=:401「套件含 ATX 转接线」）；§11 T1 行 :328 亦要求「确认接的是 J2 非 J83」。核验记录早期所引「§3 勘误（:318）」经现文件复核系 RR6 插入前行号且归属有误——guide §3（:88-97）主题为 SW6 启动模式拨码、通节不涉 J83，该出处本报告撤弃；全仓 grep 两 MANIFEST＋两计划文档均无实物记录可佐证——实体存在性只读命令不可验，如实归需用户 | 用户线下确认实物在位，按 bringup §4（:101）连线（J2/J52/SW1，勿接 J83） |
| 11 | 串口终端与网络工具（`serial-network-tools`） | 需用户 | 工具侧已就绪并核验：`tools/putty.exe`（1,706,136B，PE32+ GUI）本机 sha256 `d01fdb5a…` 与官方 sha256sums（WebFetch 实时抓取）＋tools/README.md:8 三方逐字符一致（官方 0.85 免安装版）；`which scp ssh`＋`ssh -V`（OpenSSH_9.9p1）在位。剩网线实体与上板日动作（COMx/登录/udhcpc）属线下，机器不可代验 | 上板日：网线连 PS 网口→设备管理器找 COMx→putty Serial/115200 登录 root/root→T6 udhcpc 取 IP→scp（R13 备选） |
| 12 | 板上 python3 ≥3.9 运行时（`board-python3`） | 就绪 | 载体已实证：RR6 重出后的 image.ub 独立解析（uv run，内存只读）——FIT→ramdisk（len 49,083,617）→cpio(newc) 5099 条目（旧镜像 2490）；python 条目 1614，`python→python3→python3.12` 符号链完整，python3.12 ELF machine=0xb7（AArch64），libpython3.12.so.1.0 版本串 3.12.12；json/urllib/unittest/argparse 抽查 PRESENT；`.bak` 阴性对照 0 条目。判据命令本身须板上执行（主机无板，未跑，如实注明） | D0 板上跑 `python3 -c "import sys; print(sys.version)"` 例行确认（应报 3.12.12） |
| 13 | 结果模板与判据文档（`results-criteria-docs`） | 就绪 | 三文件在位（RESULTS-WP0 43 行/计划 355 行/guide 402 行）；RESULTS-WP0 三节空表＋roofline 四格＋结论段全空待填属实（行 37 的 0.379 GB 为 378MB 换算常量，非实测格）；G1–G4（计划 §1.2:20-44）、三级分级（§1.3:46-50）、§5.2 分表模板、A.2「不许留空」总控矩阵（:335-347）、A.3 十条 prompt（:349-351 逐条点数=10）齐全；bringup §6.5（:201-211）收工验收清单含「roofline 四数已算出」（:209）与回填 `docs/archive/RESULTS-WP0-template.md`（:211） | D1 起逐格回填，未执行项不得留空或事后补写（计划 §5.5） |

> **注①（模型数字口径，三个数这样对上）**：**8**＝测试对象数（MANIFEST:6「2026-10-26 测试窗口收窄：测试对象＝§一前 8 件 Qwen 家族 GGUF」）；**14**＝盘上 GGUF 实数（`ls chipdoctor/models/*.gguf | wc -l`＝14，与 MANIFEST §一标题「14 件」一致——其中 TinyLlama＋Llama-3.2 系 6 件（:20-25）已随收窄移出测试范围、仅存档）；**22**＝MANIFEST 终检全清单总账（§一 GGUF 14＋§二板上二进制 4＋§三 xmodel×3 与 DPU 镜像×1 共 4；:5「22 件产物无一损坏、无一条目失配」，2026-10-27 复读确认）。§4.2 sd-card-reader 行「models/ 实测 14 件共 14590MB」的 14 即盘上 GGUF 实数（不含 MANIFEST.md 自身）。

---

## 3. 需用户准备 与 设计内待办

### 3.1 需用户准备（实体物品与线下动作）

| 物品/动作 | 规格/口径 | 依据 |
|---|---|---|
| microSD 卡＋读卡器 | **16GB×1**（默认口径，全量 8 模型＋启动件 ≈8.9GB 占 56%）；可按计划 E4 加备 8GB+/16GB×1；到手格 **FAT32 单分区**（单文件最大 2.5GB＜4GiB 上限，不构成约束） | bringup §2.1（:70；表 :74-77，单文件 2.5GB 句 :79）/§2.2（:81，FAT32 步骤 :83）/§12（:353）；计划 §6（:258） |
| 12V 电源套件 | 12V 适配器＋ATX 转接线（套件含）；接 **J52**、经 **SW1** 上电 | bringup §4（:101）、附录 A.4（:401） |
| micro-USB 数据线 | 接板 **J2**（USB-JTAG/UART 二合一，靠 SD 卡槽侧）；**勿接 J83** | bringup §4（:101「勿接 J83」）、附录 A.4（:399-400：J2 主入口/J83 备用）、§11 T1（:328） |
| 网线 | 主机—ZCU102 PS 网口；上板日 T6 `udhcpc` 取 IP 后 scp 传 ReAct 包、取回 runs | bringup §11 T6（:333）、deploy_board.md §3（:70-79 传包）/§8（:167 scp 取回 runs）、R13（计划 §7） |
| 上板日串口登录 | 设备管理器找 COMx → `F:\FPGA\tools\putty.exe`（Serial/COMx/115200）→ root/root | bringup §4（:102-104：COMx :102、putty/115200 :103、root/root :104）；putty 已核验（§2 第 11 项） |

### 3.2 设计内待办（文档既定流程，非缺口）

**① wiki_cache 录全**（`react-wiki-cache`）
- 排期原文：deploy_board.md §2.2(b)（:47-49，2026-10-27 实测）「(b) 正式级（覆盖模型真实搜索的全部实体）：等板卡可达后，按 §6 的 T2 主机命令以 `--cache-mode auto` 跑一遍同题单（LLM=板上 llama-server，环境走真 Wikipedia 并录制），缓存自动累积进 react/data/wiki_cache/，随后重打包 §2.3 再上板 replay」；react README §3-1（:110-113）「T2 首跑 §4 的 auto 模式会顺带录制」。
- 无法提前录的原因：主机无 x86 llama-server（PORT_NOTES.md:134）。
- 板上后果已核实：replay 模式缺条目即抛 WikiCacheMissError（env.py:447-452）。
- 执行命令（核验记录 action 原文）：
  `uv run --project hls4ml python react/zcu102/run_react.py --task hotpotqa --data react/data/hotpotqa_dev_500.json --limit 100 --server http://<板IP>:9931 --model-family qwen3 --prompt-mode chat --cache-mode auto --proxy http://127.0.0.1:7897 --resume`

**② 部署包重打包**（`react-deploy-packages`）
- 排期原文：README:118「现有产物 react-zcu102-20261024-232444 两件（正式上板前建议用最新缓存重打包）」；deploy_board.md §2.2(b)/§2.3。
- 重打包顺带收进：更新后的 env.py/run_react.py/test_env.py/test_protocol.py/deploy_board.md＋PORT_NOTES.md＋全量 wiki_cache；脚本打印 sha256/md5 供板上 deploy_board.md §3.1 md5sum 对照（:73；门槛句「md5 输出与 §2 表一致方可继续」:82，2026-10-27 实测）。

**时序澄清（两记录 action 的措辞差异，如实合并）**：`react-deploy-packages` 的 action 写「上板前……录全 wiki_cache 再重打包」，而录全本身依赖板卡可达（deploy_board.md:47-48）。两者统一为：**首次上板（D0/T2 首跑）可用现有两包**（模型包不陈旧；T2 的 agent 循环在主机、用主机源码，不受包内旧代码影响）；**T1 正式 replay 上板前**必须完成「录全 → 重打包 → scp → 板上 md5sum 对照」。

---

## 4. 核验方法记录

### 4.1 机器门（核验脚本执行；结果按题设给定直接引用，本报告未重复执行）

| 门 | 规模 | 结果 |
|---|---|---|
| 首门·校验和（bash md5sum） | 14 件 | **14/14 一致**（8 GGUF＋4 llama 二进制＋2 启动件，覆盖 MANIFEST §一/§二与彼时 guide §1.1） |
| 首门·脚本语法（bash -n） | 4 脚本 | 全过 |
| 收尾门·校验和（bash md5sum） | 14 件 | **13/14 一致，失配 `build/sdcard/image.ub`**（定性见 §1.3：RR6 有意重出的时间差失配，现文件与现表经两次独立复算一致） |
| 收尾门·脚本语法（复跑） | 4 脚本 | 全过 |
| 修复轮次 | — | 本次共执行修复 2 轮。核验记录可指认的会话内修复动作有二：RR6 image.ub 重出补 python3（RR6 定义＝react 方案 §11 风险表 :295「板上无 python3／T1 不可用」，执行记录 guide:18-26）；putty.exe 补齐并三方核验（tools/putty.exe 2026-10-26 23:35、guide:103「已备」句同步指向）。putty 补齐的轮次编号核验记录未给出，且 react 方案 RR 表内无 putty 条目（`grep -i putty` 零命中，2026-10-27 实测）；两轮与两动作的对应关系亦未逐轮标注——均如实注明 |

### 4.2 逐项实际执行的命令（2026-10-26 核验会话；平台 Git Bash / WSL / uv）

| 项 | 本会话实跑（命令 → 关键输出） |
|---|---|
| boot-files | `ls -l`/`stat -c '%n %s bytes'`（BOOT.BIN 28,475,568B、旧 image.ub 44,589,055B）；`md5sum` 补算 → `99e90c77…`/`bfdca579…` 对彼时 guide:13-14；重出后 md5 复算见 board-python3 项 |
| llama-binaries | `ls -la`（四件字节数对 MANIFEST §二）；`od -An -tx1 -N20`（ELF 头 64 位/小端/ET_EXEC/e_machine=b7）；`strings` 查 interpreter（四件无 `/lib/ld-linux-aarch64.so.1`，旧目录动态版对照有）＋旗标（--spec-type×1、draft-simple×3、--load-mode×2、'[on\|off\|auto]'×1、-md、-b/-ub、Q4_K_M/Q5_K_M/Q8_0、qwen2×105/qwen3×347）；`git -C chipdoctor/deploy/src/llama.cpp log -1/rev-parse HEAD` → f5027fb |
| qwen-gguf-models | `ls -la chipdoctor/models/`（8 件字节数逐项对 MANIFEST §一）；`head -c 4`×8 → 全部 `GGUF` |
| react-datasets | `wc -l fever_dev_500.jsonl`＝500；`grep -o '"question"'/'"answer"'` 各 500（json.load 亦 500）；`sha256sum` 两源 → `4115…`/`05001dcd…` 对 react/data/MANIFEST.md:6/:13；`uv.exe run --project hls4ml python` 重现洗牌前 3 idx＋500 行逐行相等（all 500: True）；采样件 md5 实测留档 `28ffb60e…`/`d13fa905…` |
| react-wiki-cache | `ls -la react/data/wiki_cache/`（1 条 ea356e1b… 47,994B@10-25）＋`ls fixtures/wiki_cache_smoke/`（1 条 72491ee3…）；`head` 实读 key；`find react -type d -name "*wiki*"`；`tar -tzf` 现代码包 data/ 成员（不含 wiki_cache） |
| react-deploy-packages | `ls -la out/`（两包 173,188B/395,232,429B）；`tar -tzvf` 模型包（llama-server 19,762,576B＋0.6B-Q4 396,705,472B，与源同字节）；`tar -tzvf` vs `ls --time-style=full-iso` 代码包五文件新旧比对 |
| host-uv-python | `uv.exe --version`→0.13.5；`uv.exe python list --only-installed`→cpython-3.12.15；`.venv/Scripts/python.exe --version`→3.12.15；`PYTHONDONTWRITEBYTECODE=1 uv.exe run --project hls4ml --frozen python react/zcu102/run_tests.py` → ran=105 failures=0 errors=0 skipped=2、exit=0；桩冒烟 → EM=1/1、exit=0 |
| wsl-build-env | `wsl.exe -l -v`→Ubuntu-22.04 VERSION 2；WSL 内 `head -2 /etc/os-release`→22.04.5、`ls ~/petalinux/`→2026.1、`which aarch64-linux-gnu-gcc`＋`--version`→11.4.0、`file ~/build-arm-master/bin/llama-server`→statically linked ARM aarch64、`ls -d ~/plnx/zcu102_llm`＋images/linux 四件、`git rev-parse HEAD`→f5027fb（工作区干净）；WSL 实跑 `cd /mnt/f/FPGA/chipdoctor && python3 tests/test_offline.py` → Ran 16 tests OK、EXIT=0；读 build_llama_wsl.sh:2-3/:18/:24-34 自证为动态版 |
| sd-card-reader | `ls -l --block-size=M chipdoctor/models/`＋`du -sm` → 14 件共 14590MB、8 测试模型 8395MB、最大 2382MiB（与 §2.1 口径自洽） |
| power-usb-cable | 核验时点 `grep -n` 对彼时 guide §4/A.4/T1 原行号（后随 RR6 段插入整体下移，原值 :91/:318/:389-391 现已偏移，其中「§3 勘误 :318」归属有误、见 §2 第 10 项撤弃说明）；本报告落盘前对现文件 `grep -n`/`sed -n` 复测：§4 连线 :101、A.4 表 :397-402、T1 :328；find 两处 MANIFEST＋两计划文档 grep 12V/micro-USB/ATX/J52/电源/数据线 → 零命中（无实物记录可佐证） |
| serial-network-tools | `ls -l tools/putty.exe`（1,706,136B）；`file`→PE32+ GUI x86-64；`sha256sum`→`d01fdb5a…` 与官方 sha256sums（WebFetch 实时）＋tools/README.md:8 三方一致；PowerShell VersionInfo→Release 0.85；`which scp ssh`＋`ssh -V`→OpenSSH_9.9p1 |
| board-python3 | `ls -la build/sdcard/`（新 image.ub 62,254,567B@10-26 23:59＋.bak）；`md5sum`→`2d778420…`/`99e90c77…` 对更新后 guide:13-14；`uv run` 内存只读解析 FIT→ramdisk（off=13170024/len=49,083,617）→gunzip 154,387,456B→cpio(newc) 5099 条目；python 条目 1614、符号链完整、python3.12 ELF machine=0xb7、libpython3.12.so.1.0 版本串 3.12.12、stdlib 抽查 PRESENT；`.bak` 阴性对照 python 条目=0 |
| results-criteria-docs | `ls -l` 三文件；Read RESULTS-WP0 全文（三节空表＋roofline 四格空＋结论段空）；Read 计划 §1.2/§1.3/§5.1/§5.2/§5.5/A.2/A.3（十条 prompt 逐条点数=10）；Read bringup §6.5 |

**本报告落盘前补跑（2026-10-27，报告撰写会话）**：① `ls -la /f/FPGA/build/sdcard/` + `md5sum BOOT.BIN image.ub` → BOOT.BIN 28,475,568B/`99e90c77…`、image.ub 62,254,567B（Oct 26 23:59）/`2d778420…`、`.bak` 44,589,055B 在档；Read guide:1-30 确认 §1.1 现表与 RR6 记录（:18-26）——用于 §1.3 定性。② 依独立审读意见，对本报告所引 bringup guide／deploy_board.md／react README／两 MANIFEST 行号逐处复测（`grep -n`／`sed -n`）：guide §2.1=:70、§2.2=:81、§3=:88-97、§4=:99（连线 :101、登录 :102-104）、§5③=:116-120、§6.5=:201-211、§10.2=:280、§10.4=:309（动态版句 :322）、§11=:324（T6 :333）、§12 16GB 行=:353、§13=:363、附录 A.4=:395（表 :397-402）；deploy_board.md :17/:47-49/:73/:82/:167；react README :34/:110-118/:258；chipdoctor/models/MANIFEST.md :5/:6/§一:8（14 件）/:20-25（存档 6 件）/§二:32/§三:43。正文行号均以此批现值为准（见头部「行号口径」）。

### 4.3 未执行/不可执行项（如实列出）

1. **机器门四道未重复执行**（md5×2、bash -n×2）——按题设给定结果直接引用。
2. **板上判据命令** `python3 -c "import sys; print(sys.version)"`（board-python3 判据原文）——需板连接，未执行；所验为其载体（镜像内容解析＋两次 md5 复算），D0 上板日照 deploy_board.md:17 前提例行确认。
3. **SD 卡/电源线材/网线实物**——只读命令不可验，归需用户（§3.1）。
4. **采样件两 500 条文件无哈希权威记录可对**（react/data/MANIFEST.md 仅录两个源文件 sha256）——按「条数＋源哈希链＋洗牌重现」口径判就绪，实测哈希留档备查。
5. **llama-server strings 无 `Q5_K_M` 字面量**——与源码一致（显示名 "Q5_K - Medium"，src/llama-model-loader.cpp:58；ftype→GGML_TYPE_Q5_K 枚举驱动，src/llama-quant.cpp:932，该字面量仅进 llama-quantize），非能力缺口；quantize 件中 Q5_K_M×2 命中。

---

## 5. 与既有文档的关系

- **哈希与清单权威**：文件字节数/md5 全表以 `chipdoctor/models/MANIFEST.md`（2026-10-23 终检，22 件全量复算）为准；板上二进制构建旗标以 `chipdoctor/deploy/out/aarch64-master/BUILD-INFO.md` 为准；启动件口径以 bringup guide §1.1（RR6 后已更新为 `2d778420…`/62,254,567 B）为准；数据集源哈希以 `react/data/MANIFEST.md` 为准。**本报告不新增权威记录**，仅为 2026-10-26 时点的核验快照；后续重打包/重出镜像后，以脚本新打印值与更新后的 MANIFEST/guide 为准。
- **流程权威**：上板步骤＝bringup guide（`docs/archive/zcu102-board-bringup-guide.md`，仓库唯一上板手册）；判据/日程/回填规则＝计划（`docs/archive/zcu102-edge-inference-test-plan-2026.md` §1.2/§1.3/§5）；ReAct 流水线＝`react/zcu102/README.md`＋`react/zcu102/deploy/deploy_board.md`。判据冲突时以计划为准。
- **代号体系**：R 编号＝计划 §7「风险与回退（R1–R24 一句话版）」（:275 起，本报告引用的 R2/R4/R13/R18/R20/R22 分见 :280/:282/:286/:291/:293/:295）；RR 编号＝react 方案 §11「风险表（RR）」（:286 起，RR6=:295）。本报告不另定义编号。
- **本报告的位置**：材料侧就绪核验记录，服务 bringup §6.5 收工验收清单的输入侧；D1 起的实测数据仍回填 `docs/archive/RESULTS-WP0-template.md` 与计划 §5.2/A.2，不许留空（计划 §5.5）。
- **口径变更提醒**：image.ub 已于 2026-10-26 重出（RR6），一切旧引用（44,589,055 B / `bfdca579…`）对应 `.bak` 留档件，拷卡与核对一律用现值（62,254,567 B / `2d778420…`）。
