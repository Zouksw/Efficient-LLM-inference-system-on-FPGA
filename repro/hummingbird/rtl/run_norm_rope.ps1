param(
  [string]$Prefix = "pos0"
)
$ErrorActionPreference = 'Stop'
$root = 'F:\FPGA'
$build = Join-Path $root 'build\repro\hummingbird\spu\norm_rope'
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
    (Join-Path $src 'hb_rmsnorm.sv'),
    (Join-Path $src 'hb_norm_rope.sv'),
    (Join-Path $tb 'tb_norm_rope.sv'),
    $glbl
  )
  cmd /c "call E:\Vivado\2026.1\Vivado\settings64.bat >nul 2>&1 && xvlog -sv $($files -join ' ')"
  if ($LASTEXITCODE -ne 0) { throw "xvlog failed" }
  cmd /c "call E:\Vivado\2026.1\Vivado\settings64.bat >nul 2>&1 && xelab -debug typical tb_norm_rope glbl -s tb_norm_rope -L unisims_ver"
  if ($LASTEXITCODE -ne 0) { throw "xelab failed" }
  cmd /c "call E:\Vivado\2026.1\Vivado\settings64.bat >nul 2>&1 && xsim tb_norm_rope --runall --testplusarg ""PREFIX=$Prefix"""
  if ($LASTEXITCODE -ne 0) { throw "xsim failed" }
} finally {
  Pop-Location
}
