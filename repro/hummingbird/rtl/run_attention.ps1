$ErrorActionPreference = 'Stop'
$root = 'F:\FPGA'
$build = Join-Path $root 'build\repro\hummingbird\attention'
New-Item -ItemType Directory -Force -Path $build | Out-Null
Copy-Item (Join-Path $root 'repro\hummingbird\tb\tb_attention_*.hex') $build -Force

$src = Join-Path $root 'repro\hummingbird\rtl'
$tb = Join-Path $root 'repro\hummingbird\tb'
$files = @(
  'E:\Vivado\2026.1\Vivado\data\verilog\src\glbl.v',
  (Join-Path $src 'hb_exp_lut_pkg.sv'),
  (Join-Path $src 'hb_prob_ram.sv'),
  (Join-Path $src 'hb_kv_buffer.sv'),
  (Join-Path $src 'hb_softmax.sv'),
  (Join-Path $src 'hb_dsp_mac4.sv'),
  (Join-Path $src 'hb_vpu.sv'),
  (Join-Path $src 'hb_attention_head.sv'),
  (Join-Path $tb 'tb_attention.sv')
) -join ' '

Push-Location $build
try {
  # A killed xvlog can leave a locked xvlog.pb / xsim.dir that makes the next
  # compile spin.  Always start from a clean simulator library.
  Remove-Item -Force -ErrorAction SilentlyContinue xvlog.pb, xvlog.log, xvlog.out, xelab.pb, xelab.log, xelab.out
  Remove-Item -Recurse -Force -ErrorAction SilentlyContinue xsim.dir, .Xil
  cmd /c "call E:\Vivado\2026.1\Vivado\settings64.bat >nul 2>&1 && xvlog -sv $files && xelab -debug typical -L unisims_ver tb_attention glbl -s tb_attention && xsim tb_attention -runall"
  $code = $LASTEXITCODE
} finally {
  Pop-Location
}
exit $code
