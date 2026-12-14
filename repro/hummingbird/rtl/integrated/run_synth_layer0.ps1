# run_synth_layer0.ps1
#
# Out-of-context synthesis of the integrated Hummingbird layer-0 top.
# Runs at the target clock first; if timing fails, re-synthesizes at relaxed
# clocks until one closes, so the report states an actually achievable
# frequency instead of only a negative WNS.
#
# Usage:
#   & .\run_synth_layer0.ps1
#   & .\run_synth_layer0.ps1 -TargetPeriod 3.333 -RelaxedPeriods 5.0,10.0,20.0
#
# Outputs (build\repro\hummingbird\integrated_synth):
#   report.json, RESULTS.md, target_<period>/, relaxed_<period>/
# Exit code 0 when the target synthesized and report.json was written
# (timing may still fail; the relaxed runs document what is achievable).
# Exit code 1 only for a real synthesis/data failure.

param(
  [double]$TargetPeriod = 3.333,
  [double[]]$RelaxedPeriods = @(5.0, 10.0, 20.0),
  [string]$OutRoot = 'build\repro\hummingbird\integrated_synth',
  [switch]$KeepRuns
)
$ErrorActionPreference = 'Stop'

$root = 'F:\FPGA'
$scriptDir = $PSScriptRoot
$tcl = Join-Path $scriptDir 'synth_layer0.tcl'
$out = if ([System.IO.Path]::IsPathRooted($OutRoot)) { $OutRoot } else { Join-Path $root $OutRoot }
New-Item -ItemType Directory -Force -Path $out | Out-Null

$inv = [System.Globalization.CultureInfo]::InvariantCulture
$part = 'xczu9eg-ffvb1156-2-e'
$avail = @{ lut = 274080; ff = 548160; bram = 912; uram = 0; dsp = 2520 }

function Format-Period([double]$p) {
  return $p.ToString('0.###', $inv)
}
function Get-Label([double]$p, [string]$role) {
  return ('{0}_{1}ns' -f $role, ((Format-Period $p) -replace '\.', 'p'))
}

function Read-Utilization([string]$path) {
  $u = [ordered]@{ lut = 0; ff = 0; bram = 0; uram = 0; dsp = 0; carry8 = 0 }
  if (-not (Test-Path $path)) { return $u }
  foreach ($l in Get-Content $path) {
    if     ($l -match '^\|\s*CLB LUTs\*\s*\|\s*(\d+)')      { $u.lut    = [int]$Matches[1] }
    elseif ($l -match '^\|\s*CLB Registers\s*\|\s*(\d+)')   { $u.ff     = [int]$Matches[1] }
    elseif ($l -match '^\|\s*Block RAM Tile\s*\|\s*(\d+)')  { $u.bram   = [int]$Matches[1] }
    elseif ($l -match '^\|\s*URAM\s*\|\s*(\d+)')            { $u.uram   = [int]$Matches[1] }
    elseif ($l -match '^\|\s*DSPs\s*\|\s*(\d+)')            { $u.dsp    = [int]$Matches[1] }
    elseif ($l -match '^\|\s*CARRY8\s*\|\s*(\d+)')          { $u.carry8 = [int]$Matches[1] }
  }
  return $u
}

function Read-TimingSummary([string]$path) {
  $r = [ordered]@{ wns = $null; tns = $null; failing = $null; total = $null }
  if (-not (Test-Path $path)) { return $r }
  $lines = Get-Content $path
  $start = -1
  for ($i = 0; $i -lt $lines.Count; $i++) {
    if ($lines[$i] -match 'WNS\(ns\)' -and $lines[$i] -match 'TNS\(ns\)') { $start = $i; break }
  }
  if ($start -lt 0) { return $r }
  $stop = [Math]::Min($lines.Count - 1, $start + 15)
  for ($i = $start + 1; $i -le $stop; $i++) {
    if ($lines[$i] -match '^\s*(-?\d+\.\d+)\s+(-?\d+\.\d+)\s+(\d+)\s+(\d+)\s+(-?\d+\.\d+)\s+(-?\d+\.\d+)\s+(\d+)\s+(\d+)\s*$') {
      $r.wns     = [double]$Matches[1]
      $r.tns     = [double]$Matches[2]
      $r.failing = [int]$Matches[3]
      $r.total   = [int]$Matches[4]
      break
    }
  }
  return $r
}

function Read-KV([string]$path) {
  $h = @{}
  if (Test-Path $path) {
    foreach ($l in Get-Content $path) {
      $p = $l -split "`t", 2
      if ($p.Count -eq 2) { $h[$p[0]] = $p[1] }
    }
  }
  return $h
}

function Invoke-SynthRun([string]$role, [double]$period) {
  $label = Get-Label $period $role
  $dir = Join-Path $out $label
  New-Item -ItemType Directory -Force -Path $dir | Out-Null

  $log     = Join-Path $dir 'vivado.log'
  $console = Join-Path $dir 'vivado.console'
  foreach ($f in 'utilization.rpt', 'utilization_hier.rpt', 'timing.rpt', 'crit_paths.rpt',
                 'clocks.rpt', 'timing_paths.txt', 'post_synth.dcp', 'vivado.log', 'vivado.console') {
    Remove-Item (Join-Path $dir $f) -Force -ErrorAction SilentlyContinue
  }

  $pstr = Format-Period $period
  Write-Host "== synthesize hb_layer0_top ($role) period_ns=$pstr -> $dir"
  $cmdLine = 'call "E:\Vivado\2026.1\Vivado\settings64.bat" >nul 2>&1 && vivado -mode batch -nojournal -log "{0}" -source "{1}" -tclargs "{2}" {3} > "{4}" 2>&1' -f $log, $tcl, $dir, $pstr, $console
  cmd /c $cmdLine
  $code = $LASTEXITCODE

  if (Test-Path $console) {
    Select-String -Path $console -Pattern 'SYNTH_LAYER0_START|SYNTH_LAYER0_DONE|^ERROR:|^CRITICAL WARNING:' |
      ForEach-Object { Write-Host "   $($_.Line)" }
  }

  $util = Read-Utilization (Join-Path $dir 'utilization.rpt')
  $tim  = Read-TimingSummary (Join-Path $dir 'timing.rpt')
  $kv   = Read-KV (Join-Path $dir 'timing_paths.txt')

  $ok = ($code -eq 0) -and (Test-Path (Join-Path $dir 'post_synth.dcp')) -and ($tim.wns -ne $null)
  $fmax = $null
  if ($tim.wns -ne $null) {
    $delay = $period - [double]$tim.wns
    if ($delay -gt 0) { $fmax = [Math]::Round(1000.0 / $delay, 3) }
  }

  $fails = @()
  foreach ($k in ($kv.Keys | Where-Object { $_ -match '^fail\d+$' } | Sort-Object { [int]($_ -replace '^fail', '') })) {
    $f = $kv[$k] -split "`t"
    if ($f.Count -ge 4) {
      $fails += [ordered]@{ slack_ns = [double]$f[0]; startpoint = $f[1]; endpoint = $f[2] }
    }
  }

  $crit = $null
  if ($kv.ContainsKey('path_found') -and $kv['path_found'] -eq '1') {
    $crit = [ordered]@{
      startpoint      = $kv['startpoint']
      endpoint        = $kv['endpoint']
      path_group      = $kv['path_group']
      logic_levels    = if ($kv['levels'] -match '^\d+$') { [int]$kv['levels'] } else { $null }
      requirement_ns  = if ($kv['requirement'] -match '^-?\d+\.?\d*$') { [double]$kv['requirement'] } else { $null }
      datapath_delay_ns = if ($kv['datapath'] -match '^-?\d+\.?\d*$') { [double]$kv['datapath'] } else { $null }
    }
  }

  $pct = { param($k, $v) if ($avail[$k] -gt 0) { [Math]::Round(100.0 * $v / $avail[$k], 2) } else { 0 } }

  return [ordered]@{
    label              = $label
    role               = $role
    period_ns          = $period
    clock_mhz          = [Math]::Round(1000.0 / $period, 3)
    synth_ok           = $ok
    vivado_exit_code   = $code
    wns_ns             = $tim.wns
    tns_ns             = $tim.tns
    failing_endpoints  = $tim.failing
    total_endpoints    = $tim.total
    constraint_met     = if ($tim.wns -ne $null) { ([double]$tim.wns -ge 0.0) } else { $null }
    fmax_mhz_est       = $fmax
    resources          = [ordered]@{
      lut    = $util.lut
      lut_pct    = & $pct 'lut' $util.lut
      ff     = $util.ff
      ff_pct     = & $pct 'ff' $util.ff
      bram   = $util.bram
      bram_pct   = & $pct 'bram' $util.bram
      uram   = $util.uram
      dsp    = $util.dsp
      dsp_pct    = & $pct 'dsp' $util.dsp
      carry8 = $util.carry8
    }
    critical_path      = $crit
    worst_failing_paths = $fails
    utilization_rpt    = (Join-Path $dir 'utilization.rpt')
    hierarchical_rpt   = (Join-Path $dir 'utilization_hier.rpt')
    timing_rpt         = (Join-Path $dir 'timing.rpt')
    critical_paths_rpt = (Join-Path $dir 'crit_paths.rpt')
    clocks_rpt         = (Join-Path $dir 'clocks.rpt')
    checkpoint         = (Join-Path $dir 'post_synth.dcp')
    vivado_log         = $log
    vivado_console     = $console
  }
}

# ---------------------------------------------------------------------------
# Run target, then relaxed clocks only if the target misses timing.
# ---------------------------------------------------------------------------
$runs = @()
$target = Invoke-SynthRun 'target' $TargetPeriod
$runs += $target

if (-not $target.synth_ok) {
  Write-Host "TARGET SYNTHESIS FAILED (exit=$($target.vivado_exit_code)); not running relaxed clocks."
  Write-Host "See $($target.vivado_console)"
} elseif (-not $target.constraint_met) {
  foreach ($p in $RelaxedPeriods) {
    if ($p -le $TargetPeriod) { continue }
    $r = Invoke-SynthRun 'relaxed' $p
    $runs += $r
    if (-not $r.synth_ok) { break }
    if ($r.constraint_met) { break }
  }
} else {
  Write-Host "Target clock met; relaxed runs not needed."
}

$anySynth = @($runs | Where-Object { $_.synth_ok }).Count -gt 0
$metRuns  = @($runs | Where-Object { $_.constraint_met -eq $true })
$best = $null
if ($metRuns.Count -gt 0) {
  $best = $metRuns[0]
} else {
  $best = ($runs | Sort-Object { if ($_.wns_ns -ne $null) { $_.wns_ns } else { -1e9 } } -Descending)[0]
}

$generated = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ssK', $inv)
$report = [ordered]@{
  design    = 'hb_layer0_top'
  part      = $part
  mode      = 'out_of_context'
  vivado    = '2026.1'
  generated = $generated
  geometry  = [ordered]@{
    H = 128; QH = 4; KVH = 2; D = 128; I = 256; CTX = 2; GROUP = 128
    GMAX = 4; NMAX = 512
  }
  target_period_ns = $TargetPeriod
  achievable = [ordered]@{
    timing_met_at_some_clock = ($metRuns.Count -gt 0)
    best_run_label           = if ($best) { $best.label } else { $null }
    best_period_ns           = if ($best) { $best.period_ns } else { $null }
    best_wns_ns              = if ($best) { $best.wns_ns } else { $null }
    best_fmax_mhz_est        = if ($best) { $best.fmax_mhz_est } else { $null }
  }
  runs   = $runs
  notes  = @(
    'Post-synthesis only: no opt/place/route, no board run, no performance claim.',
    'Fmax est = 1000/(period - WNS). When WNS >= 0 this extrapolates above the applied constraint; the applied clock is a proven lower bound.',
    'Resource counts are Vivado post-synthesis estimates for xczu9eg-ffvb1156-2-e.'
  )
}

$reportPath = Join-Path $out 'report.json'
$report | ConvertTo-Json -Depth 12 | Set-Content -Path $reportPath -Encoding utf8

# ---------------------------------------------------------------------------
# RESULTS.md
# ---------------------------------------------------------------------------
function Fmt-OrDash($v, [string]$fmt = '{0}') {
  if ($null -eq $v) { return 'n/a' }
  return ($fmt -f $v)
}
function Get-RoleText($role) {
  if ($role -eq 'target') { return 'target (300 MHz)' } else { return 'relaxed' }
}

$md = New-Object System.Collections.Generic.List[string]
$md.Add('# hb_layer0_top integrated synthesis (out of context)')
$md.Add('')
$md.Add(('Design `hb_layer0_top`, geometry H=128 QH=4 KVH=2 D=128 I=256 CTX=2, part `{0}`, Vivado 2026.1, `-mode out_of_context`. Generated {1}.' -f $part, $generated))
$md.Add('')
$md.Add('Synthesis only. No implementation, no board run, no throughput/latency claim.')
$md.Add('')
$md.Add('## Runs')
$md.Add('')
$md.Add('| run | role | period (ns) | clock (MHz) | WNS (ns) | TNS (ns) | failing/total | Fmax est (MHz) | LUT | FF | BRAM | URAM | DSP |')
$md.Add('|---|---|---|---|---|---|---|---|---|---|---|---|---|')
foreach ($r in $runs) {
  if ($r.synth_ok) {
    $md.Add(('| {0} | {1} | {2} | {3} | {4} | {5} | {6}/{7} | {8} | {9} | {10} | {11} | {12} | {13} |' -f `
      $r.label, (Get-RoleText $r.role), (Format-Period $r.period_ns), $r.clock_mhz,
      $r.wns_ns, $r.tns_ns, $r.failing_endpoints, $r.total_endpoints, (Fmt-OrDash $r.fmax_mhz_est '{0}'),
      $r.resources.lut, $r.resources.ff, $r.resources.bram, $r.resources.uram, $r.resources.dsp))
  } else {
    $md.Add(('| {0} | {1} | {2} | {3} | synthesis failed (exit {4}) | - | - | - | - | - | - | - | - |' -f `
      $r.label, (Get-RoleText $r.role), (Format-Period $r.period_ns), $r.clock_mhz, $r.vivado_exit_code))
  }
}
$md.Add('')
if ($metRuns.Count -gt 0) {
  $md.Add(('Timing is met by **{0}** at {1} ns ({2} MHz applied); estimated Fmax {3} MHz. The target run {4}.' -f `
    $best.label, (Format-Period $best.period_ns), $best.clock_mhz, (Fmt-OrDash $best.fmax_mhz_est '{0}'), $(if ($target.constraint_met) { 'also meets 300 MHz' } else { 'misses 300 MHz' })))
} elseif ($anySynth) {
  $line = 'Timing is **not met at any tried clock**; the most relaxed run {0} still has WNS {1} ns at {2} ns period.' -f `
    $best.label, (Fmt-OrDash $best.wns_ns '{0}'), (Format-Period $best.period_ns)
  $md.Add($line)
}
$md.Add('')
$md.Add('`Fmax est = 1000/(period - WNS)`. For a passing run this is an extrapolation above the applied constraint, not a measured Fmax; the applied clock is a proven lower bound.')
$md.Add('')
$md.Add('## Critical path (worst reported run)')
$md.Add('')
$cpRun = @($runs | Where-Object { $_.critical_path -ne $null })[0]
if ($cpRun) {
  $cp = $cpRun.critical_path
  $md.Add(('- Run: `{0}` (period {1} ns, WNS {2} ns)' -f $cpRun.label, (Format-Period $cpRun.period_ns), (Fmt-OrDash $cpRun.wns_ns '{0}')))
  $md.Add(('- Source: `{0}`' -f $cp.startpoint))
  $md.Add(('- Destination: `{0}`' -f $cp.endpoint))
  $md.Add(('- Path group `{0}`, logic levels `{1}`, requirement `{2}` ns, datapath `{3}` ns' -f $cp.path_group, (Fmt-OrDash $cp.logic_levels), (Fmt-OrDash $cp.requirement_ns), (Fmt-OrDash $cp.datapath_delay_ns)))
  if ($cpRun.worst_failing_paths.Count -gt 0) {
    $md.Add('')
    $md.Add('Worst failing endpoints (`slack`, start -> end):')
    $md.Add('')
    foreach ($f in ($cpRun.worst_failing_paths | Select-Object -First 10)) {
      $md.Add(('- `{0}` ns: `{1}` -> `{2}`' -f $f.slack_ns, $f.startpoint, $f.endpoint))
    }
  }
} else {
  $md.Add('No timing path was reported.')
}
$md.Add('')
$md.Add('## Files')
$md.Add('')
foreach ($r in $runs) {
  $md.Add(('- `{0}`: `utilization.rpt`, `utilization_hier.rpt`, `timing.rpt`, `crit_paths.rpt`, `clocks.rpt`, `post_synth.dcp`, `vivado.log`' -f $r.label))
}
$md.Add('- `report.json`: machine-readable runs, resources, timing, critical path.')
$md.Add('')
$md.Add('## Not verified')
$md.Add('')
$md.Add('- No place/route, so no routed WNS, no clock skew, no congestion or DRC result.')
$md.Add('- No board run and no accuracy/performance measurement.')
$md.Add('- Reduced geometry only (same module supports the full 4096/12288 layer by parameters).')
$md.Add('')

$resultsPath = Join-Path $out 'RESULTS.md'
$md | Set-Content -Path $resultsPath -Encoding utf8

# ---------------------------------------------------------------------------
# Console summary / exit code.
# ---------------------------------------------------------------------------
Write-Host ''
foreach ($r in $runs) {
  if ($r.synth_ok) {
    Write-Host ('{0}: period={1}ns WNS={2}ns Fmax_est={3}MHz LUT={4} FF={5} BRAM={6} URAM={7} DSP={8}' -f `
      $r.label, (Format-Period $r.period_ns), $r.wns_ns, (Fmt-OrDash $r.fmax_mhz_est '{0}'), `
      $r.resources.lut, $r.resources.ff, $r.resources.bram, $r.resources.uram, $r.resources.dsp)
  } else {
    Write-Host ('{0}: SYNTHESIS FAILED exit={1} (see {2})' -f $r.label, $r.vivado_exit_code, $r.vivado_console)
  }
}
Write-Host "report.json: $reportPath"
Write-Host "RESULTS.md : $resultsPath"

if ($anySynth) {
  Write-Host "SYNTH_LAYER0_DONE report=$reportPath"
  exit 0
} else {
  Write-Host 'SYNTH_LAYER0_FAILED: no run synthesized (see logs above)'
  exit 1
}
