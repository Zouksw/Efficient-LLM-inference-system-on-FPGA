# scripts —— Vivado 构建与环境脚本

| 文件 | 用途 |
|---|---|
| `vivado_env.bat` | 加载 Vivado 2026.1 环境（`E:\Vivado\2026.1`，CORE 许可） |
| `vitis_env.bat` | 加载 Vitis-for-HLS 2026.1（`E:\Vivado\2026.1`） |
| `vitis_app_env.bat` | 加载 Vitis Unified 2026.1.1（`G:\BaiduNetdiskDownload\2026.1.1`，ZCU102 裸机 app 用） |
| `create_bd_edgellm_zcu102.tcl` | 重建 EdgeLLM ZCU102 BD：`DataPath_xN` + S00_AXIL + 4×128-bit HP，300 MHz，输出 `build/export/edgellm_bd.xsa` |
| `create_bd_edgellm_debug.tcl` | 重建调试探针 BD（含 `0x28..0x38` logits/argmax 探针） |
| `create_fp_ips_zcu102.tcl` | 为 `xczu9eg-ffvb1156-2-e` 重建 KV260 的 FP IP 与 DataMover |

> 两套 AMD 工具树不要在同一 cmd 会话混用：
> `E:\Vivado\2026.1`（Vivado + Vitis-for-HLS）与
> `G:\BaiduNetdiskDownload\2026.1.1`（Vitis Unified 2026.1.1，含 Embedded/aarch64）。

裸机应用的建平台/建应用/出 `BOOT.bin` 脚本在 `zcu102_app/scripts/`，不在本目录。
重建 BD 需要上游 RTL clone `build/tmp/repos/llama-fpga`（`llama-fpga` 仓库 commit `bdd9020`）。
上板流程见 `docs/board-guide.md`，架构与构建步骤见 `docs/edgellm-zcu102.md`。
