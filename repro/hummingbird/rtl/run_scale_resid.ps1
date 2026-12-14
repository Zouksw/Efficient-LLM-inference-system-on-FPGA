param(
  [string]$Prefix = "oproj_case0",
  [int]$Shift = 48,
  [int]$G = 32,
  [int]$N = 4096
)
$ErrorActionPreference = 'Stop'
$root = 'F:\FPGA'
$build = Join-Path $root 'build\repro\hummingbird\spu\scale_resid'
New-Item -ItemType Directory -Force -Path $build | Out-Null

$src = Join-Path $root 'repro\hummingbird\rtl'
$tb = Join-Path $root 'repro\hummingbird\tb'
$glbl = 'E:\Vivado\2026.1\Vivado\data\verilog\src\glbl.v'
$gw = [int][math]::Ceiling([math]::Log($G, 2))
$dw = [int][math]::Ceiling([math]::Log($N * $G, 2))

foreach ($f in 'xvlog.pb','xvlog.log','xvlog.out','xelab.pb','xelab.log','xelab.out') {
  Remove-Item (Join-Path $build $f) -Force -ErrorAction SilentlyContinue
}
Remove-Item (Join-Path $build 'xsim.dir') -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item (Join-Path $build '.Xil') -Recurse -Force -ErrorAction SilentlyContinue

Push-Location $build
try {
  $files = @(
    (Join-Path $src 'hb_scale_resid.sv'),
    (Join-Path $tb 'tb_scale_resid.sv'),
    $glbl
  )
  cmd /c "call E:\Vivado\2026.1\Vivado\settings64.bat >nul 2>&1 && xvlog -sv $($files -join ' ')"
  if ($LASTEXITCODE -ne 0) { throw "xvlog failed" }
  cmd /c "call E:\Vivado\2026.1\Vivado\settings64.bat >nul 2>&1 && xelab -debug typical tb_scale_resid glbl -s tb_scale_resid -L unisims_ver -generic_top ""N=$N"" -generic_top ""G=$G"" -generic_top ""GW=$gw"" -generic_top ""DW=$dw"""
  if ($LASTEXITCODE -ne 0) { throw "xelab failed" }
  cmd /c "call E:\Vivado\2026.1\Vivado\settings64.bat >nul 2>&1 && xsim tb_scale_resid --runall --testplusarg ""PREFIX=$Prefix"" --testplusarg ""SHIFT=$Shift"""
  if ($LASTEXITCODE -ne 0) { throw "xsim failed" }
} finally {
  Pop-Location
}
