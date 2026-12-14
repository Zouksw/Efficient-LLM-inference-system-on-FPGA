param(
  [string]$Prefix = "attn_output",
  [int]$NOut = 4096,
  [int]$NGroups = 32,
  [int]$MaxBeats = 131072,
  [string]$BuildDir = 'build\repro\hummingbird\gemv',
  [switch]$Behav
)
$ErrorActionPreference = 'Stop'
$root = 'F:\FPGA'
$build = if ([System.IO.Path]::IsPathRooted($BuildDir)) {
  $BuildDir
} else {
  Join-Path $root $BuildDir
}
New-Item -ItemType Directory -Force -Path $build | Out-Null

$src = Join-Path $root 'repro\hummingbird\rtl'
$tb = Join-Path $root 'repro\hummingbird\tb'
$glbl = 'E:\Vivado\2026.1\Vivado\data\verilog\src\glbl.v'

foreach ($f in 'xvlog.pb','xvlog.log','xvlog.out','xelab.pb','xelab.log','xelab.out') {
  Remove-Item (Join-Path $build $f) -Force -ErrorAction SilentlyContinue
}
Remove-Item (Join-Path $build 'xsim.dir') -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item (Join-Path $build '.Xil') -Recurse -Force -ErrorAction SilentlyContinue

Push-Location $build
try {
  $files = @(
    (Join-Path $src 'hb_dsp_mac4.sv'),
    (Join-Path $src 'hb_vpu.sv'),
    (Join-Path $src 'hb_gemv.sv'),
    (Join-Path $tb 'tb_gemv.sv'),
    $glbl
  )
  $defs = if ($Behav) { '-d HB_SIM_BEHAV' } else { '' }
  cmd /c "call E:\Vivado\2026.1\Vivado\settings64.bat >nul 2>&1 && xvlog -sv $defs $($files -join ' ')"
  if ($LASTEXITCODE -ne 0) { throw "xvlog failed" }

  $elab = 'call E:\Vivado\2026.1\Vivado\settings64.bat >nul 2>&1 && xelab -debug typical tb_gemv glbl -s tb_gemv -L unisims_ver -generic_top "MAX_BEATS={0}"' -f $MaxBeats
  cmd /c $elab
  if ($LASTEXITCODE -ne 0) { throw "xelab failed" }

  $sim = 'call E:\Vivado\2026.1\Vivado\settings64.bat >nul 2>&1 && xsim tb_gemv --runall --testplusarg "PREFIX={0}" --testplusarg "N_OUT={1}" --testplusarg "N_GROUPS={2}"' -f $Prefix, $NOut, $NGroups
  cmd /c $sim
  if ($LASTEXITCODE -ne 0) { throw "xsim failed" }
} finally {
  Pop-Location
}
