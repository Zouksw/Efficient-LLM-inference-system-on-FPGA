# ZCU102 操作系统简要说明（2026）

> 面向没参与前期调试的成员：这块板跑的是什么系统、怎么启动、怎么连、怎么登录、怎么跑推理，一页说清。
> 标注规范（仓库三色口径）：🟢＝实测/命令级证据（2026-10-27 起，本次修订新增证据至 10-29）；📖＝官方/仓库文档；🟡＝估算/推断。
> 制卡、拨码、测量全流程见《ZCU102 上板操作手册》（`docs/archive/zcu102-board-bringup-guide.md`，下称「手册」）。
> **手册三处旧口径尚未回填，读手册前先记住，一律以本文为准**：① §4 写「密码 root」→ 实为**空密码**；
> ② §1.1 的 image.ub 校验值（62,254,567 B / `2d778420…`）→ 现行网络版（62,254,935 B / `feed0633…`）；
> ③ §2.2 手工拷卡步骤漏 `extlinux/extlinux.conf`（缺它不启动，见本文 §2 / §6 A）。

## 1. 系统是什么

- **硬件**：ZCU102 评估板，主芯片 XCZU9EG——PS 侧 4×Cortex-A53（ARMv8, 64 位）＋4GB DDR4 📖（UG1182 v1.3，本地 `docs/ug1182-zcu102-eval-bd.pdf`）。
- **软件**：自建 PetaLinux(Yocto) 构建的 aarch64 Linux（非厂商出厂镜像）。推理栈是 llama.cpp master `f5027fb`（2026-10-23 交叉构建；四件均 `file` 判定 statically linked 📖 `chipdoctor/deploy/out/aarch64-master/BUILD-INFO.md`）的静态四件（llama-cli / llama-server / llama-bench / llama-quantize）＋ 8 个 Qwen 家族 GGUF 模型，全部放在 SD 卡上。
- **最重要的特性**：根文件系统是 **initramfs**——整个系统在内存中运行，**掉电/重启即丢**：`passwd` 改密、改 `/etc`、在 `/root` 下放文件，重启全部消失。唯一持久层是 **SD 卡 FAT32 单分区**（板上挂载点 `/mnt/sd`）：要保留的东西放这里。
- **网络已配置**（2026-11-12 起 🟢）：`end0` 直连主机（主机侧 192.168.137.1/24），固定 MAC `00:0a:35:00:1e:53`，systemd-networkd 开机自配静态 IP `192.168.137.50/24`（MAC 固化在设备树、IP 固化在 rootfs，重启不丢）；千兆实测通（板↔主机 ping 1–2ms，sshd 22 端口监听）。此前双向全错帧的根因＝TI DP83867 PHY 驱动因设备树无 PHY 节点而 probe 失败（兜底绑 Generic PHY，RGMII 延迟无人编程），修复＝DT 补 mdio/phy 节点重出镜像。数据进出从此可走 ssh/scp；SD 卡仍是大文件（GB 级模型）首选通道。

## 2. 启动过程与启动文件

```
上电 → BootROM 从 SD 卡加载 BOOT.BIN（FSBL＋PMU 固件＋U-Boot 2025.x）
     → U-Boot distro boot 读 extlinux/extlinux.conf（三行引导项）
     → bootm 加载 image.ub（FIT 格式：Linux 内核＋设备树＋initramfs 打包为一件）
     → 内核启动，initramfs 作根文件系统 → 串口出现登录提示
```

- 引导项全文（卡上 `extlinux/extlinux.conf`，49 B，🟢仓库源件逐字节核验）：

```
default zcu102
label zcu102
    kernel /image.ub
```

- 🟢实测：卡上**没有** `extlinux/extlinux.conf` 时，U-Boot 依次滚落 mmc/usb/dhcp/pxe，最终卡在 pxelinux 报错，永远到不了登录界面。换卡/重格必复现——制卡一律用 `bash scripts/make_sd.sh <盘符> <档位>`（各档位都含该件；档位取值与容量见 §7）。
- 启动模式开关 SW6：**仅 1 号拨码 ON**（2/3/4 全 OFF）📖（UG1182 p19 Table 2-4）；拨错则上电无输出。
- U-Boot 由 WSL 侧 PetaLinux 2026.1 工程打包进 BOOT.BIN（手册 §10.2 📖）；「2025.x」为 2026-10-27 调试口径，确切版本号待板端启动打印抄录回填 🟡。
- 启动三件在仓库 `build/sdcard/`：`BOOT.BIN`、`image.ub`、`extlinux/extlinux.conf`。

## 3. 连接控制台

- 接 **J83** micro-USB（四路 USB-UART 桥 Silicon Labs CP2108）。📖 UG1182 p60：port0＝UART0(ttyPS0)＝主控制台，port1–3 为 UART1 / PL-UART / 系统控制器。**控制台取 Interface 0 对应的 COM 口**。
- ⚠️ 别插 J2：那是 FTDI FT232H **纯 JTAG** 口，没有串口 🟢实测——插 J2 永远黑屏；J2 仅供 Vivado JTAG 调试/救砖。
- 主机先装 Silicon Labs CP210x 驱动 **≥6.7** 📖（UG1182 p60 原文要求；本机装后枚举 Interface 0–3 → COM9–COM12，控制台＝COM9 🟢）。换电脑时以设备管理器里 Interface 0 的实际 COM 号为准。
- 终端：putty（仓库已备 `tools/putty.exe`），连接类型 Serial / 该 COM 口 / **115200, 8N1** 🟢；黑屏按一次回车。中文显示乱码时，查 putty Window→Translation→Remote character set 是否为 UTF-8。

## 4. 登录与密码

- **用户名 `root`，密码留空，直接回车。** 🟢镜像侧核验：`/etc/shadow` 的 root 行为 `root::`（复现命令：`uv run --project hls4ml python tools/extract_shadow_from_fit.py build/sdcard/image.ub "root::"`，退出码 0＝PASS）。
- 前提：卡上 `image.ub` 为 **网络版**（md5 `feed0633fdf58f6db5f7efd5e414c27c`，2026-11-12 起；含 debug-tweaks，root 仍空密码）。仓库 `build/sdcard/image.ub` 已是该版 🟢（2026-11-12 制卡逐件 md5 复核一致）。
- 旧版镜像（md5 `2d778420c7f38866340fe24826fe9442`）root 为**锁定态**（shadow 行 `root:*`），**输任何密码都登不进** 🟢实测＋镜像侧核验——不是「忘了密码」，是镜像本身锁了。
- 手册 §4 写「账号 root 密码 root」有误：**勘误待回填**，实际为空密码。
- ⚠️ 如实标注：实体 SD 卡截至 2026-10-27 疑仍为旧版（待卡回主机复核），新版部署前的板端空密码登录复验也未做——首次上板若登不进，按 §6 症状 C 处置。
- **安全注意（信任边界＝「物理接触即 root」，分两面）**：
  - **物理面**：串口线插上即 root（空密码）；打断 U-Boot 即裸 root shell（§6 D）——后者**换任何密码都拦不住**（引导参数可任意改）。共享实验台上任何摸到板子或串口线的人就是 root，板卡保管按此对待。
  - **远程面（🟢2026-11-12 网络打通后实测）**：网络已通且 sshd 随启动监听（主机测 22 端口 TcpTestSucceeded=True），`PermitRootLogin yes`＋`PermitEmptyPasswords yes`（debug-tweaks 注入）——**远程 root 空密码登录当前真实可达**。眼下仅因网线直连自己主机而无第三方暴露；**接交换机/实验室网络前必须先重出加固镜像**（方法见附录）。
  - **扩展暴露面前置条件**：接入更大网络（交换机/实验室网）前必须先重出加固镜像——root 设密码＋摘 debug-tweaks **必须同轮做**（只摘不设＝root 锁定，复现 10 月事故；方法见附录）；并评估 llama-server 暴露面（默认只绑 127.0.0.1，`--host 0.0.0.0` 才对外；服务无内建鉴权 🟡未实测——主机侧走 `ssh -L 9931:127.0.0.1:9931 root@192.168.137.50` 隧道可免开 0.0.0.0）。

## 5. 上手：挂 SD 卡、跑推理

> 本节命令为**待验证剧本** 🟡：口径来自 2026-10-27 调试会话的实测记录（当时经 §6 D 裸 shell 路径在板上实跑过 llama 工具）；「正常启动→挂卡→推理」端到端复验待新版镜像部署后与 §4 登录复验同批进行。

```bash
mount | grep mmc                      # 先查：SD 是否已自动挂载（是否自动挂载板端未实测 🟡）
mkdir -p /mnt/sd                      # 挂载点若未预建则先建
mount -t vfat /dev/mmcblk0p1 /mnt/sd  # 未自动挂载时手动挂；已挂会报 already mounted，忽略即可
chmod +x /mnt/sd/llama-*              # 保险项：FAT32 不保留权限位，vfat 默认挂载一般已可执行；
                                      # 报 Permission denied 再执行（板端行为未实测 🟡）

cd /mnt/sd
./llama-cli -m Qwen3-0.6B-Q4_K_M.gguf -p "请用一句话介绍你自己" \
    -n 128 -c 2048 -t 4 -st --simple-io
```

- 参数速注 🟢（llama.cpp 源码文档）：`-n 128`＝最多生成 128 token；`-c 2048`＝上下文长度；`-t 4`＝4 线程（＝A53 核数）；`-st`＝单轮即答、不进交互（`tools/cli/README.md:158`）；`--simple-io`＝简化 IO，适配串口等受限终端（`tools/cli/README.md:184`）。
- ⚠️ **必须显式 `-c`**：Qwen3 原生上下文 40960 🟢（GGUF 元数据实测），不带 `-c` 会按原生值分配 KV 缓存——f16 KV ≈ 112 KiB/token（Qwen3-0.6B，计划表格口径）× 40960 ≈ **4.4 GiB** 🟡估算 → 4GB 板直接 OOM。所有命令都显式给 `-c`。
- `llama-server` 默认端口 **9931** 是上游 master `f5027fb` 自身口径 🟢（源码 `tools/server/README.md:194`「default: 9931」）；默认只绑 127.0.0.1，对外须 `--host 0.0.0.0`。HTTPS 禁用为构建期决定（WSL 侧未装 OpenSSL，HTTP 不受影响 📖 BUILD-INFO.md）。依赖网络，现已可用（🟢2026-11-12 网络打通）。
- **数据保全**：写进 `/mnt/sd` 的东西断电前先 `sync`（稳妥可再 `umount /mnt/sd`）；收工流程＝`sync` → `poweroff` → 等串口打印停 → 关电源开关再拔卡拔线 📖（手册 §6.5）。**带写直接掉电可能写坏卡上 extlinux.conf，把板送回 §6 症状 A**。取回数据：`sync`/`umount` 后拔卡插回 Windows 直读 FAT32 拷出。

## 6. 常见故障排查

**A. 启动滚到 pxelinux 报错，到不了登录界面**
卡上缺 `extlinux/extlinux.conf` 🟢实测。处置：卡回主机，`bash scripts/make_sd.sh <盘符> <档位>` 重拷（脚本各档位都含它，拷前/拷后逐件 md5 复核）。

**B. 串口完全无输出**
判据 🟡（经验估算，本板启动时序未实测）：上电数秒内应见 U-Boot 打印，黑屏超过约 30 秒即可排查、不必久等。按序查：① 插的是 J83 不是 J2（J2 纯 JTAG 无串口 🟢）；② 设备管理器有无 Interface 0 的 COM 口——无则先装 CP210x 驱动 ≥6.7；③ SW6 仅 1 号 ON。

**C. 有登录提示，但 root 输什么密码都进不去**
卡上 `image.ub` 是旧版（root 锁定）🟢。处置：卡回主机 `md5sum` 对 §7 表——`feed0633…`＝现行网络版（空密码），其余一律视为待换件；用 `make_sd.sh` 重拷 image.ub。手册 §4 密码口径勘误待回填。

**D. 逃生通道：打断 U-Boot 进裸 shell（系统起不来/要改启动参数时）**
上电瞬间在串口狂按任意键打断 U-Boot，依次执行：

```
setenv bootargs 'console=ttyPS0,115200 rdinit=/bin/sh'
fatload mmc 0:1 0x10000000 image.ub
bootm 0x10000000
```

得到的是**裸 shell**（`/proc` `/sys` `/dev` 都没挂、lo 没起），先依次执行四行 bootstrap 🟢实测：

```bash
mount -t proc proc /proc
mount -t sysfs sys /sys
mount -t devtmpfs devtmpfs /dev
ip link set lo up     # 🟢实测：lo 不起，llama 系工具报 couldn't bind HTTP server socket
```

挂卡：`mount -t vfat /dev/mmcblk0p1 /mnt/sd`（依赖上面 devtmpfs 已挂）。裸 shell 里的改动同样掉电即失。

## 7. SD 卡文件清单、档位与校验

`make_sd.sh` 第二个参数＝档位，合法取值与容量要求（含件大小为 2026-11-12 口径 🟢：image.ub 换网络版后重算，其余沿用 2026-10-29 源文件 stat 实测；建议卡容量为手册 §2.1 口径 📖）：

| 档位（命令行写法） | 含件 | 实测大小 | 建议卡 |
|---|---|---|---|
| `冒烟` 或 `smoke` | 启动三件＋cli/server＋0.6B，共 6 件 | 527,091,472 B ≈ 0.53 GB | ≥1GB（建议 2GB+） |
| `p1` | 上行＋bench/quantize＋P1 四模型，共 11 件 | 3,265,099,976 B ≈ 3.27 GB | 8GB |
| `p1p2` | 上行＋P2 两模型（4B/3B），共 13 件 | 7,867,313,864 B ≈ 7.87 GB | 16GB（默认口径） |
| `全量` 或 `all` | 上行＋Q5/Q8 两模型，共 15 件 | 8,951,176,232 B ≈ 8.95 GB（8.34 GiB） | 16GB |

源件三处：启动件 `build/sdcard/`、二进制 `chipdoctor/deploy/out/aarch64-master/`、模型 `chipdoctor/models/`。下表 15 件 md5 均为 2026-10-29 仓库源实测 🟢，与 `scripts/make_sd.sh` 内嵌期望表逐字一致（该表为权威口径）。

| 卡上路径 | 大小 (B) | md5 | 用途与档位 |
|---|---|---|---|
| BOOT.BIN | 28,475,568 | `99e90c7773c363f725619c88a2bd9d69` | 启动第一级（FSBL＋PMU 固件＋U-Boot），各档必备 |
| image.ub | 62,254,935 | `feed0633fdf58f6db5f7efd5e414c27c` | 内核＋设备树＋rootfs（网络版：固定 MAC＋DP83867 节点＋静态 IP；含 debug-tweaks，root 空密码），各档必备 |
| extlinux/extlinux.conf | 49 | `a99b84e2910b5f0d0c70647c495ad802` | U-Boot 引导项（缺它卡 pxe），各档必备 |
| llama-cli | 19,892,872 | `abdd9bb1d41e32b4b80a61fc8b24eb86` | 交互推理 CLI，各档必备 |
| llama-server | 19,762,576 | `eae9302aa5755ebba384ed1971a783ba` | HTTP 推理服务（端口 9931），各档必备 |
| llama-bench | 12,968,920 | `e6c9663a3b74187e28b356f7d5bdcd69` | 吞吐基准，p1 档起 |
| llama-quantize | 8,909,344 | `cbf4459fb1e39fb8b5540266a9f1eaaa` | GGUF 重量化，p1 档起 |
| Qwen3-0.6B-Q4_K_M.gguf | 396,705,472 | `45349ac9dec6a388775cbd720be5f8df` | 首测/冒烟模型，各档必备 |
| Qwen3-0.6B-Q5_K_M.gguf | 444,415,680 | `4d5e032254295a0c307e4f213725fe09` | 量化对比件，仅全量档 |
| Qwen3-0.6B-Q8_0.gguf | 639,446,688 | `fcd6e70c809c010b283b3f6b4ecc91fe` | 量化对比件，仅全量档 |
| Qwen3-1.7B-Q4_K_M.gguf | 1,107,409,472 | `dc4836c71a28a136d2a5b782b8465b6f` | 主力模型，p1 档起 |
| Qwen3-4B-Instruct-2507-Q4_K_M.gguf | 2,497,281,120 | `b0fb32ddfc96646b1f30a39349895a36` | 上界探针，p1p2 档起（必须 `-c`≤2048） |
| qwen2.5-0.5b-instruct-q4_k_m.gguf | 491,400,032 | `a24e22d4ea0d9a6b3efd57936ecb127b` | 主力模型，p1 档起 |
| qwen2.5-1.5b-instruct-q4_k_m.gguf | 1,117,320,736 | `8e5111fdbc5c150920d368ff802c4b5a` | 主力模型，p1 档起 |
| qwen2.5-3b-instruct-q4_k_m.gguf | 2,104,932,768 | `45fc4fbbb4e49a4da2d68fd372d1e6b5` | 上界探针，p1p2 档起 |

- 校验：制卡用 `make_sd.sh`（拷前/拷后自动逐件 md5 复核）；板上对照 `md5sum /mnt/sd/<文件>` 与上表。
- ⚠️ `build/sdcard/` 里的 `.bak` 是历史留档（见附录），**不要拷卡**。（手册 §1.1/§2.2 的旧口径见导言勘误清单。）

## 附录：密码与镜像的保留机制

- 空密码不是「哪个镜像碰巧没设密码」，而是 Yocto **debug-tweaks** 特性，写在 WSL 构建源 `~/plnx/zcu102_llm/project-spec/meta-user/conf/petalinuxbsp.conf` 第 8 行：`EXTRA_IMAGE_FEATURES:append = " debug-tweaks"` 🟢（2026-10-29 grep 复验在位）。只要这行在，**重出镜像仍是空密码**——不存在「重新构建完突然要密码」的意外。
- 在板上 `passwd` 改密只改内存（initramfs），**重启即回到空密码**；要持久改密码须改构建配置重出 image.ub。
- **2026-11-12 网络版重出**（构建源三处，均在 WSL `~/plnx/zcu102_llm/project-spec/`）：① `meta-user/recipes-bsp/device-tree/files/system-user.dtsi` 补 gem3 的 mdio/phy 节点（`ethernet-phy-id2000.a231`＝TI DP83867，无节点则驱动 probe 返回 -ENODEV、兜底 Generic PHY、RGMII 延迟无人编程→双向全错帧）＋固定 `local-mac-address`；② `rootfs-overlay/etc/systemd/network/10-end0.network` 静态 IP（networkd 镜像内本已启用，此前缺的只是配置文件）；③ `meta-user/recipes-core/images/petalinux-image-minimal.bbappend` 注入 overlay（2026.1 的 configs/config 已无 ROOTFS_OVERLAY_PATH 符号，注意镜像 recipe 名是 petalinux-image-minimal 非 petalinux-user-image）。镜像侧核验：`python3 tools/verify_net_image.py build/sdcard/image.ub` → PASS 🟢。
- `build/sdcard/` 镜像沿革（按时间序）：

| 文件 | md5 | 状态 |
|---|---|---|
| image.ub.wp0-nopython3-20261005.bak | `bfdca579ba1705f021027778b450b57d`（44,589,055 B） | 最早版（无 python3），留档不拷卡 |
| image.ub.root-locked-20261026.bak | `2d778420c7f38866340fe24826fe9442`（62,254,567 B） | 补 python3、root 锁定，留档不拷卡 |
| image.ub.nonet-20261027.bak | `5db1f54f3817c3f5af90ebda370c1d80`（62,254,727 B） | debug-tweaks 空密码、无网络配置，留档不拷卡 |
| **image.ub（现行）** | `feed0633fdf58f6db5f7efd5e414c27c`（62,254,935 B） | 网络版（2026-11-12）：固定 MAC＋DP83867 节点＋networkd 静态 IP；含 debug-tweaks、root 空密码，拷卡用这件 |

（四件 md5：前三件为 2026-10-29 实测 🟢，现行件为 2026-11-12 实测 🟢。）

- 构建环境（WSL Ubuntu-22.04＋PetaLinux 2026.1）与重出流程见手册 §10。

---

*实测口径 2026-10-27/10-29，网络配置与打通实测 2026-11-12；剩余待办：接交换机前的加固重出（root 设密码＋摘 debug-tweaks，两步同轮）。引用数字按仓库三色标注规范。*
