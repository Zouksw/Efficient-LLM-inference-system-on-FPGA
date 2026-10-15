# 项目进度看板

> 研究主题：**高效大模型推理系统**（ZCU102 平台）· 方案书：[docs/llm-on-zcu102-proposal.md](docs/llm-on-zcu102-proposal.md)
> 更新：2026-10-15

## 总体状态：M0 环境全部就绪 ✅ 100%（待上板）

### ✅ 已完成

| 项 | 证据/位置 |
|----|-----------|
| Vivado 2026.1 + CORE 许可修复（zcu102 板卡可见） | `scripts/vivado_env.bat`，用户级环境变量 |
| 方案书 v2.0（roofline/里程碑/风险） | `docs/llm-on-zcu102-proposal.md` |
| 控制面/演示层基础框架（regio+意图路由+工具白名单） | `chipdoctor/`，单测 16/16 通过 |
| 模型 Qwen3-0.6B-Q4_K_M（379MB） | `chipdoctor/models/` |
| llama.cpp aarch64 交叉编译（16MB×2，**动态链接**——板上依赖自检见 runbook 第 4/10 步） | `chipdoctor/deploy/out/aarch64/` |
| PetaLinux 2026.1 安装（WSL） | `~/petalinux/2026.1`（含 multilib 冲突解法，见 stage0 文档） |
| BD 平台底座（纯 PS，GP0 控制面/HP 数据面预留），bit+XSA | `build/export/llm_platform.xsa`，脚本 `scripts/create_bd_llm_top.tcl` |
| **2026-10-15 清理：hw_health 健康监测链已移除**（rtl/sim/ip/doctor） | 本表及 README 已同步；commit 见 git log |
| PetaLinux 工程 zcu102_llm（XSA 已导入） | WSL `~/plnx/zcu102_llm` |
| **系统构建成功（6352 任务全过）** | WSL `~/plnx/zcu102_llm/images/linux/` |
| **BOOT.BIN(28MB) + image.ub(43MB) 打包完成** | **`build/sdcard/`（拷入 SD 卡 FAT 分区即可启动）** |
| （注：该 BOOT.BIN 含清理前平台比特流，休眠 IP 无害；M1 集成后重出） | |
| WSL 空间维护（缓存清理 ~10G + sparse 标志） | 详见下方"磁盘空间" |

### ⬜ 下一步（按序）

1. **上板（手册：`bench/WP0-runbook.md`，含 SD 制作/SW6/串口/故障排查）**：
   BOOT.BIN+image.ub+llama 双件+模型 一卡带走，板卡启动后按手册测 WP0
2. **WP0 基线回填 `bench/RESULTS-WP0.md`**：三组 ctx tok/s、DDR 带宽、roofline 四数
3. M1 收尾：GEMV cosim → BD 集成（双 HP 口）→ 上板实测 ≥8 GB/s

### ✅ M1 优化迭代完成（2026-10-15，v4 定稿）

- v1（UNROLL=8 逐字节）→ v2（64bit 宽读）→ v2a（128bit 宽读）→
  v3（双 128bit 端口）→ **v4（段循环扁平化 + 宽 x 预取）**
- **v4 最终：32,877 cycles @250MHz = 0.132ms，等效带宽 7.95 GB/s**
  （= 2×128bit 端口理论值 8 GB/s 的 99.4%，v1→v4 提速 79.5×）
- C 仿真全版本逐位一致；时序 est 2.92ns @4ns 通过；资源 LUT 1.9%/DSP 0.7%
- 完整演进与方法论见 `hls/gemv/RESULTS.md`，报告 `reports/csynth_v4.rpt`
- M1 剩余（需板卡/下一阶段）：C/RTL 协同仿真 → BD 挂 GEMV 双 HP 口 → 上板实测

## 磁盘空间备忘（2026-10-05 维护记录）

- WSL VHDX 位于 `G:\Ubuntu-22.04\ext4.vhdx`（99G，G 盘剩 39G）
- 已做：uv/pip/apt 缓存清理（~10G）、fstrim、稀疏标志（`fsutil` 确认已设）
- **待手动**：双击 `scripts\compact_wsl_vhdx.bat`（一次 UAC）可再回收若干 GB
- 大头分析：`~/plnx` 构建缓存 ~50G（M0 稳定后可选清理，会拖慢重构建）、
  用户科研数据 Recommender-System 17G（未动）、PetaLinux 13G（必需）

## 环境速查

| 环境 | 位置 | 说明 |
|------|------|------|
| Vivado 2026.1 | `E:\Vivado\2026.1` | 桌面快捷方式已指向；CORE 许可经 `XILINXD_LICENSE_FILE` |
| PetaLinux | WSL `~/petalinux/2026.1` | `source settings.sh`；注意 source 别放管道里 |
| 交叉工具链 | WSL apt | 与 gcc-multilib 互斥，勿同时装 |
| llama.cpp 源码 | WSL `~/llm_build/llama.cpp` | build-arm-static 为静态产物 |
| 板卡工程 | WSL `~/plnx/zcu102_llm` | 启动镜像副本在 `build/sdcard/` |
