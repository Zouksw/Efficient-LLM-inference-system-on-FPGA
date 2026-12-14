param(
  [string]$OutRoot = 'build\repro\hummingbird\full_layer',
  [switch]$SkipGen,
  [switch]$SkipSim,
  [switch]$Reuse
)
$ErrorActionPreference = 'Stop'
$root = 'F:\FPGA'
$out = if ([System.IO.Path]::IsPathRooted($OutRoot)) {
  $OutRoot
} else {
  Join-Path $root $OutRoot
}
$vec = Join-Path $out 'vectors'
$sim = Join-Path $out 'sim'
$here = Join-Path $root 'repro\hummingbird\full_layer'
$src = Join-Path $root 'repro\hummingbird\rtl'
$glbl = 'E:\Vivado\2026.1\Vivado\data\verilog\src\glbl.v'

function Run-Py([string[]]$argv) {
  & uv run --frozen --no-sync --project (Join-Path $root 'hls4ml') python @argv
  if ($LASTEXITCODE -ne 0) { throw "python failed: $($argv -join ' ')" }
}

New-Item -ItemType Directory -Force -Path $vec, $sim | Out-Null

if (-not $SkipGen) {
  Run-Py @(
    (Join-Path $here 'gen_real_proj.py'),
    '--out', $vec
  )
}

$meta = Get-Content (Join-Path $vec 'q.meta.json') -Raw | ConvertFrom-Json
$shift = [int]$meta.e_shift
Write-Host "q projection: N=$($meta.shape[0]) K=$($meta.k) ng=$($meta.ng) gmax=$($meta.gmax) E=$shift"

$doSim = -not $SkipSim
if ($Reuse -and (Test-Path (Join-Path $vec 'q.y.rtl.hex'))) {
  $doSim = $false
}

if ($doSim) {
  foreach ($f in 'xvlog.pb','xvlog.log','xvlog.out','xelab.pb','xelab.log','xelab.out',
                 'xsim.jou','xsim.log','run_console.txt','xvlog.console','xelab.console') {
    Remove-Item (Join-Path $sim $f) -Force -ErrorAction SilentlyContinue
  }
  Remove-Item (Join-Path $sim 'xsim.dir') -Recurse -Force -ErrorAction SilentlyContinue
  Remove-Item (Join-Path $sim '.Xil') -Recurse -Force -ErrorAction SilentlyContinue

  $files = @(
    (Join-Path $src 'hb_dsp_mac4.sv'),
    (Join-Path $src 'hb_vpu.sv'),
    (Join-Path $src 'hb_gemv.sv'),
    (Join-Path $src 'hb_scale_resid.sv'),
    (Join-Path $here 'tb_real_proj.sv'),
    $glbl
  )

  Push-Location $sim
  try {
    cmd /c "call E:\Vivado\2026.1\Vivado\settings64.bat >nul 2>&1 && xvlog -sv -d HB_SIM_BEHAV $($files -join ' ') > xvlog.console 2>&1"
    if ($LASTEXITCODE -ne 0) { throw 'xvlog failed (see sim/xvlog.console)' }

    cmd /c "call E:\Vivado\2026.1\Vivado\settings64.bat >nul 2>&1 && xelab -debug typical tb_real_proj glbl -s tb_real_proj -L unisims_ver > xelab.console 2>&1"
    if ($LASTEXITCODE -ne 0) { throw 'xelab failed (see sim/xelab.console)' }

    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    cmd /c "call E:\Vivado\2026.1\Vivado\settings64.bat >nul 2>&1 && xsim tb_real_proj --runall --testplusarg ""SHIFT=$shift"" > run_console.txt 2>&1"
    $code = $LASTEXITCODE
    $sw.Stop()
    @{
      xsim_exit_code = $code
      wall_seconds = [math]::Round($sw.Elapsed.TotalSeconds, 3)
      shift = $shift
    } | ConvertTo-Json | Set-Content (Join-Path $sim 'wall.json') -Encoding ascii
    if ($code -ne 0) { throw 'xsim failed (see sim/run_console.txt)' }
  } finally {
    Pop-Location
  }
}

$console = Join-Path $sim 'run_console.txt'
if (Test-Path $console) {
  Get-Content $console |
    Select-String -Pattern 'PROJ_|REAL_' |
    ForEach-Object { $_.Line }
}

Run-Py @(
  (Join-Path $here 'finalize.py'),
  '--vec', $vec,
  '--sim', $sim,
  '--out', (Join-Path $out 'real_layer.json')
)

Run-Py @(
  (Join-Path $here 'feasibility.py'),
  '--out', (Join-Path $out 'feasibility.json'),
  '--wall', (Join-Path $sim 'wall.json'),
  '--real-layer', (Join-Path $out 'real_layer.json')
)

Write-Host "real_layer.json: $(Join-Path $out 'real_layer.json')"
Write-Host "feasibility.json: $(Join-Path $out 'feasibility.json')"

$rl = Get-Content (Join-Path $out 'real_layer.json') -Raw | ConvertFrom-Json
if ($rl.projection.pass) {
  Write-Host ("REAL_PROJECTION_PASS checked_dots={0} checked_y={1} cos_host={2}" -f `
    $rl.projection.dots_checked, $rl.projection.y_checked, `
    $rl.projection.vs_host_float.cosine)
} else {
  Write-Host ("REAL_PROJECTION_FAIL dot_mismatch={0} y_mismatch={1}" -f `
    $rl.projection.dots_mismatches, $rl.projection.y_mismatches)
}
if ($rl.verdict -eq 'BLOCKED_FULL_LAYER_SINGLE_PROJECTION_PASS') {
  Write-Host ("REAL_LAYER_BLOCKED full_layer_infeasible: hb_scale_resid " +
    "N=12288/G=96 synth 2614 RAMB36 = 286.62% of 912; real-weight q " +
    "projection passed")
} else {
  Write-Host ("REAL_LAYER_BLOCKED full_layer_not_run_projection_failed: " +
    "see real_layer.json")
}
