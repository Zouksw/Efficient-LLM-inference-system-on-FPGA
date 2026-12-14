<#
.SYNOPSIS
    把一次完成的 Vivado 构建收敛成可上板的 SD 卡内容。

.DESCRIPTION
    读取构建日志里的 EDGELLM_* 标记，确认比特流与 XSA 都已生成，
    拷到 build\export，然后调 make_sd_pkg.ps1 组装 SD 四件套。

    任何一步不满足都会直接抛错退出，不会产出半成品。

.PARAMETER BuildDir
    create_bd_edgellm_zcu102.tcl 的 out_dir，例如
    F:\FPGA\build\llama2-7b\vivado\edgellm_rst_bd

.PARAMETER Export
    交付目录，默认 build\export。

.PARAMETER SkipSdPkg
    只收敛比特流，不组装 SD 卡（用于先行检查）。

.EXAMPLE
    pwsh -File edgellm\zcu102_app\scripts\finalize_release.ps1 `
        -BuildDir build\llama2-7b\vivado\edgellm_rst_bd
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$BuildDir,
    [string]$Export = 'F:\FPGA\build\export',
    [switch]$SkipSdPkg
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Fail([string]$msg) {
    Write-Host "[FAIL] $msg" -ForegroundColor Red
    exit 1
}

function Info([string]$msg) {
    Write-Host "[ ok ] $msg" -ForegroundColor Green
}

# ---------------------------------------------------------------- 1. 日志标记
$log = Join-Path $BuildDir 'build.log'
if (-not (Test-Path $log)) { Fail "找不到构建日志：$log" }
$text = Get-Content $log -Raw

if ($text -notmatch 'EDGELLM_RESULT=OK') { Fail '构建日志里没有 EDGELLM_RESULT=OK，构建未正常收敛' }
Info 'EDGELLM_RESULT=OK'

$wns = $null; $whs = $null
if ($text -match 'EDGELLM_WNS=([-\d\.]+)') { $wns = [double]$Matches[1] }
if ($text -match 'EDGELLM_WHS=([-\d\.]+)') { $whs = [double]$Matches[1] }
if ($null -eq $wns -or $null -eq $whs) { Fail '构建日志里缺 EDGELLM_WNS / EDGELLM_WHS' }
Write-Host "       WNS = $wns ns, WHS = $whs ns"
if ($wns -lt 0) { Fail "时序未收敛：WNS=$wns ns < 0" }
if ($whs -lt 0) { Fail "时序未收敛：WHS=$whs ns < 0" }
Info '时序无违例'

# --------------------------------------------------------------- 2. 产物存在
$bitSrc = Join-Path $BuildDir 'edgellm_300mhz.bit'
$xsaSrc = Join-Path $BuildDir 'edgellm_300mhz.xsa'
foreach ($f in @($bitSrc, $xsaSrc)) {
    if (-not (Test-Path $f)) { Fail "构建目录缺产物：$f" }
}
Info '比特流与 XSA 均已生成'

# ------------------------------------------------------------------ 3. 收敛
if (-not (Test-Path $Export)) { New-Item -ItemType Directory -Path $Export -Force | Out-Null }
$bitDst = Join-Path $Export 'edgellm_300mhz.bit'
$xsaDst = Join-Path $Export 'edgellm_300mhz.xsa'
Copy-Item $bitSrc $bitDst -Force
Copy-Item $xsaSrc $xsaDst -Force

foreach ($f in @($bitDst, $xsaDst)) {
    $i = Get-Item $f
    $h = (Get-FileHash $f -Algorithm MD5).Hash
    Write-Host ("       {0,-24} {1,12:N0} B  md5={2}" -f $i.Name, $i.Length, $h)
}
Info "已拷到 $Export"

# ------------------------------------------------------------------ 4. SD 卡
if ($SkipSdPkg) {
    Write-Host '[skip] -SkipSdPkg：未组装 SD 卡' -ForegroundColor Yellow
    Write-Host 'FINALIZE_RESULT=OK_PARTIAL'
    exit 0
}

$pkg = Join-Path $PSScriptRoot 'make_sd_pkg.ps1'
if (-not (Test-Path $pkg)) { Fail "找不到 make_sd_pkg.ps1：$pkg" }
& $pkg -Bit $bitDst
if ($LASTEXITCODE -ne 0) { Fail "make_sd_pkg.ps1 退出码 $LASTEXITCODE" }

Write-Host ''
Write-Host 'FINALIZE_RESULT=OK' -ForegroundColor Green
Write-Host '下一步（人工）：把 BOOT.bin / llama0.bin / llama1.bin / tkz.bin 放到 FAT32 单分区 SD 根目录，'
Write-Host '卡插 J100，SW6[4:1]=1110，J83 串口 115200 8N1，等串口走到 Turn: 0。'
