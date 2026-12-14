<#
  Build and run the standalone C++17 Qwen3-8B Hummingbird decode loop.

  Examples:
    .\run.ps1                       # export once, build, run 36 layers x 2 tokens
    .\run.ps1 -SkipExport           # reuse build/repro/hummingbird/cpp/data
    .\run.ps1 -ReuseLayers -SkipRef # rebuild payload, keep existing layer bins
#>
param(
  [string]$Tokens = "151643,151644",
  [int]$Layers = 36,
  [int]$Ctx = 8,
  [int]$Threads = 0,
  [string]$Data = "",
  [switch]$SkipExport,
  [switch]$ReuseLayers,
  [switch]$SkipRef
)

$ErrorActionPreference = "Stop"

$root = Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent
$outDir = Join-Path $root "build/repro/hummingbird/cpp"
if (-not $Data) { $Data = Join-Path $outDir "data" }
New-Item -ItemType Directory -Force $outDir | Out-Null

if (-not $SkipExport) {
  $exportArgs = @(
    "run", "--frozen", "--no-sync", "--project", (Join-Path $root "hls4ml"),
    "python", (Join-Path $PSScriptRoot "export_model.py"),
    "--data", $Data, "--layers", $Layers, "--ctx", $Ctx, "--tokens", $Tokens
  )
  if ($ReuseLayers) { $exportArgs += "--reuse-layers" }
  if ($SkipRef) { $exportArgs += "--skip-ref" }
  & uv @exportArgs
  if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}

$exe = Join-Path $outDir "hb_cpp.exe"
g++ -std=c++17 -O3 -march=native -o $exe (Join-Path $PSScriptRoot "hb_cpp.cpp") -lpsapi
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

& $exe --data $Data --tokens $Tokens --layers $Layers --ctx $Ctx `
  --threads $Threads --out (Join-Path $outDir "cpp36.json")
exit $LASTEXITCODE
