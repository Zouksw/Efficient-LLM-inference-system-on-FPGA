# sw\ —— Vitis 软件工程（流程 B 占位）

本目录用于 **软硬件协同开发**（PS 裸机程序 / Linux 应用）。

## 计划步骤

1. **Vivado 侧**：新建 Block Design → 添加 "Zynq UltraScale+ MPSoC" IP →
   Run Block Automation（按 ZCU102 板卡预设）→ 加入自定义 AXI IP →
   生成 Bitstream → `File → Export → Export Hardware`（勾选 Include bitstream）得到 `.xsa`，
   导出位置建议：`build\export\`。
2. **Vitis 侧**：`Tools → Launch Vitis IDE`，用 XSA 创建 Platform 工程；
   A53 上建 standalone 域，创建 Hello World 应用起步；
   之后写 C 代码通过 AXI 地址读写自己的 PL IP 寄存器。
3. 生成的应用工程、平台工程放在本目录（如 `sw\workspace\`）。

## 提示

- Vitis 2026.1 是 Unified IDE（VS Code 风格界面）。
- 工具自带的预建平台：`E:\AMDDesignTools\2026.1\data\embeddedsw\lib\fixed_hwplatforms\zcu102.xsa`
  可直接用来跑第一个 A53 裸机 Hello World，不需要先做硬件设计。
