# serial_capture.ps1 - capture the ZCU102 PS UART (J83 CP2108) to a log file.
#
#   pwsh -File tools\serial_capture.ps1 -List
#   pwsh -File tools\serial_capture.ps1 -Port COM9 -Seconds 120
#
# The EdgeLLM app now reaches Turn: 0; capture the full boot, PL0_REF_CTRL,
# LOAD/BANK debug and any [dbg ...] lines. Open this before power-cycling.

param(
    [string] $Port,
    [int] $Baud = 115200,
    [int] $Seconds = 0,
    [string] $LogDir = 'F:\FPGA\logs',
    [switch] $List
)

$ErrorActionPreference = 'Stop'

if ($List -or -not $Port) {
    Write-Output 'COM ports:'
    [System.IO.Ports.SerialPort]::GetPortNames() | ForEach-Object { Write-Output ('  ' + $_) }
    if (-not $Port) { return }
}

if (-not (Test-Path $LogDir)) { New-Item -ItemType Directory -Force -Path $LogDir | Out-Null }
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$log = Join-Path $LogDir "serial-$stamp.log"

$sp = New-Object System.IO.Ports.SerialPort $Port, $Baud, 'None', 8, 'One'
$sp.ReadTimeout = 500
$sp.NewLine = "`n"
$sp.DtrEnable = $true
$sp.RtsEnable = $true

try {
    $sp.Open()
} catch {
    throw "cannot open $Port at $Baud 8N1: $($_.Exception.Message)"
}

Write-Output "capturing $Port at $Baud 8N1 -> $log"
$sw = [System.Diagnostics.Stopwatch]::StartNew()
$buf = New-Object System.Text.StringBuilder

try {
    while ($true) {
        if ($Seconds -gt 0 -and $sw.Elapsed.TotalSeconds -ge $Seconds) { break }
        try {
            $chunk = $sp.ReadExisting()
            if ($chunk.Length -gt 0) {
                [void]$buf.Append($chunk)
                Write-Host -NoNewline $chunk
                if ($buf.Length -ge 4096) {
                    Add-Content -Path $log -Value $buf.ToString() -NoNewline
                    [void]$buf.Clear()
                }
            } else {
                Start-Sleep -Milliseconds 50
            }
        } catch [System.TimeoutException] {
            # ReadExisting does not normally throw; keep the loop responsive.
        }
    }
} finally {
    if ($buf.Length -gt 0) { Add-Content -Path $log -Value $buf.ToString() -NoNewline }
    $sp.Close()
    $sp.Dispose()
    Write-Output ''
    Write-Output "capture stopped: $log"
}
