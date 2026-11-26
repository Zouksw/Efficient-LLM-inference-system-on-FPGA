# WP0 基线测量结果（上板实测，2026-10-__ 待填）

> 环境：ZCU102（XCZU9EG），PetaLinux 2026.1（build/sdcard 镜像），
> Qwen3-0.6B-Q4_K_M（GGUF，378MB），llama.cpp aarch64 交叉编译版。
> 操作步骤见 [上板手册](../docs/archive/zcu102-board-bringup-guide.md) §6。

## 1. llama-cli CPU 基线（WP0-1）

prompt：`"请用一句话介绍你自己"`，`-n 128`：

| ctx | prefill tok/s | decode tok/s | 首 token 延迟(ms) | 备注 |
|-----|--------------|--------------|------------------|------|
| 128 |              |              |                  | |
| 1024 |             |              |                  | |
| 2048 |             |              |                  | |

## 2. DDR 实测带宽（WP0-2，tmpfs dd 粗测）

| 方向 | MB/s | 说明 |
|------|------|------|
| 写（dd→/dev/shm） |  | 含内核路径开销，比裸带宽低 20–40% |
| 读（/dev/shm→null） |  | 同上 |

## 3. XADC 温度/电压（WP0-4）

| 时点 | 温度(raw) | 核电压(raw) | 备注 |
|------|----------|------------|------|
| 空闲 |  |  | |
| 推理后 |  |  | |

（WP0-3 S_AXI_HP 口裸带宽：需 M1 DMA 回环设计，本阶段未测。）

## 4. roofline 校准结论（核心产出）

| 量 | 值 | 公式/来源 |
|----|-----|----------|
| 每 token 权重读取 | 0.379 GB | Q4_K_M 378MB |
| tok/s 理论上限 |  | 实测 DDR 带宽 ÷ 0.379 |
| CPU 实测 decode |  | 第 1 节 ctx=1024 行 |
| CPU 效率 |  | decode ÷ 上限 |
| 加速空间 | ×__ | 上限 ÷ decode |

**结论段（M1/M2 立项依据，实测后写）：**
