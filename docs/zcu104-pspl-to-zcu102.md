# 把 ZCU104 的 LLaMA2-7B 部署适配到 ZCU102

上游参考：`LLAMA_SD_ZCU104_PS_PL/`（SD 包）+ `LLAMA_SD_ZCU104_PS_PL/llama-fpga/`
（源码 clone，commit `bdd9020`，与本仓库 `build/tmp/repos/llama-fpga` 同一 commit）。

## 1. 结论摘要

| 问题 | 结论 |
|---|---|
| 上游 `zcu104_ps_pl` 变体能否直接搬 | **不能**。它把 7B 权重拆成 PS 2 GiB + PL 2 GiB，ZCU102 的 PL DDR 只有 512 MiB |
| 应采用哪个变体 | `kv260/` 的 **PS-DDR-only** 变体（权重全在 PS 4 GiB DDR） |
| 权重文件能否复用 ZCU104 的 `llmpl/llmps` | **不能**。见 §4，两套分片尺寸与头部都不同 |
| 复用哪套权重 | KV260 包 `llama0.bin` + `llama1.bin`（本仓库 `build/tmp/edgellm/kv260_sd/llama_sd_k260/`，3.8 GB，已在位） |
| tokenizer | `tkz.bin` 两包 **sha256 完全相同**（`50a52ef8…`），可直接复用 |
| 地址方案是否需要改 | **不需要**。kv260 与本仓库 ZCU102 SDK 的 `EDGELLM_BASE_ADDR`/`region_1` 宏逐字一致 |

## 2. 上游四个变体（README.md 实测记录）

| 变体 | 权重位置 | 实测吞吐 |
|---|---|---|
| `kv260/` | PS 侧 4 GB RAM | ~5 tok/s |
| `zcu104_pl/` | PL 侧 4 GB DDR4 | ~4 tok/s |
| `zcu104_ps_pl/` | PS 2 GB + PL 2 GB | 8–9 tok/s |
| `alveo_u250/` | 4 通道 | 18–19 tok/s |

四个变体的 RTL 是**同一个 `DataPath_xN.v` 的不同展开**（实测）：

| 变体 | MD5 | 行数 | 字节 |
|---|---|---|---|
| kv260 | `66D0B4E9…` | 43,267 | 2,087,775 |
| zcu104_pl | `49AC265C…` | 41,153 | 1,971,359 |
| zcu104_ps_pl | `A09614CE…` | 84,716 | 4,104,813 |
| au250 | `C8E94D4F…` | 216,902 | 10,895,974 |

`ps_pl` 恰好是 kv260 的 ~2 倍：BD 里 `DataPath_xN_0` 有 **5 个主口**
（4×128-bit 到 PS HP + 1×512-bit 到 PL DDR4 MIG），而 kv260 只有 4 个。
即"双通道 = 两份 GEMV 引擎并行"，这才是 8–9 tok/s 的来源。

## 3. 为什么 ZCU102 不能照搬 ps_pl

| 资源 | ZCU104 (XCZU7EV) | ZCU102 (XCZU9EG) | 影响 |
|---|---|---|---|
| PL 侧 DDR | 4 GB DDR4（ps_pl 用其 2 GB） | **512 MB**，16-bit，4.8 GB/s | 只够放 12.5% 权重 |
| PS 侧 DDR | 4 GB | 4 GB SODIMM（17.06 GB/s @2133） | 一致 |
| URAM | 有 | **0**（ZU9EG 无 URAM） | 不能拿 URAM 补 PL 侧容量 |
| Logic | 504K LC | 599,550 LC | 够 |
| DSP | 1,728 | 2,520 | 够 |

如果把 1.5 GB 权重放到 512 MB 之外的 PL DDR，剩下的必须回 PS DDR 走
`m_axi_hp`，而 PL DDR 只有 4.8 GB/s —— 比 PS DDR 的 17 GB/s 慢 3.5×，
decode 会被拖成负优化。**结论：ZCU102 上唯一合理目标是 PS-DDR-only。**

## 4. 权重包不可互换（实测）

| 文件 | 字节数 | sha256 |
|---|---|---|
| ZCU104 `llmps.bin` | 2,012,725,248 | `8e76c8e6…` |
| ZCU104 `llmpl.bin` | 2,012,725,248 | `eb97cc8a…` |
| KV260 `llama0.bin` | 2,109,472,768 | `45bb125d…` |
| KV260 `llama1.bin` | 1,915,437,056 | `7e947c15…` |
| `tkz.bin`（两包） | 433,869 | `50a52ef8…`（相同） |

ZCU104 两份各 2,012,725,248 B（严格对半分）；KV260 是 2,109,472,768 /
1,915,437,056（按层边界切）。总字节差 540,672 B。**分片边界不同，不能互换。**

## 5. ZCU102 侧实现（本仓库既有 300 MHz 线）

BD：`scripts/create_bd_edgellm_zcu102.tcl` → part `xczu9eg-ffvb1156-2-e`，
RTL 取 `build/tmp/repos/llama-fpga/kv260/.../EdgeLLM/DataPath_xN.v`（kv260 变体）。
时钟：PS `pl_clk0`（100 MHz）→ `clk_wiz_0` → 300 MHz。
复位：`proc_sys_reset_0` 产 `peripheral_aresetn` 驱动 datapath 与 5 个 smartconnect。
控制口：`M_AXI_HPM0_FPD → smartconnect_ctrl → datapath/S00_AXIL`，
地址 `0x1000000000`，BD range 64 KiB（上游 kv260 为 1 KiB；RTL 仅解码 `addr[9:0]`，有效寄存器窗口 1 KiB）。数据面：4×`m_axi_hp_0_k` ↔ `S_AXI_HP{k}_FPD`（上游 kv260 为 HP0/HP2/HP3/HPC0）。

## 6. 地址与寄存器映射（已验证，非猜测）

`translation_table.S`（Vitis BSP，`64bit/platform/ZynqMP/gcc`）：

```
L35: | PL, PCIe | 0x1000000000 - 0xBFFFFFFFFF | Strongly Ordered |
L157: .rept 0x1C0   /* 0x0010_0000_0000 - 0x007F_FFFF_FFFF */
L158: .8byte SECT + Device      /* 448 GB PL */
```

即 `0x1000000000` 已映射为 **Device（non-cacheable）**，不会 data abort。
高 2 GiB 依据 `DDR_1_SIZE` 动态映射：`lscript.ld` 的
`psu_ddr_1_MEM_0 ORIGIN=0x800000000 LENGTH=0x80000000` → `DDR_1_REG=2`，
覆盖 `0x8_0000_0000`–`0x8_FFFF_FFFF` 为 cacheable Memory。

SDK 内存布局与上游 `kv260_sdk.c` **逐行一致**：

| 内容 | 目标地址 | 长度 |
|---|---|---|
| `llama0.bin` | `region_1` = `0x800000000` | `first_bank` 2,109,472,768 |
| `llama1.bin` | `region_0`（BSS，低 DDR） | `second_bank` 1,915,437,056 |

AXI-Lite 寄存器（RTL 配置模块 L2364–2401）：`0x00` token/valid 旗标、
`0x04` 输出 token 状态（bit31 = valid）、`0x0C` **testReg（纯回环）**、
`0x10` destTokenCnt、`0x24` cmdSel、`0x80` argMaxVldClr、`0xC0` softReset。

## 7. bring-up 阻塞的排查记录

现象（2026-12-08 上板）：串口到 `High DDR probe OK` 后，第一次 PL AXI-Lite 写
（`Xil_Out32(BASE+0x0c, 77)`）挂死。

已排除的假设：

| 假设 | 验证方式 | 结论 |
|---|---|---|
| 地址方案错 | 比对上游 `kv260_sdk.c` 宏 | 排除，逐字一致 |
| MMU 未映射 `0x1000000000` | 读 BSP `translation_table.S` | 排除，映射为 Device |
| 权重分片顺序错 | 比对 `first_bank`/`second_bank` 来源 | 排除，一致 |
| 高 DDR 不可用 | 板上 `region1_probe` 64 次读写 | 通过 |
| RTL 功能 bug | `0x0C` 是纯回环寄存器 | **不可能**，剩余只能是 fabric 存活 |

剩余唯一解释：`S00_ACLK` 无时钟，或 `S00_ARESETN` 长期为低。
本轮构建（`edgellm_plclk_20261210`）的修正点是：`clk_wiz_0` 输入从板上 Si570
改为 PS `pl_clk0`，消除 MMCM/复位链悬空的可能。

## 8. 复位拓扑修正（已通过 Vivado 验证）

2026-12-10 12-07 版 BD 与 kv260 参考有两处实质偏差：

1. `datapath_0/softReset` **未连接**。kv260 是
   `softReset AND pl_resetn0 → proc_sys_reset_0/ext_reset_in`
   （`util_vector_logic_0` 的 `C_OPERATION = "and"`，见 §8.1）。
   缺这条通路时 SDK 写 `0xC0=1` 是空操作，多轮对话之间状态不会清零。
2. 5 个 smartconnect 的 `aresetn` 与数采面共用同一个 `peripheral_aresetn`。
   kv260 是分开的（数据面软复位不该把 AXI 互连一起复位）。

`scripts/create_bd_edgellm_zcu102.tcl` 已按 kv260 拓扑改写，并在
`build/llama2-7b/vivado/edgellm_rst_bd` 实跑 `stage=bd` 通过：
输出 `EDGELLM_BD_VALIDATED` / `EDGELLM_RESULT=OK`。生成的 BD 实际连线（逐字取自
`edgellm_bd.bd` 的 nets）：

```
datapath_0_softReset   : datapath_0/softReset , util_vector_logic_0/Op1
ps_e_0_pl_resetn0      : ps_e_0/pl_resetn0 , rst_axi_0/ext_reset_in , util_vector_logic_0/Op2
util_vector_logic_0_Res: util_vector_logic_0/Res , proc_sys_reset_0/ext_reset_in
proc_sys_reset_0_peripheral_aresetn : proc_sys_reset_0/peripheral_aresetn , datapath_0/S00_ARESETN
rst_axi_0_peripheral_aresetn        : rst_axi_0/peripheral_aresetn , smartconnect_ctrl/aresetn ,
                                      smartconnect_hp0/aresetn , smartconnect_hp1/aresetn ,
                                      smartconnect_hp2/aresetn , smartconnect_hp3/aresetn
clk_wiz_0_locked       : clk_wiz_0/locked , rst_axi_0/dcm_locked , proc_sys_reset_0/dcm_locked
```

`xlconstant_0`（原先接 `ext_reset_in` 的常量 0）已不存在。地址段
`SEG_datapath_0_reg0` offset = `0x1000000000`，datapath 各接口 `FREQ_HZ` =
`299970015`（即 PS 99.990005 MHz 经 MMCM 的 300 MHz 实际值）。

### 8.1 两处会直接让设计失效的配置错误（已修正）

第一版改写有两个错误，都会让 PL 侧完全无响应，正是 bring-up 挂死的形态：

**（1）`C_EXT_RESET_HIGH` 必须为 0（低有效），而 IP 默认是 1（高有效）。**

IP 定义实测（`E:\Vivado\2026.1\data\ip\xilinx\proc_sys_reset_v5_0\component.xml`）：

```
<spirit:name>C_EXT_RESET_HIGH</spirit:name>
<spirit:value ... spirit:resolve="generated" ...>1</spirit:value>
```

即默认 **1**。而 `ps_e_0/pl_resetn0` 空闲为 **1**，把它接进高有效的
`ext_reset_in` 就等于"永久复位"，PL 侧完全无响应。原 tcl 里 `xlconstant_0`
给的是常量 0（高有效下=不复位），所以旧比特流恰好没踩到；一旦改成接
`pl_resetn0` 就必然踩到。

kv260bd 生成的 xci 实测为 0：

```
kv260bd_proc_sys_reset_0_0.xci : "C_EXT_RESET_HIGH": value "0"
kv260bd_rst_ps8_0_299M_0.xci   : "C_EXT_RESET_HIGH": value "0"
两者 C_AUX_RESET_HIGH 同样为 "0"
```

修正：两个实例统一 `CONFIG.C_EXT_RESET_HIGH {0} CONFIG.C_AUX_RESET_HIGH {0}`。

注意实际生效机制：`C_EXT_RESET_HIGH` 在实例上被 Vivado 判为**只读**，构建日志里
会出两条

```
CRITICAL WARNING: [BD 41-737] Cannot set the parameter C_EXT_RESET_HIGH on /rst_axi_0. It is read-only.
CRITICAL WARNING: [BD 41-737] Cannot set the parameter C_EXT_RESET_HIGH on /proc_sys_reset_0. It is read-only.
```

但生成后的 xci 里该参数为 `value_permission = "bd"`、`value_src = "propagated"`、
`value = "0"`（user 与 generated 两段都是 0），即由 BD 从 `pl_resetn0` 的
低有效极性传播得到，与 kv260bd 的 "user 0" 等效。注意：该极性只适用于 kv260 变体（`resetOut=!resetDly`）；上游 `zcu104_pl`/`zcu104_ps_pl` 变体是 `resetOut=resetDly`，其 BD 使用 OR + `C_EXT_RESET_HIGH=1`，不能直接互换。**验证时必须看 xci 落盘值，
不能只看有没有 CRITICAL WARNING。**

**（2）`util_vector_logic_0` 写成了 `or`，参考设计是 `and`。**

原因是 `softReset` 是**低有效**信号，不是高有效脉冲：

```
DataPath_xN.v L2130 : assign resetOut = (! resetDly);
DataPath_xN.v L499  : assign softReset = cfg_resetOut;   // 即 softReset = !resetDly
DataPath_xN.v L2381 : softReset <= liteBus_w_payload_data[0];   // 写 0xC0 置 1
```

写 `0xC0=1` 只把内部寄存器置 1 一拍，经 24 级 `resetKeep_delay_*` 后
`resetDly` 拉高，`resetOut` 因此**拉低**——即 `softReset` 空闲为 1、脉冲为 0。
于是 AND 的真值才是对的：

| 状态 | softReset | pl_resetn0 | AND | 低有效复位输入的含义 |
|---|---|---|---|---|
| 空闲 | 1 | 1 | 1 | 不复位 |
| 写 0xC0 后 | 0 | 1 | 0 | 复位有效 |

若写成 OR，空闲仍是 1（不复位），但脉冲期 0 OR 1 = 1，软复位**静默失效**——
这正好解释了为什么缺少这条连线时系统仍能跑、但多轮对话状态不清零。

修正：`CONFIG.C_OPERATION {and}`。

修正后重新生成 BD 并核验 xci 落盘值：

```
util_vector_logic_0 : "C_OPERATION": [ { "value": "and", ... } ]
proc_sys_reset_0    : "C_EXT_RESET_HIGH": "0" , "C_AUX_RESET_HIGH": "0"
rst_axi_0           : "C_EXT_RESET_HIGH": "0" , "C_AUX_RESET_HIGH": "0"
```

第三次构建起于 `build/llama2-7b/vivado/edgellm_rst_bd`（LLaMA 工作独立构建目录）。

## 9. 复现步骤

```powershell
# 1) 重建 BD + 比特流（约 2.5 h）
call E:\Vivado\2026.1\Vivado\settings64.bat
vivado -mode batch -source scripts\create_bd_edgellm_zcu102.tcl

# 2) 建平台/BSP/FSBL/PMUFW
call G:\BaiduNetdiskDownload\2026.1.1\Vitis\settings64.bat
vitis -s edgellm\zcu102_app\scripts\create_platform.py     # 期望 PLATFORM_SETUP_OK
vitis -s edgellm\zcu102_app\scripts\create_app.py          # 期望 APP_BUILD_OK

# 3) 出 BOOT.bin
pwsh -File edgellm\zcu102_app\scripts\make_boot_bin.ps1 `
     -Elf edgellm\zcu102_app\ws\zcu102_edgellm_app\build\zcu102_edgellm_app.elf `
     -Bit build\export\edgellm_300mhz.bit
```

SD 卡根目录四件：`BOOT.bin`、`llama0.bin`、`llama1.bin`、`tkz.bin`（FAT32 单分区，
卡槽 J100，SW6[4:1]=`1110`）。串口 J83，115200 8N1。

## 10. 当前状态

- 本文记录的是 2026-12-10/11 的适配与复位排障过程。当前主线状态以
  [PROGRESS.md](../PROGRESS.md) 与 [docs/edgellm-zcu102.md](edgellm-zcu102.md) 为准。
- 2026-12-15：LLaMA EdgeLLM 已用 40 位 datamover 修复版探针在 `LLAMA300` 卡
  完成板级验证（`argmax=74af`、`decodeTk=29871`、输出通顺英文）；40 位生产版
  比特流已在 `build/llama2-7b/vivado/edgellm_rst_bd` 重建完成（`1DCCEFA6…`，
  WNS +0.015 / WHS +0.010），生产 BOOT `F370EEAC…` 已写卡并完成两轮板级对话验证。
- 应用 ELF / FSBL / PMUFW / xpfm 已导出；打包链路已实测（`bootgen v2026.1.1`）。
- 板上已跑通加载、bank 校验、tokenizer 与 32 层执行；随后完成 `[timing]` 分项计时、
  E1 上下文扫描（15 轮）、E2 主结果（60 轮）与 E3 300 MHz 稳定性（四类各连续
  15 轮，CV ≤0.60%）；当前状态以 PROGRESS/REPORT 为准，290/280 MHz 与功耗仍待测。
