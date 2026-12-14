# ZCU102 部署 Qwen3-8B Q2_K（准备状态）

日期：2026-12-03。**板卡当前不可达**：`192.168.137.50` ping 失败，22 端口关闭，
`192.168.137.0/24` 全网段扫描无主机，`arp -a` 无条目，主机没有串口设备，也没有
可移动 SD 卷。因此本文只有 L1 主机验证和上板步骤，**没有任何板级实测数字**。

制卡的官方格式、完整文件清单和校验值见 [sd-card.md](sd-card.md)。

## 1. 资产

| 项目 | 路径 | 大小/校验 |
|---|---|---|
| 模型 | `build/qwen3-8b/dl/q2_k/Qwen3-8B-Q2_K.gguf` | 3,281,733,440 B；SHA256 `7226E0183D31DCA14D81C6F799ADA2944BE62160B8B7549A70254FBA4124A5CF` |
| 备选 | `build/qwen3-8b/dl/iq2_m/Qwen3-8B-UD-IQ2_M.gguf` | 2.90 GiB；精度更低 |
| 板上二进制 | `chipdoctor/deploy/out/aarch64-master/llama-cli` | 19,892,872 B |
| 基准二进制 | 同目录 `llama-bench` / `llama-server` | 静态 aarch64 |
| 运行脚本 | `scripts/board_qwen3_8b.sh` | 本文件第 3 节 |

2026-12-03 起 `make_sd.sh` 新增 `pl` 档：启动三件 + 0.6B + 4B Q4_K_M + 8B Q2_K +
`board_qwen3_8b.sh` + `bin-fpga/` 七件（共 14 件），一条命令拷完并逐件 md5 复核；
不含独立 CPU 版 llama 组件。2026-12-04 已重建带 v5 GEMV 的新 `BOOT.BIN`（125 MHz，
`clk_wiz_0` 改由 PS `pl_clk0` 供时钟），PL 路径可直接走，但仍需上板验证。

## 2. 内存账（估算，不是实测）

Qwen3-8B 有 36 层、8 个 KV head、head_dim 128。INT8/q8_0 KV 约 1.06 B/值：

| 上下文 | KV 估算 | 权重 | 合计 | 4 GiB 剩余 |
|---|---:|---:|---:|---:|
| 2048 | ~156 MB | 3.282 GB | ~3.44 GB | ~0.86 GB |
| 4096 | ~311 MB | 3.282 GB | ~3.59 GB | ~0.70 GB |

4 GiB 还要放内核、initramfs、llama.cpp 计算缓冲和 mmap 页，所以 **2048 起步**，
4096 只在 `MemAvailable` 足够时尝试。`board_qwen3_8b.sh` 用 300 MB 可用内存作为
硬门槛，低于门槛直接 `SKIP`。

## 3. 板上步骤

```sh
# 0) 先确认卡和二进制：0.6B 冒烟（可选但建议）
MODEL=/mnt/sd/Qwen3-0.6B-Q4_K_M.gguf sh /mnt/sd/board_qwen3_8b.sh quick

# 1) 8B 单次：2048 上下文，4 线程，32 token
cd /mnt/sd
./llama-cli -m Qwen3-8B-Q2_K.gguf -p "用一句话介绍你自己。" -n 32 \
  -c 2048 -t 4 -b 128 -ub 128 -ctk q8_0 -ctv q8_0 -st --simple-io

# 2) 脚本 quick：2048 跑完再试 4096
sh /mnt/sd/board_qwen3_8b.sh quick

# 3) 参数阶梯：ctx 1024/2048/3072/4096 × t 2/3/4，内存不足自动跳过
sh /mnt/sd/board_qwen3_8b.sh sweep
```

日志写到 `/mnt/sd/qwen3-8b-<时间戳>.log`，末尾汇总 `load time`、`prompt eval time`、
`eval time`。把汇总段整段贴回主机，才能记为 **实测**。

## 4. 主机 L1 验证（已完成）

`build/qwen3-8b/host/bin/llama-completion.exe` 在 x86 主机上加载同一 Q2_K：

```text
load time = 1926.72 ms
prompt eval = 1922.91 ms / 13 tokens (6.76 tok/s)
eval = 3613.74 ms / 15 runs (4.15 tok/s)
```

这证明 GGUF 头、张量和 q8_0 KV 路径可用；**4.15 tok/s 是 x86 主机数字，不是
ZCU102 数字**，不能写进板级结论。

## 5. 优化顺序

1. `-c 2048 -t 4 -b 128 -ub 128 -ctk q8_0 -ctv q8_0`：先求稳定出 token。
2. 若 4 线程互相抢核，试 `-t 3` 或 `-t 2`；A53 只有 4 核，llama.cpp 的线程数
   不总等于物理核数。
3. 稳定后再上 `-c 4096`；失败就退回 2048，不要用更大 batch 换上下文。
4. 仍 OOM 时换 `IQ2_M`（2.90 GiB），或降低上下文到 1024；不要删 KV 量化。
5. 记录 `MemAvailable`、`dmesg | grep -i oom`、首次 token 延迟和 eval tok/s；
   每次只改一个变量。

## 6. 验收与边界

- 通过：板卡连续生成 ≥16 token，无 OOM，日志含完整 timing 段。
- 不通过：只加载成功但没有生成、或生成中途被 OOM killer 杀死。
- 当前状态：**未上板**。脚本语法已用 Git Bash `bash -n` 检查（退出 0）；
  主机 L1 已跑通；板级 L3、tok/s、带宽、功耗全部为零。
