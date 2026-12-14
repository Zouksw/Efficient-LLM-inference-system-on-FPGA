@echo off
REM ------------------------------------------------------------
REM vitis_app_env.bat - load Vitis Unified 2026.1.1 (Embedded)
REM Use for ZCU102 standalone app builds: call this first, then
REM run vitis -s ... or aarch64-none-elf-gcc.
REM
REM Version boundary:
REM   Vivado 2026.1 + Vitis-for-HLS : E:\Vivado\2026.1
REM   Vitis Unified 2026.1.1 (app) : G:\BaiduNetdiskDownload\2026.1.1
REM This file forces XILINX_VITIS/XILINX_VIVADO/XILINX_HLS to G:
REM so an inherited E: environment cannot redirect the Vitis server.
REM If paths change, edit ROOT only.
REM ------------------------------------------------------------
set "ROOT=G:\BaiduNetdiskDownload\2026.1.1"
set "SETTING=%ROOT%\Vitis\.settings64-Vitis.bat"

if not exist "%SETTING%" (
    echo [ERROR] Missing %SETTING%
    exit /b 1
)
if not exist "%ROOT%\Vitis\data\emulation\platforms\zynqmp\sw\a53_linux\qemu" (
    echo [ERROR] Missing Vitis Embedded qemu component:
    echo         %ROOT%\Vitis\data\emulation\platforms\zynqmp\sw\a53_linux\qemu
    exit /b 1
)
if not exist "%ROOT%\Vitis\gnu\aarch64\nt\aarch64-none\bin\aarch64-none-elf-gcc.exe" (
    echo [ERROR] Missing aarch64-none-elf-gcc:
    echo         %ROOT%\Vitis\gnu\aarch64\nt\aarch64-none\bin
    exit /b 1
)

REM Clear inherited 2026.1 variables before loading G: Vitis.
set "XILINX_VITIS="
set "XILINX_VIVADO="
set "XILINX_HLS="
call "%SETTING%"

set "XILINX_VIVADO=%ROOT%\Vivado"
set "XILINX_VITIS=%ROOT%\Vitis"
set "XILINX_HLS=%ROOT%\Vitis"
set "PATH=%ROOT%\Vitis\bin;%ROOT%\Vitis\gnu\aarch64\nt\aarch64-none\bin;%PATH%"

echo [INFO] Vitis 2026.1.1 environment loaded: %XILINX_VITIS%
echo [INFO] Vivado data: %XILINX_VIVADO%
echo [INFO] License: XILINXD_LICENSE_FILE=%XILINXD_LICENSE_FILE%
