# ZCU102 SD 卡：官方格式与复现内容

日期：2026-12-03。范围：Qwen3-8B 主线（llama.cpp 跑 PS，PL 只做 decode 的
K-quant GEMV）。

## 0. 先看结论

- **官方格式**：MBR/DOS 分区表，**第一主分区**设为 bootable，格式 **FAT32**，
  `BOOT.BIN` 放在该分区**根目录**（不能在子目录）。官方 BootROM 只列了
  FAT16/32，未列 exFAT/NTFS；启动分区上限 32 GB。
- **不需要第二个 ext4 分区**：本仓库的 `image.ub` 是 FIT，内含内核、设备树和
  initramfs，属于官方说的“用 ramdisk 的系统，单个 FAT 启动分区就够”。
- **目标卡是 PL-only**：卡上只放 FPGA 后端的 `bin-fpga/`，不再放独立的 CPU 版
  `llama-cli`/`llama-server`/`llama-bench`/`llama-quantize`。`bin-fpga/` 里的二进制
  默认 `GGML_FPGA=1`，板脚本再设 `GGML_FPGA_STRICT=1`，PL 不可用时直接报错，不回落 CPU。
- **当前进度**：2026-12-04 已重建新 `BOOT.BIN`（28,475,760 B，MD5
  `a10251770e8a2a2a5d17dc6788bb9b3d`），内含新 FSBL（打开 HPC0/HPC1）和
  125 MHz 的 v5 GEMV 比特流；`clk_wiz_0` 改由 PS `pl_clk0` 供时钟。
  **尚未上板验证**，不要把它当成板测结论。
- **8B 模型能放**：Q2_K 为 3.28 GB，小于 FAT32 的单文件 4 GiB 上限；8B Q8_0
  为 8.71 GB，放不进 FAT32，不要在 8B 主线用 Q8_0。
- **卡容量**：优先 16 GB 或 32 GB。64 GB 是 SDXC，超出官方“SD 3.0/SDHC、启动
  分区 ≤32 GB”的验证口径；真要用，只建 32 GB 第一分区，剩余不分配。

卡根目录（FAT32 第一分区）：

```text
/
├─ BOOT.BIN                 # BootROM 读的启动镜像，必须在根目录
├─ image.ub                 # FIT：内核 + DTB + initramfs
├─ extlinux/extlinux.conf   # U-Boot 的启动脚本
├─ Qwen3-0.6B-Q4_K_M.gguf   # 冒烟
├─ Qwen3-4B-Instruct-2507-Q4_K_M.gguf  # 更高精度（Q4_K_M，2.50 GB）
├─ Qwen3-8B-Q2_K.gguf       # 更大参数（8B，3.28 GB，主线）
├─ board_qwen3_8b.sh        # 8B 上板脚本（PL-only）
└─ bin-fpga/                # 7 个 FPGA 后端件（无独立 CPU 版）
```

`BOOT.BIN` 是唯一“烧写”进启动流程的镜像；其余都是普通文件，直接拷进 FAT32
分区即可，不需要 dd 整卡镜像。官方教程的制卡口径是“格式化 FAT32 + 拷文件”，
不是把 `.img`/`.wic` 整盘写入（那是另一种 PetaLinux wic 流程，本仓库不产 `.wic`）。

## 1. 官方依据

| 文档 | 位置 | 能证明什么 | 关键原文 |
|---|---|---|---|
| UG1085 Zynq UltraScale+ TRM | 本地 `ug1085-zynq-ultrascale-trm.pdf` v1.8（2018-08-03）p237 | BootROM 的文件系统与位置 | “SD0/SD1: These boot modes support FAT 16/32 file systems…”; “For SD and eMMC boot modes, the boot image file should be at the root of first partition of the SD card (not inside any directory).” |
| AMD wiki《How to format SD card for SD boot》 | https://xilinx-wiki.atlassian.net/wiki/spaces/A/pages/18842385 | 分区表、分区标志、容量、单分区是否够 | “some Linux systems only require a single FAT-formatted boot partition (e.g. those that use a ramdisk)”; “the FAT partition … is used to hold the boot image (BOOT.BIN) and Linux image (image.ub or Image + .dtb)”; BootROM “FAT 16/32”, “Up to 32 GB boot partition sizes” |
| UG1137 MPSoC Software Developers Guide | v11.0（2019-12-05）p68–69 | SD 启动文件系统、SD1_LS | “The formatted SD card then contains the boot.bin, the kernel image, and the device tree file in the FAT32 partition; the root file system resides in the EXT 3 partition.” SD1_LS 启动引脚值 `0xE` |
| UG1209 MPSoC Embedded Design Tutorial | 2026.1 “Preparing the SD Card”；GitHub `Embedded-Design-Tutorials` 的 `8-boot-and-configuration.rst` | 实际要拷哪些文件、BIF 顺序 | GitHub 版：“Copy the BOOT.bin, image.ub, and boot.scr to the SD card.” 2026.1 页面只列 `BOOT.bin` + `image.ub`；并注明 PetaLinux SD 启动默认用 initramfs |
| UG1182 ZCU102 Evaluation Board UG | v1.6 p39–42、p111 | 卡座与拨码 | J100 为 SD1（MIO39–51），SD3.0/SDR104，经电平转换器，启动模式为 SD1_LS |

三点说明：

1. **UG1209 是“怎么做镜像”的教程，不是分区格式规范**。它默认你手里已经有一张
   可启动的 FAT32 卡，所以只写“把 BOOT.bin 和 image.ub 拷到 SD 卡”，没有写
   分区表、bootable 标志、32 GB 上限。格式问题以 UG1085 + AMD wiki 为准。
2. UG1209 明确说 **比特流要排在 TF-A 之前**（FSBL 会借用 TF-A 保留的 OCM 做
   比特流临时缓冲，排在后面会覆盖 TF-A）。新 BOOT.BIN 的 BIF 已按
   `FSBL → PMUFW → bitstream → BL31 → DTB → U-Boot` 排；`bootgen -read` 看到
   6 个 image，`llm_k.bit` 在 BL31 之前。
3. UG1137 那句“rootfs 在 EXT3”是通用双分区情形；本仓库的 `image.ub` 带
   initramfs，按 AMD wiki 的单 FAT 启动分区即可，不需要再建 ext4。

## 2. 为什么本仓库是“单 FAT32 + extlinux”

- `image.ub` 已经把内核、`system.dtb`、`rootfs.cpio.gz.u-boot` 打成一个 FIT；
  根文件系统在内存里，掉电即丢，持久层就是这张 FAT32 卡（板上挂 `/mnt/sd`）。
- 本仓库不用 `boot.scr`，用 `extlinux/extlinux.conf`（内容只有三行：
  `default zcu102`、`label zcu102`、`kernel /image.ub`）。U-Boot 的 distro boot
  会读它；缺了它 U-Boot 会滚到 pxe 然后停住（已实测）。不要同时放
  `boot.scr` 和 `extlinux.conf`，避免两套启动脚本打架。
- `BOOT.BIN` 必须放在第一分区根目录。放 `boot/` 子目录 BootROM 找不到。

## 3. 卡上文件清单

### 3.1 启动三件（每张卡都必须有）

| 文件 | 仓库来源 | 大小（B） | MD5 |
|---|---|---:|---|
| `BOOT.BIN` | `build/sdcard/BOOT.BIN` | 28,475,760 | `a10251770e8a2a2a5d17dc6788bb9b3d` |
| `image.ub` | `build/sdcard/image.ub` | 62,254,935 | `feed0633fdf58f6db5f7efd5e414c27c` |
| `extlinux/extlinux.conf` | `build/sdcard/extlinux/extlinux.conf` | 49 | `a99b84e2910b5f0d0c70647c495ad802` |

### 3.2 PL-only 档的模型与脚本

`pl` 档不再拷独立的 CPU 版 llama 组件；根目录只放模型和上板脚本：

| 文件 | 仓库来源 | 大小（B） | MD5 |
|---|---|---:|---|
| `Qwen3-0.6B-Q4_K_M.gguf` | `chipdoctor/models/` | 396,705,472 | `45349ac9dec6a388775cbd720be5f8df` |
| `Qwen3-4B-Instruct-2507-Q4_K_M.gguf` | `chipdoctor/models/` | 2,497,281,120 | `b0fb32ddfc96646b1f30a39349895a36`（更高精度，Q4_K_M） |
| `Qwen3-8B-Q2_K.gguf` | `build/qwen3-8b/dl/q2_k/` | 3,281,733,440 | `224cd1f2f578c7787ac73e4766e55d6f`；SHA256 `7226E0183D31DCA14D81C6F799ADA2944BE62160B8B7549A70254FBA4124A5CF`（更大参数，8B） |
| `board_qwen3_8b.sh` | `scripts/board_qwen3_8b.sh` | 3,415 | `420f8fb6957d5b0cd8faf875d83bdde9` |

`board_qwen3_8b.sh` 默认读 `/mnt/sd/Qwen3-8B-Q2_K.gguf`，所以模型放**根目录**，
不要放 `models/` 子目录（除非用 `MODEL=` 覆盖）。4B Q4_K_M 是更高精度选项，
8B Q2_K 是更大参数选项；跑 4B 时显式给
`MODEL=/mnt/sd/Qwen3-4B-Instruct-2507-Q4_K_M.gguf EXPECTED_SIZE=2497281120`。

### 3.3 PL 后端二进制（放在 `bin-fpga/`）

来自 `build/qwen3-8b/aarch64/bin/`，带 `GGML_FPGA` 后端，静态 aarch64，共 7 件。
`pl` 档把它们放到卡上的 `bin-fpga/`，根目录没有同名 CPU 版。

| 文件 | 大小（B） | MD5 |
|---|---:|---|
| `bin-fpga/llama-cli` | 30,821,576 | `835704ee4471d7cf375b261e96bc8fe7` |
| `bin-fpga/llama-server` | 30,631,648 | `16c729651c3c8c2e860179b08d238c23` |
| `bin-fpga/llama-bench` | 27,271,944 | `381e2c75a2a0e57d3dcdec482d24f376` |
| `bin-fpga/llama-completion` | 27,158,432 | `570b9a314b908b6fdbca6d9bbb86ed46` |
| `bin-fpga/llama-imatrix` | 27,188,136 | `6145e5e8be95454abf617e6ee704a0c4` |
| `bin-fpga/llama-perplexity` | 27,184,320 | `58212bffc0d9186e262880dd2086c098` |
| `bin-fpga/llama-quantize` | 23,316,704 | `9784c555efd346bbf68e9e9306fd7e9c` |

注意：

- `bin-fpga/llama-cli` 是板上 PL 入口，支持 `-st --simple-io`；`llama-server`
  也在 `bin-fpga/` 里，但首轮 bring-up 先用 `llama-cli`。
- 这些是 **FPGA 后端构建**，不是 CPU 基线；默认 `GGML_FPGA=1`。
  `GGML_FPGA=0` 只是调试时切回 CPU，`pl` 档不依赖它。
- 板脚本设 `GGML_FPGA_STRICT=1`：PL 路径不可用、步进检查失败或运行失败时直接
  报错，不会静默回落 CPU。首轮用 `GGML_FPGA_EXIT=C`，不需要预留 DDR 环；
  出口 A/B 才要 `GGML_FPGA_RING_PHYS`（保留 DDR 物理基址），等 `facts`/`physmap`
  结果再切。
- 7 个二进制都要经新 BOOT.BIN 的比特流和打开 HP 口的新 FSBL 才能走 PL；旧
  `build/sdcard/BOOT.BIN` 下不要用它们做“加速已就绪”的结论。

### 3.4 可选件

| 文件 | 来源 | 说明 |
|---|---|---|
| `Qwen3-8B-UD-IQ2_M.gguf` | `build/qwen3-8b/dl/iq2_m/` | 3,110,897,472 B；SHA256 `1DFD67F311A5A82F57ECC1763B54884066CCF1727C45CBE1A619F85AC96368B2`，Q2_K OOM 时的退路 |
| `qwen3_8b_bringup.tar.gz` | `scripts/qwen3_8b_bringup.sh pack` | 含 `qwen3_8b_cp_probe`、`qwen3_8b_single`、ABI 头、切片；当前 `build/qwen3-8b/bringup/` 还不存在，未打包 |
| `llm_k_probe.bit` | `build/export/llm_k_probe.bit` | 26,510,993 B；不是启动文件，只用于 JTAG 或 U-Boot `fpga load` 做带宽探针，不能替代 BOOT.BIN 里的最终比特流 |

### 3.5 容量账

| 组合 | 约计 |
|---|---:|
| `make_sd.sh pl`：启动三件 + 0.6B + 4B Q4_K_M + 8B Q2_K + 板脚本 + `bin-fpga/` 七件 | 6.46 GB |

16 GB 卡余量充足；32 GB 也可以。`smoke`/`q8b` 是带 CPU 组件的旧档位，PL-only
复现不要用。不要用 64 GB 卡去赌 SDXC 兼容性。

## 4. 制卡步骤（Windows）

### 4.1 先确认盘，别格错

```powershell
Get-Disk | Format-Table Number,FriendlyName,BusType,PartitionStyle,Size
Get-CimInstance Win32_DiskDrive | Format-Table Index,Model,InterfaceType,MediaType,Size
Get-PnpDevice -PresentOnly -Class SDHost
```

- 本次检查时主机只有两块盘：Disk 0 是三星 NVMe 系统盘；Disk 1 是
  `Mass Storage Device USB Device`（VID_14CD&PID_1212，59.45 GB，exFAT）。
  这个 **不能确认是 SD 卡**：可能是 USB 存储棒、IDE-SATA 桥，也可能是
  64 GB 卡插在 USB 读卡器里；**先不要格它**。
- 本次检查没有看到 `SDHost` 类设备；USB 读卡器不会出现在 `SDHost` 类里，
  所以必须靠物理标签/容量确认 `I:` 到底是什么。把要用的 SD 卡插进读卡器，
  确认新出现的盘号、`BusType` 和容量，再继续。

### 4.2 分区与格式化

以管理员身份打开 PowerShell，`diskpart`：

```text
diskpart
list disk
select disk N
clean
create partition primary
active
format fs=fat32 quick
assign letter=E
exit
```

- `N` 必须是 SD 卡；`clean` 会清空整张盘，执行前再用 `list disk` 核对容量。
- 16/32 GB 卡直接一个分区用满。64 GB 卡把 `create partition primary` 改成
  `create partition primary size=32768`（32 GB），剩余不分配；这是为了守住
  BootROM 的 32 GB 启动分区口径。
- 不要选 exFAT/NTFS。Windows 对大于 32 GB 的 FAT32 会拒绝，所以 64 GB 卡
  只能建 32 GB 分区或用第三方工具；不建议为此引入第三方工具。

### 4.3 拷启动件、PL 后端与 8B/4B

Git Bash：

```bash
bash scripts/make_sd.sh /e pl
```

`pl` 档拷 14 件：启动三件、0.6B、4B Q4_K_M、8B Q2_K、`board_qwen3_8b.sh`，
以及 `bin-fpga/` 七件。脚本逐件核对源 MD5、拷贝、再核对卡上 MD5；不拷任何独立
的 CPU 版 `llama-cli`/`server`/`bench`/`quantize`。

先预检、不写卡：

```bash
DRY_RUN=1 bash scripts/make_sd.sh /e pl
```

手工补件时，8B 模型从 `build/qwen3-8b/dl/q2_k/` 拷到根目录，4B 模型从
`chipdoctor/models/` 拷到根目录，后端七件从 `build/qwen3-8b/aarch64/bin/` 拷到
`bin-fpga/`；不要把后端版放到根目录。

### 4.4 卡上复核

```bash
md5sum /e/BOOT.BIN /e/image.ub /e/extlinux/extlinux.conf
md5sum /e/Qwen3-0.6B-Q4_K_M.gguf /e/Qwen3-4B-Instruct-2507-Q4_K_M.gguf /e/board_qwen3_8b.sh
md5sum /e/bin-fpga/*
sha256sum /e/Qwen3-8B-Q2_K.gguf
sync
```

对照第 3 节的表；`pl` 档共 14 件，`make_sd.sh` 末尾会打印完整对照表。
最后安全弹出。

## 5. 上板与运行

1. SW6：**仅 1 号 ON，2/3/4 OFF**（SD1_LS，UG1182 v1.6 Table 2-4）。
2. 卡插 J100；串口 J83（CP2108 port0，115200 8N1）；12V 接 J52，再开 SW1。
3. 登录 `root`（空密码），然后：

```sh
uname -m                                  # aarch64
head -2 /proc/meminfo                     # MemTotal ≈3.9 GB
mount -t vfat /dev/mmcblk0p1 /mnt/sd
md5sum /mnt/sd/BOOT.BIN /mnt/sd/image.ub
/mnt/sd/bin-fpga/llama-cli --version      # 应见 b1-f5027fb

cd /mnt/sd
GGML_FPGA=1 GGML_FPGA_STRICT=1 GGML_FPGA_EXIT=C \
  ./bin-fpga/llama-cli -m Qwen3-0.6B-Q4_K_M.gguf -p "请用一句话介绍你自己" \
  -n 128 -c 2048 -t 4 -st --simple-io

sh /mnt/sd/board_qwen3_8b.sh smoke
sh /mnt/sd/board_qwen3_8b.sh quick
```

8B 单次命令（脚本内部同款）：

```sh
GGML_FPGA=1 GGML_FPGA_STRICT=1 GGML_FPGA_EXIT=C \
  ./bin-fpga/llama-cli -m Qwen3-8B-Q2_K.gguf -p "用一句话介绍你自己。" -n 32 \
  -c 2048 -t 4 -b 128 -ub 128 -ctk q8_0 -ctv q8_0 -st --simple-io
```

4B 更高精度（覆盖默认模型和大小校验）：

```sh
MODEL=/mnt/sd/Qwen3-4B-Instruct-2507-Q4_K_M.gguf EXPECTED_SIZE=2497281120 \
  GGML_FPGA=1 GGML_FPGA_STRICT=1 GGML_FPGA_EXIT=C \
  sh /mnt/sd/board_qwen3_8b.sh quick
```

进入 `bin-fpga/` 后的等价写法：

```sh
cd /mnt/sd/bin-fpga
GGML_FPGA=1 GGML_FPGA_STRICT=1 GGML_FPGA_EXIT=C \
  ./llama-cli -m ../Qwen3-8B-Q2_K.gguf -p "用一句话介绍你自己。" \
  -n 32 -c 2048 -t 4 -b 128 -ub 128 -ctk q8_0 -ctv q8_0 -st --simple-io
```

首轮用 `GGML_FPGA_EXIT=C`，不需要 `GGML_FPGA_RING_PHYS`；等 `facts`/`physmap`
确认保留 DDR 环后，再切出口 A/B 并显式给物理基址。`GGML_FPGA_STRICT=1` 下
PL 不可用会直接报错，不会回落到 CPU。

## 6. 复现边界（重要）

| 目标 | 现在能否 | 缺什么 |
|---|---|---|
| PS 纯 CPU 0.6B / 8B（仅对照） | 可以，等板卡 | 卡上 `bin-fpga/llama-cli` 设 `GGML_FPGA=0`；或另拷 `aarch64-master/` 的 CPU 件 |
| 4B Q4_K_M 更高精度 | 可以（卡上已含） | 2.50 GB < 4 GiB；PL 核支持 Q4_K/Q6_K；新 BOOT.BIN 已生成，待板测 |
| PL 带宽探针 | 可尝试，不保证 | `llm_k_probe.bit` 可经 JTAG/U-Boot `fpga load`；新 BOOT.BIN 已打开 HP 口 |
| PL v5 K-quant GEMV | **启动件已齐，待上板验证** | IP 已导出；最终 `llm_k.bit` 125 MHz（WNS +1.0169 ns）；新 FSBL 已构建；新 `BOOT.BIN` 已写入卡 |
| 8B Q8_0 | 不行（FAT32） | 8.71 GB > 4 GiB 单文件上限；换分片/ext4 方案，8B 主线不需要 |

当前 `build/sdcard/BOOT.BIN` 已用 `bootgen -arch zynqmp -read` 核验：`total_images=6`，
顺序为 FSBL → `llm_k.bit` → BL31（两段）→ `system.dtb` → U-Boot；FSBL 头
`fsbl_exec=0xfffc0000`、`fsbl_length=0x1ed48`（126,280 B）。新 FSBL ELF 593,512 B
（SHA256 `8337aff2…bf818`），旧 PMUFW 521,412 B 继续使用。

旧 2026-10-05 件（历史对照，`bootgen -dump`）：

| 分区 | 大小（B） | SHA256 前 8 位 |
|---|---:|---|
| FSBL | 126,280 | `c140d074` |
| BL31（两段） | 36,864 / 13,536 | `5b374fef` / `fcdfdf17` |
| U-Boot | 1,607,152 | `1ba047e5` |
| system.dtb | 40,812 | `655a95d5` |
| system.bit | 26,510,780 | `98519534` |

上表是 2026-10-05 旧件，仅作历史对照；它含清理前的 hw_health 比特流，PS 没
打开 HP 口。当前新件已换成 v5 GEMV + 新 FSBL，但仍需上板验证。

## 7. 参考

- UG1085 v1.8（本地 `ug1085-zynq-ultrascale-trm.pdf`），Chapter 11 “Boot and
  Configuration”，p237。
- AMD wiki: <https://xilinx-wiki.atlassian.net/wiki/spaces/A/pages/18842385>
- UG1137 v11.0 “SD Boot Mode”，p68–69。
- UG1209 2026.1 “Preparing the SD Card”:
  <https://docs.amd.com/r/en-US/ug1209-embedded-design-tutorial/Preparing-the-SD-Card>
- UG1209 GitHub 源（含 `boot.scr` 与 BIF 顺序说明）:
  <https://github.com/Xilinx/Embedded-Design-Tutorials/blob/master/docs/Getting_Started/ZynqMPSoC-EDT/8-boot-and-configuration.rst>
- UG1182 v1.6（本地 `docs/ug1182-zcu102-eval-bd.pdf`）p39–42、p111。
