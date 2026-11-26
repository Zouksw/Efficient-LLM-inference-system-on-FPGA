# scripts —— 构建与板卡脚本

| 文件 | 用途 |
|---|---|
| `vivado_env.bat` | 一键加载 Vivado/Vitis 2026.1 环境与 CORE 许可（XCZU9EG） |
| `create_bd_llm_top.tcl` | 早期 BD 平台底座（纯 PS → bitstream → XSA），现役启动镜像的比特流出处 |
| `create_bd_llm_k.tcl` | Qwen3-8B 线 BD 生成：`PROBE=1` 带宽探针（4 读 + 1 写），`PROBE=0` 最终比特流（v5 核进 BD） |
| `check_bd_llm_k.sh` | 生成并验收上面的比特流（探针版 / `--final` 最终版） |
| `make_sd.sh` | SD 卡制作：逐件 md5 复核 → 按档位拷卡 → 再复核（不格式化） |
| `bench_sweep_board.sh` | 板上 8 模型标准化推理 sweep（在板上跑，结果写 /mnt/sd） |
| `compact_wsl_vhdx.bat` | WSL 虚拟磁盘压缩（需要一次 UAC） |

用法见各脚本头部注释；上板流程见 `docs/board-guide.md`。
