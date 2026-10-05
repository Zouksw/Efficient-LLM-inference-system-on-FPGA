# 阶段 0 上板路线：PetaLinux on WSL + llama.cpp + 模型

> 前提（本机均已具备）：WSL2 Ubuntu-22.04 ✓ · Vivado 2026.1 + CORE 许可 ✓
> **进度（2026-10-05）**：PetaLinux 2026.1 已装好（WSL `~/petalinux/2026.1`，aarch64 版，13GB），
> `petalinux-create` 验证可用；llama.cpp aarch64 交叉编译产物已生成。
> 目标：板子启动进 Linux，跑通 llama.cpp + Qwen3-0.6B，与 doctor.py 对话。

## ⚠️ 本机踩坑记录（重要）

1. **gcc-multilib 与 gcc-aarch64-linux-gnu 在 Ubuntu 22.04 互斥**：装一个会自动卸另一个。
   解法：PetaLinux 安装器检查 multilib 时先装 multilib，**装完 PetaLinux 后换回交叉工具链**
   （`settings.sh` 运行期不需要 multilib，验证可正常 source）；
2. **`source settings.sh` 不要放在管道里**（`source x | grep y` 会在子 shell 执行，PATH 丢失）；
3. `/bin/sh` 需为 bash：已执行 `dpkg-reconfigure dash` 修复；
4. PetaLinux 官方提示 2026.2 起将弃用 PetaLinux 工具链（转向 AMD EDF/Yocto 流程），
   2026.1 不受影响，但论文写作时可注明工具链版本。

## 总览

```
[Windows/WSL]                          [ZCU102]
1. Vivado: BD 集成 hw_health ──bit+XSA──▶┐
2. WSL: PetaLinux 构建 BOOT.BIN/image.ub ─┤ SD 卡 ─▶ 上电启动 Linux
3. WSL: 交叉编译 llama.cpp ──scp──▶ 板上 /opt/chipdoctor
4. Windows: 模型 GGUF ──scp──▶ 板上
                                          ssh 进板子，起服务
```

## 步骤 1：Vivado 侧——Block Design 集成（下一步执行）

把 `rtl/hw_health.v` 包成 AXI IP 挂到 PS：

1. 新建 Block Design → 添加 Zynq UltraScale+ MPSoC IP → Run Block Automation
   （用 zcu102 板卡预设，DDR/UART/网口自动配好）；
2. `Add Module`（或 Create and Package New IP）把 hw_health 挂到 M_AXI_HPM0/LPD，
   SmartConnect 互联，地址编辑器分配合基址（默认会落在 0x8000_0000 段，
   `tools/hw_health_map.py` 的 `HW_HEALTH_BASE_SIM` 改成实际值）；
3. Generate Bitstream → Export Hardware（含 bitstream）得 XSA。

## 步骤 2：PetaLinux（✅ 已完成 2026-10-05）

已安装在 WSL `~/petalinux/2026.1`（aarch64 源码集，13GB）。日常使用：

```bash
wsl -d Ubuntu-22.04
source ~/petalinux/2026.1/settings.sh    # 注意：不要放进管道里执行
```

板级工程 `~/plnx/zcu102_llm` 已用我们的 XSA（`build/export/llm_platform.xsa`）
配置完成；`petalinux-build` 产物在 `images/linux/`，打包：

```bash
cd ~/plnx/zcu102_llm
petalinux-package --boot --fpga --u-boot --force   # 用当前 XSA 内的 bit
# BOOT.BIN + image.ub 拷入 SD 卡 FAT 分区
```

（原始安装命令备忘，供重装参考：）
```bash
# 依赖包见 ~/petalinux 官方文档；安装器：
~/Downloads/petalinux-v2026.1-06061130-installer.run -d ~/petalinux/2026.1 -p aarch64 -y
```

## 步骤 3：交叉编译 llama.cpp（Windows 侧运行）

```bash
# Windows cmd: wsl -d Ubuntu-22.04 进入后
bash /mnt/f/FPGA/chipdoctor/deploy/build_llama_wsl.sh
```

## 步骤 4：上板

```bash
# SD 卡插入 ZCU102，SW6 切 SD 启动（见 UG1249），上电，串口 115200 观察
# 板上 IP 后（默认 DHCP），从 Windows：
scp -r deploy/out/aarch64 root@<IP>:/opt/chipdoctor/bin/
scp models/Qwen3-0.6B-Q4_K_M.gguf root@<IP>:/opt/chipdoctor/models/
scp -r agent tools root@<IP>:/opt/chipdoctor/
# 板上：
bash /opt/chipdoctor/install.sh 的手动启动两行（README 有）
```

## 步骤 5：验收标准

- [ ] 串口能进 shell，`uname -m` = aarch64
- [ ] llama-server 起来后 `curl http://<IP>:8080/health` 返回 OK
- [ ] `python3 doctor.py --backend server ...` 能中文问答
- [ ] 记录 tok/s（llama-cli -p "你好" -n 64 的统计行）作为阶段 4 加速的基线

## 常见坑

- PetaLinux 需要 `/bin/sh` 为 bash：`sudo dpkg-reconfigure dash` 选 No；
- WSL 里 PetaLinux 编译慢属正常（无 KVM 加速）；
- 板上 `/dev/mem` 访问需 root（或加 devmem 权限/用 UIO）；
- hw_health 基址要与 BD 地址编辑器一致，否则 PermissionError（regio 白名单）。
