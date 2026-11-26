@echo off
set DRV=D:\86187\CDM-v2.12.36.20-WHQL-Certified
pnputil /add-driver "%DRV%\ftdibus.inf" /install > F:\FPGA\tools\ftdi-install-out.txt 2>&1
pnputil /add-driver "%DRV%\ftdiport.inf" /install >> F:\FPGA\tools\ftdi-install-out.txt 2>&1
pnputil /scan-devices >> F:\FPGA\tools\ftdi-install-out.txt 2>&1
echo BAT-DONE >> F:\FPGA\tools\ftdi-install-out.txt
