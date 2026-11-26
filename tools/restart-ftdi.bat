@echo off
pnputil /restart-device "USB\VID_0403&PID_6014\210308A7AA8A" > F:\FPGA\tools\ftdi-restart-out.txt 2>&1
echo BAT-DONE >> F:\FPGA\tools\ftdi-restart-out.txt
