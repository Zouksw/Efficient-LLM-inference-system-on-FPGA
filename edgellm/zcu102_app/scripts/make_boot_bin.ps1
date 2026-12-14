# make_boot_bin.ps1 - assemble ZCU102 BOOT.bin for the EdgeLLM bare-metal app.
#
#   pwsh -File scripts\make_boot_bin.ps1 `
#        -Elf  <ws>\zcu102_edgellm_app\build\zcu102_edgellm_app.elf `
#        -Bit  <edgeLLM>.bit
#
# FSBL/PMUFW default to the components generated from edgellm_bd.xsa by
# scripts/create_platform.py. They match the EdgeLLM BD (dynamic DDR SPD,
# PL0 100 MHz, UART0 MIO18/19, SD1 MIO39-51).

param(
    [Parameter(Mandatory = $true)] [string] $Elf,
    [Parameter(Mandatory = $true)] [string] $Bit,
    [string] $Fsbl  = 'F:\FPGA\edgellm\zcu102_app\ws\zcu102_edgellm\export\zcu102_edgellm\sw\boot\fsbl.elf',
    [string] $Pmufw = 'F:\FPGA\edgellm\zcu102_app\ws\zcu102_edgellm\export\zcu102_edgellm\sw\boot\pmufw.elf',
    [string] $Out    = 'F:\FPGA\edgellm\zcu102_app\out',
    [string] $Bootgen = 'G:\BaiduNetdiskDownload\2026.1.1\Vivado\bin\bootgen.bat'
)

$ErrorActionPreference = 'Stop'

foreach ($f in @($Elf, $Bit, $Fsbl, $Pmufw)) {
    if (-not (Test-Path $f)) { throw "missing input: $f" }
}
New-Item -ItemType Directory -Force -Path $Out | Out-Null

$bif = Join-Path $Out 'BOOT.bif'
@"
the_ROM_image:
{
  [bootloader, destination_cpu=a53-0] $((Resolve-Path $Fsbl).Path)
  [pmufw_image] $((Resolve-Path $Pmufw).Path)
  [destination_device=pl] $((Resolve-Path $Bit).Path)
  [destination_cpu=a53-0, exception_level=el-3] $((Resolve-Path $Elf).Path)
}
"@ | Set-Content -Path $bif -Encoding ascii

$bin = Join-Path $Out 'BOOT.bin'
& $Bootgen -arch zynqmp -image $bif -o $bin -w on
if ($LASTEXITCODE -ne 0) { throw "bootgen failed with exit code $LASTEXITCODE" }

$len = (Get-Item $bin).Length
Write-Output "BOOT.bin: $bin ($len bytes)"
