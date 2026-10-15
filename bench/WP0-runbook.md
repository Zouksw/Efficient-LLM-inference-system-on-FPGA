# WP0 上板实验手册（ZCU102 首次上板 + 基线测量）

> 目标：板卡启动进 Linux → 跑通 Qwen3-0.6B → 完成 WP0 四项测量中的 1/2/4 →
> 回填 roofline 校准表。第 3 项（S_AXI_HP 口裸带宽）需 M1 DMA 设计，本次不做。
> 预计全程 60–90 分钟（含拷卡 10 分钟）。

## 0. 发车前检查（本机已确认 ✅ 2026-10-15）

| 项 | 状态 |
|----|------|
| BOOT.BIN（28MB）| ✅ `build/sdcard/`，MD5 `99e90c7773c363f725619c88a2bd9d69` |
| image.ub（43MB）| ✅ `build/sdcard/`，MD5 `bfdca579ba1705f021027778b450b57d` |
| llama-cli / llama-server（16MB×2）| ✅ aarch64 ELF，MD5 `bcc7…46cb` / `e1da…3fb7` |
| 模型 Qwen3-0.6B-Q4_K_M.gguf（378MB）| ✅ `chipdoctor/models/` |
| ⚠️ 已知风险 | llama 二进制为**动态链接**（需板上 glibc ≥2.35 + libstdc++），见第 4 步自检与第 10 步应急 |

需自备：microSD 卡（≥1GB，建议 2GB+）+ 读卡器、micro-USB 数据线（接板 J2）、
串口终端（Windows 无自带，**putty.exe 单文件免安装**即可）、网线（可选，scp 用）。

## 1. 制作启动卡（Windows 上操作）

1. SD 卡用读卡器插电脑，格成 **FAT32**（单分区）；
2. 拷入 **5 个文件**到根目录：

   | 源路径 | 卡上文件名 |
   |---|---|
   | `F:\FPGA\build\sdcard\BOOT.BIN` | BOOT.BIN |
   | `F:\FPGA\build\sdcard\image.ub` | image.ub |
   | `F:\FPGA\chipdoctor\deploy\out\aarch64\llama-cli` | llama-cli |
   | `F:\FPGA\chipdoctor\deploy\out\aarch64\llama-server` | llama-server |
   | `F:\FPGA\chipdoctor\models\Qwen3-0.6B-Q4_K_M.gguf` | Qwen3-0.6B-Q4_K_M.gguf |

3. 弹出前右键属性核对总大小 ≈ **500MB**；拷贝 378MB 模型约 2–5 分钟（别急）。

> 说明：BOOT.BIN 里含清理前平台的休眠 IP（hw_health），不影响任何功能。

## 2. 连线与启动模式

1. **串口/JTAG**：micro-USB 线接板上 **J2（USB-JTAG/UART 二合一，靠 SD 卡槽侧）**，另一端接电脑；
2. **电源**：接 12V 适配器，先不开电源开关；
3. **启动模式 SW6**（拨码开关，4 位）设为 **SD 卡启动**：
   **SW6 的 1 号脚 OFF，2/3/4 号脚 ON**；拨完对照 SW6 旁丝印表的 SD 行复核。
   （JTAG 模式=全 OFF，仅救砖用）；
4. SD 卡插卡槽，上电（电源开关/按钮）。

## 3. 串口登录

1. 设备管理器 → "端口(COM 和 LPT)" 找到新出现的 **USB Serial Port (COMx)**；
2. 打开 putty：连接类型 Serial，Serial line=`COMx`，Speed=`115200`，Open；
3. 若黑屏：按一次回车；仍黑屏 → 见第 10 步排查；
4. 出现登录提示后：账号 `root`，密码 `root`；
5. 首个自检：

   ```bash
   uname -m          # 期望输出 aarch64
   cat /proc/meminfo | head -2    # 看 MemTotal（应 ~2GB 量级）
   ```

## 4. 挂载 SD 分区 + llama 依赖自检

```bash
# 1) 挂载（多数 BSP 会自动挂到 /run/media/mmcblk0p1）
mount | grep mmc                      # 已挂载则记下路径
mkdir -p /mnt/sd && mount /dev/mmcblk0p1 /mnt/sd   # 未挂载时手动挂
ls /mnt/sd                            # 应看到 5 个文件

# 2) 校验启动文件完整性（可选但推荐）
md5sum /mnt/sd/BOOT.BIN /mnt/sd/image.ub

# 3) llama 依赖自检（⚠️ 关键一步）
chmod +x /mnt/sd/llama-cli /mnt/sd/llama-server
/mnt/sd/llama-cli --version
```

- `--version` 正常打印 → 直接进第 5 步；
- 报 `not found` / `No such file or directory`（文件明明在）→ 缺动态链接器或库，
  按第 10 步 T3 处理；
- 板上 `md5sum` 与第 0 步表格不符 → 重拷对应文件。

## 5. WP0-1：llama-cli CPU 基线（核心测量）

三组上下文各跑一次，**每次记三行计时输出**：

```bash
cd /mnt/sd
./llama-cli -m Qwen3-0.6B-Q4_K_M.gguf -p "请用一句话介绍你自己" -n 128 -c 128
./llama-cli -m Qwen3-0.6B-Q4_K_M.gguf -p "请用一句话介绍你自己" -n 128 -c 1024
./llama-cli -m Qwen3-0.6B-Q4_K_M.gguf -p "请用一句话介绍你自己" -n 128 -c 2048
```

输出末尾 `llama_print_timings` 怎么读：

| 输出行 | 对应指标 |
|---|---|
| `prompt eval time … (X tok/s)` | **prefill 速度**（首 token 延迟≈该行总 ms） |
| `eval time … (Y tok/s)` | **decode 速度**（WP0 核心数） |
| `total time` | 全程 |

把每组 X/Y/首 token 延迟填进 `bench/RESULTS-WP0.md`。
预期量级：decode 2–8 tok/s（roofline 预估），跑出别的数更有价值。

## 6. WP0-2：DDR 实测带宽（tmpfs 法，粗测）

> 原理：tmpfs 本身就在 DDR 里，dd 经内核页读写 DDR。测的是内核路径带宽，
> 比裸带宽低 20–40%，只用于校准 roofline 量级（精确值 M1 阶段用 DMA 回环测）。

```bash
dd if=/dev/zero of=/dev/shm/t bs=1M count=512      # 写：看末尾 MB/s
echo 3 > /proc/sys/vm/drop_caches
dd if=/dev/shm/t of=/dev/null bs=1M                # 读：看末尾 MB/s
rm /dev/shm/t
```

若 `/dev/shm` 不存在：`mkdir -p /dev/shm && mount -t tmpfs none /dev/shm`。
记录两个 MB/s（写、读）。

## 7. WP0-4：XADC 温度/电压（空闲 vs 满载）

```bash
# 探测 XADC 节点（PetaLinux 一般注册为 iio 设备）
find /sys -name "*xadc*" -o -name "*XAdc*" 2>/dev/null
ls /sys/bus/iio/devices/ 2>/dev/null
# 常见路径（以实际探测为准）：
cat /sys/bus/iio/devices/iio:device*/in_temp0_raw        # 温度原始值
cat /sys/bus/iio/devices/iio:device*/in_voltage*_raw     # 各路电压
cat /sys/bus/iio/devices/iio:device*/in_*_scale 2>/dev/null  # 换算系数
```

流程：**空闲读一次** → 跑第 5 步任一组长生成（`-n 256`）→ **结束后立即再读一次**。
没有 iio 节点就跳过，功耗精确测量留给 M4（Vitis 系统控制器/xsdb 方案）。

## 8. roofline 校准计算（拿到数后现场算）

```
每 token 权重读取量 ≈ 0.379 GB（Q4_K_M 378MB）
tok/s 上限 = 实测 DDR 带宽(GB/s) ÷ 0.379
CPU 效率   = 实测 decode tok/s ÷ tok/s 上限
加速空间   = tok/s 上限 ÷ 实测 decode tok/s
```

例：若 DDR 实测 6 GB/s → 上限 15.8 tok/s；实测 decode 4 tok/s → CPU 效率 25%、
加速空间 4×。把这四个数填进 RESULTS-WP0.md 的结论表——这就是 M1/M2 的立项依据。

## 9. 收工

1. 全部数据先抄录/拍照，回电脑后回填 `bench/RESULTS-WP0.md`；
2. 板上 `sync` → `poweroff`，等串口打印停 → 关电源开关再拔线拔卡；
3. 模型文件在卡上不动，下次实验免拷。

## 10. 故障排查

| # | 症状 | 处置 |
|---|------|------|
| T1 | 上电无任何串口输出 | 换 COM 口/按回车；确认接的是 **J2** 而非 J83；SW6 全 OFF（JTAG 模式）下重上电看有无 FSBL 报错输出 |
| T2 | 反复重启/卡在 `NOTICE:  BL31` | SD 卡未格成 FAT32 或 BOOT.BIN 不在根目录；重做第 1 步，核对 MD5 |
| T3 | `llama-cli: not found`（文件存在） | 动态链接缺库。应急：回电脑从 WSL 拷库到卡上 `lib/` 目录：<br>`wsl cp /usr/aarch64-linux-gnu/lib/libstdc++.so.6* /mnt/f/...`（无则 `sudo apt install libstdc++-12-dev-arm64-cross`）<br>板上：`export LD_LIBRARY_PATH=/mnt/sd/lib` 后重试。仍失败→回电脑加 `-DCMAKE_EXE_LINKER_FLAGS=-static` 重编译（约 10 分钟） |
| T4 | `Kernel panic - not syncing: VFS` | image.ub 损坏（对比 MD5）；或卡上分区表异常，重新格式化单分区 |
| T5 | llama 输出乱码/崩溃 | 多半是 OOM：`dmesg | tail`，改小 `-c 1024`；确认 MemTotal ≥1.5GB |
| T6 | 没有 IP（想 scp） | `udhcpc` 手动要地址；或插网线看 `ip addr`；不影响主线（主线用 SD 卡上的文件） |
| T7 | 想看启动日志回头排查 | 串口翻页有限，`dmesg | more` 看内核日志 |

## 附：成功标准（对应 stage0 验收）

- [ ] 串口进 shell，`uname -m` = aarch64
- [ ] llama-cli 中文问答正常
- [ ] 三组 ctx 的 prefill/decode tok/s 已记录
- [ ] DDR 读/写带宽已记录
- [ ] roofline 四数（上限/实测/效率/空间）已算出
