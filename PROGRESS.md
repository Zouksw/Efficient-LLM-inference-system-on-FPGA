# 进展

> 更新：2026-12-16 · 仓库已精简为当前主线核心（源码、构建脚本、主机工具、技术报告与实验记录）。
> 历史侧线与归档文档已从工作树移除，可在 Git 历史提交 `c91710a` 中查阅。

## 当前主线

**EdgeLLM LLaMA2-7B AWQ 4-bit @ ZCU102（XCZU9EG）裸机部署**：PS 4×A53 负责 FATFS
加载、tokenizer、AXI-Lite 控制、串口输出与 `[timing]` 计时；PL 单核 `DataPath_xN`
整网数据流负责矩阵乘、注意力、KV cache 与贪心采样。当前比特流为 40 位地址修复版
`1DCCEFA6…`（300 MHz，WNS +0.015 / WHS +0.010 ns）。

## 板级结果（`LLAMA300` 卡，2026-12-15，BOOT `8A64A523…`）

| 实验 | 结果 |
|---|---|
| 正确性/缺陷修复 | 40 位 DataMover 修复 logits NaN（`argmax=74af`、`decodeTk=29871`）；复位极性与 AND 合并修复；PS prefill 写流控修复 64 深 `tokenIndex` 队列溢出（>64 prefill token 挂死） |
| E1 上下文扫描 | 15/15 轮 `flag=ok`/`eos=1`；纯 decode **4.299–4.468 tok/s**（中位 4.436）；prefill 5.309–105.709 s，线性 `≈217,401.5·n − 337,035 µs`（R²=0.99997）；`results_e1.csv` |
| E2 主结果 | 60/60 轮 `flag=ok`/`eos=1`；纯 decode 中位 **4.458 tok/s**（4.341–4.485），四类中位 short_qa 4.472 / code 4.444 / reasoning 4.465 / long_summary 4.369；long_summary（n=218–329）TTFT 中位 **58.78 s**；`prompt+gen` 最大 479≤1024；`results_e2.csv` |
| E3 300 MHz 稳定性 | E2 四类各连续 15 轮（4 次上电、60 轮）：decode CV 0.18–0.60%，首 3 轮→末 3 轮漂移 −0.63%~+0.54%，无挂死/LOAD 错误 |
| 分项计时首轮 | Turn 0 `encode_us=363`、`prefill_us=4,867,148`、`decode_us=54,786,275`、`decode_tps=4.454`（n=23，BOOT `31B7E2B8…`） |
| 有效带宽（反推） | 15.35–15.67 GB/s（中位 15.58，按 `W(n)=3,485,949,952+n×270,336 B` 口径）`[估算]` |
| 上下文上限 | 1024 token（`maxToken=1024`，须满足 `prompt_tokens + gen_tokens ≤ 1024`） |

完整数据与表格见 `docs/report/REPORT.md` §10、`docs/report/experiments/E-2026-12-15-timing-split.md`
与 `docs/report/experiments/results_e*.csv`。

## 产物哈希（本地 `build/` 与 `zcu102_app/out/`，均已 gitignore）

| 产物 | 字节数 | MD5 | 说明 |
|---|---:|---|---|
| 生产版 40 位 bit | 26,510,998 | `1DCCEFA65092BE4E8746F5E0302423EE` | WNS +0.015 / WHS +0.010；`build/export/edgellm_300mhz.bit` |
| 生产版 40 位 XSA | 4,641,969 | `4B3E2BF49B4FF7AF45ECF5AB67AECAE5` | `build/export/edgellm_300mhz.xsa` |
| 当前实验 BOOT | 27,006,920 | `8A64A523B75E9BDC0F209BCE2DCF95AD` | 计时拆分 + 长 prompt + prefill 流控；`zcu102_app/out/BOOT.bin` |
| 生产版 BOOT（历史） | 27,002,824 | `F370EEAC49A95C679B40F077692F96EC` | 两轮板级对话验证 |
| 修复版探针 bit | 26,510,998 | `5FDAEA4AEBB7A26DEA6408CECF8B2F17` | WNS +0.013 / WHS +0.010 |
| 修复版探针 BOOT | 27,002,824 | `4F825F4E2E4531035315A5520EADBC5F` | `LLAMA300` 卡验证通过 |

模型包（本地保留、不入库）：`llama0.bin` 2,109,472,768 B / MD5 `D79DA1E3…`；
`llama1.bin` 1,915,437,056 B / MD5 `7FC8F0AC…`；`tkz.bin` 433,869 B / MD5 `C5A4F2F2…`。
完整 SHA256/MD5 见 `docs/report/sources.md` 与 `docs/edgellm-zcu102.md`。

## 遗留项（`⬜`）

- 290/280 MHz 降频比特流与 E3 降频稳定性（需重新生成 bit/BOOT）；
- 板级功耗（无功率计）；
- ReAct 正式实验（侧线，已移出本仓库）。

## 复现前提

- 工具链：Vivado + Vitis-for-HLS 2026.1（`E:\Vivado\2026.1`）；Vitis Unified 2026.1.1
  （`G:\BaiduNetdiskDownload\2026.1.1`）；脚本默认仓库路径 `F:\FPGA`。
- 上游 RTL clone：`llama-fpga` commit `bdd9020` 置于 `build\tmp\repos\llama-fpga`。
- 模型包与比特流/BOOT 不在仓库内；模型哈希见上，构建步骤见 `docs/edgellm-zcu102.md`，
  上板步骤见 `docs/board-guide.md`。
