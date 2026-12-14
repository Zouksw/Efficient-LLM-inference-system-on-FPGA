# chipdoctor —— 模型与工具框架

原「板端部署/llama.cpp 后端」部分已于 2026-12-10 删除，归档在
`docs/archive/llama-backend/`。这里只保留与推理引擎无关的资产。

## 目录

| 路径 | 内容 |
|---|---|
| `models/` | 本地 GGUF 模型 14 件（约 14.6 GB，不入库）；字节数 / md5 / 来源见 `models/MANIFEST.md` |
| `agent/` | 意图路由（LLM 结构化输出 + 规则兜底）+ 工具白名单框架（M4 演示层用） |
| `tools/regio.py` | AXI 寄存器白名单读写（`/dev/mem`，含离线 Fake 后端）；仅适用于 Linux 环境，EdgeLLM 裸机不用 |
| `tests/test_offline.py` | 框架离线自测（不需要板卡/模型），16 项 |

## 快速开始

```bash
# 离线自测（WSL/Git Bash；Windows 上用 uv 的解释器）
uv run --frozen --no-sync --project hls4ml python chipdoctor/tests/test_offline.py
# 期望 16/16 PASS
```

## 注意

- GGUF 是唯一副本，不要删除或提交；`git status` 里不应出现它们。
- EdgeLLM 主线不用 GGUF：它读 SD 卡上的 `llama0.bin` / `llama1.bin` / `tkz.bin`
  （KV260 LLaMA2-7B AWQ 包，在 `build/tmp/edgellm/kv260_sd/`）。
- 主线应用在 `edgellm/zcu102_app/`，架构见 `docs/edgellm-zcu102.md`。
