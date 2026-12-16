# make_boot_bin_dp.ps1 - assemble BOOT.bin for the Qwen3-8B datapath PS app.
#
#   pwsh -File qwen\baremetal\scripts\make_boot_bin_dp.ps1 `
#        -Elf qwen\baremetal\ws\zcu102_qwen270\qwen_dp\build\qwen_dp.elf `
#        -Bit build\qwen3-8b\vivado\qwen_bd\qwen_270mhz.bit
#
# The defaults below describe the CURRENT 270 MHz card.  If -Mhz differs, pass
# -PlatformDir/-Platform explicitly; never let the FSBL/PMUFW come from a
# platform built on a different XSA.
#
# FSBL/PMUFW default to the boot components exported by create_platform_dp.py
# (same XSA as the bitstream).  Do not mix in FSBL/PMUFW from a different XSA.
#
# NOTE (docs/ddr-map.md section 6): the app is linked at 0x7927_0000, the first
# 64 KiB-aligned address above core 0's image, inside the low DDR bank.  Core 1's
# image is staged at physical 0x8_0000_0000 (high bank) and the PL reaches it at
# the same 40-bit address (BD identity mapping M01 -> HP2_DDR_HIGH), so the FSBL
# must be built from a BD that contains that segment.  This script only
# assembles the container; it does not validate the bitstream against the model
# layout.

param(
    [Parameter(Mandatory = $true)] [string] $Elf,
    [string] $Bit = '',
    [string] $PlatformDir = 'F:\FPGA\qwen\baremetal\ws\zcu102_qwen270\zcu102_qwen270',
    [string] $Platform = 'zcu102_qwen270',
    [string] $Fsbl = '',
    [string] $Pmufw = '',
    [string] $Out = 'F:\FPGA\build\qwen3-8b\baremetal\out_dp',
    [string] $Bootgen = 'G:\BaiduNetdiskDownload\2026.1.1\Vivado\bin\bootgen.bat'
)

$ErrorActionPreference = 'Stop'

if (-not $Fsbl) {
    $Fsbl = Join-Path $PlatformDir "export\$Platform\sw\boot\fsbl.elf"
}
if (-not $Pmufw) {
    $Pmufw = Join-Path $PlatformDir "export\$Platform\sw\boot\pmufw.elf"
}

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
