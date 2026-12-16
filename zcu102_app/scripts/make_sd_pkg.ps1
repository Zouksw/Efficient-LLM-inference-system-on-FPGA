# make_sd_pkg.ps1 - assemble the ZCU102 EdgeLLM SD-card set (FAT32, single partition).
#
#   pwsh -File edgellm\zcu102_app\scripts\make_sd_pkg.ps1 -Bit build\export\edgellm_300mhz.bit
#
# Produces, in -Out:
#   BOOT.bin      FSBL + PMUFW + bitstream + app ELF (via make_boot_bin.ps1)
#   llama0.bin    weights, loaded to 0x8_0000_0000 (high 2 GiB)
#   llama1.bin    weights, loaded to 0x0 (low DDR BSS)
#   tkz.bin       tokenizer (identical in the KV260 and ZCU104 packages)
#
# The kv260 PS-only variant is the only one that fits ZCU102: its PL-side DDR is
# 512 MiB, so the ZCU104 ps_pl 2 GiB+2 GiB split cannot be reproduced here.
# See docs/zcu104-pspl-to-zcu102.md.

param(
    [Parameter(Mandatory = $true)] [string] $Bit,
    [string] $Elf  = 'F:\FPGA\edgellm\zcu102_app\ws\zcu102_edgellm_app\build\zcu102_edgellm_app.elf',
    [string] $Model = 'F:\FPGA\build\tmp\edgellm\kv260_sd\llama_sd_k260',
    [string] $Out   = 'F:\FPGA\edgellm\zcu102_app\sd'
)

$ErrorActionPreference = 'Stop'

# The datapath addresses two banks of a fixed size; a truncated file would make
# the core read stale DDR contents and produce garbage tokens.
$sizes = @{
    'llama0.bin' = 2109472768
    'llama1.bin' = 1915437056
    'tkz.bin'    = 433869
}

foreach ($f in @($Elf, $Bit)) {
    if (-not (Test-Path $f)) { throw "missing input: $f" }
}
foreach ($n in $sizes.Keys) {
    $p = Join-Path $Model $n
    if (-not (Test-Path $p)) { throw "missing weight file: $p" }
    $len = (Get-Item $p).Length
    if ($len -ne $sizes[$n]) { throw "$n is $len B, expected $($sizes[$n]) B" }
}

New-Item -ItemType Directory -Force -Path $Out | Out-Null

# 1) boot image
$boot = & pwsh -NoProfile -File (Join-Path $PSScriptRoot 'make_boot_bin.ps1') -Elf $Elf -Bit $Bit -Out $Out
Write-Output $boot

# 2) weights + tokenizer
foreach ($n in $sizes.Keys) {
    Copy-Item (Join-Path $Model $n) (Join-Path $Out $n) -Force
}

# 3) report
$total = 0
foreach ($n in @('BOOT.bin', 'llama0.bin', 'llama1.bin', 'tkz.bin')) {
    $i = Get-Item (Join-Path $Out $n)
    $h = (Get-FileHash $i.FullName -Algorithm MD5).Hash
    $total += $i.Length
    Write-Output ("{0,-12} {1,15:N0} B  md5={2}" -f $n, $i.Length, $h)
}
Write-Output ("SD set total: {0:N0} B ({1:N2} GiB) in {2}" -f $total, ($total / 1GB), $Out)
