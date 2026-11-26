# chipdoctor —— 板端部署与控制面

把模型跑上 ZCU102 的配套工具集。

## 目录

| 路径 | 内容 |
|---|---|
| `deploy/out/aarch64-master/` | 板上主线：llama.cpp master f5027fb 静态四件（llama-cli / llama-server / llama-bench / llama-quantize），构建记录见同目录 `BUILD-INFO.md` |
| `deploy/src/llama.cpp/` | llama.cpp 源码树（构建用，不入库） |
| `deploy/install.sh`、`build_llama_wsl.sh` | 旧的板上安装脚本与 WSL 动态版构建脚本（备用） |
| `ggml-fpga/` | 自研 llama.cpp FPGA 后端：让 PL 完成 decode 的 K-quant GEMV；含补丁、仿真模式、构建与验收脚本，见 `ggml-fpga/README.md` |
| `models/` | 本地 GGUF 模型 14 件（约 14.6 GB，不入库）；字节数 / md5 / 来源见 `models/MANIFEST.md` |
| `agent/` | 意图路由（LLM 结构化输出 + 规则兜底）+ 工具白名单框架（M4 演示层用） |
| `tools/regio.py` | AXI 寄存器白名单读写（/dev/mem，含离线 Fake 后端） |
| `tests/test_offline.py` | 框架离线自测（不需要板卡/模型），16 项 |

## 快速开始

```bash
# 离线自测（WSL/Git Bash）
cd chipdoctor && python3 tests/test_offline.py        # 期望 16/16 PASS
```

```bash
# 板上跑推理：二进制和模型放 /mnt/sd 直接执行（根文件系统在内存，重启即丢）
/mnt/sd/llama-cli -m /mnt/sd/Qwen3-0.6B-Q4_K_M.gguf -p "你好" -n 128 -c 1024
```

注意：Qwen3 必须显式 `-c`（原生 ctx 40960，不写会按原生分配 KV 缓存，4GB 板必 OOM）。

文档：上板流程见 `docs/board-guide.md`；当前主线见 `docs/plan-qwen3-8b.md`。
