param()
$ErrorActionPreference = 'Stop'
$root  = 'F:\FPGA'
$pl    = Join-Path $root 'repro\hummingbird\rtl\pl'
$tb    = Join-Path $pl 'tb'
$build = Join-Path $root 'build\repro\hummingbird\pl'
New-Item -ItemType Directory -Force -Path $build | Out-Null

foreach ($f in 'xvlog.pb','xvlog.log','xvlog.out','xelab.pb','xelab.log','xelab.out') {
  Remove-Item (Join-Path $build $f) -Force -ErrorAction SilentlyContinue
}
Remove-Item (Join-Path $build 'xsim.dir') -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item (Join-Path $build '.Xil') -Recurse -Force -ErrorAction SilentlyContinue

$files = @(
  (Join-Path $pl 'hb_pl_pkg.sv'),
  (Join-Path $pl 'hb_dma_reader.sv'),
  (Join-Path $pl 'hb_irq_ctrl.sv'),
  (Join-Path $pl 'hb_token_loop.sv'),
  (Join-Path $pl 'hb_pl_top.sv'),
  (Join-Path $tb 'tb_axi_slave.sv'),
  (Join-Path $tb 'tb_dma.sv'),
  (Join-Path $tb 'tb_irq.sv'),
  (Join-Path $tb 'tb_token_loop.sv'),
  (Join-Path $tb 'tb_pl_top.sv')
)
$quoted = $files | ForEach-Object { '"' + $_ + '"' }

Push-Location $build
try {
  $log = cmd /c "call E:\Vivado\2026.1\Vivado\settings64.bat >nul 2>&1 && xvlog -sv $($quoted -join ' ') 2>&1"
  $log | Set-Content (Join-Path $build 'xvlog_pl.log')
  if ($LASTEXITCODE -ne 0) {
    $log | Write-Host
    throw "xvlog failed"
  }

  $results = [ordered]@{}
  foreach ($top in 'tb_dma','tb_irq','tb_token_loop','tb_pl_top') {
    $log = cmd /c "call E:\Vivado\2026.1\Vivado\settings64.bat >nul 2>&1 && xelab -debug typical $top -s $top 2>&1"
    $log | Set-Content (Join-Path $build ("xelab_$top.log"))
    if ($LASTEXITCODE -ne 0) {
      $log | Write-Host
      throw "xelab $top failed"
    }

    $log = cmd /c "call E:\Vivado\2026.1\Vivado\settings64.bat >nul 2>&1 && xsim $top -runall 2>&1"
    $log | Set-Content (Join-Path $build ("xsim_$top.log"))
    $log | Write-Host
    $results[$top] = @{ code = $LASTEXITCODE; log = ($log -join "`n") }
  }
} finally {
  Pop-Location
}

$dmaLog   = $results['tb_dma'].log
$irqLog   = $results['tb_irq'].log
$loopLog  = $results['tb_token_loop'].log
$topLog   = $results['tb_pl_top'].log

$dmaOk  = ($results['tb_dma'].code -eq 0) -and ($dmaLog  -notmatch 'Fatal:') -and ($dmaLog  -match 'TB_DMA_PASS checks=(\d+) descriptors=(\d+) overlap=1 integrity=1')
$irqOk  = ($results['tb_irq'].code -eq 0) -and ($irqLog  -notmatch 'Fatal:') -and ($irqLog  -match 'TB_IRQ_PASS events=72 job_pulses=864 irq_edges=72')
$loopOk = ($results['tb_token_loop'].code -eq 0) -and ($loopLog -notmatch 'Fatal:') -and ($loopLog -match 'TB_TOKEN_LOOP_PASS events=72 jobs=864 kv=576')
$topOk  = ($results['tb_pl_top'].code -eq 0) -and ($topLog  -notmatch 'Fatal:') -and ($topLog  -match 'TB_PL_TOP_PASS events=72 jobs=864 kv=576 irq=72')

$dmaChecks = 0
$dmaDescs = 0
if ($dmaLog -match 'TB_DMA_PASS checks=(\d+) descriptors=(\d+)') {
  $dmaChecks = [int]$Matches[1]
  $dmaDescs  = [int]$Matches[2]
}

$report = [ordered]@{
  scope      = 'Hummingbird PL control plane only; no compute datapath and no board result'
  simulator  = 'Vivado xsim 2026.1'
  source     = 'repro/hummingbird/rtl/pl'
  checks     = [ordered]@{
    dma        = [ordered]@{ pass = [bool]$dmaOk; checks = $dmaChecks; descriptors = $dmaDescs; overlap = [bool]$dmaOk; integrity = [bool]$dmaOk }
    irq        = [ordered]@{ pass = [bool]$irqOk; events = 72; job_pulses = 864; irq_edges = 72 }
    token_loop = [ordered]@{ pass = [bool]$loopOk; events = 72; jobs = 864; kv = 576; read_windows = [bool]$loopOk; no_alias = [bool]$loopOk }
    pl_top     = [ordered]@{ pass = [bool]$topOk; events = 72; jobs = 864; kv = 576; irq = 72; integrity = [bool]$topOk }
  }
  events     = 72
  jobs       = 864
  kv         = 576
  irq        = 72
  pl_pass    = [bool]($dmaOk -and $irqOk -and $loopOk -and $topOk)
}
$report | ConvertTo-Json -Depth 6 | Set-Content (Join-Path $build 'pl_report.json')

if (-not $report.pl_pass) {
  throw 'PL control-plane checks failed; see build/repro/hummingbird/pl'
}
Write-Host 'PL_PASS events=72 jobs=864 kv=576 irq=72'
exit 0
