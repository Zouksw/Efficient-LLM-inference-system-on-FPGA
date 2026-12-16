# finalize_card.ps1 - one-command rebuild of the Qwen3-8B datapath card after a
# new bitstream lands.
#
#   pwsh -File qwen\baremetal\scripts\finalize_card.ps1                 # 270 MHz
#   pwsh -File qwen\baremetal\scripts\finalize_card.ps1 -Mhz 300
#   pwsh -File qwen\baremetal\scripts\finalize_card.ps1 -Force          # skip timing gate
#
# Steps (each is an existing script; this one only sequences and gates them):
#   1. gate: qwen_<Mhz>mhz.bit exists AND the bit log reported QWEN_TIMING_MET=1
#   2. platform  from qwen_<Mhz>mhz.xsa under a FRESH platform name
#   3. app       against that platform
#   4. BOOT.bin  with that bitstream (never the LLaMA2 one)
#   5. stage + verify the five-file SD candidate
#
# Traps this script exists to avoid:
#   - make_boot_bin_dp.ps1 -Bit must never default to
#     build\export\edgellm_300mhz.bit (the LLaMA2 bitstream): a Qwen-PS /
#     LLaMA2-PL card boots and then silently misbehaves.
#   - create_platform_dp.py reopens an existing component instead of recreating
#     it, so reusing a platform name would keep the OLD XSA. A new name derived
#     from the frequency is always used.
#   - a stale Vitis server holds ws\_ide\.wsdata\.lock and every build then
#     fails with "workspace is already in use".
#   - Vitis batch scripts return exit code 0 even when they fail, so every step
#     is gated on its printed marker, not on $LASTEXITCODE.
#   - QWEN_RESULT=OK in the bit log only means "the tools finished"; timing is
#     gated separately on QWEN_TIMING_MET.

param(
    [int]    $Mhz     = 270,
    [string] $Bit     = '',
    [string] $Xsa     = '',
    [string] $Platform = '',
    [string] $BitDir  = 'F:\FPGA\build\qwen3-8b\vivado\qwen_bd',
    [string] $BitLog  = '',
    [string] $PackDir = 'F:\FPGA\build\qwen3-8b\pack',
    [string] $Stage   = 'F:\FPGA\build\sd_candidate\qwen_dp',
    [string] $VitisSettings = 'G:\BaiduNetdiskDownload\2026.1.1\Vitis\settings64.bat',
    [switch] $Force
)

$ErrorActionPreference = 'Stop'

$repo     = 'F:\FPGA'
# The reset-fix bitstream is qwen_270mhz_resetfix.bit, not qwen_270mhz.bit.
# Without these overrides this script would silently rebuild the card around
# the known-bad 270 MHz bitstream.  Pass -Bit/-Xsa/-Platform explicitly for a
# reset-fix card, e.g.:
#   -Bit ...\qwen_270mhz_resetfix.bit -Xsa ...\qwen_270mhz_resetfix.xsa `
#   -Platform zcu102_qwen270_resetfix -BitLog ...\qwen_bit270_resetfix.log
if (-not $Bit)      { $Bit      = Join-Path $BitDir "qwen_${Mhz}mhz.bit" }
if (-not $Xsa)      { $Xsa      = Join-Path $BitDir "qwen_${Mhz}mhz.xsa" }
if (-not $Platform) { $Platform = "zcu102_qwen$Mhz" }
$bit      = $Bit
$xsa      = $Xsa
$platform = $Platform
$ws       = Join-Path $repo "qwen\baremetal\ws\$platform"
$platDir  = Join-Path $ws $platform
$elf      = Join-Path $ws 'qwen_dp\build\qwen_dp.elf'
if (-not $BitLog) { $BitLog = Join-Path $repo "build\qwen3-8b\baremetal\qwen_bit$Mhz.log" }

function Fail($msg) {
    Write-Output "FINALIZE_FAIL $msg"
    exit 1
}
function Step($n, $msg) { Write-Output "FINALIZE_STEP $n $msg" }

# Vitis leaves a server (java ... RigelApp) holding ws\_ide\.wsdata\.lock after
# every successful run, so the NEXT build against the same workspace fails with
# "The workspace ... is already in use". This happened between the platform and
# app steps on the first 270 MHz run; clear it before every Vitis invocation.
function Clear-VitisWorkspace($Path) {
    $stale = Get-CimInstance Win32_Process -Filter "Name = 'java.exe'" -ErrorAction SilentlyContinue |
             Where-Object { $_.CommandLine -match 'RigelApp' }
    $killed = 0
    foreach ($p in $stale) {
        Write-Output "FINALIZE_KILL stale Vitis server pid=$($p.ProcessId)"
        Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue
        $killed++
    }
    if ($killed -gt 0) { Start-Sleep -Seconds 3 }
    $lock = Join-Path $Path '_ide\.wsdata\.lock'
    if (Test-Path $lock) {
        Remove-Item $lock -Force -ErrorAction SilentlyContinue
        Write-Output "FINALIZE_LOCK removed $lock"
    }
    for ($i = 0; $i -lt 20 -and (Test-Path $lock); $i++) { Start-Sleep -Milliseconds 500 }
    if (Test-Path $lock) { Write-Output "FINALIZE_LOCK still present $lock" }
}

# ---------------------------------------------------------------- 1. gate
Step 1 "gate bitstream"
if (-not (Test-Path $bit)) { Fail "missing bitstream $bit" }
if (-not (Test-Path $xsa)) { Fail "missing bitstream-carrying XSA $xsa (never use qwen_bd.xsa, it is pre-synthesis)" }

$bitItem = Get-Item $bit
$timing = $null
if (Test-Path $BitLog) {
    # A stale log from an earlier build must not satisfy the timing gate for a
    # newer bitstream: check the log was written after the bit, not just that it
    # contains QWEN_TIMING_MET=1 somewhere.
    $logItem = Get-Item $BitLog
    if ($logItem.LastWriteTime -lt $bitItem.LastWriteTime -and -not $Force) {
        Fail "timing log $BitLog ($($logItem.LastWriteTime)) is older than $bit ($($bitItem.LastWriteTime)); pass the log from this build or -Force"
    }
    $hit = Select-String -Path $BitLog -Pattern 'QWEN_TIMING_MET=(\d)' | Select-Object -Last 1
    if ($hit) { $timing = $hit.Matches[0].Groups[1].Value }
}
if ($timing -ne '1') {
    if (-not $Force) {
        Fail "timing gate: QWEN_TIMING_MET=$timing in $BitLog (bitstream exists but is not timing-clean at ${Mhz} MHz; pass -Force only for a known-bad experiment)"
    }
    Write-Output "FINALIZE_WARN timing gate bypassed by -Force (QWEN_TIMING_MET=$timing)"
}

$bitMd5  = (Get-FileHash $bit -Algorithm MD5).Hash
Write-Output ("FINALIZE_BIT {0} bytes={1} mtime={2:yyyy-MM-dd HH:mm:ss} md5={3} timing_met={4}" -f `
    $bitItem.Name, $bitItem.Length, $bitItem.LastWriteTime, $bitMd5, $timing)

# ---------------------------------------------------------------- 2. platform
Step 2 "platform $platform from $xsa"
if (-not (Test-Path $VitisSettings)) { Fail "missing Vitis settings $VitisSettings" }

# A Vitis server left over from a previous run keeps the workspace locked.
Clear-VitisWorkspace $ws

$env:ZCU102_WS       = $ws
$env:ZCU102_XSA      = $xsa
$env:ZCU102_PLATFORM = $platform
$env:ZCU102_NO_BOOT  = ''

$platLog = Join-Path $repo "build\qwen3-8b\baremetal\finalize_platform_$Mhz.log"
cmd /c "call `"$VitisSettings`" && cd /d $repo && vitis -s qwen\baremetal\scripts\create_platform_dp.py" *> $platLog
if (-not (Select-String -Path $platLog -Pattern 'PLATFORM_DP_SETUP_OK' -Quiet)) {
    Get-Content $platLog -Tail 25 | Out-String -Width 250 | Write-Output
    Fail "platform build did not print PLATFORM_DP_SETUP_OK (see $platLog)"
}
Write-Output "FINALIZE_PLATFORM_OK $platform"

# ---------------------------------------------------------------- 3. app
Step 3 "app against $platform"
$env:ZCU102_XPFM = ''
$appLog = Join-Path $repo "build\qwen3-8b\baremetal\finalize_app_$Mhz.log"
$appOk = $false
for ($attempt = 1; $attempt -le 3 -and -not $appOk; $attempt++) {
    Clear-VitisWorkspace $ws
    cmd /c "call `"$VitisSettings`" && cd /d $repo && vitis -s qwen\baremetal\scripts\create_app_dp.py" *> $appLog
    if (Select-String -Path $appLog -Pattern 'APP_DP_BUILD_OK' -Quiet) {
        $appOk = $true
    } else {
        Write-Output "FINALIZE_APP_RETRY attempt=$attempt did not print APP_DP_BUILD_OK"
        Get-Content $appLog -Tail 15 | Out-String -Width 250 | Write-Output
    }
}
if (-not $appOk) { Fail "app build did not print APP_DP_BUILD_OK after 3 attempts (see $appLog)" }
if (-not (Test-Path $elf)) { Fail "missing ELF $elf" }
Write-Output ("FINALIZE_APP_OK {0} bytes={1}" -f $elf, (Get-Item $elf).Length)

# ---------------------------------------------------------------- 4. BOOT.bin
Step 4 "BOOT.bin"
$bootOut = Join-Path $repo 'build\qwen3-8b\baremetal\out_dp'
pwsh -NoProfile -File (Join-Path $repo 'qwen\baremetal\scripts\make_boot_bin_dp.ps1') `
    -Elf $elf -Bit $bit -PlatformDir $platDir -Platform $platform -Out $bootOut *> $null
$boot = Join-Path $bootOut 'BOOT.bin'
if (-not (Test-Path $boot)) { Fail "BOOT.bin not produced in $bootOut" }
$bootItem = Get-Item $boot
if ($bootItem.LastWriteTime -lt $bitItem.LastWriteTime) {
    Fail "BOOT.bin ($($bootItem.LastWriteTime)) is older than the bitstream ($($bitItem.LastWriteTime))"
}
Write-Output ("FINALIZE_BOOT {0} bytes={1} md5={2}" -f $bootItem.Name, $bootItem.Length, (Get-FileHash $boot -Algorithm MD5).Hash)

# ---------------------------------------------------------------- 5. stage
Step 5 "stage SD candidate"
pwsh -NoProfile -File (Join-Path $repo 'qwen\baremetal\scripts\stage_sd_card.ps1') `
    -Boot $boot -Bit $bit `
    -Core0 (Join-Path $PackDir 'qwen_core0.bin') `
    -Core1 (Join-Path $PackDir 'qwen_core1.bin') `
    -Embed (Join-Path $PackDir 'qwen_embed_fp16.bin') `
    -Out $Stage -Copy | ForEach-Object { Write-Output $_ }
if (-not (Test-Path (Join-Path $Stage 'MD5SUMS.txt'))) { Fail "staging did not produce MD5SUMS.txt in $Stage" }

Write-Output "FINALIZE_OK mhz=$Mhz bit=$bit boot=$boot stage=$Stage"
Write-Output "FINALIZE_NOTE no board evidence exists until the card is written and the board is run; do not quote tok/s, bandwidth or power."
