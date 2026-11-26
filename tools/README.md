# tools —— 主机侧小工具

| 文件 | 用途 |
|---|---|
| `putty.exe` | PuTTY 0.85 串口终端（接板卡 J83，115200 8N1；SHA256 见下） |
| `board_ssh.sh` | 空密码板卡 ssh/scp 免交互封装（root@192.168.137.50，支持 tar-over-ssh 传文件） |
| `install-cp210x.bat` / `restart-ftdi.bat` / `install-ftdi-driver.bat` | Windows 串口/JTAG 驱动安装与重启（CP210x ≥6.7） |
| `extract_shadow_from_fit.py` | 从 image.ub（FIT）里提取 /etc/shadow 的 root 行做校验 |
| `verify_fit_python3.py` | 校验 image.ub 内 rootfs 是否带 python3 及关键标准库 |
| `verify_net_image.py` | 校验 image.ub 内设备树/网络配置（DP83867 PHY + 固定 IP） |
| `qwen3_8b_budget.py` | Qwen3-8B 内存账与速度模型计算 |
| `qwen3_8b_facts.json` | 8B/4B/0.6B GGUF 的层数、张量类型构成等事实表 |
| `qwen3_8b_toolchain_check.sh` | 编译并验收 llama.cpp 主机版与 aarch64 交叉版（方案 S1） |

PuTTY 来源与校验：官方 `https://the.earth.li/~sgtatham/putty/latest/w64/putty.exe`，
sha256 `d01fdb5aae8f112526040a39b0bfb9e27d813003178645e65f8d1cfdb2a26c87`。

驱动安装脚本与 `putty.exe` 只在本机保留（二进制不入库）；上板流程见 `docs/board-guide.md`。
