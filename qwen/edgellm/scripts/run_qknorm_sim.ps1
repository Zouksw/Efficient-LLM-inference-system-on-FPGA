param(
  [string]$Proj = 'F:\FPGA\build\qwen3-8b\sim_qknorm_zcu102',
  [string]$VivadoEnv = 'F:\FPGA\scripts\vivado_env.bat'
)
$ErrorActionPreference = 'Stop'
$ip = Join-Path $Proj 'qknorm_sim.gen\sources_1\ip\fp16acc16'
$patchCount = 0
foreach ($sub in @('sim', 'synth')) {
  $f = Join-Path $ip "$sub\fp16acc16.vhd"
  if (-not (Test-Path $f)) { throw "missing $f" }
  $s = [System.IO.File]::ReadAllText($f)
  $map = @(
    @('s_axis_operation_tvalid => s_axis_operation_tvalid,', "s_axis_operation_tvalid => '1',"),
    @('s_axis_operation_tdata => s_axis_operation_tdata,', 's_axis_operation_tdata => "00000000",'),
    @("m_axis_result_tready => '0',", "m_axis_result_tready => '1',")
  )
  foreach ($m in $map) {
    $n = ([regex]::Matches($s, [regex]::Escape($m[0]))).Count
    if ($n -gt 1) { throw "ambiguous pattern in $f : $($m[0])" }
    if ($n -eq 1) { $s = $s.Replace($m[0], $m[1]); $patchCount++ }
  }
  [System.IO.File]::WriteAllText($f, $s)
}
Write-Output "PATCHED=$patchCount"
$sim = Join-Path $Proj 'qknorm_sim.sim'
if (Test-Path $sim) { Remove-Item -Recurse -Force $sim }
$log = 'F:\FPGA\build\qwen3-8b\baremetal\qknorm_sim_scripted.log'
New-Item -ItemType Directory -Force (Split-Path $log) | Out-Null
cmd /c "call `"$VivadoEnv`" && cd /d `"$Proj`" && vivado -mode batch -source sim_qknorm.tcl -log vivado_scripted.log -journal vivado_scripted.jou" *> $log
$rc = $LASTEXITCODE
$txt = Get-Content $log -Raw
Write-Output "VIVADO_EXIT=$rc"
if ($txt -match 'QKNORM_SIM_PASS') {
  Write-Output 'QKNORM_SIM_REPRODUCED'
  exit 0
}
Write-Output 'QKNORM_SIM_NOT_REPRODUCED'
exit 1
