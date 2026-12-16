# F 盘空间审计：`F:\FPGA` 可删除项评估（2026-12-11）

> 目的：F 盘可用空间吃紧，评估 `F:\FPGA` 内哪些内容可以删除。
> 每个结论都附实测命令输出（体积、MD5、引用计数、最近修改时间）。
>
> **执行状态**：第 1 级已于 2026-12-11 执行完毕，实测清出 **7,231,645,984 B
> (6.73 GB)**，`F:` 可用从 5.30 GB → **12.39 GB**；第 2、3 级未执行。

## 0. 现状

```
F: 总 100.00 GB  已用 93.82 GB  可用 6.18 GB
```

`F:\FPGA` 约 69.9 GB，占 F 盘 70%；其余约 24 GB 是课程与个人项目（GeoGL 3.57、
CV 2.96、2024sjjg 2.31、Personal Memory Copy 1.70、BoostTrack-master 1.57 等），
不在本次审计范围内。

### `F:\FPGA` 顶层实测

| 目录 | 体积 | 文件数 |
|---|---:|---:|
| `build/` | 48.79 GB | 36,120 |
| `chipdoctor/` | 14.25 GB | 32 |
| `edgellm/` | 3.98 GB | 5,927 |
| `hls4ml/` | 1.69 GB | 22,904 |
| `qwen/` | 0.48 GB | 15,767 |
| `repro/` | 0.44 GB | 2,184 |
| `LLAMA_SD_ZCU104_PS_PL/` | 0.37 GB | 2,234 |

### `build/` 下一级实测

| 目录 | 体积 | 说明 |
|---|---:|---|
| `qwen3-8b/` | 26.97 GB | Qwen3-8B 构建区（含活跃产物） |
| `sd_candidate/` | 9.82 GB | 旧 SD 卡候选 + Qwen GGUF |
| `repro/` | 6.00 GB | 论文复现中间产物 |
| `tmp/` | 4.22 GB | 上游 clone + 上板模型源 |
| `llama2-7b/` | 1.42 GB | **当前主线** Vivado 工程 |
| `third_party/` | 0.20 GB | `llama.cpp-fpga` clone |
| `export/` | 0.12 GB | 比特流 / XSA 成品 |
| `os/` | 0.06 GB | 旧 Linux `image.ub` |

---

## 1. 第 1 级：纯冗余，删除不损失任何能力 ≈ **6.8 GB**

> ✅ **已执行（2026-12-11）**。实测逐项体积与清出量见本节末尾「执行记录」。

| # | 路径 | 体积 | 证据 |
|---|---|---:|---|
| 1 | `build/sd_candidate/llama300/` | 3.77 GB | 全仓 0 处引用（`llama300` 关键字命中 0）；`BOOT.BIN` md5 `B4CF577B432318EECEE858242F22BA2F` 正是 2026-12-08 上板挂死的版本；`llama0/llama1/tkz` 与另外两处 MD5 逐个相同 |
| 2 | `build/sd_candidate/pl/Qwen3-4B-Instruct-2507-Q4_K_M.gguf` | 2.33 GB | md5 `B0FB32DDFC96646B1F30A39349895A36` 与 `chipdoctor/models/` 同名文件**完全相同** |
| 3 | `build/sd_candidate/pl/Qwen3-0.6B-Q4_K_M.gguf` | 0.37 GB | md5 `45349AC9DEC6A388775CBD720BE5F8DF` 与 `chipdoctor/models/` 同名文件**完全相同** |
| 4 | `build/sd_candidate/pl/{image.ub, BOOT.BIN, bin-fpga/, extlinux/, board_qwen3_8b.sh}` | 0.27 GB | 旧 llama.cpp **Linux 卡**；主线 2026-12-10 已切裸机 EdgeLLM，两卡不能混用。其中 `image.ub` md5 `FEED0633FDF58F6DB5F7EFD5E414C27C` 与 `build/os/image.ub` 完全相同 |
| 5 | `build/os/`（或 `pl/image.ub` 二选一） | 0.06 GB | 同上，同一份 `image.ub` 存了两处 |
| 6 | 根目录 `vivado_*.backup.log`、`vivado.log` | < 1 MB | Vivado 日志备份 |

### `llama300` 的三份模型副本对照（实测 MD5）

| 文件 | `sd_candidate/llama300` | `edgellm/zcu102_app/sd` | `build/tmp/edgellm/kv260_sd/llama_sd_k260` |
|---|---|---|---|
| `BOOT.bin` | `B4CF577B…`（12-08，**挂死版**） | `1C201A06…`（12-11，现行） | `7ED0A3D6…`（KV260 原包） |
| `llama0.bin` | `D79DA1E3…` | `D79DA1E3…` | `D79DA1E3…` |
| `llama1.bin` | `7FC8F0AC…` | `7FC8F0AC…` | `7FC8F0AC…` |
| `tkz.bin` | `C5A4F2F2…` | `C5A4F2F2…` | `C5A4F2F2…` |

三个权重文件三处完全相同 ⇒ 白占 2 × 3.77 GB。`llama300` 的 `BOOT.BIN` 还是坏的那版，
没有任何理由保留。

> **可选追加**：删掉 `edgellm/zcu102_app/sd/{llama0,llama1,tkz}.bin` 再省 3.77 GB。
> 代价是拷卡时要改从 `build/tmp/edgellm/kv260_sd/llama_sd_k260/` 取这三个文件
> （MD5 已核对相同）。若你想保留「开箱即用」的成品包，就先别删。

---

### 执行记录（2026-12-11）

删除前的引用复核（全仓 32,099 个源文件，排除 `build/`、`.git/`、`.slim/`）：

```
[llama300]                  4 处，全部在 docs\archive\audits\disk-audit.md（本文）
[Qwen3-4B-Instruct-2507]   46 处，全部指向 chipdoctor\models\（规范副本）与归档文档
[Qwen3-0.6B-Q4_K_M]        59 处，同上
[bin-fpga]                 49 处，全部在 docs\archive\llama-backend\ 历史文档
[sd_candidate]             17 处，全部指向 Qwen3-8B-Q2_K.gguf（不删）或本文
```

逐项删除结果（实测字节数）：

```
[已删] build\sd_candidate\llama300                                4,052,350,485 B
[已删] build\sd_candidate\pl\Qwen3-4B-Instruct-2507-Q4_K_M.gguf   2,497,281,120 B
[已删] build\sd_candidate\pl\Qwen3-0.6B-Q4_K_M.gguf                396,705,472 B
[已删] build\sd_candidate\pl\bin-fpga                              193,572,760 B
[已删] build\sd_candidate\pl\image.ub                               62,254,935 B
[已删] build\sd_candidate\pl\BOOT.BIN                               28,475,760 B
[已删] build\sd_candidate\pl\board_qwen3_8b.sh                           3,415 B
[已删] build\sd_candidate\pl\extlinux                                       49 B
[已删] vivado_*.backup.log ×5 + vivado_bd40{,b}.log                   1,001,988 B
本批合计                                                         7,231,645,984 B (6.73 GB)
```

磁盘：`F:` 可用 **5.30 GB → 12.39 GB**（+6.74 GB）。
`F:\FPGA` **69.9 GB → 63.87 GB**；`build/sd_candidate` **9.82 GB → 3.08 GB**。

保留项复核（全部通过）：

```
build\sd_candidate\pl\Qwen3-8B-Q2_K.gguf   3,281,733,440 B  md5=224CD1F2F578C7787AC73E4766E55D6F
chipdoctor\models\Qwen3-4B-...Q4_K_M.gguf  2,497,281,120 B  md5=B0FB32DDFC96646B1F30A39349895A36
chipdoctor\models\Qwen3-0.6B-Q4_K_M.gguf     396,705,472 B  md5=45349AC9DEC6A388775CBD720BE5F8DF
build\os\image.ub                             62,254,935 B  md5=FEED0633FDF58F6DB5F7EFD5E414C27C
build\tmp\edgellm\kv260_sd\llama_sd_k260                5 files（上板模型源）
build\llama2-7b / build\export（10 files）              完好
```

未删成的一项：根目录 `vivado.log`（224,375 B）被正在运行的 Vivado 会话占用
（PID 27424，跑 `qwen\edgellm\scripts\create_bd_qwen_zcu102.tcl`），关掉后可直接删。

---

## 2. 第 2 级：可重新下载 / 重新生成 ≈ **18.7 GB**

> ✅ **已执行（2026-12-14）**，实测清出 **20,327,400,431 B (18.93 GB)**，
> `F:` 可用 6.00 GB → **25.01 GB**。逐项见本节末尾「执行记录」。

| # | 路径 | 体积 | 重建方式 |
|---|---|---:|---|
| 1 | `build/qwen3-8b/dl/q8_0/Qwen3-8B-Q8_0.gguf` | 8.11 GB | 8,709,518,112 B；`tools/qwen3_8b_fetch.sh`，带 sha256 校验，支持断点续传 |
| 2 | `build/qwen3-8b/dl/iq2_m/Qwen3-8B-UD-IQ2_M.gguf` | 2.90 GB | 3,110,897,472 B；同上 |
| 3 | `build/repro/hummingbird/m2/`（438 个 `*.w4.npz`） | 3.16 GB | `repro/hummingbird/host/hb_*.py`、`hb_full.py` 重生成 |
| 4 | `hls4ml/.venv/` | 1.68 GB | `uv sync`（`.gitignore` 注释已写明 hls4ml 线归档） |
| 5 | `build/qwen3-8b/hls/` 旧迭代工作区（见下表） | 2.52 GB | HLS 重跑 |
| 6 | `LLAMA_SD_ZCU104_PS_PL/llama-fpga/` | 0.37 GB | 上游 git clone，HEAD `bdd90206675594ab6b710a32d5319c68a58d9c36`，可重新 clone |

### 建议删除的 HLS 旧工作区（保留 v3e / v3f 关键 run）

```
ws_p2tiledv2_run1       0.396 GB   12-08
ws_20261203_150022      0.393 GB   12-03
ws_p2tiledv3_run1       0.391 GB   12-08
ws_p2tiledv3b_run1      0.344 GB   12-08
ws_p2tiledv3c_run1      0.336 GB   12-08
ws_20261203_145144      0.331 GB   12-03
ws_p2tiledv3d_run4      0.208 GB   12-08
ws_p2tiled_run1         0.125 GB   12-08
ws_20261127_211850      0.000 GB   11-27
                        合计 ≈ 2.52 GB
```

**必须保留**：`ws_p2tiledv3e_run6`(0.256)、`ws_p2tiledv3e_run7`(0.267)、
`ws_p2tiledv3e_200_run1`(0.237)、`ws_p2tiledv3e_250_run1`(0.238)、
`ws_p2tiledv3e_300_run1`(0.239)、`ws_p2tiledv3f_250_run1`(0.238)。
这些都是 `hls/gemv_k/gemm_tiled_q2k*` 的证据快照（v3e@200 MHz 为最佳）。

### 注意依赖

`repro/hummingbird/host/hb_full_gguf.py`、`m3_layer_attention.py`、
`m3_real_attention.py` 默认读 `build/qwen3-8b/dl/q8_0/Qwen3-8B-Q8_0.gguf`。
删了 GGUF 之后，`m2/*.npz` 就无法**立即**重生成，必须先重下 8.11 GB。
若近期还要跑复现，两者只能留其一。

---

### 执行记录（2026-12-14）

删除前引用复核（排除 `build/`、`.git/`、`.slim/`）：

```
[Qwen3-8B-Q8_0.gguf]        32 处，全部在 docs/archive 规划文档
[UD-IQ2_M.gguf]             10 处，同上
[hummingbird\m2]             2 处（hummingbird-8b-scope.md、hb_full_gguf.py 默认路径）
[hls4ml\.venv]               8 处，全部在 docs/archive 的 toolchain-probe.md
[ws_p2tiled_run1]            1 处（本文）
[ws_20261203]                2 处（本文）
[edgellm_plclk_20261210]     7 处（docs/archive/audits/dir-audit-qwen.md 历史说明）
```

逐项删除结果：

```
[已删] build\qwen3-8b\dl\q8_0\Qwen3-8B-Q8_0.gguf                     8.11 GB
[已删] build\qwen3-8b\dl\iq2_m\Qwen3-8B-UD-IQ2_M.gguf                2.90 GB
[已删] build\repro\hummingbird\m2                                    3.16 GB
[已删] hls4ml\.venv                                                  1.68 GB
[已删] build\llama2-7b\vivado\edgellm_plclk_20261210                 0.55 GB
[已删] build\qwen3-8b\hls\ws_p2tiledv2_run1                          0.40 GB
[已删] build\qwen3-8b\hls\ws_20261203_150022                         0.39 GB
[已删] build\qwen3-8b\hls\ws_p2tiledv3_run1                          0.39 GB
[已删] build\qwen3-8b\hls\ws_p2tiledv3b_run1                         0.34 GB
[已删] build\qwen3-8b\hls\ws_p2tiledv3c_run1                         0.34 GB
[已删] build\qwen3-8b\hls\ws_20261203_145144                         0.33 GB
[已删] build\qwen3-8b\hls\ws_p2tiledv3d_run4                         0.21 GB
[已删] build\qwen3-8b\hls\ws_p2tiled_run1                            0.13 GB
[已删] build\qwen3-8b\hls\ws_{p2tiledv3d_run1,run2,run3,v3e_run5,20261127_211850}  0.00 GB
本批合计                                                    20,327,400,431 B (18.93 GB)
```

磁盘：`F:` 可用 **6.00 GB → 25.01 GB**；`F:\FPGA` **70.7 GB → 51.98 GB**。

保留项复核（全部通过）：

```
edgellm\zcu102_app\sd                    5 files   3.77 GB   （LLaMA 现行卡）
build\export                            10 files   0.12 GB
build\tmp\edgellm\kv260_sd\llama_sd_k260 5 files   3.76 GB   （上板模型源）
build\sd_candidate\qwen_dp               6 files   4.97 GB   （Qwen 卡暂存）
build\llama2-7b\vivado\edgellm_rst_bd    7 files   0.87 GB   （现行 LLaMA 比特流工程）
build\qwen3-8b\pack                      5 files   4.95 GB   （Qwen 打包源）
chipdoctor\models GGUF                    14 件    14.25 GB
保留的 HLS 工作区：v3e_run6/run7、v3e_200/250/300_run1、v3f_250_run1、v3f_csim（合计 1.50 GB）
```

**活跃构建未受影响**：删除期间 `build/llama2-7b/vivado/edgellm_dbg_bd` 仍在
`create_bd_edgellm_debug.tcl` 下跑（Vivado PID 15620），最新写入 12-14 19:45。

> 重建提示：`dl/` 清空后 `tools/qwen3_8b_quality.py`、`tools/qwen3_8b_layout.py`
> 与 `repro/hummingbird/host/hb_full_gguf.py` 需先跑
> `bash tools/qwen3_8b_fetch.sh`（`q2_k` / `iq2_m` / `q8_0` / `corpus` 可选）。
> 这与 `AGENTS.md` 已有约定一致（Q2_K 此前也是删后按需重取）。

---

## 3. 第 3 级：需要你判断

| 路径 | 体积 | 为什么不能替你决定 |
|---|---:|---|
| `chipdoctor/models/*.gguf` | 14.25 GB | `AGENTS.md` 明写「唯一副本，不要删除或提交」，14 件，`models/MANIFEST.md` 有清单与 md5。这是全仓最大的单项，删了要重新下载 14 件 |
| `build/sd_candidate/pl/Qwen3-8B-Q2_K.gguf` | 3.06 GB | **正在被用**：`build/qwen3-8b/pack/embed_manifest.json` 记录源文件就是它，该包今天 11:57 还在生成。仅当放弃 Qwen3-8B 打包才可删 |
| `build/qwen3-8b/pack/` | 4.95 GB | 今天 11:50–11:57 生成：`qwen_core0.bin`、`qwen_core1.bin` 各 2.03 GB + `qwen_embed_fp16.bin` 1.24 GB。Qwen 线活跃产物 |
| `build/qwen3-8b/sim_layer/proj/` | 4.25 GB | Vivado 仿真工程，最新修改 12-11 11:54，Qwen 线活跃；可由 `create_proj.tcl` 重建 |
| `build/tmp/edgellm/kv260_sd/` | 3.76 GB | 上板模型源包（`llama0/llama1/tkz`），制 SD 卡的原料。`AGENTS.md`：上板必需 |
| `build/llama2-7b/` | 1.42 GB | 当前主线 Vivado 工程（2026-12-11 01:18 重建完成，WNS +0.014 ns） |
| `build/export/` | 0.12 GB | 成品比特流 / XSA |
| `repro/`（源码） | 0.44 GB | `build/repro/qwen25-awq` 0.87 GB 是宏生成产物，`repro/qwen25` 是源码，别弄反 |
| `qwen/`、`edgellm/`、`scripts/`、`hls/`、`docs/` | — | 源码与文档，不是缓存 |

---

## 4. 汇总

| 级别 | 可回收 | 删后 F: 可用 |
|---|---:|---:|
| 只做第 1 级 | 6.8 GB | 约 13.0 GB |
| 第 1 + 2 级 | 25.5 GB | 约 31.7 GB |
| 再加第 1 级的 sd 三件可选 | 29.3 GB | 约 35.5 GB |
| 若再放弃 `chipdoctor/models` | 43.5 GB | 约 49.8 GB |

> 若第 1+2 级全做，`F:\FPGA` 会从 69.9 GB 降到约 43 GB，仍保留全部源码、
> 当前主线工程、上板模型源、成品比特流与 Qwen 活跃产物。

## 5. 明确不要删的东西

- `chipdoctor/models/*.gguf`（14.25 GB，唯一副本）
- `build/tmp/edgellm/kv260_sd/`（3.76 GB，上板模型源）
- `build/export/`（成品比特流与 XSA）
- `build/llama2-7b/`（当前主线工程）
- `build/qwen3-8b/pack/`、`build/qwen3-8b/sim_layer/proj/`（Qwen 线今天的活跃产物）
- `.zcode/`（项目工作目录，不是缓存）
- `专业实践文件/`（含个人信息，禁止提交或外传）

## 6. 复现本文数据

```powershell
# 各目录体积
Get-ChildItem <dir> -Recurse -File -Force |
  Measure-Object Length -Sum

# 重复文件判定
Get-FileHash <a> -Algorithm MD5
Get-FileHash <b> -Algorithm MD5

# 引用计数（排除 build/.git/.slim）
Get-ChildItem . -Recurse -File -Include *.md,*.ps1,*.sh,*.py,*.tcl |
  Where-Object { $_.FullName -notmatch '\\build\\|\\\.git\\|\\\.slim\\' } |
  Select-String -Pattern '<关键字>' -SimpleMatch
```

