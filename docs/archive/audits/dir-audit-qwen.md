# 目录审计：所有 `qwen` 命名目录的归属合规性

审计日期：2026-12-10。目的：确认没有把 LLaMA2-7B / EdgeLLM 的工作放在 `qwen` 命名的
目录里，并给出每个 `qwen` 目录的真实归属。

> **2026-12-14 注：本文是 12-10 的审计快照，路径状态已变。**
> `build/qwen3-8b/vivado/edgellm_rstfix_bd`（当时「在跑」）因配置错误已作废并删除；
> `build/llama2-7b/vivado/edgellm_plclk_20261210`（当时「已迁出」）已按
> [docs/archive/audits/disk-audit.md](disk-audit.md) 第 2 级删除，其继任者
> `build/llama2-7b/vivado/edgellm_rst_bd` 于 12-11 01:18 出比特流。
> 现行 LLaMA 上板包见 `edgellm/zcu102_app/sd/`，Qwen 卡暂存见
> `build/sd_candidate/qwen_dp/`。

## 结论摘要

- LLaMA2-7B 的 Vivado 工作已迁出 `build/qwen3-8b/vivado/`，新根目录为
  `build/llama2-7b/`。
- llama.cpp 上游源码快照（原 `build/qwen3-8b/src/llama.cpp-fpga`）已迁到中立的
  `build/third_party/llama.cpp-fpga`，它是 `hls/gemv_k` 与 Qwen GGUF 脚本共用的
  工具依赖，不属于任何单一模型。
- `build/qwen3-8b/` 剩余内容经逐项核对，均属 Qwen3-8B 线（模型、HLS 算子、
  Linux 启动件、模拟），合规。
- `qwen/edgellm/` 目录名带 `edgellm`，但内容是 **Qwen3-8B 的 RTL 生成产物**
  （`config/Qwen3_8B.json`、`gen/qwen3_8b_layer_commands.json`、
  `scala/QkNormHead.v` 等），归属 Qwen，合规；命名建议见文末。

## 逐项审计

| 目录 | 体积 | 内容 | 归属 | 判定 |
|---|---|---|---|---|
| `build/qwen3-8b/dl` | 11,290.1 MB | Qwen3-8B 的 Q8_0 / IQ2_M / corpus | Qwen3-8B | 合规 |
| `build/qwen3-8b/hls` | 4,109.8 MB | `p2tiled*` / `v5*` Vitis HLS 工作区（`gemm_tiled_q2k` 在 Qwen Q2_K 上调优） | Qwen3-8B | 合规 |
| `build/qwen3-8b/boot` | 286.2 MB | Qwen3-8B Linux 卡：`BOOT_*.BIN`、`llm_k.bit`、u-boot/bl31/dtb | Qwen3-8B | 合规 |
| `build/third_party/llama.cpp-fpga` | 209.4 MB | llama.cpp 上游源码快照（f5027fb），`hls/gemv_k/run_host_check.sh` 与 Qwen GGUF 脚本共用 | 共享工具依赖 | **已迁出**（原 `build/qwen3-8b/src/llama.cpp-fpga`） |
| `build/qwen3-8b/toolchain` | 138.0 MB | `aarch64-none-linux-gnu` 工具链 tar.xz | Qwen3-8B Linux 卡 | 合规 |
| `build/qwen3-8b/sim_qknorm_zcu102` | 69.8 MB | Qwen3 QK-norm 仿真 | Qwen3-8B | 合规 |
| `build/qwen3-8b/hls-probe` | 52.5 MB | `ws_201137`… 探针工作区 | Qwen3-8B | 合规 |
| `build/qwen3-8b/baremetal` | 26.6 MB | Qwen 裸机探针构建 | Qwen3-8B | 合规 |
| `build/qwen3-8b/ip` | 14.4 MB | `gemv_k` HLS IP | Qwen3-8B | 合规 |
| `build/qwen3-8b/lead` | 14.2 MB | GEMV v1–v5 csynth 报告 | Qwen3-8B | 合规 |
| `build/qwen3-8b/fpga` | 13.1 MB | `host/bin/llama-perplexity.exe` | Qwen3-8B 质量评估 | 合规 |
| `build/qwen3-8b/gemv_k_{hls,host,tiled}` | 2.2 MB | GEMV / tiled GEMM 主机检查 | Qwen3-8B | 合规 |
| `build/qwen3-8b/sim_qknorm*` | — | QK-norm 仿真 | Qwen3-8B | 合规 |
| **`build/qwen3-8b/vivado/edgellm_rstfix_bd`** | 384.1 MB | **LLaMA2-7B EdgeLLM ZCU102 构建（在跑）** | **LLaMA2-7B** | **待迁出** |
| `build/qwen3-8b/vivado/edgellm_plclk_20261210` | 566.9 MB | LLaMA2-7B EdgeLLM ZCU102 构建 | LLaMA2-7B | **已迁出** → `build/llama2-7b/vivado/` |
| `build/qwen3-8b/vivado/proj_llm_k` | 857.8 MB | v5 GEMV ZCU102 工程（Qwen3-8B 线） | Qwen3-8B | 合规 |
| `build/qwen3-8b/vivado/proj_llm_k_137` | 891.2 MB | 同上，137.5 MHz | Qwen3-8B | 合规 |
| `build/qwen3-8b/vivado/proj_llm_k_probe` | 12.0 MB | 探针版 | Qwen3-8B | 合规 |
| `qwen/baremetal` | 278.7 MB | Qwen 裸机探针平台 `zcu102_qwen` | Qwen3-8B | 合规 |
| `qwen/edgellm` | 22.7 MB | `config/Qwen3_8B.json`、`gen/qwen3_8b_layer_commands.json`、`scala/QkNormHead.v`、`scripts/*qwen*` | Qwen3-8B（用 EdgeLLM 生成器生成） | 合规 |
| `repro/qwen25` | 301.6 MB | Qwen2.5 AWQ 宏 GEMV | Qwen2.5 | 合规 |
| `build/repro/qwen25-awq` | 889.7 MB | Qwen2.5 AWQ 权重/检查件 | Qwen2.5 | 合规 |
| `build/repro/qwen25-hls` | 0.5 MB | Qwen2.5 HLS testbench | Qwen2.5 | 合规 |
| `build/qwen3-8b/sim_qknorm`、`sim_qknorm_vivado` | — | QK-norm 仿真 | Qwen3-8B | 合规 |
| `build/sd_candidate/qwen_baremetal_probe` | 25.6 MB | Qwen 探针 SD 包 | Qwen3-8B | 合规 |
| `qwen/baremetal/ws/*` | 274.4 MB | Vitis 工作区 | Qwen3-8B | 合规 |
| `react/runs/host-hotpotqa-qwen3-0.6b` | 0.1 MB | ReAct 评测轨迹 | Qwen3-0.6B | 合规 |
| `docs/archive/qwen3-8b` | 0.5 MB | 论文/方案归档 | Qwen3-8B | **已修正**，见下 |
| `.slim/deepwork/qwen-hybrid-refactor` | 0.0 MB | 工具侧进度文件 | 无关 | 合规 |

## 新目录布局

```
build/llama2-7b/            LLaMA2-7B（EdgeLLM kv260 变体 → ZCU102）专用
├── vivado/
│   └── edgellm_plclk_20261210/   已迁入
└── records/                     报告/日志归档位
```

`build/qwen3-8b/vivado/edgellm_rstfix_bd/` 仍在原位，因为 Vivado 正在其中构建；
构建收敛后立即迁到 `build/llama2-7b/vivado/`，`.bit`/`.xsa` 落到 `build/export/`。

后续新构建统一用：

```
vivado -mode batch -source scripts/create_bd_edgellm_zcu102.tcl \
       -tclargs F:/FPGA/build/llama2-7b/vivado/<run_name> bit
```

## 本轮修正的违规项

1. `build/qwen3-8b/vivado/edgellm_plclk_20261210/`（566.9 MB，LLaMA2-7B EdgeLLM
   ZCU102 构建）→ 已迁至 `build/llama2-7b/vivado/edgellm_plclk_20261210/`。
2. `build/qwen3-8b/vivado/edgellm_rstfix_bd/`（406.3 MB，同类）→ **已删除**。
   该目录是复位拓扑修正过程中在 qwen 路径下起的临时构建；构建中发现两处会直接
   导致设计失效的配置错误（见 `docs/zcu104-pspl-to-zcu102.md` §8），产物已判定
   无效，重新构建改为直接在 `build/llama2-7b/vivado/edgellm_rst_bd/` 进行。
   现在 `build/qwen3-8b/vivado/` 下已无任何 `edgellm*` 条目（实测计数 0）。
3. `docs/archive/qwen3-8b/papers/supp-date25-llama2-7b-kv260.md`
   （Li et al., DATE 2025：LLaMA2-7B 在 KV260 4 GB DDR 上的极限部署）
   → 已迁至 `docs/llama2-7b/papers/`。这篇文献正是当前 ZCU102 kv260 变体的
   直接参考，不属于 Qwen3-8B。
4. `build/qwen3-8b/src/llama.cpp-fpga/`（209.4 MB 的完整 llama.cpp fork，含 `.git`、
   `ggml`、`gguf-py`、`examples`）→ 已迁至 `build/third_party/llama.cpp-fpga/`，
   空的 `build/qwen3-8b/src/` 已删除。同步更新的引用：

   | 文件 | 改动 |
   |---|---|
   | `hls/gemv_k/run_host_check.sh` | L10 注释、L18 默认值 `$repo/build/third_party/llama.cpp-fpga` |
   | `qwen/baremetal/scripts/extract_gguf.py` | L36 `root / "build" / "third_party" / "llama.cpp-fpga" / "gguf-py"` |
   | `qwen/baremetal/scripts/verify_gguf_extract.py` | L20 同上 |
   | `tools/qwen3_8b_toolchain_check.sh` | L19 注释、L40 默认 `src_dir`、L85 相等判断 → `build/third_party/llama.cpp` |
   | `AGENTS.md` | L44 路径说明 |

`docs/archive/qwen3-8b/papers/` 剩余 5 篇（`embda.md`、`hummingbird.md`、
`llamaf.md`、`meadow.md`、`on-device-qwen2.5.md`）是当初为 Qwen3-8B 部署方案
收集的通用/邻域文献，保留在原处；若要求“只放 Qwen 专属材料”，应整体迁到
`docs/archive/papers/`，本次未动。

## 命名建议（未执行，避免打断脚本）
`qwen/edgellm/` 内容属 Qwen3-8B，但名字沿用了上游生成器名 EdgeLLM。若要消除歧义，
可改名为 `qwen/edgellm-gen/`；改名需同步 `qwen/edgellm/scripts/*.py` 中的相对路径，
本次未动。
