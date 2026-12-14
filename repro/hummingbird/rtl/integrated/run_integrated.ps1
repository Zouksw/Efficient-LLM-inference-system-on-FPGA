param(
  [string]$OutRoot = 'build\repro\hummingbird\integrated',
  [switch]$SkipGolden,
  [switch]$NoBehav
)
$ErrorActionPreference = 'Stop'
$root = 'F:\FPGA'
$out = if ([System.IO.Path]::IsPathRooted($OutRoot)) { $OutRoot } else { Join-Path $root $OutRoot }
$vec = Join-Path $out 'vectors'
$sim = Join-Path $out 'sim'
$py  = Join-Path $root 'repro\hummingbird\rtl\integrated\golden_layer.py'
$src = Join-Path $root 'repro\hummingbird\rtl'
$int = Join-Path $src 'integrated'
$glbl = 'E:\Vivado\2026.1\Vivado\data\verilog\src\glbl.v'

function Run-Py([string[]]$argv) {
  & uv run --frozen --no-sync --project (Join-Path $root 'hls4ml') python @argv
  if ($LASTEXITCODE -ne 0) { throw "python failed: $($argv -join ' ')" }
}

if (-not $SkipGolden) {
  Run-Py @($py, '--out', $vec)
}

New-Item -ItemType Directory -Force -Path $sim | Out-Null
foreach ($f in 'xvlog.pb','xvlog.log','xvlog.out','xelab.pb','xelab.log','xelab.out',
               'xsim.jou','xsim.log','run_console.txt','tb_report.txt') {
  Remove-Item (Join-Path $sim $f) -Force -ErrorAction SilentlyContinue
}
Remove-Item (Join-Path $sim 'xsim.dir') -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item (Join-Path $sim '.Xil') -Recurse -Force -ErrorAction SilentlyContinue

$files = @(
  (Join-Path $src 'hb_exp_lut_pkg.sv'),
  (Join-Path $src 'hb_kv_buffer.sv'),
  (Join-Path $src 'hb_prob_ram.sv'),
  (Join-Path $src 'hb_softmax.sv'),
  (Join-Path $src 'hb_dsp_mac4.sv'),
  (Join-Path $src 'hb_vpu.sv'),
  (Join-Path $src 'hb_gemv.sv'),
  (Join-Path $src 'hb_rmsnorm.sv'),
  (Join-Path $src 'hb_norm_rope.sv'),
  (Join-Path $src 'hb_silu.sv'),
  (Join-Path $src 'hb_swiglu.sv'),
  (Join-Path $src 'hb_scale_resid.sv'),
  (Join-Path $src 'hb_attention_head.sv'),
  (Join-Path $src 'hb_attention_layer.sv'),
  (Join-Path $int 'hb_layer0_top.sv'),
  (Join-Path $int 'tb_layer0_top.sv'),
  $glbl
)
$defs = if ($NoBehav) { '' } else { '-d HB_SIM_BEHAV' }

Push-Location $sim
try {
  cmd /c "call E:\Vivado\2026.1\Vivado\settings64.bat >nul 2>&1 && xvlog -sv $defs $($files -join ' ') > xvlog.console 2>&1"
  if ($LASTEXITCODE -ne 0) { throw 'xvlog failed (see sim/xvlog.console)' }

  cmd /c "call E:\Vivado\2026.1\Vivado\settings64.bat >nul 2>&1 && xelab -debug typical tb_layer0_top glbl -s tb_layer0_top -L unisims_ver > xelab.console 2>&1"
  if ($LASTEXITCODE -ne 0) { throw 'xelab failed (see sim/xelab.console)' }

  # The TB default is VECDIR=../vectors, so no testplusarg is needed (and a
  # ".."-containing plusarg trips xsim's argument parser on this host).
  cmd /c "call E:\Vivado\2026.1\Vivado\settings64.bat >nul 2>&1 && xsim tb_layer0_top --runall > run_console.txt 2>&1"
  if ($LASTEXITCODE -ne 0) { throw 'xsim failed (see sim/run_console.txt)' }
} finally {
  Pop-Location
}

Get-Content (Join-Path $sim 'run_console.txt') |
  Select-String -Pattern 'TB_START|TB_DONE_SEEN|INTEGRATED_|STGMIS|DOTMIS' |
  ForEach-Object { $_.Line }

Run-Py @($py, '--finalize', '--vec', $vec, '--sim', $sim, '--out', (Join-Path $out 'integrated.json'))

$pass = Select-String -Path (Join-Path $sim 'run_console.txt') -Pattern '^INTEGRATED_PASS '
if (-not $pass) { throw 'INTEGRATED_PASS not found' }
Write-Host $pass.Line
Write-Host "integrated.json: $(Join-Path $out 'integrated.json')"
