# ZCU102 官方规格速查（部署用）

> 更新：2026-11-27 · 目的：把官方发布的 ZCU102 板卡事实集中到一页，供上板与 LLM 部署直接引用。
> 每条标来源：**[UG1182 v1.6]**＝ZCU102 官方用户指南（2019-06-12 版，本仓库 `docs/ug1182-zcu102-eval-bd.pdf` 已同步为这一版）；**[UG1182 v1.3]**＝旧版板卡手册（2017，仅用于对照）；
> **[产品页]**＝AMD ZCU102 套件页面；**[AR#…]**＝AMD 官方 Answer Record；**[本地工程]**＝本仓库构建产物里的可核对证据；
> **[UG1085 v2.2] / [DS891 v1.9] / [DS925 v1.20]**＝Zynq UltraScale+ 器件层官方文档（PS-PL 端口、器件资源、时序上限，见 §8.2）。
> 与旧版（UG1182 v1.3，2017）的差异集中在「PS DDR4 换条/去 ECC」，见 §8。

## 0. 先看结论（对部署最要紧的 5 条）

1. **PS 侧内存 4 GB DDR4，挂在 J1 SODIMM 上；带宽理论峰值 17.06 GB/s（当前工程配置 2133 MT/s）**，板上实测仍为零，一切 tok/s 估算都依赖这个数。
2. **板上还有一块独立的 PL 侧 512 MB DDR4（16-bit，理论 4.8 GB/s）**，接 PL bank 64，需要 MIG 才能用；Linux 默认看不到，**装不下 8B 权重**（Q2_K 要 3.28 GB）。
3. **板卡有新老两代内存配置**（Vivado/U-Boot 的板卡定义里是 rev1.0 / rev1.1；官方按套件标签区分条子：0432055-01～04 与 -05 起），当前工程的 FSBL 开了「动态读 SODIMM SPD」参数（`PSU_DYNAMIC_DDR_CONFIG_EN=1`），同一镜像理论上兼容两种条；**首次上板要记录实际板卡版本与 SODIMM 型号**。
4. **启动拨码：SD 启动＝SW6 只把 1 号拨到 ON**（SW6[4:1]=1110，拨向 ON=0）；JTAG＝四位全 ON；QSPI32＝on,on,off,on。
5. **串口只认 J83**（CP2108 四路 UART，port0＝PS UART0 控制台），官方要求 CP210x 驱动 **≥6.7.0**；J2 是 Digilent USB-JTAG，没串口。

## 1. 板卡与器件身份

| 项 | 官方值 | 来源 |
|---|---|---|
| 套件型号 | EK-U1-ZCU102-G（ZCU102 Evaluation Kit） | [产品页] |
| MPSoC | XCZU9EG-2FFVB1156E（-2 速度等级；生产板为 -2） | [UG1182 v1.6] §3；[产品页] |
| 本地工程器件 | `xczu9eg-ffvb1156-2-e`（板卡件 `xilinx.com:zcu102:part0:3.4`） | [本地工程] `build/export/llm_platform.xsa` → `xsa.json`/`sysdef.xml` |
| PS | 4×Cortex-A53 + 2×Cortex-R5F + Mali-400 MP2 GPU | [产品页] |
| PL 资源 | 599,550 logic cells；548,160 CLB FF；274,080 LUT；8.8 Mb distributed RAM；912 块 block RAM（32.1 Mb）；**UltraRAM 0（ZU9EG 没有 URAM）**；2,520 DSP；24 GTH 16.3 Gb/s；5 个 HD bank（120 pin）、4 个 HP I/O bank（208 pin） | [UG1182 v1.6] Table 1-1；[DS891 v1.9] Table 3 |
| 供电 | +12 VDC | [UG1182 v1.6] Table 1-1 |
| 环境 | 工作 0～+45 °C；存储 -25～+60 °C；湿度 10%～90% 不结露 | [UG1182 v1.6] §1 |

> 注意：UG1182 v1.6 明确写「文档覆盖 Rev 1.0 及以后，**不同板卡版本之间的差异不在本文档范围内**，以对应版本的原理图和 XDC 为准」。所以本页把版本差异单独列在 §8。

## 2. 内存（与 LLM 部署最相关）

### 2.1 PS DDR4（CPU/Linux 用的那块）

| 项 | 官方值 | 来源 |
|---|---|---|
| 位置/座子 | J1，260-pin DDR4 SODIMM 座 | [UG1182 v1.6] §3 |
| 出厂 SODIMM | Micron **MTA4ATF51264HZ-2G6E1**：4 GB、单 Rank、x16 颗粒、512 Mbit×64-bit、**最高支持 DDR4-2666、无 ECC** | [UG1182 v1.6] §3；[AR#71961] |
| 早期 SODIMM | Kingston KVR21SE15S8/4（4 GB，PC4-2133）；过渡期条 MTA8ATF51264HZ-2G6B1（x8 颗粒） | [UG1182 v1.3] §3；[AR#71961] |
| 本地工程 DDR 配置 | `DDR4_2133P`、接口频率 1067 MHz、64-bit、ECC **Disabled**、DRAM 位宽 8 bit、单颗 4096 Mbit、单 Rank | [本地工程] `psu_init.html`（`build/export/llm_platform.xsa`） |
| 动态 SPD 配置 | `PSU_DYNAMIC_DDR_CONFIG_EN=1`：FSBL 会读 SODIMM 上的 SPD，自动用正确 DDR 参数（[AR#71961] 的官方方案） | [本地工程] `llm_top.hwh`；[AR#71961] |

**带宽口径（理论，必须用板上实测替换）**：2133 MT/s × 64 bit ÷ 8 = **17.06 GB/s**（当前工程静态配置）。
上限按 [DS925 v1.20] Table 74：ZU9EG（FFVB1156，-2，0.85 V）单颗元件最高 DDR4-2666；但本板是 **1 rank SODIMM 模块**，对应「1 rank DIMM」行 = **2400 Mb/s → 19.2 GB/s**（2666 档不适用；2 rank DIMM 会降到 2133）。所以 17.06 → 19.2 GB/s 是现实可争取的上限（+12.5%），不是 21.3。
本仓库的 roofline、tok/s 估算目前用 **17.06 GB/s**；改 DDR 配置有收益但必须重新验证稳定性（DDR4 训练、温度），见 [AR#72113]。

### 2.2 PL DDR4（FPGA 自己那块，当前未用）

| 项 | 官方值 | 来源 |
|---|---|---|
| 颗粒 | U2，Micron **MT40A256M16GE-075E**：4 Gb（512 MB）、x16、DDR4-2666 | [UG1182 v1.6] §3 |
| 容量/位宽 | **512 MB，16-bit 数据总线**，接 PL bank 64 | [UG1182 v1.6] §3；[产品页] |
| 理论峰值 | 1200 MHz DDR / 2400 Mb/s × 16 bit ÷ 8 = **4.8 GB/s**（产品页口径） | [产品页] |
| 怎么用 | 需要自己在 PL 里例化 MIG 控制器（官方指南 PG150）；PS 侧看不到它，除非再做 DMA/窗口映射 | [UG1182 v1.6] §3；[产品页] |

**对 8B 部署的含义**：这块 512 MB 太小，Q2_K 的 8B 权重 3.28 GB 放不下；带宽也只有 PS DDR 的约 28%。它更适合放 KV/暂存之类的辅助数据，不能替代 PS DDR 做权重池——主线「PL 直读 PS DDR」的方案不变。

### 2.3 其它存储

| 项 | 官方值 | 来源 |
|---|---|---|
| QSPI Flash | U119/U120 各 64 MB（合计 1 Gb，Micron MT25QU512ABB8ESF），接 MIO 0–12 | [UG1182 v1.6] Table 2-1 |
| I2C EEPROM | 8 KB | [产品页] |
| SD 卡座 | J100（Hirose DMIAA-SF-PET），SD1 接口 MIO 39–51，**SD3.0 / SDR104**（NXP IP4856CX25 电平转换） | [UG1182 v1.6] §3 |

## 3. 启动、调试与控制台

### 3.1 启动模式（SW6）

[UG1182 v1.6] Table 2-4（官方原表）：

| Boot Mode | Mode Pins [3:0] | SW6 [4:1] | 直白说法 |
|---|---|---|---|
| JTAG | 0000 | on, on, on, on | 四位全 ON |
| QSPI32（默认） | 0010 | on, on, off, on | 1、2、4 ON，3 OFF |
| **SD** | **1110** | **off, off, off, on** | **只把 1 号拨到 ON，2/3/4 全 OFF** |

- 官方注：拨码朝 ON 方向为 **0**；DIP 的 1～4 号对应 Mode 引脚 0～3。
- SD 启动就是把含 BOOT.BIN 的镜像放进 SD 卡（插 J100），拨到 SD 后重新上电或按 POR；U-Boot 再由 extlinux 引导 image.ub。

### 3.2 串口 / JTAG

| 项 | 官方值 | 来源 |
|---|---|---|
| USB-UART | U40 **CP2108** 四路桥，micro-USB 座 **J83** | [UG1182 v1.6] §3 |
| 通道映射 | port0＝PS UART0（MIO 18–19，**控制台**）；port1＝PS UART1（MIO 20–21）；port2＝PL UART（HD bank 49）；port3＝MSP430 系统控制器 | [UG1182 v1.6] Table 3-25 |
| 驱动要求 | 官方原文 IMPORTANT：**CP210x VCP 驱动 6.7.0 或更新**才能正常枚举 | [UG1182 v1.6] §3 |
| JTAG 三个入口 | J8＝Xilinx PC4 排线；J6＝ARM 20-pin；J2＝Digilent SMT2.5 USB-JTAG（micro-USB） | [UG1182 v1.6] §3 |
| J92 | MSP430 系统控制器 JTAG（不是 MPSoC JTAG） | [UG1182 v1.6] Table 2-1 |

- J2 **没有串口**：它只是 USB-JTAG；串口只在 J83。
- 重要：从 Vivado 2018.3 起 FSBL 会动态读 SPD 配置 DDR，[AR#71961] 明确说 **ZCU102 上 `psu_init.tcl` 不能再用于调试**（它不含动态 SPD 算法）——SDK/Vitis 调试时不要勾 Run psu_init，先跑 FSBL。

### 3.3 以太网

- 只有一路：PS **GEM3**（MIO 64–77）→ TI **DP83867IRPAP** RGMII PHY（U98），PHY 地址 0x0C，自协商使能，RJ45 座 P12；支持 10/100/1000 Mb/s。[UG1182 v1.6] §3
- 本项目的固定 IP（192.168.137.50/24，板端 end0）是旧 llama.cpp 线的工程配置，已随该线归档；当前 EdgeLLM 裸机主线**不用网络**。

## 4. 电源与散热

| 项 | 官方值 | 来源 |
|---|---|---|
| 电源输入 | **J52**，6-pin mini-fit，+12 VDC；**SW1** 为电源滑动开关；上电后 **DS2 绿灯亮** | [UG1182 v1.6] §3 |
| 官方警告 | **绝不能把 PC 的 ATX 6-pin 插到 J52**：引脚定义不同，会损坏板卡并使保修失效 | [UG1182 v1.6] §3 |
| 散热 | U1 带散热器（Radian FA35+K52B+T710）；板载风扇上电即转（风扇供电座 J10） | [UG1182 v1.6] Table 2-1、§3 |
| 温度上限 | 工作环境 0～+45 °C | [UG1182 v1.6] §1 |

**部署注意**：EdgeLLM 主线是 PL 长时间满载（DataPath_xN 持续读 PS DDR，300 MHz、WNS +0.053 ns），散热和风道比跑 demo 重要；环境温度接近 45 °C 时先降频/降负载，不要只看芯片结温。

## 5. PS-PL 数据面（HP 口，器件层）

> 板卡本身不改变这些数字，但「PL 直读 PS DDR」的方案全靠它；来源是 Zynq UltraScale+ 器件文档，不是板卡手册。

| 项 | 官方值 | 来源 |
|---|---|---|
| PL→PS 高性能从口 | **4× S_AXI_HP[0:3]_FPD**（32/64/128-bit，经 AFI2–5 到 FPD 主交换与 DDR，非一致性） | UG1085 v2.2 Table 35-1/2-13；DS891 v1.9 p25 |
| 一致性从口 | **2× S_AXI_HPC[0:1]_FPD**（128-bit，经 CCI+SMMU，I/O 一致）；另有 1× ACP（128-bit，可分配 L2）、1× ACE（128-bit，全一致） | 同上 |
| 低功耗域 | 1× S_AXI_LPD（PL→LPD，到 OCM/TCM） | 同上 |
| PS→PL 主口 | 2× M_AXI_HPM[0:1]_FPD + 1× M_AXI_HPM0_LPD（32/64/128-bit） | 同上 |
| 单口速率上限 | 官方没有「每口 GB/s」表；[DS925 v1.20] Table 33 给 FAXICLK 最大 AXI 接口性能 **333 MHz**。按 128-bit 折算约 **5.33 GB/s/口**（计算值），4 个 HP 合计约 **21.3 GB/s** | DS925 v1.20 Table 33 |

- 本工程：EdgeLLM BD 使能 **HP0–HP3** 四个口作为 `DataPath_xN` 的 4×128-bit 主口；PS→PL 的 `M_AXI_HPM0_FPD` 只开 64 KiB AXI-Lite 控制窗（`0x100_0000_0000`）。见 `docs/edgellm-zcu102.md`。
- 结论：4 个 HP 口的 AXI 上限（约 21.3 GB/s）高于 PS DDR4 的实测/理论带宽（17.06～19.2 GB/s），**端到端瓶颈在 DDR，不在 AXI 端口**。
- 读写通道如何分到端口以 XSA/BD 为准，带宽账按实际映射算；不要引用旧探针的 4 读 + 1 写口径。

## 6. 其它接口速览（不常用，备查）

- 2×FMC-HPC：J5（HPC0，全 LA）/ J4（HPC1，部分 LA）；VADJ 出厂 1.8 V，插 3.3 V 子卡前必须改。
- PCIe Gen2 x4 根端口（P1）、USB3（J96）、DisplayPort（P11）、SATA、4×SFP+、HDMI in/out、2×PMOD、用户 DIP/按键/LED。
- 这些与 LLM 主线无关，别占用 PL 的 GT/HP 资源。

## 7. 上板前核对清单

- [ ] **板卡版本**：看套件标签（0432055-xx）与板卡丝印，记录实际 SODIMM 型号（[AR#71961]）。
- [ ] **SW6**：SD 启动＝只 1 号 ON；拨完对照丝印 SD 行复核。
- [ ] **J83 串口**：装 CP210x ≥6.7.0，认准 port0 对应的 COM（115200 8N1）。
- [ ] **电源**：12 V 接 J52（先别开 SW1），插卡后再开；DS2 亮。
- [ ] **SD**：FAT32 单分区，含 `BOOT.bin` / `llama0.bin` / `llama1.bin` / `tkz.bin`；插 J100。
- [ ] **启动**：J83 依次出现 `Hello World` → 地址/高 DDR 探针 → `Load Finish` → `Turn: 0`；**没有 Linux 登录提示**。
- [ ] **内存**：`llama0.bin` 落高 2 GiB、`llama1.bin` 落低 2 GiB；高 DDR 探针必须 OK；明显不符先查 FSBL/链接脚本。
- [ ] **DDR 实际配置**：本工程开了动态 SPD，实际频率/时序以 FSBL 日志与实测为准，**不要默认就是 2133**。
- [ ] **记录**：`BOOT.bin`/比特流 MD5、SW6 位置、板卡 rev；不要用旧 llama.cpp 卡的 `image.ub`/`bin-fpga` 混跑。
- [ ] **实测**：串口没到 `Turn: 0` 之前不写 tok/s。

## 8. 版本差异与官方文档索引

### 8.1 这次核对发现的关键差异（旧资料 → 官方现状）

| 主题 | 旧口径（UG1182 v1.3 / 旧文档） | 官方现状（UG1182 v1.6 + AR#71961） |
|---|---|---|
| PS DDR4 ECC | 64-bit＋ECC（72-bit） | **无 ECC**（v1.5 修订明确「Removed ECC from Board Features」）；工程配置也是 ECC Disabled |
| PS DDR4 出厂条 | Kingston KVR21SE15S8/4，PC4-2133 | **Micron MTA4ATF51264HZ-2G6E1**，4 GB、单 Rank x16、支持到 DDR4-2666；套件 -01～-04 是旧条，-05 起是新条 |
| PL DDR4 容量 | 512 MB、16-bit（v1.3 已写） | 不变：512 MB、16-bit、DDR4-2666，接 PL bank 64 |
| ZU9EG 片上存储 | 归档 README 写「27Mb URAM」 | **UltraRAM = 0（ZU9EG 没有 URAM）**；只有 912 块 / 32.1 Mb BRAM（DS891 v1.9 Table 3） |
| 板卡版本 | 未强调 | 官方明确「不覆盖各版本差异」；换条影响 FSBL DDR 配置，需动态 SPD 或按版本重建 |
| AMD 产品页 | 仍写「PS 4GB DDR4 64-bit SODIMM w/ ECC」 | 与 UG1182 v1.6 不一致（产品页未更新）；以 UG1182 v1.6 与工程实际为准 |

### 8.2 官方文档清单

| 文档 | 用途 | 链接 |
|---|---|---|
| UG1182 v1.6（2019-06-12）ZCU102 Evaluation Board User Guide | 板卡权威手册（本仓库本地 PDF 同版本） | https://docs.amd.com/v/u/en-US/ug1182-zcu102-eval-bd |
| AMD ZCU102 套件页 | 套件内容、器件规格、内存配置 | https://www.amd.com/en/products/adaptive-socs-and-fpgas/evaluation-boards/ek-u1-zcu102-g.html |
| AR#71961（2021-02-15，Active） | DDR4 SODIMM 换料通知与 FSBL 动态 SPD 方案 | https://adaptivesupport.amd.com/s/article/71961 |
| AR#72113 | 新 DIMM 上 DDR4 训练偶发失败（相关已知问题） | https://adaptivesupport.amd.com/s/article/72113 |
| UG1085 v2.2（2020-12-04） | Zynq UltraScale+ MPSoC TRM（PS-PL 接口、启动、时钟；Table 2-13 / 35-1） | https://docs.amd.com/v/u/en-US/ug1085-zynq-ultrascale-trm |
| DS925 v1.20（2022-01-06） | Zynq UltraScale+ MPSoC DC/AC 开关特性（Table 33 PS-PL AXI 上限、Table 74 PS DDR4 速率上限） | https://docs.amd.com/v/u/en-US/ds925-zynq-ultrascale-plus |
| DS891 v1.9（2021-05-26） | Zynq UltraScale+ MPSoC 数据手册概览（器件资源 Table 3、PS-PL 接口 p25） | https://docs.amd.com/v/u/en-US/ds891-zynq-ultrascale-plus |
| PG150 | UltraScale 架构 MIG（用 PL DDR4 时必读） | https://docs.amd.com/v/u/en-US/pg150-ultrascale-memory-ip |

> docs.amd.com 的文档页是单页应用（SPA），直链在浏览器里能打开；命令行抓取只会拿到空壳。链接失效时在站点内搜文档编号（UG1182 / UG1085 / DS925 / DS891 / PG150）。
> UG1085 / DS891 / DS925 的引文版本分别是 v2.2 / v1.9 / v1.20（官方 PDF 的 2022-03 Wayback 快照）；官网若已出新版，以新版数值为准。

### 8.3 本地 PDF 版本

- `docs/ug1182-zcu102-eval-bd.pdf` 原来是 **v1.3（2017-08-02）**，2026-11-27 已更新为 **v1.6（2019-06-12）**（5,406,292 B，125 页）。
- v1.6 相关内容页码：PS DDR4 SODIMM §3 p27；PL DDR4 §3 p31；SD 卡 p40；JTAG p42；GEM3 p51；以太网 PHY p52；CP2108 p54；开关 p111；电源 p114。
- 早期版本的差异（ECC、Kingston 条、换条）在 v1.3 与 [AR#71961] 里都能对上，引用时注意版本。

## 9. 这次改了什么、为什么（决策记录）

1. **新增本页**：把散落在归档文档、构建产物和官方手册里的板卡事实集中到一页，避免下次部署再从 5 份文档里拼。
2. **修正「4GB DDR」的单一口径**：板上是 PS 4 GB + PL 512 MB 两块独立内存，不是一块 4 GB；对「8B 放不下、只能放 PS DDR」的结论没有影响，但能防止把 PL DDR 误当第二权重池。
3. **补充官方启动/接口事实**：SW6 表、CP2108 四通道、DP83867、J52/ATX 警告、散热上限，全部给出 UG1182 v1.6 出处。
4. **补充换条与动态 DDR 配置**：这是「同一镜像能不能在别的 ZCU102 上启动」的关键，之前只存在于归档文档里。
5. **更新本地 UG1182 PDF 到 v1.6**：v1.3 的 ECC/Kingston 条描述已被官方修订，继续引用会误导。
6. **补 PS-PL 与器件层上限**：4 HP + 2 HPC（UG1085 v2.2 / DS891 v1.9）、AXI 333 MHz（DS925 Table 33）、PS DDR4 现实上限 19.2 GB/s（DS925 Table 74）、ZU9EG UltraRAM=0——这些不是板卡手册内容，但对「PL 直读 PS DDR」是硬约束，之前只散落在归档文档里。
