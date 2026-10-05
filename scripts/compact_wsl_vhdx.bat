@echo off
REM ------------------------------------------------------------
REM compact_wsl_vhdx.bat —— 压缩 WSL2 虚拟磁盘，把空间还给 G 盘
REM 用法：双击运行（会弹 UAC 提权确认），或从本文件右键"以管理员身份运行"
REM 前提：脚本会自动关停 WSL；确认没有正在运行的构建任务再执行
REM ------------------------------------------------------------
net session >nul 2>&1
if %errorlevel% neq 0 (
    echo [INFO] 需要管理员权限，正在请求提权...
    powershell -Command "Start-Process '%~f0' -Verb RunAs"
    exit /b
)

echo [1/3] 关停 WSL...
wsl --shutdown
timeout /t 8 /nobreak >nul

echo [2/3] 压缩 VHDX（约 1-3 分钟）...
echo select vdisk file="G:\Ubuntu-22.04\ext4.vhdx"> "%TEMP%\cdp.txt"
echo attach vdisk readonly>> "%TEMP%\cdp.txt"
echo compact vdisk>> "%TEMP%\cdp.txt"
echo detach vdisk>> "%TEMP%\cdp.txt"
echo exit>> "%TEMP%\cdp.txt"
diskpart /s "%TEMP%\cdp.txt"

echo [3/3] 完成。当前大小：
dir "G:\Ubuntu-22.04\ext4.vhdx" | findstr ext4
pause
