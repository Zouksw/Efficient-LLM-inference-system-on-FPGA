@echo off
REM ------------------------------------------------------------
REM vivado_env.bat —— 加载本机 Vivado 2026.1 环境与许可证
REM 用途：cmd 中先 call 本文件，之后可直接使用 vivado 命令
REM
REM 两个关键设置：
REM   1. Vivado 使用 E:\Vivado\2026.1（含 Zynq US+ 器件数据的完整安装）
REM   2. XILINXD_LICENSE_FILE 指向 CORE 档许可证（ZU9EG 器件可见的前提；
REM      已同时通过用户环境变量持久化，此处再设一次保证 cmd 会话立即可用）
REM 路径若有变化，请修改 SETTING / LIC 变量
REM ------------------------------------------------------------
set "SETTING=E:\Vivado\2026.1\Vivado\settings64.bat"
set "LIC=C:\Users\86187\AppData\Roaming\XilinxLicense\Xilinx (2).lic;C:\Users\86187\AppData\Roaming\XilinxLicense\Xilinx (1).lic;C:\Users\86187\AppData\Roaming\XilinxLicense\Xilinx.lic"

if not exist "%SETTING%" (
    echo [ERROR] 未找到 %SETTING%，请修改本文件中的路径
    exit /b 1
)
call "%SETTING%"
set "XILINXD_LICENSE_FILE=%LIC%"
echo [INFO] Vivado 环境已加载: %XILINX_VIVADO%
echo [INFO] 许可证: 已指向 CORE 档（XCZU9EG 可用）
