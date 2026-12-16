# tools —— 主机侧工具

| 文件 | 用途 |
|---|---|
| `tkz_tokenize.py` | 主机侧 tokenizer（复现 PS `encode()`），`--check` 对照板级日志 token 数 |
| `parse_timing_log.py` | 串口日志 → per-turn CSV 解析器，`--selftest` 自检 |
| `zcu102_bench.ps1` | COM9 自动串口 bench：按 CSV prompt 发送并保存原始日志 |
| `serial_capture.ps1` | 串口日志采集（配合自动 bench 使用） |
| `install-cp210x.bat` / `install-ftdi-driver.bat` / `restart-ftdi.bat` | Windows 串口/JTAG 驱动安装与重启（CP210x ≥6.7） |

`putty.exe` 为本地串口终端，不入库；官方来源：
`https://the.earth.li/~sgtatham/putty/latest/w64/putty.exe`，
sha256 `d01fdb5aae8f112526040a39b0bfb9e27d813003178645e65f8d1cfdb2a26c87`。
上板串口参数与流程见 `docs/board-guide.md`。
