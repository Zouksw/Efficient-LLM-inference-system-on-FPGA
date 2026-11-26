# 进度看板

> 更新：2026-11-27 · 当前主线计划：[docs/plan-qwen3-8b.md](docs/plan-qwen3-8b.md)

## 一句话

Qwen3-8B 部署方案已定稿，主机侧基础工作完成大半；板上正式数据还没开始测。
旧线（Qwen 家族基线矩阵、M1 算子、ReAct、Hummingbird、hls4ml、DPU）都已收口或移出测试范围。

## 当前主线：Qwen3-8B @ ZCU102

| 阶段 | 状态 | 说明 |
|---|---|---|
| 内存账与方案 | ✅ | Q2_K 级可放下（余量：主机读数口径约 259 MiB，任务口径约 44 MiB） |
| 主机/交叉工具链 | ✅ | llama.cpp f5027fb 主机版 + aarch64 静态版（带 FPGA 后端）；产物在 `build/qwen3-8b/{host,aarch64}/bin/` |
| v5 K-quant GEMV 核 | 🔶 | 可移植 C 黄金模型 + HLS 实现 + 主机逐位对拍 + C 仿真测试平台已有；综合/协同仿真报告还没有 |
| llama.cpp FPGA 后端 | ✅ 仿真 | `chipdoctor/ggml-fpga/`：补丁、仿真模式、验收脚本；板上路径未验证 |
| 带宽探针比特流 | ✅ | 4 读 + 1 写通道；`build/export/llm_k_probe.bit` / `.xsa` |
| 最终比特流（v5 核进 BD） | ⬜ | 还没成功跑过一次 `write_bitstream` |
| BOOT.BIN 与板上脚本包 | ⬜ | 依赖最终比特流；板上事实采集脚本还没写 |
| 板上测量 | ⬜ | 全部未做（零正式数据） |

## 旧线状态

| 线 | 状态 | 结论 / 位置 |
|---|---|---|
| M0 系统与启动镜像 | ✅ | 自制 PetaLinux 镜像可启动、网络已通；`build/sdcard/` |
| M1 INT8 GEMV v4 | ✅ 综合定稿 | 7.95 GB/s（综合口径，双 128bit 口理论上限的 99.4%），未上板；`hls/gemv/` |
| Qwen 家族测试矩阵 | 🔶 材料齐 | 14 件 GGUF 在 `chipdoctor/models/`（约 14.6 GB，不入库）；正式基线未测 |
| ReAct 端侧复现 | 🔶 主机侧完成 | 代码与离线测试完成；板上正式 100 题待跑；`react/` |
| Hummingbird 8B 部署方案 | 📄 仅文档 | 与 8B 主线部分重叠；原文已归档 |
| hls4ml Jet-Tagger | 📄 已移出 | C 仿真通过、未综合；材料在 `hls4ml/` |
| Vitis AI DPU | 📄 已移出 | 模型与镜像在 `vitisai/`，不再上板 |

## 下一步（按顺序）

1. **质量门**：重新下载 Qwen3-8B Q2_K / UD-IQ2_M（清理时随临时目录删掉了，来源与 sha256 见计划文档），
   跑全集困惑度与 10 条 prompt 的格式合法率，确认 Q2_K 能不能用。
2. **内存闭合**：用主机实测运行时开销确定位宽档；不一定非要用 Q2_K。
3. **v5 核收尾**：C 仿真 → 综合 → 协同仿真（验收：每条突发 ≥64 拍）。
4. **最终比特流**：v5 IP 进 BD，综合/实现/`write_bitstream`；然后再做新 BOOT.BIN。
5. **上板**：只读事实包 → 纯 PS 基线 → 探针带宽 → 端到端（先 0.6B 再 8B）。
6. 旧线如有需要：补 WP0 基线数据（0.6B/0.5B/1.5B/1.7B）。
7. **板卡版本/DDR 口径**：记录套件标签（0432055-xx）与 SODIMM（AR#71961），确认动态 SPD 生效；实测 DDR 带宽后替换 17.06 GB/s 估算（见 docs/board-reference.md）。

## 已知阻塞 / 坑

- 板上正式数据为零。唯一一次板端 sweep（2026-10-27）口径不全（裸 shell 调试路径、没记 ctx/线程），只作量级参考。
- `write_bitstream` 没有成功先例；协同仿真没跑过。
- 本机 WSL 只有 archlinux，旧文档假设的 Ubuntu-22.04 + PetaLinux 构建环境已不可用；重出启动镜像暂时受阻。
- 第二张 SD 卡还没准备（上板实验要求原卡不动）。
- 板卡版本未记录、DDR 实际速率未确认：官方同型号板卡有 rev1.0/rev1.1 两代（内存条不同，AR#71961），工程静态配置 2133 但 FSBL 开动态 SPD，上板先核对（见 docs/board-reference.md）。
- 控制面吞吐（每 token 约 7.2 MB 要在 PS↔PL 间搬）没有实测。
- 提醒：清理期间同一目录还有另一个 AI 会话（ZCode）在跑构建；若 `build/` 又变大，直接删即可（全部可再生成）。
