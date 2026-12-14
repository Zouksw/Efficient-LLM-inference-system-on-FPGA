param(
  [string]$BuildDir = 'build\repro\hummingbird\m3_qkv'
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
    (Join-Path $src 'hb_exp_lut_pkg.sv'),
    (Join-Path $src 'hb_prob_ram.sv'),
    (Join-Path $src 'hb_kv_buffer.sv'),
    (Join-Path $src 'hb_softmax.sv'),
    (Join-Path $src 'hb_dsp_mac4.sv'),
    (Join-Path $src 'hb_vpu.sv'),
    (Join-Path $src 'hb_attention_head.sv'),
    (Join-Path $src 'hb_attention_layer.sv'),
    (Join-Path $tb 'tb_m3_layer.sv'),
    $glbl
  )
  cmd /c "call E:\Vivado\2026.1\Vivado\settings64.bat >nul 2>&1 && xvlog -sv $($files -join ' ')"
  if ($LASTEXITCODE -ne 0) { throw "xvlog failed" }
  cmd /c "call E:\Vivado\2026.1\Vivado\settings64.bat >nul 2>&1 && xelab -debug typical tb_m3_layer glbl -s tb_m3_layer -L unisims_ver"
  if ($LASTEXITCODE -ne 0) { throw "xelab failed" }
  cmd /c "call E:\Vivado\2026.1\Vivado\settings64.bat >nul 2>&1 && xsim tb_m3_layer -runall"
  if ($LASTEXITCODE -ne 0) { throw "xsim failed" }
} finally {
  Pop-Location
}
