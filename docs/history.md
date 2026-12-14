# 项目历史与各条路线（简版）

> 更新：2026-11-27 · 原始详细文档归档在 docs/archive/
>
> **2026-12-10 状态变更**：llama.cpp 后端/主线已删除并归档到
> [docs/archive/llama-backend/](archive/llama-backend/README.md)；当前主线是 EdgeLLM 裸机
> 整网数据流，见 [PROGRESS.md](../PROGRESS.md) 与 [docs/edgellm-zcu102.md](edgellm-zcu102.md)。
> 下文保留为历史记录，其中的文件路径和「现在」状态不再代表仓库现状。

## 总述

项目在 Xilinx ZCU102（XCZU9EG，PS 侧 4 核 A53＋4 GB PS DDR4；另有 512 MB PL DDR4 未用）上做 batch=1 大模型解码加速：以 roofline 为纲，
用 PL 侧权重流式 GEMV 把 decode 推向 PS DDR 带宽上限。2026-11-24 起主线是「Qwen3-8B 在 ZCU102
上的优化部署」，11-26 定稿：llama.cpp 当运行时、PL 只做 K-quant GEMV 直读 PS DDR、位宽压到 Q2_K 级。
其他线的停因：M0/M1 是主线底座（M0 已上板但 WP0 基线未回填，M1 停在综合、未验收）；2026-10-26 测试窗口收窄为
Qwen 家族（≤4B 共 8 件），hls4ml 与 Vitis AI DPU 被移出；Hummingbird 只是 8B 论文方案、没实现，其「8B 必须卸载」
被主线改写成「Q4 放不下、Q2_K 放得下」；ReAct 没被移出测试范围，但停在真机 pilot，正式 100 题没跑。

## 各条路线

### M0：系统上板与 SD 启动镜像

- **做了什么**：搭 Vivado/Vitis 2026.1（CORE 许可）与 PetaLinux 2026.1，做纯 PS 平台底座（GP0 控制面、HP 口留给
  数据面），产出自制 SD 启动镜像；更早的 v1 板载硬件医生已在 2026-10-15 删除，只留 regio 控制面。
- **现在**：系统已上板（10-27 首启、10-29 串口登录、11-12 修好 GEM3 网口后固定 IP 192.168.137.50、ssh
  可达），仍欠 root 空密码加固；WP0 基线一个数都没回填；现役比特流是纯 PS 版、4 个 HP 口未使能，数据面要重出。
- **关键数字**：BOOT.BIN 28,475,568 B、image.ub 62,254,935 B（板上核对）；MemTotal 预期约 3.9GB（仓库无板上
  实测记录）；PS DDR4 理论峰值约 17.06 GB/s（2133 MT/s×64 bit，工程配置；官方现行条支持到 DDR4-2666，见 [board-reference.md](board-reference.md)），板上带宽实测为零。
- **材料**：build/sdcard/、build/export/llm_platform.xsa、scripts/make_sd.sh、scripts/create_bd_llm_top.tcl。

### M1：自研 INT8 GEMV 算子

- **做了什么**：四轮迭代把 1024×1024 INT8 GEMV（decode 主热点）从 v1 逐字节加载做到 v4 段循环扁平化＋宽 x 预取
  （中间有 v2/v2a 宽读、v3 双 128 bit 端口）。
- **现在**：v4 定稿，C 仿真与黄金参考逐位一致；C/RTL 协同仿真、BD 集成、上板实测都没做。仓库早期把 M1 标
  「完成」，但验收线是 ≥8 GB/s、7.95 是综合口径——严格讲未验收。
- **关键数字**：32,877 cycles @250MHz＝0.132 ms，等效权重带宽 7.95 GB/s＝双 128 bit 端口理论上限 8 GB/s 的
  99.4%，v1→v4 提速 79.5×（综合口径，非实测）；时序估计 2.92ns 对 4ns 有余量，DSP 17（约 0.7%）。
- **材料**：hls/gemv/（源码、测试平台、RESULTS.md、reports/）；v4 的段循环后来演进为 8B 主线的 v5 K-quant
  核，代码在 hls/gemv_k/。

### ReAct：智能体端侧复现（HotpotQA / FEVER）

- **做了什么**：2026-10-24 立项移植 ysymyth/ReAct 的 HotpotQA/FEVER 协议：agent 循环与 Wikipedia 环境只用
  Python 标准库，LLM 走板上 llama-server；协议常量逐字核对官方 notebook，官方 seed233 采样 500 题两套入库，
  离线测试 105 例全绿。
- **现在**：2026-11-12 真机首跑暴露 Qwen3 思考模式打碎 stop 解析，已修（chat 模板级关思考、去掉字面
  /no_think 拼接），raw 补全格式正确；正式 T1 replay 与 T2 主机循环各 100 题没跑，wiki_cache 只录了 10 条，
  板上小跑 2 题 EM=0（单题墙钟 242–365 秒，另 1 题网络重试耗尽）。
- **关键数字**：离线 105 用例 0 失败（Python 3.12 与 3.9 双口径）、桩服务器双任务冒烟 EM=1/1；板上 2 题
  EM=0 只是链路验证，不代表效果；-c 4096 下峰值内存约 1.4GB（估算）。
- **材料**：react/zcu102/（README、PORT_NOTES.md、deploy/）、react/data/、react/runs/；这条线没被移出测试
  范围，只是停在 pilot 后，板卡窗口先让给了 8B 主线。

### Hummingbird：LLaMA3-8B 部署方案（论文复现）

- **做了什么**：2026-10-24 读 ICCAD'25 论文，回答「复现时 LLaMA3-8B 在 ZCU102 上怎么部署」：GPTQ 对称 INT4
  权重 3.49GB、FP16 嵌入表 1.05GB 卸到 SD 卡直通 PL、KV INT8 4096 ctx 占 256MiB、4 个 HP 口；并列出论文没
  交代的四个复现缺口与 H0–H4 阶梯。
- **现在**：仅文档方案，无代码无权重（论文未开源，复现等于自研）；资产清单五项（Llama-3.1-8B 权重、GPTQ
  环境、导出器、参考锚点、SD 卡）全未启动。它是并行研究线、不是测试对象，主线也没沿用它的 SD 直通/双存储形态。
- **关键数字**：论文 KV260 实测 4.8 tok/s（19.2GB/s、利用率 94%）、ZCU104 双核 8.6；ZCU102 单存储估算约
  4.5 tok/s；8B 的 Q4_K_M 约 4.9GB，超 CPU 路线 3.5GB 预算，CPU 形态只够跑小模型对照。
- **材料**：Hummingbird 部署方案原文（已归档在 docs/archive/）、论文笔记 docs/archive/qwen3-8b/papers/hummingbird.md。

### hls4ml Jet-Tagger：已移出测试范围

- **做了什么**：用 hls4ml 0.8.1 把 Jet-Tagger 的 Keras 分类模型转成 HLS 工程并跑 C 仿真，环境由 uv 管理
  （pyproject.toml＋uv.lock 锁定），工程与日志留在仓库。
- **现在**：C 仿真通过、综合没启动；2026-10-26 测试窗口收窄为只测 Qwen 家族 LLM 后，随 dataflow 线一起移出
  测试范围，不再追修；板上没跑过，数字全是仿真口径。
- **关键数字**：Keras 评估准确率 0.7644 vs HLS C 仿真 0.7651，argmax 一致率 99.27%，MSE 0.00108（10 epoch、
  1 万评估样本）。
- **材料**：hls4ml/（jettagger-prj/、logs/csim_summary.json）。

### Vitis AI DPU 对照：已移出测试范围

- **做了什么**：为 CNN 对照备料：Vitis AI 3.0 的 ZCU102 DPU 镜像（3,429,816,507 B）与 3 份 xmodel
  （ResNet50、MobileNetV2、SSDLite），字节数与 md5 记在 MANIFEST。
- **现在**：从未烧写、没上板实测；2026-10-26 同轮收窄移出测试范围，材料只在磁盘存档。停因是定位冲突：本板
  Vitis AI 冻结在 3.0，DPU 是 CNN 加速器、没有 transformer/LLM 算子，LLM 加速只能走自研 HLS。
- **关键数字**：镜像 3,429,816,507 B；3 份 xmodel 各 26.7MB、4.3MB、5.7MB；DPU 无 LLM 算子是文档结论，非实测。
- **材料**：vitisai/（DPU 镜像与 xmodels/）、chipdoctor/models/MANIFEST.md。

### Qwen 家族测试矩阵：备料完成，板上基线未回填

- **做了什么**：等板期把模型测试矩阵收窄成 Qwen 家族专用（2026-10-26）：8 件 Qwen GGUF 入库、6 件非 Qwen
  只存档；14 件 GGUF 全做 md5/元数据校验（资产总账 0 缺口），交叉编译 llama.cpp master f5027fb 静态
  四件（cli/server/bench/quantize）。
- **现在**：备料 100%，WP0 基线表（docs/archive/RESULTS-WP0-template.md）还是空的；唯一的板上吞吐是 2026-10-27 一次
  sweep，没记 ctx 与线程数、0.6B 那次还在思考模式，不能当基线。8B 不在这个矩阵里（MANIFEST 最大到 4B），
  是另起的并行研究线。
- **关键数字**：0.6B Q4/Q5/Q8 分别 396.7MB、444.4MB、639.4MB；1.7B Q4 1.11GB；4B-Instruct-2507 Q4
  2.50GB；板上 10-27：0.6B prompt 8.5 t/s、decode 4.8 t/s，4B 1.1/0.9 t/s（实测，口径不全）。
- **材料**：chipdoctor/models/MANIFEST.md、chipdoctor/deploy/out/aarch64-master/（BUILD-INFO.md）、bench/；
  测试方案已归档。

### Qwen3-8B 部署：当前主线

- **做了什么**：2026-11-24 起点是零（全仓没有 8B 记录与模型）；读五篇论文、写三份候选方案 A/B/C，11-26 定稿
  唯一执行版：A 做主干，llama.cpp f5027fb 加一个 ggml 后端，PL 只做 K-quant GEMV 直读 PS DDR；M1 的 v4
  段循环演进成 v5 核（hls/gemv_k/）。
- **现在**：主机侧推进中：工具链已通（主机版齐、aarch64 交叉版后端还缺件）、v5 核主机对拍通过、后端仿真与
  探针比特流在跑；板上仍是零，8B 没跑起来，write_bitstream 此前没有一次成功记录，控制面吞吐没有数；上板
  里程碑 S12–S18 全等板卡。
- **关键数字**：8B Q2_K 3,281,733,440 B，任务口径余量约 43.8 MiB（主机读数口径 258.7 MiB）；每 token 读约
  3.07GB；估算 decode 2.4–4.4 tok/s、中心 3.5–4.0（利用率 80%、控制面 500MB/s）；纯 PS 基线估 0.5–1.0
  tok/s、4B 退路约 4.8；精度代价：Q2_K 前 16 块困惑度 +16.1%，10 条中文 prompt 格式合法 6/10（Q8_0 8/10）。
- **材料**：docs/archive/qwen3-8b/（deployment-plan.md、papers/、proposals/、surveys/）、hls/gemv_k/、
  scripts/create_bd_llm_k.tcl、tools/qwen3_8b_*；简化版计划见 docs/plan-qwen3-8b.md。早期「≥7B 全排除」
  已改为「≥7B 的 Q4 排除」。

## 归档说明

详细旧文档已移到 docs/archive/ 下：调研总纲、测试方案、上板手册与快速上板记录、材料核验报告、ReAct 复现方案、
Hummingbird 部署方案等，旧 README/PROGRESS 快照与 WP0 结果模板也在其中。本页只做索引、不复抄细节；
原始数字与证据以归档原文和三份权威清单为准：
chipdoctor/models/MANIFEST.md（模型）、chipdoctor/deploy/out/aarch64-master/BUILD-INFO.md（二进制）、
hls/gemv/RESULTS.md（算子）。当前计划与上板操作另有简版：docs/plan-qwen3-8b.md、docs/board-guide.md。
