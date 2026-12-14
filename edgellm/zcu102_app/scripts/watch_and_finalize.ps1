<#
.SYNOPSIS
  等待 Vivado 构建打印终态标记，然后自动执行 finalize_release.ps1。

.DESCRIPTION
  build.log 里 create_bd_edgellm_zcu102.tcl 会打印三种终态之一：
    EDGELLM_RESULT=OK
    EDGELLM_RESULT=SYNTH_FAILED
    EDGELLM_RESULT=BITSTREAM_FAILED
  本脚本轮询 build.log，等到终态后：
    - OK      -> 调 finalize_release.ps1 收敛比特流并出 SD 四件套
    - 非 OK   -> 只记录失败，不做任何拷贝
  全部动作写入 <BuildDir>\watch.log，便于事后核对。

.NOTES
  只读 build.log 与构建产物；除 finalize 的既定动作外不改任何文件。
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)][string]$BuildDir,
  [string]$Export = 'F:\FPGA\build\export',
  [int]$PollSec = 60,
  [int]$TimeoutMin = 600
)

$ErrorActionPreference = 'Stop'
$BuildDir = (Resolve-Path -LiteralPath $BuildDir).Path
$logPath  = Join-Path $BuildDir 'build.log'
$watchLog = Join-Path $BuildDir 'watch.log'

function Write-Watch {
  param([string]$Message)
  $line = "[{0}] {1}" -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'), $Message
  Add-Content -LiteralPath $watchLog -Value $line -Encoding utf8
  Write-Output $line
}

Write-Watch "watch start: BuildDir=$BuildDir PollSec=$PollSec TimeoutMin=$TimeoutMin"

$deadline = (Get-Date).AddMinutes($TimeoutMin)
$result   = $null

while ((Get-Date) -lt $deadline) {
  if (Test-Path -LiteralPath $logPath) {
    $hit = Select-String -LiteralPath $logPath `
             -Pattern '^EDGELLM_RESULT=(OK|SYNTH_FAILED|BITSTREAM_FAILED)\s*$' `
             -ErrorAction SilentlyContinue | Select-Object -Last 1
    if ($hit) { $result = ($hit.Line -replace '^EDGELLM_RESULT=', '').Trim(); break }
  }
  Start-Sleep -Seconds $PollSec
}

if (-not $result) {
  Write-Watch 'TIMEOUT: 未等到终态标记，放弃'
  exit 2
}

Write-Watch "terminal marker: EDGELLM_RESULT=$result"

if ($result -ne 'OK') {
  Write-Watch "构建失败（$result），不执行收敛"
  exit 1
}

$wns = (Select-String -LiteralPath $logPath -Pattern '^EDGELLM_WNS=' -ErrorAction SilentlyContinue |
        Select-Object -Last 1).Line
$whs = (Select-String -LiteralPath $logPath -Pattern '^EDGELLM_WHS=' -ErrorAction SilentlyContinue |
        Select-Object -Last 1).Line
Write-Watch "timing: $wns / $whs"

$finalize = Join-Path $PSScriptRoot 'finalize_release.ps1'
Write-Watch "running: finalize_release.ps1 -BuildDir $BuildDir -Export $Export"
& $finalize -BuildDir $BuildDir -Export $Export *>&1 | ForEach-Object { Write-Watch "  $_" }
$code = $LASTEXITCODE
Write-Watch "finalize exit=$code"
exit $code
