# ZCU102 上板手册（EdgeLLM 裸机）

适用于当前主线：PS 裸机 + PL EdgeLLM。没有 Linux、没有网络登录，唯一控制台是
J83 串口。架构、内存图和构建步骤见 [edgellm-zcu102.md](edgellm-zcu102.md)。

## 1. 准备

| 项 | 要求 |
|---|---|
| 板卡 | ZCU102 rev1.0/1.1，XCZU9EG，4 GiB PS DDR4 |
| 电源 | J52 12V |
| SD 卡 | ≥16 GB，MBR，单分区 FAT32（≤32 GiB），官方格式 |
| 串口 | J83 micro-USB；CP2108 驱动；115200 8N1 |
| 工具 | G: `Vitis Unified 2026.1.1`；`scripts\vitis_app_env.bat` |

模型包在 `build/tmp/edgellm/kv260_sd/llama_sd_k260/`（约 3.8 GB）：
`llama0.bin`、`llama1.bin`、`tkz.bin`。`BOOT.bin` 由
`edgellm/zcu102_app/scripts/make_boot_bin.ps1` 生成。

## 2. 制卡

FAT32 根目录只放四件：

```
BOOT.bin
llama0.bin
llama1.bin
tkz.bin
```

- `BOOT.bin` 含 FSBL、PMUFW、比特流、应用 ELF；大小约 27 MB。
- 三个模型文件都小于 4 GiB，FAT32 可直接放。
- 写完执行 `Write-VolumeCache`，再安全弹出；不要在未 flush 时拔卡。
- 卡上不要留旧 `image.ub`/`boot.scr`：裸机 BootROM 只认 `BOOT.bin`，但旧文件会
  让现场判断变复杂。

## 3. 启动

1. 卡插 **J100**，12V 上电。
2. SW6[4:1] = `1110`：**仅 1 号 ON**，2/3/4 OFF（ON = 0）。
3. 串口选 CP2108 的 **port0**（通常是 COM9），115200 8N1，无流控。
4. 打开串口后再上电，避免漏掉最早的 FSBL 输出。

FSBL 要先清零 1.79 GiB `.bss`，`Hello World` 之前可能停顿数十秒，不要急着断电。

## 4. 正常输出

```
Hello World
Successfully ran Hello World application
EdgeLLM ZCU102: EDGELLM_BASE_ADDR = 0x1000000000
region_0: 0x..., 1915437056 B
region_1: 0x800000000, 2109472768 B
High DDR probe OK
77 / 77 / 77
Loading LLama2-7B...
Load Finish!
Init tokenizer...
Init Finish!
Sort Finish!
Turn: 0, User Prompt:
```

`77 / 77 / 77` 是 AXI-Lite scratch 写读；`High DDR probe OK` 失败说明高 2 GiB
没训练好，先查 FSBL 是否开了动态 SPD，而不是改应用。

## 5. 排障

| 现象 | 先查 |
|---|---|
| 串口完全无输出 | 端口是否 port0、波特率、SW6 是否仅 1 号 ON、卡是否插在 J100 |
| 有 FSBL 输出但无 `Hello World` | 应用 ELF 是否在 BOOT.bin 里、BSS 清零是否还在跑 |
| 停在 `High DDR probe OK`，没有 `77` | 第一次 PL AXI-Lite 访问就挂住，说明 `S00_ARESETN` 或 `S00_ACLK` 没动。已知根因（12-10 定位）：`proc_sys_reset` 的 `C_EXT_RESET_HIGH` 用了 IP 默认 1，而 `pl_resetn0` 与 `softReset` 都是低有效；且 `util_vector_logic` 必须为 `and`（参考 kv260bd）。查法：看生成后 IP 的 xci 里 `C_EXT_RESET_HIGH` 是否为 `0`、`C_OPERATION` 是否为 `and`，**不要只看 BD 有没有 `[BD 41-737] read-only` 警告**。另需确认 BOOT.bin 里是 300 MHz DataPath 比特流、`clk_wiz_0` 由 PS `pl_clk0` 供时钟 |
| `77` 读回值不对 | AXI-Lite 基址/译码；本设计应为 `0x1000000000`，64 KiB |
| `77 / 77 / 77` 后卡住 | FATFS 或模型文件：根目录文件名/大小写、FAT32 单分区 |
| 卡在 `Loading...` | 模型文件是否在根目录、文件名/大小写、FAT32 是否单分区 |
| `High DDR probe` 失败 | FSBL 的 `PSU_DYNAMIC_DDR_CONFIG_EN`、SODIMM 是否 4 GiB |
| 跑一会挂死 | 300 MHz 时序余量只有 +0.053 ns；先降频重出比特流 |

## 6. 测量纪律

- 板上正式基线目前为零。串口没走到 `Turn: 0` 之前，不要记录 tok/s。
- 结论标注 **实测 / 文档记录 / 估算**；单次裸跑不算基线。
- 每次换卡/换比特流，记录 `BOOT.bin` 的 MD5、比特流 MD5、SW6 位置和板卡 rev。
- 每张卡只放一套 EdgeLLM；FSBL 只认根目录的 `BOOT.BIN`，没有启动菜单。要在
  PetaLinux/EdgeLLM 之间切换就换卡或重写 `BOOT.BIN`。
- EdgeLLM 只用 `llama0/1/tkz`，不读 GGUF。
