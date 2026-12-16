@echo off
REM ------------------------------------------------------------
REM vitis_env.bat - load Vitis-for-HLS 2026.1 (E: tree)
REM Load Vitis-for-HLS 2026.1 for HLS synthesis/simulation flows.
REM
REM Note: ZCU102 standalone app uses Vitis Embedded 2026.1.1
REM in the G: tree via scripts\vitis_app_env.bat. Do not mix
REM both environments in one cmd session.
REM ------------------------------------------------------------
set "SETTING=E:\Vivado\2026.1\Vitis\settings64.bat"
set "LIC=C:\Users\86187\AppData\Roaming\XilinxLicense\Xilinx (2).lic;C:\Users\86187\AppData\Roaming\XilinxLicense\Xilinx (1).lic;C:\Users\86187\AppData\Roaming\XilinxLicense\Xilinx.lic"

if not exist "%SETTING%" (
    echo [ERROR] Missing %SETTING%
    exit /b 1
)
if not exist "E:\Vivado\2026.1\Vitis\bin\vitis.bat" (
    echo [ERROR] Missing E:\Vivado\2026.1\Vitis\bin\vitis.bat
    exit /b 1
)

call "%SETTING%"
set "XILINXD_LICENSE_FILE=%LIC%"
echo [INFO] Vitis-for-HLS 2026.1 environment loaded: %XILINX_VITIS%
echo [INFO] License: CORE (XCZU9EG)
