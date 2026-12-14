$ErrorActionPreference = 'Stop'
$root = 'F:\FPGA'
$build = Join-Path $root 'build\repro\hummingbird\mem'
New-Item -ItemType Directory -Force -Path $build | Out-Null
Push-Location $build
try {
    cmd /c "call E:\Vivado\2026.1\Vivado\settings64.bat >nul 2>&1 && xvlog -sv $root\repro\hummingbird\rtl\hb_cmd_split.sv $root\repro\hummingbird\rtl\hb_axi4_reader.sv $root\repro\hummingbird\rtl\hb_ddr_model.sv $root\repro\hummingbird\tb\tb_mem.sv && xelab -debug typical tb_mem -s tb_mem && xsim tb_mem -runall > mem_sim.log 2>&1"
    if ($LASTEXITCODE -ne 0) { throw "xsim failed: $LASTEXITCODE" }
    Get-Content mem_sim.log | Select-String -Pattern 'MEM,|MEM_DONE'
    uv run --python 3.12 --no-project python $root\repro\hummingbird\rtl\ref_addr.py --log (Join-Path $build 'mem_sim.log')
    if ($LASTEXITCODE -ne 0) { throw "ref_addr failed: $LASTEXITCODE" }
} finally {
    Pop-Location
}
