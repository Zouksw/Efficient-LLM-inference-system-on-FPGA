# ChipDoctor —— 板载硬件医生（**演示层**）

> **定位变更（2026-10-05）**：研究主线已重构为"高效大模型推理加速"
> （见 `F:\FPGA\docs\llm-on-zcu102-proposal.md` v2.0）。
> 本项目保留为**端到端演示层**（M4 里程碑：展示加速引擎 vs CPU 基线的响应速度差异），
> 不再承载研究贡献点。其中 llama.cpp 部署脚本与模型在 M0 作为**基线测量**直接复用。

> 让一个微型 LLM 常驻 ZCU102，通过工具调用观测与操控本机 FPGA 硬件，
> 实现"观测 → 诊断 → 动作"的闭环智能体（v1 方案遗产）。

## 目录结构

```
chipdoctor/
├── agent/                     # LLM 代理框架（板上运行，也可在开发机离线测试）
│   ├── doctor.py              #   主程序：交互问答 + 定时巡检（--mock 支持无模型自测）
│   ├── intent.py              #   意图路由：LLM 结构化输出 + 规则兜底 双通道
│   ├── llm_backend.py         #   LLM 后端抽象：llama.cpp server / Mock
│   └── tools_registry.py      #   工具白名单：参数校验 / 危险动作确认 / 审计日志
├── tools/                     # 硬件观测/操控库
│   ├── regio.py               #   AXI 寄存器读写（Linux /dev/mem，测试用 Fake 后端）
│   ├── hw_health_map.py       #   hw_health IP 寄存器映射（与 RTL 严格一致）
│   └── hw_snapshot.py         #   整机健康快照（XADC 温度电压 + 心跳 + 状态）
├── deploy/
│   ├── build_llama_wsl.sh     # WSL(Ubuntu-22.04) 里交叉编译 aarch64 llama.cpp
│   ├── install.sh             # 板上一键安装：llama.cpp + 模型 + systemd 服务
│   └── chipdoctor.service     # 阶段3 巡检服务
├── tests/
│   └── test_offline.py        # 离线全链路单测（无需模型/板卡）
├── models/                    # GGUF 模型（不入库）
└── docs/
    └── stage0-board-bringup.md # 阶段0 上板路线（PetaLinux on WSL）
```

## 快速开始

### 开发机离线自测（不需要板子、不需要模型）

```bash
# WSL Ubuntu 里：
cd /mnt/f/FPGA/chipdoctor
python3 tests/test_offline.py        # 期望输出全部 PASS
python3 agent/doctor.py --mock       # 用 Mock LLM 走完整问答循环
```

### 板上运行（阶段 0 完成后）

```bash
# 1. WSL 交叉编译 llama.cpp
bash deploy/build_llama_wsl.sh          # 产物 deploy/out/aarch64/

# 2. 拷到板上（PetaLinux 起来后）
scp -r deploy/out models/Qwen3-0.6B-Q4_K_M.gguf root@<板子IP>:/opt/chipdoctor/

# 3. 板上启动
/opt/chipdoctor/llama-server -m /opt/chipdoctor/models/Qwen3-0.6B-Q4_K_M.gguf --host 0.0.0.0 &
python3 agent/doctor.py --backend server --server-url http://localhost:8080
```

## 设计要点（为什么 0.6B 模型也敢做智能体）

1. **小模型只做"意图分类 + 参数填充"**，不做自由推理；
2. 意图路由双通道：LLM 输出严格 JSON（带 confidence），解析失败或低置信度时
   **回退到中英文关键词规则匹配**；
3. 所有动作走**白名单工具注册表**：参数 schema 校验、危险动作（写寄存器）
   需要显式确认、全部执行写审计日志；
4. 硬件访问全部经 `regio.py` 的地址白名单，越界地址直接拒绝。

## 硬件侧配套（在 F:\FPGA 主工程）

- `rtl/hw_health.v`：AXI4-Lite 从机 IP（"患者"），含心跳计数器、错误注入、
  状态 LED；测试平台 `sim/tb_hw_health.sv`；
  （下一步：Block Design 集成 PS + 该 IP，导出 XSA → PetaLinux，见 docs/stage0）
