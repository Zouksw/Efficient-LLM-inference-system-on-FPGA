$ErrorActionPreference = 'Stop'
$root = 'F:\FPGA'
$build = Join-Path $root 'build\repro\hummingbird\vpu'
New-Item -ItemType Directory -Force -Path $build | Out-Null
Push-Location $build
try {
    cmd /c "call E:\Vivado\2026.1\Vivado\settings64.bat >nul 2>&1 && del /q xvlog.pb xvlog.log xvlog.out xelab.pb xelab.log xelab.out 2>nul && rmdir /s /q xsim.dir 2>nul"
    uv run --frozen --no-sync --project (Join-Path $root 'hls4ml') python $root\repro\hummingbird\tb\gen_vpu_vectors.py $build
    if ($LASTEXITCODE -ne 0) { throw "gen_vpu_vectors failed: $LASTEXITCODE" }
    $glbl = 'E:\Vivado\2026.1\Vivado\data\verilog\src\glbl.v'
    cmd /c "call E:\Vivado\2026.1\Vivado\settings64.bat >nul 2>&1 && xvlog -sv $root\repro\hummingbird\rtl\hb_dsp_mac4.sv $root\repro\hummingbird\rtl\hb_vpu.sv $root\repro\hummingbird\tb\tb_vpu.sv `"$glbl`" && xelab -debug typical tb_vpu glbl -s tb_vpu -L unisims_ver && xsim tb_vpu -runall"
    if ($LASTEXITCODE -ne 0) { throw "xsim failed: $LASTEXITCODE" }
} finally {
    Pop-Location
}
