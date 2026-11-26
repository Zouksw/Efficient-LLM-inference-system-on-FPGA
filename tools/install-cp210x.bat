@echo off
set DRV=D:\86187\CP210x_Universal_Windows_Driver
pnputil /add-driver "%DRV%\silabser.inf" /install > F:\FPGA\tools\cp210x-install-out.txt 2>&1
pnputil /scan-devices >> F:\FPGA\tools\cp210x-install-out.txt 2>&1
echo BAT-DONE >> F:\FPGA\tools\cp210x-install-out.txt
