$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
$out  = Join-Path $root 'build\repro\hummingbird\synth_spu'
New-Item -ItemType Directory -Force -Path $out | Out-Null

$jobs = @(
    @{ top = 'hb_rmsnorm';     dir = 'rmsnorm_4096';    args = @('N', '4096') },
    @{ top = 'hb_norm_rope';   dir = 'norm_rope_d128';  args = @('D', '128') },
    @{ top = 'hb_silu';        dir = 'silu';            args = @() },
    @{ top = 'hb_swiglu';      dir = 'swiglu';          args = @() },
    @{ top = 'hb_scale_resid'; dir = 'scale_resid_g32'; args = @('N', '4096', 'G', '32') },
    @{ top = 'hb_scale_resid'; dir = 'scale_resid_g96'; args = @('N', '4096', 'G', '96') }
)

$fail = 0
foreach ($j in $jobs) {
    $dir = Join-Path $out $j.dir
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $log = Join-Path $dir 'vivado.log'
    $tcl = Join-Path $PSScriptRoot 'synth_spu.tcl'
    $argline = (@($j.top, $dir) + $j.args) -join ' '
    $cmd = "call `"E:\Vivado\2026.1\Vivado\settings64.bat`" >nul 2>&1 && vivado -mode batch -nojournal -log `"$log`" -source `"$tcl`" -tclargs $argline"
    Write-Host "== $($j.top) $($j.args -join ' ') -> $dir"
    cmd /c $cmd
    if ($LASTEXITCODE -ne 0) {
        Write-Host "FAILED $($j.top) exit=$LASTEXITCODE"
        $fail++
    }
}
Write-Host "SPU_SYNTH_FAILURES=$fail"
exit $fail
