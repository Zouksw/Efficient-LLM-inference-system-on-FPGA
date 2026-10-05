# bench\ —— WP0 基线测量（M0 里程碑）

目的：为推理加速研究建立**可复现的基线数据**，详见方案书 §3 WP0。

## 待测清单（M0 验收标准）

| # | 项目 | 方法 | 产出 |
|---|------|------|------|
| 1 | llama.cpp CPU 基线 | 板上 `llama-cli -m Qwen3-0.6B-Q4_K_M.gguf -p ... -n 128`，ctx=128/1024/2048 三组 | decode tok/s、prefill tok/s、首 token 延迟表 |
| 2 | DDR 实测带宽 | 板端 mmap+memcpy 流写测试（`dd`/自写工具），校准 roofline | GB/s 实测值 |
| 3 | S_AXI_HP 口裸带宽 | DMA 回环 PL 设计（M1 前置） | GB/s 实测值 |
| 4 | 功耗 | XADC 采样（复用 chipdoctor/tools 传感器代码），空闲 vs 推理满载 | W 与 tok/J |

## 环境备忘

- llama.cpp 交叉编译：`chipdoctor/deploy/build_llama_wsl.sh`（WSL Ubuntu-22.04，已验证可用路径）
- 模型：`chipdoctor/models/Qwen3-0.6B-Q4_K_M.gguf`（379MB，已下载校验）
- PetaLinux 上板：`chipdoctor/docs/stage0-board-bringup.md`
