# ZCU102 高效大模型推理加速（主项目）

**研究主题：高效大模型推理系统** —— 在 ZCU102（Zynq US+ MPSoC）上用 PL 实现权重流式
INT4/INT8 解码加速引擎，把 0.6B 模型解码从 CPU 基线（~2-8 tok/s）推向内存带宽
roofline（~28-34 tok/s）。完整论证见 **[方案书 v2.0](docs/llm-on-zcu102-proposal.md)**。

仓库内容：

1. **方案书**：`docs\llm-on-zcu102-proposal.md`（roofline 分析 / 4 个工作包 / 里程碑 / 风险）；
2. **演示层（v1 遗产）**：`chipdoctor\` —— 板载硬件医生 Agent，18 项单测全过，
   加速完成后用作端到端演示；
3. **流程 A 示例工程**：LED 闪烁/流水灯（Vivado 全流程已验证，bitstream 时序收敛）；
4. **硬件"患者" IP**：`rtl\hw_health.v`（AXI4-Lite，仿真 12/12 过），将演化为
   加速器的控制/状态寄存器接口。

## 目录结构

```
F:\FPGA\
├── docs\
│   └── llm-on-zcu102-proposal.md   # ★ 方案书 v2.0（推理加速主轴）
├── bench\                          # WP0 基线测量（M0 里程碑建立）
├── rtl\                            # RTL 源码
│   ├── top_led_demo.v / led_ctrl.v        # 流程 A 示例
│   └── hw_health.v                        # AXI-Lite 健康 IP（→加速器控制接口）
├── sim\
│   ├── tb_led_ctrl.sv / tb_hw_health.sv   # 测试平台（均已通过）
├── constraints\zcu102_led.xdc     # 引脚约束 + 完整引脚参考
├── scripts\                       # Vivado 自动化（含 sim_hw_health.tcl 等）
├── chipdoctor\                    # 演示层：LLM Agent（v1，见其中 README）
├── petalinux\                     # PetaLinux 说明
└── build\                         # 生成产物（已 gitignore）
```

> **验证状态**（2026-10-04，本机 Vivado 2026.1 @ E:\Vivado + CORE 许可）：
> ✅ xczu9eg 器件可见 ✅ zcu102 板卡模板可见（3.3/3.4）✅ 工程已按板卡创建
> ✅ 行为仿真 PASS=6 FAIL=0 ⏳ 综合/bitstream 结果见 build\timing_summary.rpt。

## 目录结构

```
F:\FPGA\
├── rtl\                    # RTL 源码（Verilog）
│   ├── top_led_demo.v      #   顶层：差分时钟 + 按键同步复位 + 例化 led_ctrl
│   └── led_ctrl.v          #   功能核：闪烁/流水，参数化计数周期
├── sim\                    # 仿真
│   └── tb_led_ctrl.sv      #   自检查测试平台（PASS/FAIL 统计）
├── constraints\            # 约束
│   └── zcu102_led.xdc      #   引脚/时钟约束 + 完整引脚参考（注释）
├── scripts\                # Vivado 自动化脚本（TCL）
│   ├── create_project.tcl  #   创建工程（xszu9eg-ffvb1156-2-e）
│   ├── simulate.tcl        #   xsim 行为仿真
│   ├── build_bitstream.tcl #   综合→实现→bitstream→时序检查
│   ├── program_fpga.tcl    #   JTAG 烧写（需连板）
│   └── vivado_env.bat      #   加载本机 Vivado 2026.1 环境
├── sw\                     # Vitis 软件工程（流程 B 占位，见其中 README）
├── petalinux\              # PetaLinux（流程 C 占位，见其中 README）
└── build\                  # 生成产物（工程/报告/bit，已 gitignore）
```

## 环境要求

- Vivado 2026.1（**E:\Vivado\2026.1**，含 Zynq US+ 器件数据的完整安装；`scripts\vivado_env.bat` 已适配）
- 器件：`xczu9eg-ffvb1156-2-e`
- 许可证：CORE 档 XCZU9EG（有效至 2027-09-09）

## 🔑 关键配置：CORE 许可证环境变量（本机问题已修复）

Vivado 2026.1 起采用分层许可（Basic 免费 / Core / Pro / Enterprise），并按许可档位
**在运行时过滤器件和板卡列表**。本机曾出现"创建工程看不到 ZCU102 板卡模板"的问题，
根因即：默认只加载了 BASIC 档许可，ZU9EG（CORE 档器件）虽已完整安装却被隐藏。

修复（已完成，记录备查）：
1. 用户环境变量 `XILINXD_LICENSE_FILE` 已指向 CORE 档许可文件
   `...\XilinxLicense\Xilinx (2).lic`（含 XCZU9EG 器件许可），多个文件用 `;` 分隔；
2. `scripts\vivado_env.bat` 内也设置了同一变量，命令行流程不依赖系统环境变量；
3. 桌面快捷方式已指向 `E:\Vivado\2026.1`（E:\AMDDesignTools 下的旧安装没有
   Zynq US+ 器件数据，不要用它）。

验证方法（新开 cmd）：
```bat
call scripts\vivado_env.bat
vivado -mode batch -nojournal -nolog -source NUL 2>nul   & :: 或直接进 vivado 交互
# 在 Vivado Tcl Console 输入: get_board_parts *zcu102*
# 应能看到 xilinx.com:zcu102:part0:3.3 / 3.4
```

> 注意：若在图形界面中仍看不到，重启一次 Vivado（环境变量对已打开的进程不生效）。

## 快速开始（命令行方式）

```bat
cd /d F:\FPGA
call scripts\vivado_env.bat

vivado -mode batch -source scripts\create_project.tcl     :: 1. 创建工程
vivado -mode batch -source scripts\simulate.tcl           :: 2. 行为仿真（看 PASS/FAIL）
vivado -mode batch -source scripts\build_bitstream.tcl    :: 3. 生成 bitstream（约 10~20 分钟）
vivado -mode batch -source scripts\program_fpga.tcl       :: 4. 连板烧写（掉电丢失）
```

## 快速开始（GUI 方式）

1. `call scripts\vivado_env.bat` 后运行 `vivado` 打开 GUI；
2. 打开工程 `build\zcu102_led_demo\zcu102_led_demo.xpr`；
3. Flow Navigator 里依次点 Run Simulation / Generate Bitstream；
4. Open Hardware Manager → Open Target → Program Device。

## 上板现象

| 输入 | 状态 | 现象 |
|------|------|------|
| SW0 = 0 | 默认 | 8 个 LED 同步闪烁（1 Hz） |
| SW0 = 1 | 流水 | 单 LED 循环移动 |
| SW1 = 0/1 | 慢/快 | 速度 ×4 |
| 中心按键 | 按下 | 复位（LED 回到初始态） |

## 引脚来源说明

约束引脚与 [官方 Master XDC（RDF0405）](https://docs.amd.com) 及
[corundum 开源项目](https://github.com/ucsdsysnet/corundum)（`fpga/mqnic/ZCU102`）交叉核对。
板卡手册：UG1249。若板卡版本不同（Rev 1.0 / 1.1），以官方 Master XDC 为准。

## 下一步（按流程进阶）

1. **流程 B（软硬件协同）**：见 `sw\README.md` —— Block Design 加 PS + AXI IP，导出 XSA，Vitis 写裸机程序。
2. **流程 C（嵌入式 Linux）**：见 `petalinux\README.md` —— PetaLinux 构建系统镜像。

## 参考

- [ZCU102 评估板用户指南 UG1249](https://docs.amd.com)
- [Zynq UltraScale+ MPSoC 嵌入式设计教程（UG1209，针对 ZCU102）](https://docs.amd.com)
- [corundum 项目（ZCU102 约束参考）](https://github.com/ucsdsysnet/corundum)
