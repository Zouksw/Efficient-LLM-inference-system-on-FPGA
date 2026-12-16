# ZCU102 上板手册（简版）

> 更新：2026-11-27 · 原始详细手册归档在 docs/archive/zcu102-board-bringup-guide.md；官方规格与来源索引见 [board-reference.md](../../board-reference.md)

上手顺序：做卡→开机→ssh→拷模型→跑推理。**已验证**：启动、串口、ssh；**未验证**：正常启动路径推理与 WP0 基线（一直未回填，实测仅 10-27 一次）。

## 一、板卡与系统一句话

ZCU102（XCZU9EG，PS 侧 4×Cortex-A53＋**4 GB PS DDR4**；板上另有 512 MB PL DDR4，本工程未用）跑自制 PetaLinux 2026.1 的 aarch64 Linux；推理栈＝llama.cpp 静态四件（自带库、免装）＋Qwen 家族 GGUF 模型（llama.cpp 模型格式，一件一模型），启动件/二进制/模型都在卡上。**initramfs**：根文件系统在内存、掉电即丢；持久层只有 SD 卡 FAT32 分区（`/mnt/sd`）。PS DDR4 是 J1 上的 260-pin SODIMM（官方现行条 Micron MTA4ATF51264HZ-2G6E1，4 GB，最高 DDR4-2666，无 ECC；旧板可能还是 PC4-2133 条）。版本差异与出处见 [board-reference.md](../../board-reference.md)。

## 二、开机与连接

1. **SW6 拨码**：SD 启动＝**仅 1 号拨 ON，2/3/4 全 OFF**（UG1182 v1.6 Table 2-4，拨向 ON＝0）。拨完对丝印 SD 行复核；旧口诀「1 号 OFF、2/3/4 ON」错。
2. **串口 J83**：micro-USB 接 J83（CP2108 四路 USB-UART 桥）；**J2 是 Digilent USB-JTAG，无串口**（实测黑屏）。装 CP210x 驱动 **≥6.7.0**（官方要求）；**CP2108 port0（PS UART0）的 COM＝控制台**，putty（`tools/putty.exe`）选 Serial/115200 8N1。port1/2/3 分别是 PS UART1、PL UART、MSP430（UG1182 v1.6 Table 3-25）。
3. **账号**：`root`，**密码留空直接回车**（实测）；任何密码都进不去＝旧镜像 root 锁定，换现行网络版。
4. **网络**：板 end0 直连主机，板固定 IP **192.168.137.50/24** 开机自动配，主机侧配 **192.168.137.1/24**（实测）。`ssh root@192.168.137.50`。远程 root 空密码可达，接交换机前须重出加固镜像（设密码＋摘 debug-tweaks 同轮）。板上以太网只有 GEM3→TI DP83867IRPAP 一路（UG1182 v1.6）。

## 三、SD 卡制作

1. Windows 把卡格式化为 **FAT32 单分区**；默认备 16GB 卡。卡座 J100，SD1 支持 SD3.0/SDR104（UG1182 v1.6）。官方格式依据（MBR/第一主分区/bootable/≤32GB）与 8B 完整清单见 [docs/repro/sd-card.md](repro/sd-card.md)。
2. Git Bash 执行（自动逐件 md5 复核→拷卡→复核）：

```bash
bash scripts/make_sd.sh <SD卡路径> <档位>
bash scripts/make_sd.sh /e p1p2      # E: 盘、p1p2 档
```

| 档位 | 内容 | 大小 | 建议卡 |
|---|---|---|---|
| `冒烟`/`smoke` | 启动三件＋cli/server＋0.6B | 0.53GB | ≥1GB |
| `p1` | ＋bench/quantize＋P1 四模型 | 3.27GB | 8GB |
| `p1p2` | ＋4B/3B 两模型 | 7.87GB | 16GB（默认） |
| `全量`/`all` | ＋Q5/Q8 | 8.95GB | 16GB |
| `q8b` | 启动三件＋CPU cli/server/bench/quantize＋0.6B＋8B Q2_K＋board_qwen3_8b.sh＋`bin-fpga/` 五件 | 3.96GB | 16GB |
| `pl` | 启动三件＋0.6B＋4B Q4_K_M＋8B Q2_K＋board_qwen3_8b.sh＋`bin-fpga/` 七件（无 CPU 组件） | 6.46GB | 16GB |

- 各档都含 **extlinux/extlinux.conf**（卡上 `extlinux/`）；缺它 U-Boot（引导程序）滚到 pxe 停住（实测）。
- 二进制默认只取 `chipdoctor/deploy/out/aarch64-master/`；`q8b`/`pl` 的 `bin-fpga/` 例外，取自 `build/qwen3-8b/aarch64/bin/`（GGML_FPGA=ON）。`pl` 不拷 CPU 版，板脚本用 `bin-fpga/llama-cli` + `GGML_FPGA_STRICT=1`。2026-12-04 已重建带 v5 GEMV 的新 BOOT.BIN（125 MHz，`clk_wiz_0` 改由 PS `pl_clk0` 供时钟），PL 路径可直接走，但仍需上板验证。旧 `out/aarch64/` 与 `.bak` 不拷。

## 四、上板操作顺序（启动 → 自检 → 拷贝 → 跑模型）

**① 启动**：12V 接 J52（先不开 SW1）→ 插卡 → 开 SW1。串口依次 U-Boot、extlinux、image.ub（内核＋设备树＋initramfs）→登录提示。**J52 是 6-pin mini-fit；官方警告：绝不能插 PC 的 ATX 6-pin（引脚不同，会烧板并失保）。**

**② 自检**（实验门槛）：

```bash
uname -m                                  # aarch64
cat /proc/meminfo | head -2               # MemTotal ≈3.9GB
mount -t vfat /dev/mmcblk0p1 /mnt/sd      # 手动挂载
md5sum /mnt/sd/BOOT.BIN /mnt/sd/image.ub  # 对脚本期望值
/mnt/sd/llama-cli --version               # 应见 b1-f5027fb
```

**③ 拷贝**：模型随卡拷；补拷用 `scp`（未单独实测）：`scp 模型.gguf root@192.168.137.50:/mnt/sd/`。

**④ 跑模型**：

```bash
cd /mnt/sd
./llama-cli -m Qwen3-0.6B-Q4_K_M.gguf -p "请用一句话介绍你自己" -n 128 -c 2048 -t 4 -st --simple-io
```

末尾 X＝prefill（读输入/出首 token）、Y＝decode（逐 token）。板上试跑（10-27 裸 shell 路径）：0.6B 8.5/4.8、4B 1.1/0.9 t/s，仅参照。收工：`sync`→`poweroff`→关 SW1 拔卡。

## 五、基线测量命令

纪律：**所有命令显式 `-c`**（`-fit` 自动收缩未显式参数不可依赖；Qwen3 原生 40960，不写会按原生分配 KV 导致内存耗尽）。预热 1 次、每点 ×3 取中位；prefill/decode 分开报。

```bash
cd /mnt/sd
# 三组上下文，记 prompt eval/eval
for c in 128 1024 2048; do
  ./llama-cli -m Qwen3-0.6B-Q4_K_M.gguf -p "请用一句话介绍你自己" -n 128 -c $c -t 4 -st --simple-io
done
# 线程扫描（llama-bench 无 -c；-r 5 取均值±std）
./llama-bench -m Qwen3-0.6B-Q4_K_M.gguf -t 1,2,3,4 -p 512 -n 128 -r 5 -o md
```

- 参数：`-c` 上下文（KV 按它分配）；`-t` 线程（A53 四核）；`-st` 单轮；`--simple-io` 适配串口；4B 另须显式 `-b 256 -ub 128`（批/微批）。
- 回填 `docs/archive/RESULTS-WP0-template.md`（**未测**）。

## 六、故障排查速查

| 症状 | 办法 |
|---|---|
| 串口无输出 | 查 J83 非 J2；Interface 0 的 COM（无则装 CP210x）；SW6 仅 1 号 ON；仍无→SW6 全 ON 进 JTAG |
| U-Boot 滚到 pxe 停住 | 卡缺 extlinux/extlinux.conf（实测）；重跑 make_sd.sh |
| 登录提示但 root 密码进不去 | 旧镜像 root 锁定；重拷现行网络版 |
| 反复重启 / BL31 / VFS panic | FAT32、BOOT.BIN 位置或 image.ub 损坏；重做卡核 md5 |
| `llama-cli: not found` 但文件在 | 拷了旧动态版；md5 对期望表；再试 `chmod +x` |
| `couldn't bind HTTP server socket` | `lo` 没起（裸 shell 常见）；`ip link set lo up`（实测） |
| 乱码 / 崩溃 / OOM | `dmesg\|tail` 看 oom-killer；显式 `-c` 并改小 |
| 没网 / ssh 连不上 | `ip addr` 看 IP；主机 ping 板；网卡别锁 100M |

## 七、已知坑 / 注意事项

1. **initramfs 掉电即丢**：`/etc`、`/root`、改密全消失；持久只放 `/mnt/sd`，带写先 `sync`。
2. **空密码来自 `debug-tweaks`**：板上改密只改内存；接交换机前必须重出镜像（设密码＋摘 debug-tweaks 同轮，否则锁死 root）。
3. **MemTotal 硬门**：物理 4GB 正常 ≈3.9GB；偏低是镜像/设备树问题，修好前只跑 0.6B/0.5B。
4. **4B 是临界件**：峰值约 3.07GiB，须 Q4_K_M＋`-c`≤2048＋`-b 256 -ub 128`；实测 0.9 tok/s。
5. **ARM 专用量化档全灭**：A53 无 dotprod/i8mm，Q4_0_4_4 已被移除；统一 Q4_K_M/Q5_K_M/Q8_0。
6. **推测解码**：`-md` 必须配 `--spec-type draft-simple`，否则静默失效；跨代不能配（tokenizer 不同）；先试零内存 `--spec-type ngram-simple`。
7. **旧旗标/端口**：`--no-mmap`/`--mlock`→`-lm`；llama-server 端口 9931、只绑本机、无 HTTPS。
8. **板卡版本与 SODIMM 换料**：官方现行条 MTA4ATF51264HZ-2G6E1（x16，最高 DDR4-2666）；套件标签 0432055-01～04 是旧条、-05 起是新条（AR#71961）。本工程 FSBL 开了动态 SPD（`PSU_DYNAMIC_DDR_CONFIG_EN=1`），同一镜像应兼容两种条，但首次上板要记录版本/SODIMM；换条后 DDR 训练偶发失败见 AR#72113。
9. **温度**：官方工作环境 0～+45 °C；长时间满载推理注意散热与风道（U1 带散热器、板载风扇上电即转）。
