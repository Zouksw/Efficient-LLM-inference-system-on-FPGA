# zcu102_bench.ps1 - automated serial prompt runner for the ZCU102 EdgeLLM app.
#
# Opens the PS UART (J83 CP2108 port0, 115200 8N1), waits for `Turn: N, User
# Prompt:`, sends prompts from a CSV (same wrapper as the app: one line + CR),
# waits for `Finish Decoding!` / `[timing]` and saves the full transcript.
# Close PuTTY / any other serial tool first (COM port is exclusive).
#
#   pwsh -File tools\zcu102_bench.ps1 -Port COM9 -PromptCsv docs\report\experiments\prompts_e1.csv -Repeats 3
#   pwsh -File tools\zcu102_bench.ps1 -Port COM9 -ProbeOnly -Seconds 10
#
# After the run, parse the log:
#   uv run --no-project python tools\parse_timing_log.py <log> --out docs\report\experiments\results_e2.csv

param(
    [string] $Port = 'COM9',
    [int]    $Baud = 115200,
    [string] $PromptCsv = 'F:\FPGA\docs\report\experiments\prompts_e2.csv',
    [int]    $Repeats = 3,
    [int]    $StartIndex = 0,          # 0-based index into (prompt x repeats) schedule
    [int]    $MaxPrompts = 0,          # 0 = all
    [string] $LogDir = 'F:\FPGA\logs',
    [int]    $WaitTurnSec = 300,       # wait for boot / Turn: N
    [int]    $WaitTurnAfterSec = 30,   # wait for next Turn: N after a turn
    [int]    $WaitFinishSec = 600,     # per-turn timeout
    [int]    $DetectSeconds = 3,
    [switch] $ProbeOnly,
    [int]    $ProbeSeconds = 10
)

$ErrorActionPreference = 'Stop'

function Open-Serial([string]$p, [int]$b) {
    $sp = New-Object System.IO.Ports.SerialPort $p, $b, 'None', 8, 'One'
    $sp.ReadTimeout = 200
    $sp.WriteTimeout = 5000
    $sp.DtrEnable = $true
    $sp.RtsEnable = $true
    $sp.Encoding = [System.Text.UTF8Encoding]::new($false)
    $sp.NewLine = "`r"
    $sp.Open()
    return $sp
}

$sp = $null
try { $sp = Open-Serial $Port $Baud }
catch {
    Write-Output ("SERIAL_BUSY {0}: {1}" -f $Port, $_.Exception.Message)
    exit 6
}

if ($ProbeOnly) {
    $buf = ''
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while ($sw.Elapsed.TotalSeconds -lt $ProbeSeconds) {
        if ($sp.BytesToRead -gt 0) { $buf += $sp.ReadExisting() } else { Start-Sleep -Milliseconds 50 }
    }
    $sp.Close()
    Write-Output ("PROBE bytes={0}" -f $buf.Length)
    if ($buf.Length -gt 0) { Write-Output $buf.Substring(0, [Math]::Min(1000, $buf.Length)) }
    return
}

if (-not (Test-Path $PromptCsv)) { $sp.Close(); throw "missing $PromptCsv" }
$prompts = Import-Csv -Path $PromptCsv -Encoding utf8
if (-not $prompts -or -not $prompts[0].PSObject.Properties['prompt']) { $sp.Close(); throw "CSV needs 'prompt' column: $PromptCsv" }

New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$logPath = Join-Path $LogDir "serial-bench-$stamp.log"
$logStream = [System.IO.File]::CreateText($logPath)

$script:all = New-Object System.Text.StringBuilder

function Read-Avail([int]$ms) {
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while ($sw.Elapsed.TotalMilliseconds -lt $ms) {
        if ($sp.BytesToRead -gt 0) {
            $chunk = $sp.ReadExisting()
            [void]$script:all.Append($chunk)
            $logStream.Write($chunk); $logStream.Flush()
        } else { Start-Sleep -Milliseconds 30 }
    }
}

function Wait-For([string]$pattern, [int]$timeoutSec) {
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while ($sw.Elapsed.TotalSeconds -lt $timeoutSec) {
        if ($sp.BytesToRead -gt 0) {
            $chunk = $sp.ReadExisting()
            [void]$script:all.Append($chunk)
            $logStream.Write($chunk); $logStream.Flush()
            if ($script:all.ToString() -match $pattern) { return $true }
        } else { Start-Sleep -Milliseconds 30 }
    }
    return ($script:all.ToString() -match $pattern)
}

# Build schedule: prompt x repeats
$schedule = @()
for ($r = 0; $r -lt $Repeats; $r++) {
    foreach ($p in $prompts) { $schedule += [pscustomobject]@{ Repeat = $r + 1; Id = $p.id; Prompt = $p.prompt } }
}
if ($MaxPrompts -gt 0) { $schedule = $schedule[$StartIndex..([Math]::Min($StartIndex + $MaxPrompts - 1, $schedule.Count - 1))] }
elseif ($StartIndex -gt 0) { $schedule = $schedule[$StartIndex..($schedule.Count - 1)] }

Write-Output ("LOG {0}" -f $logPath)
Write-Output ("SCHEDULE {0} prompts x {1} repeats, start={2}" -f $prompts.Count, $Repeats, $StartIndex)

# --- auto-detect serial state ------------------------------------------------
$syncRe = 'Turn:\s*(\d+),\s*User Prompt:'
Write-Output ("DETECT listening {0}s on {1} ..." -f $DetectSeconds, $Port)
Read-Avail ($DetectSeconds * 1000)
$silent = $false
$bootBytes = $script:all.Length
if ($script:all.ToString() -match $syncRe) {
    Write-Output ("DETECT state=AT_PROMPT turn={0} bytes={1}" -f $Matches[1], $bootBytes)
} elseif ($bootBytes -gt 0) {
    Write-Output ("DETECT state=BOOTING bytes={0}" -f $bootBytes)
    if (-not (Wait-For $syncRe $WaitTurnSec)) {
        Write-Output 'BENCH_FAIL board is printing but no Turn prompt within WaitTurnSec'
        $logStream.Close(); $sp.Close(); exit 2
    }
    if ($script:all.ToString() -match $syncRe) { Write-Output ("DETECT state=SYNCED turn={0}" -f $Matches[1]) }
} else {
    $silent = $true
    Write-Output 'DETECT state=SILENT (0 bytes): board off, or already waiting at a Turn prompt; will send first prompt and watch for echo'
}

$done = 0
foreach ($item in $schedule) {
    [void]$script:all.Clear()
    $payload = $item.Prompt + "`r"
    Write-Output ("[{0}] send id={1} repeat={2} ({3} chars)" -f (Get-Date -Format 'HH:mm:ss'), $item.Id, $item.Repeat, $item.Prompt.Length)
    $sp.Write($payload)
    if ($done -eq 0 -and $silent) {
        # silent port: board is either at a Turn prompt (echo + Encoding line arrives
        # within ~1-2 s) or off. Fail fast instead of waiting WaitFinishSec.
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        $got = $false
        while ($sw.Elapsed.TotalSeconds -lt 25) {
            if ($sp.BytesToRead -gt 0) {
                $chunk = $sp.ReadExisting()
                [void]$script:all.Append($chunk)
                $logStream.Write($chunk); $logStream.Flush()
                $got = $true; break
            }
            Start-Sleep -Milliseconds 30
        }
        if (-not $got) {
            Write-Output 'BENCH_FAIL board not responding: no UART bytes within 25s after first prompt (off/hung/wrong port)'
            $logStream.Close(); $sp.Close(); exit 5
        }
        Write-Output 'DETECT state=ALIVE (first prompt echoed)'
    }
    if (-not (Wait-For 'Finish Decoding!' $WaitFinishSec)) {
        Write-Output ("BENCH_FAIL timeout waiting Finish Decoding for id={0} repeat={1}" -f $item.Id, $item.Repeat)
        $logStream.Close(); $sp.Close(); exit 3
    }
    # let trailing [timing] line arrive
    Read-Avail 500
    $done++
    Write-Output ("[{0}] done id={1} repeat={2} ({3}/{4})" -f (Get-Date -Format 'HH:mm:ss'), $item.Id, $item.Repeat, $done, $schedule.Count)
    if ($done -lt $schedule.Count) {
        $nextOk = Wait-For 'Turn:\s*\d+,\s*User Prompt:' $WaitTurnAfterSec
        if (-not $nextOk) {
            Write-Output 'BENCH_FAIL no next Turn prompt (NUM_TURN exhausted? power-cycle the board and continue with -StartIndex)'
            $logStream.Close(); $sp.Close(); exit 4
        }
    }
}

$logStream.Close(); $sp.Close()
Write-Output ("BENCH_DONE turns={0} log={1}" -f $done, $logPath)
