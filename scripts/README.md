# scripts —— 构建与环境脚本

| 文件 | 用途 |
|---|---|
| `vivado_env.bat` | 加载 Vivado 2026.1 环境与 CORE 许可（XCZU9EG） |
| `vitis_env.bat` | 加载 Vitis-for-HLS 2026.1（`E:\Vivado\2026.1`，HLS 用） |
| `vitis_app_env.bat` | 加载 Vitis Unified 2026.1.1（`G:\BaiduNetdiskDownload\2026.1.1`，ZCU102 裸机 app 用；含 Embedded/aarch64） |
| `create_bd_edgellm_zcu102.tcl` | 生成 EdgeLLM 的 ZCU102 BD：`DataPath_xN` + S00_AXIL + 4×128-bit HP，PS HPM0_FPD + HP0..HP3，300 MHz，出 `build/export/edgellm_bd.xsa` |
| `create_fp_ips_zcu102.tcl` | 为 `xczu9eg-ffvb1156-2-e` 重建 KV260 的 FP IP 与 DataMover |
| `compact_wsl_vhdx.bat` | WSL 虚拟磁盘压缩（需要一次 UAC） |

> 当前只保留两套 AMD 工具树：`E:\Vivado\2026.1`（Vivado + Vitis-for-HLS）和
> `G:\BaiduNetdiskDownload\2026.1.1`（Vitis Unified + Embedded/aarch64）。
> 两套不要在同一 cmd 会话混用；`E:\AMDDesignTools` 的重复安装已清理。

裸机应用的建平台/建应用/出 `BOOT.bin` 脚本在 `edgellm/zcu102_app/scripts/`，
不在本目录。上板流程见 `docs/board-guide.md`，架构见 `docs/edgellm-zcu102.md`。
