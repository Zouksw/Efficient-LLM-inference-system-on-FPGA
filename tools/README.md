# tools —— 主机侧小工具

| 文件 | 用途 |
|---|---|
| `putty.exe` | PuTTY 0.85 串口终端（接板卡 J83，115200 8N1；SHA256 见下） |
| `install-cp210x.bat` / `restart-ftdi.bat` / `install-ftdi-driver.bat` | Windows 串口/JTAG 驱动安装与重启（CP210x ≥6.7） |
| `qwen3_8b_budget.py` | Qwen3-8B 内存账与速度模型计算（为 Qwen 适配评估保留） |
| `qwen3_8b_facts.json` | 8B/4B/0.6B GGUF 的层数、张量类型构成等事实表 |
| `qwen3_8b_layout.py` / `qwen3_8b_physmap.py` / `qwen3_8b_slices.py` | GGUF 布局、物理内存映射、切片分析 |
| `qwen3_8b_quality.py` / `qwen3_8b_single.cpp` / `qwen3_8b_cp_probe.cpp` | 量化质量、单算子对照与 copy 探针 |
| `qwen3_8b_fetch.sh` | 按 sha256 重新拉取 Qwen3-8B Q2_K 等 GGUF |
| `tkz_tokenize.py` | 主机侧 tokenizer（复现 PS `encode()`），`--check` 对照板级日志 |
| `parse_timing_log.py` | 串口日志 → per-turn CSV 解析器，`--selftest` 自检 |
| `zcu102_bench.ps1` | COM9 自动串口 bench：按 CSV prompt 发送并保存原始日志 |

历史工具（llama.cpp 路线已归档，仅用于复现旧记录，不要接入当前流程）：

- `board_ssh.sh`：旧板卡 ssh/scp 封装（现在板上无 Linux、无网络）。
- `qwen3_8b_toolchain_check.sh`：llama.cpp 主机/aarch64 构建验收。
- `extract_shadow_from_fit.py` / `verify_fit_python3.py` / `verify_net_image.py`：
  校验旧 `image.ub` 的 root 密码、python3 与网络配置。

PuTTY 来源与校验：官方 `https://the.earth.li/~sgtatham/putty/latest/w64/putty.exe`，
sha256 `d01fdb5aae8f112526040a39b0bfb9e27d813003178645e65f8d1cfdb2a26c87`。

驱动安装脚本与 `putty.exe` 只在本机保留（二进制不入库）；上板流程见 `docs/board-guide.md`。
