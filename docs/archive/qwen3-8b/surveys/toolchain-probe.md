# 工具链探针报告（toolchain-probe）

> 探测日期：2026-11-24 12:30–18:56（+08:00）· 工作目录 `F:\FPGA`
> 执行环境：Git Bash（`uname -a` → `MINGW64_NT-10.0-26200 Zoukswei 3.4.10-bc1f6498.x86_64 … x86_64 Msys`，`BASH_VERSION=5.2.37(1)-release`）
> 主机：i9-13900HX（24 核 / 32 线程），内存 13.7 GB（`Get-CimInstance Win32_Processor` / `Win32_ComputerSystem`）
>
> 约定：除第 1 项 Vitis HLS 实跑外全部是只读查询，未安装、未卸载、未改任何配置或仓库已有文件。每节列出的「命令」是本次实际执行的形式（个别很长的参数以 `…` 省略），「输出」是实际输出的摘录，截断处标 `…`。本机 shell 里的 `grep` 是一个包装函数，因此涉及管道的过滤一律改用 `command grep`。

## 0. 结论速览

| # | 探测项 | 结论 |
|---|---|---|
| 1 | Vitis HLS 2026.1 实跑 | ✅ 跑通。C 仿真 23 s 并打印 `CSIM PASSED`，综合 48 s，全流程 94.8 s；综合报告与存档的 `csynth_v4.rpt` 除日期行外逐字节一致 |
| 2 | Python | ✅ uv 0.13.5 → Python 3.12.15；已装 numpy 2.5.4；**未装** torch / gguf / pytest |
| 3 | GPU 与 CUDA | ✅ RTX 4060 Laptop GPU，8188 MiB；CUDA 11.8 运行时可加载、可见 1 块 GPU。但项目 Python 环境里没有 GPU 版框架 |
| 4 | WSL | ⚠️ 只剩 `archlinux`；`Ubuntu-22.04` 已不存在（`WSL_E_DISTRO_NOT_FOUND`）；ZCU-102 的 PetaLinux 与工程被迁到 `~/zcu102/`，但主机二进制因路径失效无法执行 |
| 5 | aarch64 交叉编译 | ❌ `aarch64-linux-gnu-gcc` 不在；Windows 侧也没有面向 Linux 的 aarch64 交叉链；只有裸机链能运行 |
| 6 | 原生编译器与构建工具 | ⚠️ gcc / g++ 15.2.0 在 PATH；cmake、ninja、MSVC 都不在 PATH（cmake / ninja 只在 Vivado 目录内有，MSVC 未安装） |
| 7 | 网络 | ✅ 经代理访问 huggingface.co 与 arxiv.org 均 HTTP 200；hf-mirror.com 直连 HTTP 200 |
| 8 | 磁盘 | F: 剩余 43.8 GiB（47,005,003,776 B），共 100 GiB |
| 9 | 板卡 | ❌ `ping` 4 发 0 收；`ssh` 连接超时 |

---

## 1. Vitis HLS 2026.1（实跑 M1 GEMV）

### 1.1 可执行文件在位情况

除 `vitis.bat`（本次实跑入口）外，下面其余文件只列路径，均未运行。

命令：

```bash
find "E:/Vivado/2026.1" -maxdepth 5 -iname 'xsim*' 2>/dev/null
find "E:/Vivado/2026.1" -maxdepth 5 \( -iname 'vivado.bat' -o -iname 'vivado.exe' \)
find "E:/Vivado/2026.1" -maxdepth 5 -iname 'vitis_hls*'
ls -la --time-style=long-iso <下表各路径>
```

输出（摘录）：

| 用途 | 路径 | 大小 | 状态 |
|---|---|---|---|
| Vitis 入口（本次实跑用） | `E:\Vivado\2026.1\Vitis\bin\vitis.bat` | 18,393 B | 在位 |
| Vitis HLS 引擎 | `E:\Vivado\2026.1\Vitis\bin\unwrapped\win64.o\vitis_hls.exe` | 49,664 B | 在位，但**没有** `vitis_hls.bat` 包装器（与 `README.md`「环境要求」里的说明一致） |
| Vivado（出比特流） | `E:\Vivado\2026.1\Vivado\bin\vivado.bat` | 1,500 B | 在位 |
| Vivado 本体 | `E:\Vivado\2026.1\Vivado\bin\unwrapped\win64.o\vivado.exe` | 16,384 B | 在位 |
| xsim（协同仿真） | `E:\Vivado\2026.1\Vivado\bin\xsim.bat` | 2,032 B | 在位 |
| xsim 本体 | `E:\Vivado\2026.1\Vivado\bin\unwrapped\win64.o\xsim.exe` | 398,848 B | 在位 |

注意 xsim 在 `Vivado\bin` 下；`E:\Vivado\2026.1\Vitis\bin\xsim.bat` 与 `Vitis\bin\xsim.exe` 不存在。

### 1.2 许可

命令：

```bash
MSYS_NO_PATHCONV=1 reg query "HKCU\Environment" 2>&1 | tr -d '\r' | grep -i -E 'XILINX|VITIS|RDI' | sed -E 's/(REG_[A-Z_]+[[:space:]]+)(.{0,10}).*/\1\2…(masked)/'
if [ -n "${XILINXD_LICENSE_FILE:-}" ]; then echo "process env XILINXD_LICENSE_FILE: set (length ${#XILINXD_LICENSE_FILE})"; else echo "… NOT set in this shell"; fi
command grep -a -c -i -E 'license' build/qwen3-8b/toolchain-probe/hls_run.log     # HLS 跑完后执行
```

输出（值已打码）：

```text
    XILINXD_LICENSE_FILE    REG_SZ    C:\Users\8…(masked)
process env XILINXD_LICENSE_FILE: set (length 175)
0
```

用户级变量在位且已进入当前进程环境；系统级（`HKLM\…\Session Manager\Environment`）里没有 Xilinx 相关项。整份运行日志里含 `license` 的行数为 0，C 仿真与综合全程没有许可报错。Vivado 本次按要求没有运行，所以**它的许可现在是否有效未验证**。

### 1.3 实跑方式

原脚本 `hls/gemv/run_hls.py` 未改动。为绕开 MSYS 路径改写并给输出留档，写了两个临时脚本，放在已被 gitignore 的 `build/qwen3-8b/toolchain-probe/` 下。

`run_hls_probe.bat`（内容即 README「快速开始」第 2 步）：

```bat
@echo off
chcp 65001
set PYTHONUTF8=1
cd /d F:\FPGA
echo [probe-bat] cwd=%CD% PYTHONUTF8=%PYTHONUTF8%
E:\Vivado\2026.1\Vitis\bin\vitis.bat -s hls\gemv\run_hls.py
set PROBE_RC=%ERRORLEVEL%
echo [probe-bat] vitis.bat exit_code=%PROBE_RC%
exit /b %PROBE_RC%
```

`run_hls_probe.sh` 的核心是 `MSYS_NO_PATHCONV=1 cmd.exe /d /c 'F:\FPGA\build\qwen3-8b\toolchain-probe\run_hls_probe.bat'`，把输出逐行加时间戳写入 `hls_run.log`，并在首尾记录 START / END。

以后台方式启动（单条命令有 10 分钟上限）：

```bash
bash /f/FPGA/build/qwen3-8b/toolchain-probe/run_hls_probe.sh
```

结束通知为 exit code 0。日志首尾两行：

```text
[2026-11-24 13:07:22.928368] [probe] START
[2026-11-24 13:08:57.699255] [probe] END exit_code=0 wall_seconds=94.8
```

本次新建的工作区是 `build/hls_ws_130728`（31 MB，291 个文件）。旧工作区 `build/hls_ws_134342` 没有动过，仍只有 `_ide/.wsdata/.lock` 一个文件（mtime 2026-10-15 13:43:44）。

**一处需要说明的副作用。** Vitis 在建组件时会把仓库里的 `hls/gemv/gemv.cfg` 原地回写一遍：它的 mtime 从 2026-10-15 13:51 变成了 2026-11-24 13:07:36，大小仍是 103 B，`git hash-object hls/gemv/gemv.cfg` 与 `git rev-parse HEAD:hls/gemv/gemv.cfg` 同为 `c725457b665727473b1b2615c6226912c867626a`，内容没有任何变化。这是按要求实跑 `run_hls.py` 带来的（它直接引用源码目录里的 cfg），不是我编辑的文件。除它之外，仓库源码目录（不含 `build/`、`tmp/`、`.zcode/`、`docs/archive/qwen3-8b/`）里没有文件因本次探针发生变化。

### 1.4 耗时

**时间戳的取值来源。** 我加的逐行时间戳不能用来拆分耗时：日志 4,770 行里有 4,769 行的时间戳都落在 13:08:53.30–13:08:57.70 这 4.4 秒内，而 START 是 13:07:22.93，说明 cmd 一侧的输出被整块缓冲到进程结束时才吐出。下表的时刻取自工具自己打印的会话时间和工作区文件的 mtime。

| 时刻 | 事件 | 证据 |
|---|---|---|
| 13:07:22.93 | START | `hls_run.log` 第 1 行 |
| 13:07:32.52 | 新工作区建立 | `_ide/.wsdata/.lock` 的 mtime |
| 13:07:36.70 | `create_hls_component` 完成 | `gemv/vitis-comp.json` 的 mtime |
| 13:07:38 | C 仿真会话开始 | `**** Start of session at: Tue Nov 24 13:07:38 2026` |
| 13:08:02.01 | C 仿真结束 | `logs/hls_run_csim.log` 的 mtime |
| 13:08:04 | 综合会话开始 | `**** Start of session at: Tue Nov 24 13:08:04 2026` |
| 13:08:46 | 顶层综合报告生成 | `* Date: Tue Nov 24 13:08:46 2026` |
| 13:08:53.05 | 综合结束 | `logs/hls_compile.log` 的 mtime |
| 13:08:57.70 | END，全流程 94.8 s | `hls_run.log` 末行 |

| 阶段 | 工具自报的墙钟时间 | HLS 内部 elapsed | 从脚本角度看的墙钟 |
|---|---|---|---|
| C 仿真（`vitis-run.bat --mode hls --csim`） | **23 s**（`Total elapsed time: 0h 0m 23s`） | 15.597 s | 约 25 s（13:07:36.7 → 13:08:02.0） |
| 综合（`v++.bat -c --mode hls`） | **48 s**（`Total elapsed time: 0h 0m 48s`） | 42.452 s | 约 51 s（13:08:02.0 → 13:08:53.2） |
| 全流程 | 94.8 s | — | — |

上报的 `csimSeconds=23`、`synthesisSeconds=48` 取的是「工具自报的墙钟时间」这一列。

### 1.5 C 仿真结果

`hls_run.log` 第 66–152 行（去掉我加的时间戳前缀）：

```text
INFO: [SIM 211-2] *************** CSIM start ***************
INFO: [HLS 200-2191] C-Simulation will use clang-16 as the compiler
INFO: [HLS 200-2036] Building debug C Simulation binaries
   Compiling ../../../../../../../hls/gemv/gemv_tb.cpp in debug mode
   Compiling ../../../../../../../hls/gemv/gemv_int8.cpp in debug mode
   Generating csim.exe
…（gmp.h 的 `__GMP_LIBGMP_DLL` macro redefined 警告 ×2，属 Vitis 自带头文件）
CSIM PASSED: 1024x1024 GEMV 全部精确一致
INFO: [SIM 211-1] CSim done with 0 errors.
INFO: [SIM 211-3] *************** CSIM finish ***************
INFO: [HLS 200-112] Total CPU user time: 3 seconds. Total CPU system time: 3 seconds. Total elapsed time: 15.597 seconds; peak allocated memory: 172.961 MB.
INFO: [vitis-run 60-791] Total elapsed time: 0h 0m 23s
C-simulation finished successfully
```

C 仿真**打印了 `CSIM PASSED`**，0 errors。

### 1.6 综合报告与 `RESULTS.md` 的 v4 对照

综合结束行：`Synthesis finished successfully, open report.`，随后 `INFO: [HLS 200-112] Total CPU user time: 13 seconds. Total CPU system time: 6 seconds. Total elapsed time: 42.452 seconds; peak allocated memory: 270.102 MB.`

新报告在 `build/hls_ws_130728/gemv/gemv/hls/syn/report/`。先做整体比对：

```bash
diff <(tr -d '\r' < hls/gemv/reports/csynth_v4.rpt | grep -v '^\* Date:') \
     <(tr -d '\r' < build/hls_ws_130728/gemv/gemv/hls/syn/report/gemv_1024_csynth.rpt | grep -v '^\* Date:')
# → 无差异（exit 0）
# 两边去掉 CR 与 Date 行后的 sha256 相同：
d7967e08142e2519a1e9cf38615fe518597fe279bd69ceae31afc3dc4d9545ad
```

本次顶层报告与存档的 `hls/gemv/reports/csynth_v4.rpt` 除日期行外完全一致。逐项数字如下（`RESULTS.md` 的行号指 `hls/gemv/RESULTS.md`）：

| 指标 | `RESULTS.md` 写的 v4 | 本次报告 | 是否一致 |
|---|---|---|---|
| 总延迟 | 32,877 cycles = 0.132 ms（L23） | `32877 / 32877`，`0.132 ms` | ✅ |
| Interval | 未列 | 32878 | — |
| 时钟 | target 4.00 ns，estimated 2.92 ns（L21） | `4.00 ns / 2.920 ns`，Uncertainty 1.08 ns | ✅ |
| SEG 循环 | 32768 段，II=1，32788 vs 32768（L22） | Trip Count 32768，II achieved 1 / target 1，循环延迟 32788，迭代延迟 22 | ✅ |
| DSP | 17（0.7%）（L24） | 17（核心与顶层合计相同） | ✅ |
| LUT | 5.1k（1.9%）（L24） | 核心实例 5890；顶层合计 9161 | ❌ |
| FF | 4.6k（L24） | 核心实例 5029；顶层合计 8020 | ❌ |
| BRAM / URAM | 0（L24） | 核心实例 0 / 0；顶层合计 BRAM_18K 24、URAM 0 | ✅ 仅对核心成立 |

报告原文（顶层 `gemv_1024_csynth.rpt`）：

```text
|  Clock |  Target | Estimated| Uncertainty|
|ap_clk  |  4.00 ns|  2.920 ns|     1.08 ns|

|  Latency (cycles) |  Latency (absolute) |    Interval   | Pipeline|
|    32877|    32877|  0.132 ms|  0.132 ms|  32878|  32878|       no|

|       Name      | BRAM_18K|  DSP |   FF   |   LUT  | URAM|
|Instance         |       24|    17|    7760|    9060|    0|
|Register         |        -|     -|     260|       -|    -|
|Total            |       24|    17|    8020|    9161|    0|
|Available        |     1824|  2520|  548160|  274080|    0|
|Utilization (%)  |        1|    ~0|       1|       3|    0|

|              Instance              |          Module          | BRAM_18K| DSP|  FF  |  LUT | URAM|
|grp_gemv_core_1024_1024_32_s_fu_88  |gemv_core_1024_1024_32_s  |        0|  17|  5029|  5890|    0|
```

SEG 循环（`gemv_core_1024_1024_32_Pipeline_SEG_csynth.rpt`）：

```text
|          |  Latency (cycles) | Iteration|  Initiation Interval  |  Trip |          |
| Loop Name|   min   |   max   |  Latency |  achieved |   target  | Count | Pipelined|
|- SEG     |    32788|    32788|        22|          1|          1|  32768|       yes|
```

**关于 LUT / FF 的不一致。** 这是 `RESULTS.md` 与它自己引用的存档报告之间的旧出入，不是本次运行发生了漂移：存档的 `csynth_v4.rpt:64` 与 `:77` 同样是 9161 / 8020（顶层）和 5890 / 5029（核心）。按报告算，核心 LUT 占 5890 / 274080 = 2.1%，顶层合计占 3.3%；`RESULTS.md` 的 1.9% 与它自己的 5.1k 自洽，但对不上报告。另外顶层合计里有 24 个 BRAM_18K，来自三个 m_axi 适配器（各 8 个），核心本身是 0。

### 1.7 其他说明

- 综合日志（`logs/hls_compile.log`）里 `ERROR` 0 行、`CRITICAL WARNING` 0 行。WARNING 共 22 行，分四类（`grep -o '^(WARNING|ERROR|CRITICAL WARNING): \[[A-Z]+ [0-9-]+\]' | sort | uniq -c`）：

  ```text
        3 WARNING: [HLS 214-167]     x / W0 / W1 可能越界访问的提示
        3 WARNING: [HLS 214-464]     对变长数组跳过 array undecay
       13 WARNING: [RTGEN 206-101]   悬空 AXI 端口置 0；设计含 AXI 端口，复位固定为同步低有效
        3 WARNING: [SYN 201-103]     函数名合法化（去掉 `<>`）
  ```
- C/RTL 协同仿真（xsim）和 Vivado 出比特流本次都没有运行。

---

## 2. Python

命令（在 `F:\FPGA` 下）：

```bash
C:/Users/86187/.local/bin/uv.exe --version
C:/Users/86187/.local/bin/uv.exe run --frozen --no-sync --project hls4ml python --version
C:/Users/86187/.local/bin/uv.exe run --frozen --no-sync --project hls4ml python -c "
import sys; print(sys.version.replace(chr(10),' ')); print('executable:', sys.executable)"
C:/Users/86187/.local/bin/uv.exe run --frozen --no-sync --project hls4ml python -c "
import importlib.util, importlib.metadata as md
print('python', __import__('sys').version.split()[0])
for name in ['numpy','torch','gguf','pytest']:
    spec = importlib.util.find_spec(name)
    try:
        ver = md.version(name)
    except md.PackageNotFoundError:
        ver = None
    print(f'{name:7s} module_found={spec is not None!s:5s} dist_version={ver!s:10s} origin={getattr(spec, \"origin\", None)}')
print('--- all installed distributions (name==version) ---')
ds = sorted((d.metadata[\"Name\"], d.version) for d in md.distributions())
print(len(ds), 'distributions')
for n, v in ds:
    print(f'  {n}=={v}')
"
C:/Users/86187/.local/bin/uv.exe sync --dry-run --frozen --project hls4ml
```

输出（依次）：

```text
uv 0.13.5 (46776a95d 2026-10-21 x86_64-pc-windows-msvc)

Python 3.12.15

3.12.15 (main, Oct 21 2026, 17:48:33) [MSC v.1944 64 bit (AMD64)]
executable: F:\FPGA\hls4ml\.venv\Scripts\python.exe
prefix: F:\FPGA\hls4ml\.venv

python 3.12.15
numpy   module_found=True  dist_version=2.5.4      origin=F:\FPGA\hls4ml\.venv\Lib\site-packages\numpy\__init__.py
torch   module_found=False dist_version=None       origin=None
gguf    module_found=False dist_version=None       origin=None
pytest  module_found=False dist_version=None       origin=None
--- all installed distributions (name==version) ---
60 distributions
  PyYAML==6.0.3
  …（共 60 行）
  wrapt==2.1.0

Would use project environment at: hls4ml\.venv
Checked 60 packages in 4ms
Would make no changes
```

- **版本**：`uv run --project hls4ml python` 对应 Python 3.12.15（`.python-version` 为 3.12，解释器来自 `C:\Users\86187\AppData\Roaming\uv\python\cpython-3.12-windows-x86_64-none`）。
- **已装**：numpy 2.5.4。**未装**：torch、gguf、pytest。
- 我在实际命令里加了 `--frozen --no-sync`，因为裸的 `uv run` 默认会先同步环境，可能触发安装，与「只查不装」冲突。随后的 `uv sync --dry-run --frozen` 报 `Would make no changes`，说明环境本来就和 `uv.lock` 一致，裸命令会落到同一个解释器。
- 环境里共 60 个发行版，主要是 `tensorflow==2.21.0` / `tensorflow_cpu==2.21.0`、`keras==3.15.1`、`hls4ml==0.8.1`、`onnx==1.23.2`、`scipy==1.18.1`、`scikit-learn==1.9.1`。
- PATH 上没有 `python` / `python3`（`command -v python` → MISSING），只有 `uv`。

---

## 3. GPU 与 CUDA

命令：

```bash
nvidia-smi
nvidia-smi --query-gpu=index,name,memory.total,memory.used,driver_version,compute_cap --format=csv
nvcc --version
ls -la "/c/Program Files/NVIDIA GPU Computing Toolkit/CUDA/v11.8/bin/" | grep -i -E 'cudart|cublas|nvcc\.exe|nvrtc'
C:/Users/86187/.local/bin/uv.exe run --frozen --no-sync --project hls4ml python -c "
import ctypes, os
base = r'C:\Program Files\NVIDIA GPU Computing Toolkit\CUDA\v11.8\bin'
dll = os.path.join(base, 'cudart64_110.dll')
print('cudart dll exists:', os.path.exists(dll))
rt = ctypes.CDLL(dll)                      # 加载失败会抛 OSError 并以 exit 2 结束
v = ctypes.c_int()
rt.cudaRuntimeGetVersion(ctypes.byref(v)); print('cudaRuntimeGetVersion =', v.value)
rt.cudaDriverGetVersion(ctypes.byref(v));  print('cudaDriverGetVersion  =', v.value)
n = ctypes.c_int()
rc = rt.cudaGetDeviceCount(ctypes.byref(n)); print('cudaGetDeviceCount rc =', rc, 'count =', n.value)
"
```

输出：

```text
| NVIDIA-SMI 592.82                 Driver Version: 592.82         CUDA Version: 13.1     |
|   0  NVIDIA GeForce RTX 4060 ...  WDDM  |   00000000:01:00.0 Off |                  N/A |
| N/A   54C    P8              2W /   80W |      44MiB /   8188MiB |      0%      Default |

0, NVIDIA GeForce RTX 4060 Laptop GPU, 8188 MiB, 44 MiB, 592.82, 8.9
Cuda compilation tools, release 11.8, V11.8.89
cublas64_11.dll  cublasLt64_11.dll  cudart32_110.dll  cudart64_110.dll  nvcc.exe  nvrtc-builtins64_118.dll  nvrtc64_112_0.dll
cudart dll exists: True
cudaRuntimeGetVersion = 11080
cudaDriverGetVersion  = 13010
cudaGetDeviceCount rc = 0 count = 1
```

（实际脚本在这三项之后还有一段设备属性查询，那一段是我探针脚本自己的笔误，报了 `'NoneType' object is not callable`，与上面三行无关，已在报告里略去。）

- **GPU**：NVIDIA GeForce RTX 4060 Laptop GPU，显存 8188 MiB，驱动 592.82，算力 8.9。`nvidia-smi` 表头里的 `CUDA Version: 13.1` 是驱动支持的上限，不是已装的运行时。
- **CUDA 运行时**：有，可用。CUDA Toolkit 11.8 装在 `C:\Program Files\NVIDIA GPU Computing Toolkit\CUDA\v11.8`（`nvcc` 在 PATH，环境变量 `CUDA_PATH_V11_8` 已设）。用 ctypes 加载 `cudart64_110.dll` 后，`cudaGetDeviceCount` 返回 0 且计数为 1，即运行时 11.8 能在这块卡上正常初始化。
- 同级的 `CUDA\v12.4` 目录不是工具包：`bin` 下只有 15 个 cudnn 文件（cudnn 8 / 9），没有 cudart 和 nvcc。
- 项目 Python 环境里没有 torch，tensorflow 是 CPU 版，所以**现在没有能直接用这块 GPU 的框架**。

---

## 4. WSL

命令：

```bash
MSYS_NO_PATHCONV=1 wsl.exe -l -v 2>&1 | iconv -f UTF-16LE -t UTF-8 | tr -d '\r'      # 下面几条 wsl.exe 同此管道
MSYS_NO_PATHCONV=1 wsl.exe --version
MSYS_NO_PATHCONV=1 wsl.exe -d Ubuntu-22.04 -- uname -a
ls -la /g/WSL/ ; ls -la /g/WSL/archlinux/
MSYS_NO_PATHCONV=1 wsl.exe -d archlinux -- bash -s < build/qwen3-8b/toolchain-probe/wsl_probe{,2,3,4,5,6,7,8,9}.sh
```

`wsl.exe` 的输出是 UTF-16LE，要先 `iconv` 再去 `\r`。

**发行版列表**（12:45 第一次执行时）：

```text
  NAME         STATE           VERSION
* archlinux    Stopped         2
```

之后（13:45 起）再查是 `* archlinux    Running         2`。`wsl.exe --version`：WSL 2.4.13.0，内核 5.15.167.4-1。

**`G:\WSL` 下的目录名**（只列，未改动）：

```text
G:\WSL\archlinux\          ← 唯一的子目录
G:\WSL\archlinux\ext4.vhdx ← 47,797,239,808 B，mtime 2026-11-18 05:57
```

**`Ubuntu-22.04` 还在吗？不能进入。** 只试了一次：

```text
$ wsl.exe -d Ubuntu-22.04 -- uname -a
不存在具有所提供名称的分发。
错误代码: Wsl/Service/WSL_E_DISTRO_NOT_FOUND
exit=127
```

`PROGRESS.md:94` 记的 `G:\Ubuntu-22.04\ext4.vhdx` 在 G: 盘上也不存在了（G: 根下只有 `WSL`、`Zotero` 等目录）。

**能进入的是 `archlinux`**：

```text
whoami=zouksw  HOME=/home/zouksw  SHELL=/bin/bash
Linux archwsl 5.15.167.4-microsoft-standard-WSL2 #1 SMP Tue Nov 5 00:21:55 UTC 2024 x86_64 GNU/Linux
NAME="Arch Linux"
```

这个虚机在我第一次进入（13:40:13）之前就已经开着了（`who -b` → `system boot 2026-11-24 13:13`），`~/README-wsl.md` 也写明有 keepalive 让它常驻，所以我没有关它。

**文档里的三样东西现在在哪。** 文档写的路径在 archlinux 里都不存在：

```text
MISSING  /home/zouksw/plnx
MISSING  /home/zouksw/plnx/zcu102_llm
MISSING  /home/zouksw/petalinux
MISSING  /home/zouksw/petalinux/2026.1
```

它们被整体挪到了 `~/zcu102/`（依据 `~/README-wsl.md` 的「ZCU-102 数据（已从 Ubuntu 迁回）」一节，并逐项 `ls` 核实）：

| 内容 | 现在的位置 | 状态 |
|---|---|---|
| PetaLinux 2026.1 | `~/zcu102/petalinux/2026.1` | 在，13G，`settings.sh` 存在 |
| PetaLinux 工程 | `~/zcu102/plnx/zcu102_llm` | 在，26G，`images/linux/` 下有 `BOOT.BIN`、`image.ub`、`rootfs.tar.gz` 等 |
| llama.cpp 交叉编译产物 | `~/zcu102/build-arm-master` | 在，372M，`bin/llama-cli` 等为 `ELF 64-bit … ARM aarch64 … statically linked` |
| aarch64 交叉工具链 | — | **不在**，见第 5 节 |

另有一份备份在 `D:\WSL-backup-20261114\`（内含 `dotfiles.tar` 与 `zcu102/`），只列了名字，没有打开。

**PetaLinux 工具本身现在能不能用，存疑。** 证据：

- 安装目录下的主机二进制，ELF 解释器仍指向旧机器的路径。抽样 `sysroots/x86_64-petalinux-linux/usr/bin` 里前 164 个带解释器的 ELF，**164 个的解释器都不存在**。例如自带的 `qemu-aarch64` 和 `python3.12.real` 都要求 `/home/ulin/petalinux/2026.1/sysroots/x86_64-petalinux-linux/lib/ld-linux-x86-64.so.2`。
- 直接执行自带的 python3：`…/python3.12.real: cannot execute: required file not found`。
- 在子 shell 里 `source settings.sh` 成功，但环境检查提示 `Please install them with your operating system package manager, and try again`。
- `petalinux-build --help` 能用系统 Python 3.14.10 打印出 usage。
- `~/README-wsl.md` 写着「PetaLinux 官方仅支持 Ubuntu/RHEL；在 Arch 上构建建议 Docker」，但 `docker` / `podman` / `distrobox` 都是 NOT FOUND。

我没有做真实的 `petalinux-build`（会改动工程，超出探针范围），所以**重建能否成功未验证**；静态证据指向不能。

---

## 5. aarch64 交叉编译

**结论：现在编译不出能在板卡 Linux 上运行的 aarch64 可执行文件。**

WSL 内（命令在 `archlinux` 里执行）：

```text
$ for t in aarch64-linux-gnu-gcc aarch64-linux-gnu-g++ aarch64-linux-gnu-ld aarch64-none-linux-gnu-gcc arm-none-eabi-gcc clang zig; do
    p=$(command -v "$t" 2>/dev/null); echo "$t -> ${p:-NOT FOUND}"; done
aarch64-linux-gnu-gcc -> NOT FOUND
aarch64-linux-gnu-g++ -> NOT FOUND
aarch64-linux-gnu-ld -> NOT FOUND
aarch64-none-linux-gnu-gcc -> NOT FOUND
arm-none-eabi-gcc -> NOT FOUND
clang -> NOT FOUND
zig -> NOT FOUND
$ pacman -Qs 'aarch64-linux-gnu'        # 无输出

$ find / -xdev \( -name 'aarch64-linux-gnu-gcc' -o -name 'aarch64-xilinx-linux-gcc' \
                   -o -name 'aarch64-none-linux-gnu-gcc' -o -name 'aarch64-*-gcc' \) 2>/dev/null
/home/zouksw/zcu102/petalinux/2026.1/components/xsct/gnu/aarch64/lin/aarch64-none/x86_64-oesdk-linux/usr/bin/aarch64-xilinx-elf/aarch64-xilinx-elf-gcc
/home/zouksw/zcu102/petalinux/2026.1/components/xsct/gnu/aarch64/lin/aarch64-none/bin/aarch64-none-elf-gcc
/home/zouksw/zcu102/plnx/zcu102_llm/build/tmp/work/zynqmp_generic_xczu9eg-amd-linux/linux-xlnx/6.18.10+git+v2026.1/recipe-sysroot-native/usr/libexec/aarch64-amd-linux/gcc/aarch64-amd-linux/13.4.0/aarch64-amd-linux-gcc
/home/zouksw/zcu102/plnx/zcu102_llm/build/tmp/work/zynqmp_generic_xczu9eg-amd-linux/linux-xlnx/6.18.10+git+v2026.1/recipe-sysroot-native/usr/bin/aarch64-amd-linux/aarch64-amd-linux-gcc
/home/zouksw/zcu102/plnx/zcu102_llm/build/tmp/sysroots-components/x86_64/gcc-cross-aarch64/usr/libexec/aarch64-amd-linux/gcc/aarch64-amd-linux/13.4.0/aarch64-amd-linux-gcc
/home/zouksw/zcu102/plnx/zcu102_llm/build/tmp/sysroots-components/x86_64/gcc-cross-aarch64/usr/bin/aarch64-amd-linux/aarch64-amd-linux-gcc
```

WSL 根文件系统内（`-xdev`，不含 `/mnt` 下的 Windows 盘）只找到两套：PetaLinux 自带的裸机链，和工程 `build/tmp` 里的 Yocto 链。把名字模式放宽到 `aarch64-*gcc*` / `aarch64-*g++*`（含带版本号的文件名）再搜一遍，除这两套的同类文件外也没有别的。

两套都不能用来出 Linux 程序：

| 候选 | 版本 | 能否执行 | 说明 |
|---|---|---|---|
| Yocto 链 `aarch64-amd-linux-gcc`（工程 `build/tmp` 内） | GCC 13.4.0 | **不能** | `cannot execute: required file not found`；它要求的解释器是 `/home/ulin/plnx/zcu102_llm/build/tmp/sysroots-uninative/x86_64-linux/lib/ld-linux-x86-64.so.2`，不存在。用显式 loader 能让它打印版本，但完整编译没有验证 |
| 裸机链 `aarch64-none-elf-gcc`（`-dumpmachine` → `aarch64-xilinx-elf`） | GCC 13.4.0 | 能 | 目标是裸机，没有 Linux / glibc。实测见下 |
| `aarch64-linux-gnu-gcc` 11.4.0（`BUILD-INFO.md:7` 记录的编译链） | — | 不存在 | 随 Ubuntu-22.04 一起没了 |

裸机链的最小实测（在 `/tmp` 的 `mktemp -d` 目录里做，做完已删）：

```text
$ aarch64-none-elf-gcc -O2 -nostdlib -static -o freestanding.elf nostd.c     # 无 libc，_start 直接 svc
/tmp/tcprobe.M6yFyb/freestanding.elf: ELF 64-bit LSB executable, ARM aarch64, version 1 (SYSV), statically linked, …
$ aarch64-none-elf-gcc --sysroot=<工程内 recipe-sysroot> -static -O2 -o hello_glibc hello.c   # 带printf
static_link_exit=1
… cannot find crti.o / crtbegin.o / crt0.o / -lgcc / crtend.o / crtn.o: No such file or directory
```

也就是说，裸机链能产出一个无 libc 的 aarch64 ELF，但链接不了普通的 Linux 程序。`crossCompilerAvailable` 按「能否编译出板卡 Linux 用的用户态程序」的口径记为 **false**。

Windows 侧：

```text
$ where.exe aarch64-linux-gnu-gcc / aarch64-none-linux-gnu-gcc / arm-none-eabi-gcc
信息: 用提供的模式无法找到文件。      （三个都是）
$ find "E:/Vivado/2026.1" \( -iname 'aarch64*gcc*' -o -iname 'aarch64*gnu*' -o -iname 'arm-none-eabi-gcc*' \)
（无输出；耗时 4m28s）
```

- PATH 上没有任何 aarch64 交叉编译器；整个 `E:\Vivado\2026.1` 里也没有，`E:\Vivado\2026.1\gnu` 下只有 `microblaze` 和 `riscv`。
- 常见安装位置都没有：`C:\Program Files (x86)\Arm GNU Toolchain`、`…\GNU Arm Embedded Toolchain`、`C:\Program Files\LLVM`。msys64 的 pacman 包列表里没有交叉、aarch64 或 clang 相关的包（`/c/msys64/usr/bin/pacman.exe -Q | grep -i -E 'cross|aarch64|arm-none|toolchain|clang'` 无输出），`C:\msys64\clang64\bin` 与 `clangarm64\bin` 是空目录。
- Vitis 自带的 clang 7.0.1（`E:\Vivado\2026.1\tps\llvm\7.0\win64\bin\clang.exe`，不在 PATH）可以给不含头文件的 C 文件生成 `ELF 64-bit LSB relocatable, ARM aarch64` 目标文件，但一带 `#include <stdio.h>` 就报 `fatal error: 'stdio.h' file not found`：没有 aarch64 的 sysroot。

现成可用的 aarch64 静态二进制还在：`chipdoctor/deploy/out/aarch64-master/` 下的 llama-cli / llama-server / llama-bench / llama-quantize（`file` 为 `ELF 64-bit LSB executable, ARM aarch64 … statically linked`），以及 WSL 的 `~/zcu102/build-arm-master/bin/`。

---

## 6. 原生编译器与构建工具

命令：

```bash
for t in gcc g++ cc clang cl cmake ninja make mingw32-make nmake msbuild git python python3 uv bash ssh ping curl; do
  p=$(command -v "$t" 2>/dev/null); if [ -n "$p" ]; then echo "FOUND   $t -> $p"; else echo "MISSING $t"; fi; done
gcc --version ; g++ --version ; make --version ; cmake --version ; ninja --version ; clang --version
where.exe cl ; where.exe cmake ; where.exe ninja ; where.exe gcc ; where.exe g++
```

输出：

```text
FOUND   gcc -> /c/msys64/ucrt64/bin/gcc
FOUND   g++ -> /c/msys64/ucrt64/bin/g++
FOUND   cc -> /c/msys64/ucrt64/bin/cc
MISSING clang
MISSING cl
MISSING cmake
MISSING ninja
FOUND   make -> /c/ProgramData/chocolatey/bin/make
MISSING mingw32-make
MISSING nmake
MISSING msbuild
FOUND   git -> /mingw64/bin/git
MISSING python
MISSING python3
FOUND   uv -> /c/Users/86187/.local/bin/uv
FOUND   bash -> /usr/bin/bash
FOUND   ssh -> /usr/bin/ssh
FOUND   ping -> /c/windows/system32/ping
FOUND   curl -> /mingw64/bin/curl
gcc.exe (Rev13, Built by MSYS2 project) 15.2.0
g++.exe (Rev13, Built by MSYS2 project) 15.2.0
GNU Make 4.4.1
/usr/bin/bash: line 3: cmake: command not found
/usr/bin/bash: line 3: ninja: command not found
/usr/bin/bash: line 3: clang: command not found
信息: 用提供的模式无法找到文件。   （cl / cmake / ninja 三个都是）
C:\msys64\ucrt64\bin\gcc.exe          （where.exe gcc）
C:\msys64\ucrt64\bin\g++.exe          （where.exe g++）
```

| 工具 | 在 PATH 上？ | 版本 / 说明 |
|---|---|---|
| gcc / g++（msys64 ucrt64） | ✅ | 15.2.0 |
| MSVC（`cl`） | ❌ | 而且没装：`C:\Program Files\Microsoft Visual Studio\2022` 是空目录，其下找不到 `cl.exe`，没有 `vswhere.exe`，注册表里没有 VS 实例，`Windows Kits\10` 下没有 `Include` |
| cmake | ❌ | 只在 Vivado 目录里有：`E:\Vivado\2026.1\tps\win64\cmake-4.0.1\bin\cmake.exe`（cmake 4.0.1），可用绝对路径调用 |
| ninja | ❌ | 只在 Vivado 目录里有：`E:\Vivado\2026.1\Vivado\bin\ninja.exe`（1.11.1）、`E:\Vivado\2026.1\tps\mingw\10.0.0\win64.o\nt\bin\ninja.exe` |
| make | ✅ | 4.4.1（chocolatey） |

对照：WSL 的 archlinux 里 `gcc`（`x86_64-pc-linux-gnu`，16.2.1）、`g++`、`make` 4.4.1、`cmake` 4.5.0、`ninja` 1.13.2、`python3` 3.14.10 都在 PATH 上。

---

## 7. 网络

命令（每个目标一次）：

```bash
W='http_code=%{http_code} time_total=%{time_total}s remote_ip=%{remote_ip} err=%{errormsg}\n'
curl -sS -o /dev/null --max-time 25 -x http://127.0.0.1:7897 -w "$W" https://huggingface.co/
curl -sS -o /dev/null --max-time 25 -x http://127.0.0.1:7897 -w "$W" https://arxiv.org/
curl -sS -o /dev/null --max-time 25 --noproxy '*' -w "$W" https://hf-mirror.com/
netstat.exe -ano | grep ':7897 '
```

输出：

```text
http_code=200 time_total=0.726733s remote_ip=127.0.0.1 err=     ← huggingface.co，经代理
http_code=200 time_total=0.559194s remote_ip=127.0.0.1 err=     ← arxiv.org，经代理
http_code=200 time_total=0.914748s remote_ip=104.250.143.18 err=  ← hf-mirror.com，直连
  TCP    127.0.0.1:7897         0.0.0.0:0              LISTENING       24780
```

三条都通。环境里 `ALL_PROXY=socks5h://127.0.0.1:7897` 已设，直连测试是靠 `--noproxy '*'` 绕开的。

---

## 8. 磁盘

命令：

```bash
df -B1 --output=size,used,avail,pcent /f
powershell.exe -NoProfile -Command "\$d = Get-PSDrive F; 'Free_bytes={0}  Free_GiB={1:N1}  Used_GiB={2:N1}' -f \$d.Free, (\$d.Free/1GB), (\$d.Used/1GB)"
fsutil.exe volume diskfree F:
```

输出：

```text
   1B-blocks        Used       Avail Use%
107373129728 60368125952 47005003776  57%
Free_bytes=47005003776  Free_GiB=43.8  Used_GiB=56.2
错误 5: 拒绝访问。          （fsutil volume diskfree F:）
```

F: 盘共 100 GiB，剩余 **43.8 GiB**（HLS 实跑之后测的）。`fsutil volume diskfree F:` 需要管理员权限，被拒绝，所以数字以前两条为准。

---

## 9. 板卡

各试一次，没有重试。

```text
$ ping 192.168.137.50                      # 18:19:11
正在 Ping 192.168.137.50 具有 32 字节的数据:
请求超时。
请求超时。
请求超时。
请求超时。
    数据包: 已发送 = 4，已接收 = 0，丢失 = 4 (100% 丢失)，

$ bash tools/board_ssh.sh 'uname -a'       # 18:24:02 → 18:24:10
ssh: connect to host 192.168.137.50 port 22: Connection timed out
exit=255
```

`boardReachable` 为 **false**。顺带查了原因：`ipconfig` 显示本机没有任何 `192.168.137.x` 的地址，只有 WLAN 的 `192.168.0.148`；「以太网」适配器是「媒体已断开连接」。也就是连板卡的那条有线链路现在没有起来，不是 ssh 或脚本的问题。

---

## 10. 对「实现与验证」的限制

1. **板卡不通，上板类验证做不了。** ping 4 发 0 收、ssh 连接超时，本机没有 `192.168.137.0/24` 的地址且「以太网」适配器已断开。目前只能做主机侧的 C 仿真与综合。
2. **编译不了板卡端的 C/C++ 程序。** `aarch64-linux-gnu-gcc` 随 Ubuntu-22.04 一起没了，现存的两套 aarch64 链一套不能执行、一套只面向裸机，Windows 侧也没有。要给板卡上新程序，现在只能用现成的静态二进制，或者板上的 python3（镜像含 python3 见 `README.md` M0 行；板卡不通，没能在板上核实）。
3. **PetaLinux 这条路没有把握。** 安装和工程虽然还在，但主机二进制指向 `/home/ulin/…` 的失效路径，容器工具也没装，真实的 `petalinux-build` 没有验证过。改了 BD 之后重出 `BOOT.BIN` / `image.ub` 能否走通，现在无法确认，静态证据指向不能。
4. **仓库文档里的 WSL 命令会直接失败。** `wsl -d Ubuntu-22.04`、`~/petalinux/2026.1`、`~/plnx/zcu102_llm` 都已失效，实际在 archlinux 的 `~/zcu102/` 下。
5. **Windows 原生侧的 CMake 构建要绕一下。** cmake 和 ninja 不在 PATH，只能用绝对路径调 Vivado 自带的那两份；MSVC 没装。需要完整工具链时得放到 WSL 里构建。
6. **主机 Python 环境缺依赖。** 只有 numpy，torch、gguf、pytest 都没装。读 GGUF、跑 pytest 单测这类验证要先加依赖。
7. **GPU 现在用不上框架。** 卡和 CUDA 运行时都在，但环境里没有 torch，tensorflow 是 CPU 版。
8. **HLS 链路只验证到 C 仿真加综合。** 只能走 `vitis.bat -s`（没有 `vitis_hls.bat`）；每次实跑会回写 `hls/gemv/gemv.cfg` 的 mtime（内容不变），并新建约 31 MB 的 `build/hls_ws_*`。协同仿真和 Vivado 比特流没跑，Vivado 的许可是否有效也没验证。
9. **`RESULTS.md` 的 LUT / FF 数字与报告对不上**（5.1k / 4.6k 对 5890 / 5029）。不影响功能，引用资源占用时以报告为准。

---

## 附：本次留下的东西

- `build/qwen3-8b/toolchain-probe/`（已被 gitignore）：`run_hls_probe.bat`、`run_hls_probe.sh`、`hls_run.log`（343,952 B，4,770 行，HLS 实跑的完整输出）、`wsl_probe.sh` 至 `wsl_probe9.sh`（WSL 内查询脚本）。
- `build/hls_ws_130728/`：本次实跑生成的正常工作区（31 MB），没有清理。
- `hls/gemv/gemv.cfg`：内容未变（与 HEAD 同一 blob），仅 mtime 被 Vitis 回写成 2026-11-24 13:07:36，见 1.3。
- `tools/board_ssh.sh` 按其自身设计在 Git Bash 的临时目录写了一个 `board_askpass.sh`。
- 已清理：WSL `/tmp` 下的两个编译测试目录（`ls -d /tmp/tcprobe.* /tmp/plnxprobe.*` 无输出），以及 Windows 侧的 clang 试编译产物。另起过一个 45 秒的 `sleep` 进程用来测试后台进程存活，已自行退出。
- 没有关 WSL 虚机：它在探针开始前就已经在运行。
