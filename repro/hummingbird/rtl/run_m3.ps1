param()
$ErrorActionPreference = 'Stop'
$root = 'F:\FPGA'
$build = Join-Path $root 'build\repro\hummingbird\m3'
New-Item -ItemType Directory -Force -Path $build | Out-Null

& uv run --frozen --no-sync --project (Join-Path $root 'hls4ml') `
  python (Join-Path $root 'repro\hummingbird\host\m3_real_attention.py') `
  --out $build
if ($LASTEXITCODE -ne 0) { throw "m3 vector generation failed" }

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
    (Join-Path $tb 'tb_m3_attention.sv'),
    $glbl
  )
  cmd /c "call E:\Vivado\2026.1\Vivado\settings64.bat >nul 2>&1 && xvlog -sv $($files -join ' ')"
  if ($LASTEXITCODE -ne 0) { throw "xvlog failed" }
  cmd /c "call E:\Vivado\2026.1\Vivado\settings64.bat >nul 2>&1 && xelab -debug typical tb_m3_attention glbl -s tb_m3 -L unisims_ver"
  if ($LASTEXITCODE -ne 0) { throw "xelab failed" }
  cmd /c "call E:\Vivado\2026.1\Vivado\settings64.bat >nul 2>&1 && xsim tb_m3 -runall"
  if ($LASTEXITCODE -ne 0) { throw "xsim failed" }
} finally {
  Pop-Location
}
