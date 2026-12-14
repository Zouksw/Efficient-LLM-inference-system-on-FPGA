param(
  [string]$Prefix = "case0"
)
$ErrorActionPreference = 'Stop'
$root = 'F:\FPGA'
$build = Join-Path $root 'build\repro\hummingbird\spu\swiglu'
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
    (Join-Path $src 'hb_silu.sv'),
    (Join-Path $src 'hb_swiglu.sv'),
    (Join-Path $tb 'tb_swiglu.sv'),
    $glbl
  )
  cmd /c "call E:\Vivado\2026.1\Vivado\settings64.bat >nul 2>&1 && xvlog -sv $($files -join ' ')"
  if ($LASTEXITCODE -ne 0) { throw "xvlog failed" }
  cmd /c "call E:\Vivado\2026.1\Vivado\settings64.bat >nul 2>&1 && xelab -debug typical tb_swiglu glbl -s tb_swiglu -L unisims_ver"
  if ($LASTEXITCODE -ne 0) { throw "xelab failed" }
  cmd /c "call E:\Vivado\2026.1\Vivado\settings64.bat >nul 2>&1 && xsim tb_swiglu --runall --testplusarg ""PREFIX=$Prefix"""
  if ($LASTEXITCODE -ne 0) { throw "xsim failed" }
} finally {
  Pop-Location
}
