# petalinux\ —— PetaLinux 工程（流程 C 占位）

本目录用于 **嵌入式 Linux** 开发（仅 Linux 主机 / WSL2 / Docker）。

## 计划步骤

```bash
# 1. 官方 BSP 直接起工程（版本须与 Vivado 配套，如 2026.1）
petalinux-create -t project -s xilinx-zcu102-v2026.1-final.bsp

# 2. 若使用自己的硬件（Vivado 导出的 XSA）
petalinux-config --get-hw-description ../build/export/

# 3. 裁剪内核/根文件系统、编辑设备树 system-user.dtsi
petalinux-config -c kernel
petalinux-config -c rootfs

# 4. 构建（首次 1~3 小时）
petalinux-build

# 5. 打包产物：BOOT.BIN + image.ub 拷入 SD 卡 FAT 分区
```

## 启动

板上 SW6 拨码切到 SD 启动模式（具体位置见 UG1249），插入 SD 卡上电，
串口工具（115200）观察启动日志。
