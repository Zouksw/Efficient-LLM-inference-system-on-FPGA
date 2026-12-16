# stage_sd_card.ps1 - assemble and verify the Qwen3-8B datapath SD card contents.
#
#   pwsh -File qwen\baremetal\scripts\stage_sd_card.ps1              # verify + list
#   pwsh -File qwen\baremetal\scripts\stage_sd_card.ps1 -Copy        # also copy
#
# The card root must hold exactly these five files (FAT32, single partition,
# long file names on - the app falls back to the 8.3 names QCORE0.BIN /
# QCORE1.BIN / QEMBED.BIN / TOKZ.BIN when LFN is unavailable):
#
#   BOOT.bin             FSBL + PMUFW + PL bitstream + qwen_dp.elf
#   qwen_core0.bin       core 0 DDR image, 2,032,594,944 B, PS 0x0_0000_0000
#   qwen_core1.bin       core 1 DDR image, 2,032,594,944 B, PS 0x8_0000_0000
#   qwen_embed_fp16.bin  embedding rows, 1,244,659,712 B (151936 x 8192 B)
#   tokenizer.bin        Qwen3 tokenizer blob, 4,263,377 B
#
# Total 5,341,074,841 B (with a 26,961,864 B BOOT.bin).  Nothing else belongs
# on the card: the old llama.cpp
# card (image.ub + bin-fpga/) must never be mixed with this one.
#
# BOOT.bin is only valid for Qwen if it was built with the Qwen bitstream:
#   pwsh -File qwen\baremetal\scripts\make_boot_bin_dp.ps1 `
#        -Elf qwen\baremetal\ws\zcu102_qwen270\qwen_dp\build\qwen_dp.elf `
#        -Bit build\qwen3-8b\vivado\qwen_bd\qwen_270mhz.bit
# and the platform it embeds must come from the Qwen XSA (ZCU102_XSA).

param(
    [string] $Out   = 'F:\FPGA\build\sd_candidate\qwen_dp',
    [string] $Boot  = 'F:\FPGA\build\qwen3-8b\baremetal\out_dp\BOOT.bin',
    [string] $Core0 = 'F:\FPGA\build\qwen3-8b\pack\qwen_core0.bin',
    [string] $Core1 = 'F:\FPGA\build\qwen3-8b\pack\qwen_core1.bin',
    [string] $Embed = 'F:\FPGA\build\qwen3-8b\pack\qwen_embed_fp16.bin',
    [string] $Tokz  = 'F:\FPGA\qwen\baremetal\gen\qwen3_8b\tokenizer.bin',
    [string] $Bit   = 'F:\FPGA\build\qwen3-8b\vivado\qwen_bd\qwen_270mhz.bit',
    [switch] $Copy
)

$ErrorActionPreference = 'Stop'

$expected = [ordered]@{
    'BOOT.bin'            = @{ Path = $Boot;  Bytes = $null }
    'qwen_core0.bin'      = @{ Path = $Core0; Bytes = 2032594944 }
    'qwen_core1.bin'      = @{ Path = $Core1; Bytes = 2032594944 }
    'qwen_embed_fp16.bin' = @{ Path = $Embed; Bytes = 1244659712 }
    'tokenizer.bin'       = @{ Path = $Tokz;  Bytes = 4263377 }
}

Write-Output "QWEN_SD_STAGE out=$Out"

$bad = 0
$rows = @()
foreach ($name in $expected.Keys) {
    $e = $expected[$name]
    if (-not (Test-Path $e.Path)) {
        Write-Output ("MISSING {0,-20} {1}" -f $name, $e.Path)
        $bad++
        continue
    }
    $len = (Get-Item $e.Path).Length
    $sizeOk = ($null -eq $e.Bytes) -or ($len -eq $e.Bytes)
    if (-not $sizeOk) { $bad++ }
    $rows += [pscustomobject]@{
        Name   = $name
        Bytes  = $len
        Expect = if ($null -eq $e.Bytes) { '-' } else { $e.Bytes }
        SizeOk = $sizeOk
        Source = $e.Path
    }
}
$rows | Format-Table -AutoSize | Out-String -Width 200 | Write-Output

if ($bad -ne 0) {
    Write-Output "QWEN_SD_STAGE_FAIL missing_or_wrong_size=$bad"
    exit 1
}

# BOOT.bin cannot be validated by size alone; check it is newer than the
# bitstream it is supposed to contain and record its provenance.
if (Test-Path $Bit) {
    $bootTime = (Get-Item $Boot).LastWriteTime
    $bitTime  = (Get-Item $Bit).LastWriteTime
    if ($bootTime -lt $bitTime) {
        Write-Output ("STALE_BOOT boot={0:o} older than bit={1:o} - rebuild with make_boot_bin_dp.ps1 -Bit" -f $bootTime, $bitTime)
        $bad++
    } else {
        Write-Output ("BOOT_PROVENANCE boot={0:o} bit={1:o} ok" -f $bootTime, $bitTime)
    }
} else {
    Write-Output "BIT_NOT_FOUND $Bit - BOOT.bin provenance unverified (Qwen bitstream not built yet)"
}

$md5 = @()
foreach ($r in $rows) {
    $h = (Get-FileHash -Algorithm MD5 -Path $r.Source).Hash
    $r | Add-Member -NotePropertyName Hash -NotePropertyValue $h -Force
    $md5 += "$h *$($r.Name)"
    Write-Output ("HASH {0} {1}" -f $r.Name, $h)
}
$total = ($rows | Measure-Object -Property Bytes -Sum).Sum
Write-Output ("TOTAL_BYTES={0}" -f $total)

New-Item -ItemType Directory -Force -Path $Out | Out-Null
$md5 | Set-Content -Encoding ascii (Join-Path $Out 'MD5SUMS.txt')

if ($Copy) {
    foreach ($r in $rows) {
        $dst = Join-Path $Out $r.Name
        # Same size is NOT identity. A rebuilt BOOT.bin keeps the exact same
        # byte count (the bootgen container layout is fixed) while carrying a
        # different bitstream, so a size-only guard silently leaves the previous
        # card in place. Compare the MD5 that was just computed from the source.
        if ((Test-Path $dst) -and ((Get-FileHash -Algorithm MD5 -Path $dst).Hash -eq $r.Hash)) {
            Write-Output "COPY_SKIP $($r.Name) (already staged, md5 matches)"
            continue
        }
        Write-Output "COPY $($r.Name) -> $dst"
        Copy-Item -Path $r.Source -Destination $dst -Force
    }
}

if ($bad -ne 0) {
    Write-Output "QWEN_SD_STAGE_FAIL total_issues=$bad"
    exit 1
}
Write-Output "QWEN_SD_STAGE_OK files=5 bytes=$total staged=$Out"
