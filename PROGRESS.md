# 项目进度看板

> 研究主题：**高效大模型推理系统**（ZCU102 平台）· 方案书：[docs/llm-on-zcu102-proposal.md](docs/llm-on-zcu102-proposal.md)
> 更新：2026-10-05

## 总体状态：M0（基线与上板）进行中 ✅~70%

### ✅ 已完成

| 项 | 证据/位置 |
|----|-----------|
| Vivado 2026.1 + CORE 许可修复（zcu102 板卡可见） | `scripts/vivado_env.bat`，用户级环境变量 |
| 方案书 v2.0（roofline/里程碑/风险） | `docs/llm-on-zcu102-proposal.md` |
| 演示层 ChipDoctor（意图路由/工具白名单） | `chipdoctor/`，单测 18/18 通过 |
| hw_health AXI-Lite IP（仿真 12/12） | `rtl/hw_health.v` + `sim/tb_hw_health.sv` |
| 模型 Qwen3-0.6B-Q4_K_M（379MB） | `chipdoctor/models/` |
| llama.cpp aarch64 静态编译（16MB 单文件×2） | `chipdoctor/deploy/out/aarch64/` |
| PetaLinux 2026.1 安装（WSL） | `~/petalinux/2026.1`（含 multilib 冲突解法，见 stage0 文档） |
| BD 平台：PS + hw_health @0xA000_0000，bit+XSA | `build/export/llm_platform.xsa`，脚本 `scripts/create_bd_llm_top.tcl` |
| PetaLinux 工程 zcu102_llm（XSA 已导入） | WSL `~/plnx/zcu102_llm` |

### ⏳ 进行中

- `petalinux-build`（WSL 后台，2026-10-05 启动，预计 1-3h）→ 产出内核/根文件系统

### ⬜ 下一步（按序）

1. 构建完成后 `petalinux-package --boot --fpga ... --u-boot` 生成 BOOT.BIN
2. SD 卡烧写（BOOT.BIN + image.ub，FAT 分区），板上电验证（SW6=SD 启动，串口 115200）
3. **WP0 基线测量**（`bench/README.md` 四项清单）：llama-cli tok/s、DDR 带宽、功耗 → roofline 校准图
4. M1：HLS 流式 GEMV 算子（C-sim 可先行，不依赖板卡）

## 环境速查

| 环境 | 位置 | 说明 |
|------|------|------|
| Vivado 2026.1 | `E:\Vivado\2026.1` | 桌面快捷方式已指向；CORE 许可经 `XILINXD_LICENSE_FILE` |
| PetaLinux | WSL `~/petalinux/2026.1` | `source settings.sh`；注意 source 别放管道里 |
| 交叉工具链 | WSL apt | 与 gcc-multilib 互斥，勿同时装 |
| llama.cpp 源码 | WSL `~/llm_build/llama.cpp` | build-arm-static 为静态产物 |
| 板卡工程 | WSL `~/plnx/zcu102_llm` | XSA 来自 `build/export/llm_platform.xsa` |
