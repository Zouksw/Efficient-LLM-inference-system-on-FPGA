# ZCU102 上板操作手册（四合一）

> 本手册由 flash-deploy-guide、WP0-runbook、stage0-board-bringup、UG1182 接口摘译、petalinux/README 五份文档合并而成（2026-10-24 并入后源文件已删除，原文备份 `.zcode/docs-backup-2026-10-24.tar.gz`），是仓库唯一上板操作手册，自足使用；适用 D0 拿板起全程摊开照做。
> 数据口径：文件字节数 / md5 全表以 `chipdoctor/models/MANIFEST.md`（2026-10-23 终检，22 件全量复算，本文不复抄）为准；板上二进制构建旗标以 `chipdoctor/deploy/out/aarch64-master/BUILD-INFO.md` 为准；判据与日程见 `docs/archive/zcu102-edge-inference-test-plan-2026.md`（下称「计划」），数据回填 `docs/archive/RESULTS-WP0-template.md` 与计划 §5.2 模板。
> 板上实测数据当前为零（板未到手），本文不预写任何实测值；性能预期一律引计划估算区间并标注。

## 1. 材料清点（按 MANIFEST.md 2026-10-23 终检实况）

### 1.1 启动件（自制 PetaLinux LLM 镜像，`F:\FPGA\build\sdcard\`）

| 文件 | 大小 | md5 |
|---|---|---|
| BOOT.BIN | 28,475,568 B（≈28.5MB） | `99e90c7773c363f725619c88a2bd9d69` |
| image.ub | 62,254,727 B（≈62.3MB） | `5db1f54f3817c3f5af90ebda370c1d80` |

说明：BOOT.BIN 含清理前平台的休眠 IP（hw_health，该链已于 2026-10-15 移除，见 git log 351c50f），不影响任何功能；启动日志见到其打印属正常。

2026-10-26 image.ub 重出（react 方案 RR6 补齐：板上 python3 运行时）：WSL 工程
`~/plnx/zcu102_llm` rootfs 配置加入 `python3/python3-core/python3-modules`
（manifest 版本 3.12.12），增量 `petalinux-build`（10 分钟，6352 任务全过）后
image.ub 由 44,589,055 B（md5 `bfdca579…57`，WP0 时期无 python3 件）更新为 62,254,567 B
（md5 `2d778420…42`），BOOT.BIN 未变；旧镜像留档同目录 `image.ub.wp0-nopython3-20261005.bak`。
镜像侧核验（FIT→ramdisk→cpio 解析，含 `usr/bin/python3.12` 与 json/urllib/argparse/
hashlib/random/html/dataclasses/pathlib 等 stdlib 文件，共 1614 条 python 条目）：
`python3 tools/verify_fit_python3.py build/sdcard/image.ub` → **PASS**（旧镜像阴性对照 FAIL）。
板上实测（2026-10-29）：`python3 -c "import sys; print(sys.version)"` →
`3.12.12 (main, Oct  9 2025, 11:07:00) [GCC 13.4.0]` ✓（≥3.9，D0 判据闭合）。

2026-10-27 image.ub 二次重出（root 口令修复，即上表当前值）：WSL 工程
`project-spec/meta-user/conf/petalinuxbsp.conf` 追加 `EXTRA_IMAGE_FEATURES:append = " debug-tweaks"`
（Yocto debug-tweaks 把 root 口令置空）后增量构建——`/etc/shadow` root 行由 `root:*`（锁定，
任何口令不可登录；10-27 板上「密码输入 root 显示不正确」的根因）变为 `root::`（root＋回车直入，
ssh root 同步放开）。镜像侧核验：`uv run --project hls4ml python tools/extract_shadow_from_fit.py
build/sdcard/image.ub root::` → PASS（旧镜像阴性对照验 `root:*` 亦 PASS）；**板上实测（2026-10-29）：
root 空口令登录成功，`grep ^root /etc/shadow` = `root::15069:0:99999:7:::`**。上一版留档
`image.ub.root-locked-20261026.bak`。同轮修复的启动件缺口（extlinux/extlinux.conf）见 §2.2 勘误。

### 1.2 板上二进制（`F:\FPGA\chipdoctor\deploy\out\aarch64-master\`，静态四件）

llama.cpp master `f5027fb`（2026-10-23）aarch64 交叉构建，`file` 判定四件均
`ELF 64-bit … ARM aarch64 … statically linked, not stripped`（BUILD-INFO.md）：

| 文件 | 大小 | md5 |
|---|---|---|
| llama-cli | 19,892,872 B | `abdd9bb1d41e32b4b80a61fc8b24eb86` |
| llama-server | 19,762,576 B | `eae9302aa5755ebba384ed1971a783ba` |
| llama-bench | 12,968,920 B | `e6c9663a3b74187e28b356f7d5bdcd69` |
| llama-quantize | 8,909,344 B | `cbf4459fb1e39fb8b5540266a9f1eaaa` |

要点：全静态一次达成，动态链接风险与 T3 库应急仅旧版需要（§11）；旧 10-05 动态版（仅 cli/server）仍留
`out/aarch64/` 备用——**拷卡别拿错目录**；llama-server 禁 HTTPS、默认端口 **9931**（§12）。

### 1.3 GGUF 模型（`F:\FPGA\chipdoctor\models\`，测试清单 8 件（Qwen 家族专用）；逐件 md5 见 MANIFEST.md 主表）

档位定义见计划 §3.10.1；大小为十进制 MB（终检口径）。矩阵收敛为 Qwen 家族：家族轴＝Qwen2.5 vs Qwen3 代际对比，规模阶梯＝0.5/0.6/1.5/1.7/3/4B（0.5 与 0.6、1.5 与 1.7 为不同代际的近邻规模）。models/ 目录另有 6 件非 Qwen 文件留盘不删（md5 仍见 MANIFEST.md 主表），不再列入测试对象，拷卡不必携带。

**P1 四件（D1–D7 逐件主力：0.6B D1 / 0.5B D2–D3 / 1.5B D4–D5 / 1.7B D6–D7，计划 §6）**

| 文件 | MB | arch | 原生 ctx | 用途（计划 §3.10.2/3.10.3） |
|---|---|---|---|---|
| Qwen3-0.6B-Q4_K_M.gguf | 396.7 | qwen3 | **40960** ⚠️ | G1 首测标定，实测值即标定全表斜率 |
| qwen2.5-0.5b-instruct-q4_k_m.gguf | 491.4 | qwen2 | 32768 | 全家族 KV 最省（12KiB/tok）＋draft 件；与 0.6B 为不同代际近邻规模（0.5 vs 0.6） |
| qwen2.5-1.5b-instruct-q4_k_m.gguf | 1117.3 | qwen2 | 32768 | 近邻规模跨代对比对（vs Qwen3-1.7B；1.5 vs 1.7 为不同代际近邻规模） |
| Qwen3-1.7B-Q4_K_M.gguf | 1107.4 | qwen3 | 40960 | 「参数×3 而 KV 不变」对照件＋draft 候选 |

**P2 二件（D8–D10，过 D0 内存门再上，R20）**：Qwen3-4B-Instruct-2507-Q4_K_M（2497.3，仅 `-c`≤2048＋`-b 256 -ub 128`）；qwen2.5-3b-instruct-q4_k_m（2104.9，双驻推测解码主模型）。

**P3 量化档二件**：Qwen3-0.6B-Q5_K_M（444.4）/ Q8_0（639.4）。

### 1.4 DPU 材料（已移出测试范围）

2026-10-26 计划收窄（用户决定）：本测试窗口只测 Qwen 家族 LLM，DPU CNN 路线整体移出——DPU 镜像（`xilinx-zcu102-dpu-v2022.2-v3.0.0.img.gz`）与 3 件 .xmodel 磁盘保留不删（md5 见 `chipdoctor/models/MANIFEST.md` §三），不再烧写上板。

### 1.5 其余缺口

控制面单测已复跑（退出码 0），上板前如再动代码按计划 E4/R18 在 WSL 内复跑；Q4_0_4_4 拒载、Qwen3 ctx 等高频坑见 §12。

## 2. LLM 主线 SD 卡制作

### 2.1 容量账（十进制）

| 档 | 内容 | 合计 | 建议卡 |
|---|---|---|---|
| 冒烟最小集 | 启动件＋cli/server＋0.6B 共五件，527,091,055 B | ≈0.53GB | ≥1GB（建议 2GB+） |
| P1 全档 | 启动件＋静态四件＋P1 四模型 | ≈**3.3GB** | 8GB 够用 |
| P1＋P2 | 上表＋P2 二模型 | ≈**7.9GB** | **16GB**（默认口径） |
| 全量 8 模型 | P1＋P2＋P3 | ≈**9.0GB**（占 16GB 卡约 56%，余量充足） | **16GB** 可全量直拷；32GB / 网线 scp 轮换（T6）为备选 |

> 容量账已按 2026-10-27 重出的 image.ub（62,254,727 B，含 python3 与 debug-tweaks）重算；冒烟档合计＝`scripts/make_sd.sh` 2026-10-27 实测值。单文件最大 2.5GB（Qwen3-4B）＜ FAT32 单文件上限 4GiB，不构成约束。

### 2.2 制作步骤（Windows 上操作）

1. SD 卡插读卡器，格成 **FAT32 单分区**；
2. **推荐自动化**：`bash scripts/make_sd.sh <SD卡路径> <档位>`（Git Bash；档位 `冒烟|smoke / p1 / p1p2 / 全量|all`，例 `bash scripts/make_sd.sh /e p1p2`）——拷前对源端逐件 md5 复核、按档位从规范目录拷卡、拷后对卡上文件逐件复算（期望值内嵌自 §1.1/§1.2 与 MANIFEST §一，杜绝拿错 `out/aarch64` 旧目录类差错），并打印 §5③ 板上对照命令；下面 3–5 为等价手工步骤；
3. （手工）拷入 7 个文件（⚠️ 二进制目录是 `aarch64-master` 而非旧目录 `out\aarch64\`；R21「llama-bench 未随拷」随此口径关闭）：`F:\FPGA\build\sdcard\` 的 **BOOT.BIN、image.ub、extlinux\extlinux.conf**（后者须落在卡上 `extlinux\` 子目录，2026-10-29 新增，见下勘误框）＋ `F:\FPGA\chipdoctor\deploy\out\aarch64-master\` 的 **llama-cli、llama-server、llama-bench、llama-quantize**（卡上同名）；
4. （手工）模型按档位从 `F:\FPGA\chipdoctor\models\` 拷入：D0 至少 Qwen3-0.6B-Q4_K_M.gguf，建议 P1 四件首日一并拷入，P2 二件过内存门再上（R20）；
5. （手工）弹出前右键属性核对总大小与 §2.1 对账；大文件拷贝别急（378MiB 模型约 2–5 分钟）。

> **2026-10-29 实测勘误（对 §2.1/§2.2 v1）**：卡上除 BOOT.BIN＋image.ub 外**必须**还有
> `extlinux/extlinux.conf`（三行：`default zcu102` / `label zcu102` / 四空格＋`kernel /image.ub`），
> U-Boot 2025.x distro boot 才会加载 FIT 并 bootm；缺失症状＝依次滚落 mmc→usb→dhcp→pxe、
> 反复 `Retrieving file: pxelinux.cfg/…` 报错后停在 U-Boot 提示符（10-27 首板实测）。
> 源件已入仓 `build/sdcard/extlinux/extlinux.conf`，`make_sd.sh` 各档位（含冒烟）自动携带
> （md5 `a99b84e2910b5f0d0c70647c495ad802`）；10-29 全量重拷上卡后板端自动引导+登录一次通过。

## 3. SW6 启动模式（⚠️ 勘误重灾区，拨错不启动；完整三行表见附录 A.2）

**正确口径（UG1182 v1.3 p19 Table 2-4 原文，本地 PDF `docs/ug1182-zcu102-eval-bd.pdf#page:19` 实读）**：

> SD 卡启动 = Mode[3:0] = **1110** = SW6[4:1] = off, off, off, on ——即 **仅 1 号拨码 ON，2/3/4 号全部 OFF**。

- 旧口诀两行均误勿用：「SD = 1 号 OFF、2/3/4 ON」（Mode 0001）与「JTAG = 全 OFF」（Mode 1111）——均不对应任何启动项；
- 编码口径（UG1182 p19 注 2）：**拨码拨向 ON 标签 = 0，拨向 OFF = 1**；SW6 拨码 1–4 对应 Mode 引脚 0–3；
- **JTAG 模式（仅救砖用）= 四位全部拨 ON**（Mode[3:0] 0000 = SW6[4:1] = on,on,on,on）；
- 拨好后**对照 SW6 旁丝印表的 SD 行逐位复核**——丝印是最终裁判；拨错症状：上电无输出 / 不认卡（R3）→ 按本节重拨，仍失败走 T1/T2（§11）。

## 4. 连线、上电与串口登录（D0）

1. micro-USB 数据线接板 **J83**（Silicon Labs CP2108 USB-UART 桥；⚠️ 2026-10-27 实测勘误：控制台在 J83 不在 J2，见本节末勘误框）→ 12V 适配器（J52，先不开 SW1 电源开关）→ SW6 按 §3 拨好 → 插卡上电；
2. 设备管理器 →「端口(COM 和 LPT)」找新出现的 4 个 `Silicon Labs Quad CP2108 ... Interface 0..3 (COMx..y)`（需先装 SiLabs CP210x 驱动 ≥6.7，见勘误框）；**Interface 0 的 COM 口即控制台**（=UART0/ttyPS0）；
3. 打开 putty（Windows 无自带串口终端，putty 单文件免安装；**已备：`F:\FPGA\tools\putty.exe`**，官方 0.85 64-bit x86，sha256 已核，见 `tools/README.md`）：连接类型 Serial / Interface 0 的 `COMx` / **115200**，Open；黑屏按一次回车；
4. 登录提示后：账号 `root`，**密码留空直接回车**（⚠️ 2026-10-29 勘误：v1 写「密码 root」有误——
   Yocto 默认 root 口令为锁定态 `root:*`，任何密码都登不进；2026-10-27 起 image.ub 加 debug-tweaks
   置空口令（§1.1），板端已实测 root＋回车登录成功。复核命令：`grep ^root /etc/shadow` 应为 `root::…`）。
   空口令仅限实验环境，正式环境须重建镜像加真实口令。

> **2026-10-27 实测勘误（对 v1 手册 §4/A.4/T1）**：原写「接 J2 看控制台」系板未到手时对 UG1182 的误读——实机 J2 = FTDI **FT232H 纯 JTAG**（VID_0403/PID_6014；装 FTDI CDM v2.12.36 驱动后仅现"USB Serial Converter"，**无 COM 口**），UG1182 全文亦无 FTDI。控制台在 **J83 CP2108**：UG1182 p60 Table 3-25——port0=PS_UART0(MIO18-19，主控制台 ttyPS0)、port1=PS_UART1、port2=PL-UART、port3=系统控制器 MSP430；驱动要求 **SiLabs CP210x ≥6.7**（p60 原文 IMPORTANT）。主机实测（2026-10-27）：CP210x Universal 驱动（silabser.inf）pnputil 安装后枚举 Interface 0–3 → COM9–COM12，控制台=Interface 0=COM9；J2 的 FTDI 驱动保留供 Vivado JTAG/救砖用。

## 5. 首板自检（每项都是后续实验的门）

```bash
# ① 体系结构
uname -m                          # 期望 aarch64

# ② MemTotal 硬门（计划 §2.4-2 / R4）：物理 4GB（UG1182 p24 裁决），正常应见 ~3.9GB
cat /proc/meminfo | head -2
#   <3.9GB → R4 修复阶梯（§5.1）；修复前暂停 1.7B 及更大模型，0.6B/0.5B（峰值均 <1.5GB）可继续测

# ③ 挂载 SD 并核对完整性
mount | grep mmc
mkdir -p /mnt/sd && mount /dev/mmcblk0p1 /mnt/sd   # 未自动挂载时手动挂
ls /mnt/sd
md5sum /mnt/sd/BOOT.BIN /mnt/sd/image.ub /mnt/sd/llama-cli   # 与 §1.1/§1.2 表逐项核对

# ④ 二进制自检（静态链接，预期一次过；异常走 §11 T3）
chmod +x /mnt/sd/llama-*
/mnt/sd/llama-cli --version      # 版本串记入环境元组，与 BUILD-INFO 的 f5027fb 对照

# ⑤ 旗标对眼（计划 §3.10.4 首验清单①，裁决 R22 版本差）：--spec-type / -lm / 三态 -fa 应在列；缺旗标 = 拷错成旧件，回 §2.2 重拷
/mnt/sd/llama-cli --help | grep -iE "spec|draft|load-mode|fit"

# ⑥ 固定 CPU 频率（计划 §3.10.4；每次测量前做）
for c in 0 1 2 3; do echo performance > /sys/devices/system/cpu/cpu$c/cpufreq/scaling_governor 2>/dev/null; done
cat /sys/devices/system/cpu/cpu*/cpufreq/cpuinfo_cur_freq 2>/dev/null
#   节点存在性「待验证」；无 DVFS 节点则记录默认频率并注明（A53 官方上限 1.5GHz，以 DVFS opp 表为准）
```

全部通过 → 把环境元组（时间戳 / 镜像与模型 MD5 / `--version` 串 / MemTotal / CPU 频率）记档（计划 §2.4-3），进 §6。

### 5.1 R4 修复阶梯（MemTotal < 3.9GB；五级详情见计划 §7 R4，每级 0.5–1 天估算）

物理 4GB 由 UG1182 v1.3 p24 裁决，MemTotal 不足属镜像/设备树配置问题，非物理。按序：① 读 U-Boot 启动打印的 DDR 容量/位宽/ECC 行确认硬件识别 4GB → ② `dmesg | grep -i memory` 与 `ls /proc/device-tree/memory*/` 查 Linux 收到的内存映射 → ③ 设备树截断则改 WSL `~/plnx/zcu102_llm` 工程 `system-user.dtsi` 的 memory 节点，增量 `petalinux-build`（增量约 0.5–1 小时，估算）后重出 image.ub 拷卡（构建环境见 §10）→ ④ **4GB 中仅低 2GB 位于 32 位地址空间**（附录 A.3），ARM64 Linux 应可见全部，恰好卡 2GB 即此类配置问题 → ⑤ 修复期间不停摆：先测完 0.6B/0.5B（峰值均 <1.5GB），修复后补 1.7B；极端接受 2GB 档，1.7B 判「不通过（G1）」。

## 6. WP0 首日基线（四项测量，勿跳过；预计全程 60–90 分钟，含拷卡 10 分钟）

LLM 内存实测门（计划 G1）：峰值 ≤3.5GB 预算口径；模型加载后 `MemAvailable ≥ 512MB` 且 256 token 长生成不 OOM（`dmesg | tail` 无 oom-killer）。

### 6.1 WP0-1：llama-cli CPU 基线（核心测量）

三组上下文各跑一次（**每点 ×3 重复取中位数**，计划 §4.2-1），记 `llama_print_timings` 三行：

```bash
cd /mnt/sd
./llama-cli -m Qwen3-0.6B-Q4_K_M.gguf -p "请用一句话介绍你自己" -n 128 -c 128
./llama-cli -m Qwen3-0.6B-Q4_K_M.gguf -p "请用一句话介绍你自己" -n 128 -c 1024
./llama-cli -m Qwen3-0.6B-Q4_K_M.gguf -p "请用一句话介绍你自己" -n 128 -c 2048
```

| 输出行 | 对应指标 |
|---|---|
| `prompt eval time … (X tok/s)` | **prefill 速度**（首 token 延迟≈该行总 ms） |
| `eval time … (Y tok/s)` | **decode 速度**（WP0 核心数） |
| `total time` | 全程 |

增补（计划 §3.2）：**P-long 长输入点**——计划 A.3 十条 prompt 拼接为一段，`-c 2048 -n 128` 跑一次（约 10 token 短 prompt 样本小噪声大；P-long 是 M2 prefill 异构决策的输入）；十条集另做 G3 定性评分。

### 6.2 WP0-2：DDR 实测带宽（tmpfs 法，粗测）

> tmpfs 本身在 DDR 里，dd 测的是内核路径带宽，比裸带宽低 20–40%，只用于校准 roofline 量级（精确值 M1 用 DMA 回环测）。

```bash
dd if=/dev/zero of=/dev/shm/t bs=1M count=512      # 写：看末尾 MB/s
echo 3 > /proc/sys/vm/drop_caches
dd if=/dev/shm/t of=/dev/null bs=1M                # 读：看末尾 MB/s
rm /dev/shm/t
```

`/dev/shm` 不存在时：`mkdir -p /dev/shm && mount -t tmpfs none /dev/shm`。记录读、写两个 MB/s。

### 6.3 WP0-4：XADC 温度/电压（空闲 vs 满载）

```bash
find /sys -name "*xadc*" -o -name "*XAdc*" 2>/dev/null
ls /sys/bus/iio/devices/ 2>/dev/null
# 常见路径（以实际探测为准）：
cat /sys/bus/iio/devices/iio:device*/in_temp0_raw
cat /sys/bus/iio/devices/iio:device*/in_voltage*_raw
cat /sys/bus/iio/devices/iio:device*/in_*_scale 2>/dev/null   # 换算系数
```

流程：**空闲读一次** → 跑 §6.1 任一组长生成（`-n 256`）→ **结束后立即再读一次**（同节点同单位，raw+scale）。无 iio 节点则跳过（R14）；功耗精确测量留 M4（Vitis 系统控制器/xsdb 方案）。

### 6.4 roofline 校准四数（拿到数后现场算）

```
每 token 权重读取量 ≈ 0.379 GB（Q4_K_M 378MB）
tok/s 上限 = 实测 DDR 带宽(GB/s) ÷ 0.379
CPU 效率   = 实测 decode tok/s ÷ tok/s 上限
加速空间   = tok/s 上限 ÷ 实测 decode tok/s
```

例：DDR 实测 6 GB/s → 上限 15.8 tok/s；decode 4 tok/s → CPU 效率 25%、加速空间 4×。四数填 `docs/archive/RESULTS-WP0-template.md` 结论表——M1/M2 的立项依据。decode 预期引用口径 2–8 tok/s（调研总纲 §1.2 估算）——**实测为准，当前板上数据为零**。

### 6.5 收工与验收

验收清单（全部勾完才算 WP0 收口）：

- [ ] 串口进 shell，`uname -m` = aarch64
- [ ] llama-cli 中文问答正常
- [ ] 三组 ctx 的 prefill/decode tok/s 已记录
- [ ] DDR 读/写带宽已记录
- [ ] roofline 四数（上限/实测/效率/空间）已算出

数据抄录/拍照 → 回填 `docs/archive/RESULTS-WP0-template.md`；板上 `sync` → `poweroff`，等串口打印停 → 关电源开关再拔线拔卡；模型文件留卡上，下次免拷。

## 7. 家族矩阵与测量命令（计划 §3.10.4 移交正文；2026-10-23 对 master `f5027fb` 源码级核实，与本批板上二进制同版本）

```bash
cd /mnt/sd

# ① 线程扫描：定全局线程数（带宽受限下 -t 3 胜 -t 4 有公开先例）。llama-bench 无 -c 参数
#    （n_ctx 按 p+n 自动推导）；-r 5 = 5 次重复取均值±std，自带 1 次 warmup
./llama-bench -m Qwen3-0.6B-Q4_K_M.gguf -t 1,2,3,4 -p 512 -n 128 -r 5 -o md

# ② 量化档对比（P3 件就位后）：同线程数横评 Q4_K_M/Q5_K_M/Q8_0（替换为卡上实际文件名）
./llama-bench -m A.gguf,B.gguf,C.gguf -t 4 -p 512 -n 128 -r 5 -o csv > bench_quant.csv

# ③ 长 prefill 梯度：P-long 的系统化版本，M2「prefill 异构决策」输入
./llama-bench -m <model>.gguf -t 4 -p 128,512,2048 -n 0 -r 5

# ④ KV 量化三连：K 量化不需要 FA；V 量化强制 FA；CPU 量化 KV 走通用路径，
#    源码推断可能更慢——无公开数据，实测裁决
./llama-bench -m <model>.gguf -t 4 -fa off -ctk f16  -ctv f16    # 基线
./llama-bench -m <model>.gguf -t 4 -fa off -ctk q8_0 -ctv f16    # 仅 K
./llama-bench -m <model>.gguf -t 4 -fa on  -ctk q8_0 -ctv q8_0   # K+V（FA 强制开）

# ⑤ 峰值内存采样：VmHWM 高水位，与加载日志 compute buffer 行互证（校准 ≈0.46GiB 开销锚点）。
#    --no-mmap/--mlock 已废弃 → 新旗标 -lm
./llama-cli -lm none -m <model>.gguf -c 2048 -t 4 -st --simple-io -p "…" -n 128 & pid=$!
while kill -0 $pid 2>/dev/null; do grep VmHWM /proc/$pid/status; sleep 2; done
```

测量纪律（计划 §4.2）：显式 `-c`（`-fit` 默认 on 会自动收缩未显式给的参数，不可依赖）；预热 1 次、每点 ×3 取中位并记 min/max；prefill/decode 分开报（禁止 wall-clock 混算）；量化档自制在宿主机 x86 跑 `llama-quantize`（GGUF 跨架构通用；再量化一律 `--allow-requantize`，优先从官方 F16/Q8_0 出发）；逐模型结果按计划 §5.2 分表模板记录（含 MD5 与版本串）。性能预期见计划 §3.10.2/§3.10.3（估算口径），首测 0.6B 实测值即标定全表斜率。

## 8. 推测解码（计划 §3.10.3 执行序，顺序不能倒）

先零内存方案，再 draft 双驻；每步都与「同参数关闭推测」的对照组配对跑（隔离机制固定开销）：

```bash
# ① ngram-simple 自推测先行：无需 draft 模型，内存增量 ~16MB（旗标值以板上 --help 实测为准）
./llama-cli -m qwen2.5-3b-instruct-q4_k_m.gguf \
    --spec-type ngram-simple -c 2048 -t 4 -st --simple-io -p "…" -n 128

# ② draft-simple 主组合：Qwen2.5-3B＋0.5B——本板最稳投机组合，双驻总峰值 ≈3.0GiB（估算），
#    tokenizer 哈希实核一致。master 必须 --spec-type draft-simple：-md 单挂不会自动识别
./llama-cli -m qwen2.5-3b-instruct-q4_k_m.gguf -md qwen2.5-0.5b-instruct-q4_k_m.gguf \
    --spec-type draft-simple --spec-draft-n-max 8 -c 2048 -t 4 -st --simple-io -p "…" -n 128

# ③ 对照组：同主模型、同参数、不带任何 --spec-type 再跑一遍——开/关配对比较
./llama-cli -m qwen2.5-3b-instruct-q4_k_m.gguf -c 2048 -t 4 -st --simple-io -p "…" -n 128
```

- 次选配对：Qwen3-1.7B＋0.6B（vocab 151936 同 tokenizer；`--spec-draft-n-max` 默认 3）——OOM 走 R9 阶梯：降主 `-c` → `-ctk q8_0 -ctkd q8_0` → 放弃双驻只报单驻；
- **禁忌配对**（启动即报错）：Qwen3↔Qwen2.5 跨代（vocab 同但 tokenizer 哈希不同）、任何↔Qwen3.5（vocab 248320）——vocab 相同 ≠ tokenizer 相同；
- 记录：draft 接受率与加速比（输出字段名以板上版本为准）＋开/关语义等价抽样 ≥8/10（G3）；CPU 收益无官方保证（社区 2.5× 至负收益均有），**只记录不设通过门**。

## 9. DPU 路线（已移出测试范围）

2026-10-26 计划收窄（用户决定）：本测试窗口只测 Qwen 家族 LLM，DPU 路线（Vitis AI 3.0 镜像烧写、MobileNetV2/ResNet-50/SSDLite 板上推理与分层计时）整体移出测试范围；镜像与 .xmodel 磁盘保留不删（§1.4、MANIFEST §三），原 9.1–9.4 小节随收窄删除、编号保留不复用。

## 10. PetaLinux on WSL 系统重建（自制镜像重出 BOOT.BIN / image.ub）

前提（本机已具备）：WSL2 Ubuntu-22.04、Vivado 2026.1 + CORE 许可。PetaLinux 2026.1 已装于 WSL `~/petalinux/2026.1`（aarch64 源码集，13GB），`petalinux-create` 验证可用。

### 10.1 踩坑记录（重装/重建先读）

1. **gcc-multilib 与 gcc-aarch64-linux-gnu 在 Ubuntu 22.04 互斥**（装一自动卸另一）：装 PetaLinux 前先装 multilib 过安装器检查，装完**换回交叉工具链**（`settings.sh` 运行期不需要 multilib，可正常 source）；
2. **`source settings.sh` 不要放在管道里**（`source x | grep y` 在子 shell 执行，PATH 丢失）；
3. `/bin/sh` 需为 bash：`sudo dpkg-reconfigure dash` 选 No；
4. WSL 里 PetaLinux 编译慢属正常（无 KVM 加速）；板上 `/dev/mem` 访问需 root（M1 控制面用 devmem/UIO）；
5. 官方提示 2026.2 起弃用 PetaLinux 工具链（转向 AMD EDF/Yocto），2026.1 不受影响，论文注明工具链版本。

### 10.2 日常使用与板级工程（现有工程重建路径）

```bash
wsl -d Ubuntu-22.04
source ~/petalinux/2026.1/settings.sh    # 注意：不要放进管道里执行

# Vivado 侧 PS 底座（M1 集成时在该脚本挂载点接入算子 IP 与 DMA，再重出 BOOT.BIN）：
vivado -mode batch -source scripts/create_bd_llm_top.tcl
# 产物 build/export/llm_platform.xsa（含 bitstream，GP0 控制面/HP 数据面预留）

# 板级工程 ~/plnx/zcu102_llm 已用上述 XSA 配置完成；petalinux-build 产物在 images/linux/，打包：
cd ~/plnx/zcu102_llm
petalinux-package --boot --fpga --u-boot --force   # 用当前 XSA 内的 bit
# BOOT.BIN + image.ub 拷入 SD 卡 FAT 分区
```

原始安装命令备忘（供重装参考）：`~/Downloads/petalinux-v2026.1-06061130-installer.run -d ~/petalinux/2026.1 -p aarch64 -y`。

### 10.3 从官方 BSP 起工程（petalinux-create 流程，版本须与 Vivado 配套如 2026.1）

```bash
petalinux-create -t project -s xilinx-zcu102-v2026.1-final.bsp   # 1. BSP 直接起工程
petalinux-config --get-hw-description ../build/export/           # 2. 用自己的硬件（Vivado 导出 XSA）
petalinux-config -c kernel                                        # 3. 裁剪内核/根文件系统、编辑 system-user.dtsi
petalinux-config -c rootfs
petalinux-build                                                   # 4. 构建（首次 1~3 小时）
                                                                  # 5. 打包产物拷卡（同 §10.2 末行）
```

### 10.4 llama.cpp 交叉编译重出（完整旗标与逐项说明见 BUILD-INFO.md）

```bash
# WSL 内（源码 chipdoctor/deploy/src/llama.cpp，构建目录 ~/build-arm-master）：
cmake -S /mnt/f/FPGA/chipdoctor/deploy/src/llama.cpp -B ~/build-arm-master \
  -DCMAKE_SYSTEM_NAME=Linux -DCMAKE_SYSTEM_PROCESSOR=aarch64 \
  -DCMAKE_C_COMPILER=aarch64-linux-gnu-gcc -DCMAKE_CXX_COMPILER=aarch64-linux-gnu-g++ \
  -DCMAKE_BUILD_TYPE=Release -DGGML_NATIVE=OFF -DGGML_CPU_ARM_ARCH=armv8-a \
  -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_SERVER=ON \
  -DLLAMA_CURL=OFF -DGGML_OPENMP=OFF -DBUILD_SHARED_LIBS=OFF \
  -DCMAKE_EXE_LINKER_FLAGS=-static
```

`-march=armv8-a` 适配 Cortex-A53（ARMv8.0 基线，无 dotprod/SVE/i8mm）；`BUILD_SHARED_LIBS=OFF` 与 `GGML_OPENMP=OFF` 为达成静态链接所必需（性能影响很小）。旧脚本 `bash /mnt/f/FPGA/chipdoctor/deploy/build_llama_wsl.sh` 对应 10-05 动态版。

## 11. 故障排查 T1–T7（自足全文）

| # | 症状 | 处置 |
|---|------|------|
| T1 | 上电无任何串口输出 | 换 COM 口 / 按回车；确认接的是 **J83**（控制台，§4 勘误）而非 J2（纯 JTAG）；COM 口不出现→先装 CP210x 驱动（§4 勘误框）；SW6 拨成 JTAG（**四位全 ON**，§3）重上电看 FSBL 报错 |
| T2 | 反复重启 / 卡在 `NOTICE: BL31` | SD 未格成 FAT32 或 BOOT.BIN 不在根目录；重做卡、核对 MD5 |
| T3 | `llama-cli: not found`（文件明明在） | 见下方 T3 专节 |
| T4 | `Kernel panic - not syncing: VFS` | image.ub 损坏（比 MD5）或分区表异常，重拷 / 重格单分区 |
| T5 | llama 输出乱码 / 崩溃 | 多半 OOM：`dmesg \| tail`，改小 `-c`；确认 MemTotal ≥1.5GB |
| T6 | 没有 IP（想 scp） | `udhcpc` 手动要地址 / 插网线看 `ip addr`；不影响 SD 主线 |
| T7 | 想回看启动日志 | 串口翻页有限，`dmesg \| more` |

### T3 专节：动态链接缺库应急命令链（仅旧 10-05 动态版需要；静态四件应已免疫）

本批 `aarch64-master` 四件全静态，此风险应已消失。若仍报 `not found`：先怀疑**拷错旧目录** `out/aarch64/`（10-05 动态版仍留那里备用，路径是活的）——板上 `md5sum` 与 §1.2 表核对即知。确认用旧动态版时按原记录应急：

```bash
# Windows/WSL 侧：从 WSL 拷库到卡上 lib/ 目录
wsl cp /usr/aarch64-linux-gnu/lib/libstdc++.so.6* /mnt/f/<SD卡路径>/lib/
# 无该库则先：sudo apt install libstdc++-12-dev-arm64-cross
# 板上：
export LD_LIBRARY_PATH=/mnt/sd/lib
# 仍失败 → 回 WSL 加 -DCMAKE_EXE_LINKER_FLAGS=-static 重编译（§10.4，约 10 分钟）
```

## 12. 新坑清单（R19–R24 与终检缺口提炼）

| 坑 | 症状 / 触发 | 处置 |
|---|---|---|
| **16GB 容量账（口径更新）** | 全量 8 模型＋启动件 ≈9.0GB，占 16GB 卡约 56%，余量充足 | 16GB 卡可全量直拷（§2.1）；32GB / 网线 scp 轮换（T6）仅备选 |
| **Qwen3 不显式 `-c` 必 OOM** | 原生 ctx 实测 40960（勘误 R24 的 32768），f16 KV ≈4.4GB | 所有命令显式 `-c`；`-fit` 自动收缩不可依赖 |
| **Q4_0_4_4 大概率拒载 / requantize 被拒** | dtype31 已被 master `f5027fb` 移除（ggml.c:905；MANIFEST 缺口 #1）；任何再量化被拒 | 已随矩阵收敛取消上板测载（计划 §2.5/§8）；如遇旧卡残留该件，拒载属预期，无需重打包 |
| **A53 无 dotprod/i8mm/SVE**（R19） | Q4_0_4_8 / Q4_0_8_8 不可用；唯一剩余 ARM 专用档 Q4_0_4_4 又已被移除 | **ARM 专用档实际全灭，统一用 K-quant 系（Q4_K_M/Q5_K_M/Q8_0）**（计划 R19 同口径） |
| **3B/4B 内存临界**（R20） | P2 二件峰值 2.5–3.1GiB（估算） | 过 MemTotal 硬门＋实测 MemAvailable 再上；不足则降 ctx / KV 量化或收档「内存门未过＋证据」 |
| **llama-server 端口与协议变了** | 默认端口 **9931**（非 8080）；HTTPS 被禁（构建环境缺 OpenSSL） | 浏览器访问 `http://<板IP>:9931`，别敲 https |
| **旧旗标已废弃** | `--no-mmap` / `--mlock` 不识别 | 改用 `-lm`（§7 ⑤） |
| **推测解码静默不生效** | `-md` 不配 `--spec-type` 则不启动（master 行为） | 必须 `--spec-type draft-simple`；跑前 `--help` 对眼（§5 ⑤） |
| **跨代 draft 报错**（Qwen3↔Qwen2.5 同属 Qwen 家族，跨代不互通） | Qwen3↔Qwen2.5、任何↔Qwen3.5 | tokenizer 不同不可配（§8 禁忌表），换同代/同 tokenizer 配对 |

## 13. 主机 Python 环境（uv）现状

- 主机 Python 已全部收敛 uv：`~/.local/bin/uv.exe`（uv 0.13.5）＋自管 CPython 3.12.15，项目环境 `F:\FPGA\hls4ml\.venv` 由 pyproject + uv.lock 锁定（react 脚本亦经 `uv run --project hls4ml` 在此环境运行）。

hls4ml Jet-Tagger 已移出测试范围（2026-10-26 计划收窄）；csim 记录与工程保留 `F:\FPGA\hls4ml\`（logs/csim_summary.json），不再列入本窗口测试日程。

## 附录 A. 板卡硬件速查（UG1182 v1.3 摘译，本地 PDF `docs/ug1182-zcu102-eval-bd.pdf`）

### A.1 XCZU9EG 器件资源（UG1182 Table 1-1 摘要）

主芯片 XCZU9EG-2FFVB1156E：逻辑单元 599,550 / CLB 触发器 548,160 / BRAM 32.1 Mb / DSP 2,520 / PL GTH 24 个（6 Quad，16.3 Gb/s）/ PS GTR 4 个 / HP banks 4 组 208 引脚 / HD banks 5 组 120 引脚 / MIO 78 引脚；处理器 Cortex-A53×4（APU）＋R5×2（RPU）＋Mali-400 MP2。

### A.2 启动模式开关 SW6（UG1182 p19 Table 2-4；拨向 ON = 逻辑 0，位 1–4 对应 Mode 引脚 0–3）

| 启动模式 | Mode 引脚 [3:0] | SW6 开关位 4–1 |
|---|---|---|
| JTAG | 0000 | ON, ON, ON, ON |
| QSPI32（出厂默认） | 0010 | ON, ON, OFF, ON |
| SD 卡 | 1110 | OFF, OFF, OFF, ON |

### A.3 存储与内存

| 路径 | 接口 | 说明 |
|---|---|---|
| microSD（J100） | SD1，MIO 39–51 | 默认启动介质，SD3.0/SDR104 |
| NVMe SSD | PCIe 插槽 P1（Gen2 x4，物理 x8 座，供电 ≤25W） | 需 M.2↔PCIe 转接卡＋PetaLinux 开 NVMe 驱动（[DigiKey 教程](https://www.digikey.com/en/articles/enabling-the-nvme-ssd-interface-on-a-xilinx-zcu102-evaluation-kit)）；≈2GB/s 实测适合放模型文件；启用 PCIe x4 时 USB3/DP/SATA 失效（串口不受影响） |
| SATA / USB 存储 | SATA 3.1（与 PCIe 复用互斥）/ J96 USB3.0 Host | U 盘可作板上拷贝通道 |
| QSPI Flash（U119/U120） | MIO 0–12，1 Gb | 仅启动镜像/比特流，不作数据存储 |

- **PS DDR4（J1 SODIMM）**：64 位＋ECC（72 位）单 Rank，出厂条 Kingston KVR21SE15S8/4（4GB，PC4-2133）；v1.4 起（Rev 1.1 板）换 Micron MTA4ATF51264HZ-2G6E1（AR 71961）。**换条警告**：需官方推荐料号，任意笔记本 DDR4 条即使容量相同也常因时序校准失败无法启动；换大条还须改 Vivado PS DDR 配置重生成 FSBL/设备树（非官方保证路径）。**4GB 中仅低 2GB 位于 32 位地址空间**（Xilinx Wiki: 64-bit Addressing）——R4 修复阶梯第④级依据。
- **PL DDR4（U2 颗粒）**：Micron MT40A256M16GE-075E，512MB，16 位宽，接 PL bank 64——与 PS DDR 为**两个独立控制器**，可作第二带宽池（M3 备选）；焊死不可扩容。

### A.4 常用接口速查

| 位号 | 器件/接口 | 备注 |
|---|---|---|
| J2 | micro-USB，FTDI FT232H USB-JTAG（实测 VID_0403/PID_6014） | **纯 JTAG**（Vivado 调试/救砖），无串口（2026-10-27 实测，§4 勘误） |
| J83 | micro-USB，Silicon Labs CP2108 四路 USB-UART | **串口控制台（D0 主入口）**：port0=UART0(ttyPS0)/port1=UART1/port2=PL-UART/port3=系统控制器（UG1182 p60）；需 CP210x 驱动 ≥6.7 |
| J52 / SW1 | 12V 电源输入 / 主电源开关 | 套件含 ATX 转接线 |
| J100 | microSD 卡座 | 启动介质 |
| P1 | PCIe Root Port（Gen2 x4） | NVMe 转接（A.3） |
| J5 / J4 | FMC HPC0（全 LA 68 单端）/ HPC1（部分 LA） | VADJ 出厂 1.8V，插 3.3V 子卡前必须先改 |
| J6 | ARM 20-pin JTAG | 可接第三方探针 |
| SW13 / SW14–SW18 | 用户 DIP ×8 / 按键 ×5 | PL GPIO |
| SW20 / SW3 / SW4 | CPU_RESET（高有效）/ SRST / POR_B（低有效）按键 | 复位类 |
| SW5 | PROG_B 按键 | 触发 FPGA 重新加载比特流（**非复位**） |

---

*实测数据产出后回填 `docs/archive/RESULTS-WP0-template.md` 与计划 §5.2 / A.2 模板；引用数字按计划 §4.2-6 三色标注（实测/官方/估算）。SW6 口径依据 UG1182 v1.3 p19 Table 2-4；MemTotal 4GB 物理裁决依据 p24。*
