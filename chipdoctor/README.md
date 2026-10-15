# chipdoctor/ —— 板端部署与控制面工具集

> **定位（2026-10-15 更新）**：研究主线为"高效大模型推理加速"
> （见 `F:\FPGA\docs\llm-on-zcu102-proposal.md` v2.0）。
> 原健康监测功能（hw_health IP 与板载医生 Agent）已从项目移除，
> 本目录现承载两类主线资产：
>
> 1. **M0/WP0 基线部署**：llama.cpp 交叉编译脚本、板上安装脚本、GGUF 模型；
> 2. **M2 控制面 & M4 演示层的基础框架**：regio 白名单寄存器读写库、
>    意图路由（LLM 结构化输出 + 规则兜底）、工具白名单框架（离线单测 16/16）。

## 目录结构

```
chipdoctor/
├── agent/                     # LLM 代理框架（M4 演示层复用，可离线测试）
│   ├── intent.py              #   意图路由：LLM 结构化输出 + 规则兜底 双通道
│   ├── llm_backend.py         #   LLM 后端抽象：llama.cpp server / Mock
│   └── tools_registry.py      #   工具白名单：参数校验 / 危险动作确认 / 审计日志
├── tools/
│   └── regio.py               # AXI 寄存器读写（Linux /dev/mem，测试用 Fake 后端）
│                              #   M1/M2 加速器控制面（启停/忙闲/性能计数器）复用
├── deploy/
│   ├── build_llama_wsl.sh     # WSL(Ubuntu-22.04) 里交叉编译 aarch64 llama.cpp
│   └── install.sh             # 板上一键安装：llama.cpp + 模型
├── tests/
│   └── test_offline.py        # 框架离线单测（无需模型/板卡，16 项）
├── models/                    # GGUF 模型（不入库）
└── docs/
    └── stage0-board-bringup.md # 上板路线（PetaLinux on WSL）
```

## 快速开始

### 开发机离线自测（不需要板子、不需要模型）

```bash
# WSL Ubuntu 里：
cd /mnt/f/FPGA/chipdoctor
python3 tests/test_offline.py        # 期望输出全部 PASS
```

### 板上部署基线（WP0，详见 docs/stage0-board-bringup.md）

```bash
# 1. WSL 交叉编译 llama.cpp
bash deploy/build_llama_wsl.sh          # 产物 deploy/out/aarch64/

# 2. 拷到板上（PetaLinux 起来后）
scp -r deploy/out/aarch64 root@<板子IP>:/opt/chipdoctor/bin/
scp models/Qwen3-0.6B-Q4_K_M.gguf root@<板子IP>:/opt/chipdoctor/models/

# 3. 板上跑基线（tok/s 测量方法见 F:\FPGA\bench\README.md）
/opt/chipdoctor/bin/llama-cli -m /opt/chipdoctor/models/Qwen3-0.6B-Q4_K_M.gguf \
    -p "你好" -n 128
```

## 设计要点（M4 演示层将复用）

1. **小模型只做"意图分类 + 参数填充"**，不做自由推理；
2. 意图路由双通道：LLM 输出严格 JSON（带 confidence），解析失败或低置信度时
   **回退到中英文关键词规则匹配**；
3. 所有动作走**白名单工具注册表**：参数 schema 校验、危险动作（写寄存器）
   需要显式确认、全部执行写审计日志；
4. 硬件访问全部经 `regio.py` 的地址白名单，越界地址直接拒绝——
   M1 算子控制寄存器（AXI-Lite）直接按此接入。
