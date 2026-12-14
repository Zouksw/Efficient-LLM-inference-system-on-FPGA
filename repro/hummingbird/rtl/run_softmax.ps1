$ErrorActionPreference = 'Stop'
$root = 'F:\FPGA'
$build = Join-Path $root 'build\repro\hummingbird\softmax'
New-Item -ItemType Directory -Force -Path $build | Out-Null
Copy-Item (Join-Path $root 'repro\hummingbird\tb\tb_softmax_scores.hex') $build -Force
Copy-Item (Join-Path $root 'repro\hummingbird\tb\tb_softmax_expected.hex') $build -Force
Push-Location $build
try {
    cmd /c "call E:\Vivado\2026.1\Vivado\settings64.bat >nul 2>&1 && xvlog -sv $root\repro\hummingbird\rtl\hb_exp_lut_pkg.sv $root\repro\hummingbird\rtl\hb_prob_ram.sv $root\repro\hummingbird\rtl\hb_softmax.sv $root\repro\hummingbird\tb\tb_softmax.sv && xelab -debug typical tb_softmax -s tb_softmax && xsim tb_softmax -runall"
    if ($LASTEXITCODE -ne 0) { throw "xsim failed: $LASTEXITCODE" }
} finally {
    Pop-Location
}
