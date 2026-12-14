# run_qwen_resetfix_after_build.ps1 - wait for the current Vivado build to exit,
# then run the Qwen reset-fix incremental rebuild.
#
# The 2026-12-14 LLaMA datamover rebuild (create_bd_edgellm_debug.tcl bit) owns
# Vivado and nearly all RAM.  Starting the Qwen implementation concurrently
# would OOM, so this waits for that specific PID and then runs
# qwen/edgellm/scripts/rebuild_reset_fix_qwen.tcl.
#
# Usage:
#   pwsh -File qwen\edgellm\scripts\run_qwen_resetfix_after_build.ps1 -WaitPid 34272

param(
    [int] $WaitPid = 34272,
    [string] $Repo = 'F:\FPGA',
    [string] $Log  = 'F:\FPGA\build\qwen3-8b\baremetal\qwen_resetfix.log',
    [string] $Status = 'F:\FPGA\build\qwen3-8b\baremetal\qwen_resetfix.status.txt'
)

$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force -Path (Split-Path $Log) | Out-Null

"WAIT start pid=$WaitPid $(Get-Date -Format o)" | Set-Content -Encoding utf8 $Status
Wait-Process -Id $WaitPid -ErrorAction SilentlyContinue
Start-Sleep -Seconds 10
"WAIT done pid=$WaitPid $(Get-Date -Format o)" | Add-Content -Encoding utf8 $Status

$tcl = Join-Path $Repo 'qwen\edgellm\scripts\rebuild_reset_fix_qwen.tcl'
if (-not (Test-Path $tcl)) { "FAIL missing $tcl" | Add-Content -Encoding utf8 $Status; exit 1 }

Push-Location $Repo
try {
    cmd /c "call scripts\vivado_env.bat && vivado -mode batch -source qwen\edgellm\scripts\rebuild_reset_fix_qwen.tcl -log `"$Log`" -journal build\qwen3-8b\baremetal\qwen_resetfix.jou" 2>&1 | Out-Null
    $code = $LASTEXITCODE
} finally {
    Pop-Location
}

"VIVADO exit=$code $(Get-Date -Format o)" | Add-Content -Encoding utf8 $Status
if (Test-Path $Log) {
    Get-Content $Log -Tail 30 | Add-Content -Encoding utf8 $Status
}
$ok = (Test-Path $Log) -and (Select-String -Path $Log -Pattern 'QWEN_RESULT=OK' -Quiet)
if ($ok) { "RESULT=OK" | Add-Content -Encoding utf8 $Status } else { "RESULT=FAIL" | Add-Content -Encoding utf8 $Status }
