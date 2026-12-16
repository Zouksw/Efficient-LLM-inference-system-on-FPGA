# Qwen3-8B 文档与目录索引

> 更新：2026-12-15 · 当前状态以 [PROGRESS.md](../PROGRESS.md) 与 [qwen/edgellm/docs/bringup-plan.md](edgellm/docs/bringup-plan.md) 为准。
> Qwen 线与 LLaMA2-7B 主线隔离，不能直接替换主线权重；文档总地图见 [docs/README.md](../docs/README.md)。

## 两条线

| 目录 | 状态 | 文档入口 |
|---|---|---|
| `qwen/edgellm/` | **当前线**：36 层 Qwen3-8B EdgeLLM fork（GQA / QK-Norm / RoPE θ=1e6），270 MHz 比特流与五件套卡已上板到 `QWEN_RT_BOOT`；AXI-Lite 因 `softReset` 极性挂死，复位修复脚本与出卡审计 A1–A9 已修正、待重跑；无有效 token/吞吐/精度数据 | [bringup-plan.md](edgellm/docs/bringup-plan.md) |
| `qwen/baremetal/` | **历史支线**：旧无 llama 裸机 Qwen 探针；保留 FSBL/PMUFW/旧应用、DDR map 与首次上板记录，主线已由 `qwen/edgellm` 取代 | [board-test.md](baremetal/docs/board-test.md) |

## 关键文档

| 文档 | 内容 |
|---|---|
| [qwen/edgellm/docs/bringup-plan.md](edgellm/docs/bringup-plan.md) | 当前 Qwen3-8B fork 上板方案：目标边界、模型配置、40 位地址图、复位极性根因、A1–A9 审计、恢复步骤与验收门槛 |
| [qwen/edgellm/docs/cross-core-reduction.md](edgellm/docs/cross-core-reduction.md) | 双核拆分语义、AllReduce 只求和、全维 RMSNorm 静态审计 |
| [qwen/baremetal/docs/ddr-map.md](baremetal/docs/ddr-map.md) | PS 视角 40 位恒等映射 DDR map（2026-12-14 更正） |
| [qwen/baremetal/docs/board-test.md](baremetal/docs/board-test.md) | 270 MHz 五件套卡内容、首次上板日志、失败对照、修复版重建与验收步骤 |

## 状态速查（2026-12-14）

- 270 MHz 比特流：`qwen_270mhz.bit` 26,510,995 B，MD5 `A9EB73BFE50FC57292B625ED1DDAE2E9`；WNS +0.186 / WHS +0.010。
- 270 MHz XSA：7,468,798 B，MD5 `E83C4A662D16CB6BE4E58ACCC3EC4D58`。
- `ZCU102` 卡：Qwen 五件套（`BOOT.bin` `BC517F78…`、`qwen_core0/1.bin`、`qwen_embed_fp16.bin`、`tokenizer.bin`）MD5 复核通过；另保留 LLaMA 三件载荷，Qwen app 不读。
- 复位修复：`create_bd_qwen_zcu102.tcl` 已加 NOT+AND；`rebuild_reset_fix_qwen.tcl` 已修正并待重跑；`qwen_270mhz_resetfix.bit/.xsa` 未产出。
- 禁止/易误用：`qwen_300mhz.bit`（WNS −0.167）、`qwen_300mhz.xsa`、平台 `zcu102_qwen40`、`qwen_bd.xsa`（pre-synthesis）。
