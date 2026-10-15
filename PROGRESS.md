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
| llama.cpp aarch64 静态编译（16MB 单文件×2） | `chipdoctor/deploy/out/aarch64/` |
| PetaLinux 2026.1 安装（WSL） | `~/petalinux/2026.1`（含 multilib 冲突解法，见 stage0 文档） |
| BD 平台底座（纯 PS，GP0 控制面/HP 数据面预留），bit+XSA | `build/export/llm_platform.xsa`，脚本 `scripts/create_bd_llm_top.tcl` |
| **2026-10-15 清理：hw_health 健康监测链已移除**（rtl/sim/ip/doctor） | 本表及 README 已同步；commit 见 git log |
| PetaLinux 工程 zcu102_llm（XSA 已导入） | WSL `~/plnx/zcu102_llm` |
| **系统构建成功（6352 任务全过）** | WSL `~/plnx/zcu102_llm/images/linux/` |
| **BOOT.BIN(28MB) + image.ub(43MB) 打包完成** | **`build/sdcard/`（拷入 SD 卡 FAT 分区即可启动）** |
| （注：该 BOOT.BIN 含清理前平台比特流，休眠 IP 无害；M1 集成后重出） | |
| WSL 空间维护（缓存清理 ~10G + sparse 标志） | 详见下方"磁盘空间" |

### ⬜ 下一步（按序）

1. SD 卡烧写：`build/sdcard/` 下 BOOT.BIN + image.ub 拷入 FAT 分区（≥1GB）
2. 上板：SW6 拨到 SD 启动模式，串口 115200，默认 root/root
3. **WP0 基线测量**（`bench/README.md` 四项清单）：llama-cli tok/s、DDR 带宽、功耗 → roofline 校准图
4. M1 v2：GEMV 宽读优化（v1 已定标 II=8 问题，见 `hls/gemv/RESULTS.md`）

### ✅ M1 进行中（2026-10-05 启动）

- v1 算子（1024×1024 INT8，UNROLL=8）：**C 仿真精确通过，综合完成**
- 首轮指标：延迟 1.05M cycles @10ns；**II=8（资源受限，展开被吃掉）**；
  等效带宽 ~0.1GB/s → v2 计划显式 64 位宽读（详见 `hls/gemv/RESULTS.md`）
- 打通 Vitis HLS 2026.1 命令行全链路（中文 Windows UTF-8 坑、
  时间戳工作区、`C_SIMULATION` 操作名等，均记录在 run_hls.py 注释）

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
