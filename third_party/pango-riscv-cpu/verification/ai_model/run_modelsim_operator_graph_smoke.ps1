param(
    [string]$ModelSimHome = $env:MODELSIM_HOME,
    [string]$WslDistribution = $(if ($env:RISCV_WSL_DISTRO) { $env:RISCV_WSL_DISTRO } else { "Ubuntu-A" }),
    [int]$ModelRepeat = 1,
    [int]$MaxCycles = 2000000,
    [int]$SupportMulE1Bypass = 1,
    [ValidateSet('operator_graph_smoke', 'micro_speech')]
    [string]$Workload = 'operator_graph_smoke'
)

$ErrorActionPreference = "Stop"
$repo = (Resolve-Path (Join-Path $PSScriptRoot "../..")).Path
. (Join-Path $repo 'verification/modelsim/common.ps1')
$ModelSimHome = Resolve-ModelSimHome $ModelSimHome
$vlog = Join-Path $ModelSimHome "win64/vlog.exe"
$vlib = Join-Path $ModelSimHome "win64/vlib.exe"
$vsim = Join-Path $ModelSimHome "win64/vsim.exe"
$modelsimIni = Join-Path $ModelSimHome "modelsim.ini"
$converter = Join-Path $repo "verification/modelsim/elf_to_memh.py"
$filelist = Join-Path $repo "verification/modelsim/filelist.f"
$testbench = Join-Path $repo "verification/modelsim/tb_tcm_regression.v"

foreach ($path in @($vlog, $vlib, $vsim, $modelsimIni, $converter, $filelist, $testbench)) {
    if (-not (Test-Path -LiteralPath $path)) {
        throw "Required operator graph ModelSim path does not exist: $path"
    }
}
if (-not (Get-Command py.exe -ErrorAction SilentlyContinue)) {
    throw "Python 3 (py.exe) is required for ELF-to-memory conversion."
}

$buildRoot = Get-SimulationRoot 'ai-model'
$outDir = Join-Path $repo ".build/ai_model"
$memh = Join-Path $buildRoot "operator_graph_smoke.memh"
if ($Workload -eq 'micro_speech') {
    $buildRoot = Get-SimulationRoot 'micro-speech'
    $outDir = Join-Path $repo '.build/micro-speech'
    $memh = Join-Path $buildRoot 'micro_speech.memh'
}
$simRoot = Join-Path $buildRoot "sim"
if (Test-Path -LiteralPath $buildRoot) {
    Clear-SimulationDirectory $buildRoot
}
New-Item -ItemType Directory -Force -Path $simRoot | Out-Null

function Convert-ToWslPath([string]$WindowsPath) {
    $full = (Resolve-Path -LiteralPath $WindowsPath).Path
    $drive = $full.Substring(0, 1).ToLowerInvariant()
    $rest = $full.Substring(2).Replace([char]92, "/")
    return "/mnt/$drive$rest"
}

$wslRepo = Convert-ToWslPath $repo
Push-Location $repo
try {
    if ($Workload -eq 'micro_speech') {
        & wsl.exe -d $WslDistribution -- bash "$wslRepo/verification/ai_model/build_micro_speech.sh"
    } else {
        & wsl.exe -d $WslDistribution -- bash "$wslRepo/verification/build_software.sh" verification/ai_model "MODEL_REPEAT=$ModelRepeat"
    }
    if ($LASTEXITCODE -ne 0) {
        throw "WSL operator graph build failed with exit code $LASTEXITCODE"
    }
}
finally {
    Pop-Location
}

$elf = Join-Path $repo ".build/ai_model/operator_graph_smoke.elf"
if ($Workload -eq 'micro_speech') { $elf = Join-Path $outDir 'micro_speech.elf' }
if (-not (Test-Path -LiteralPath $elf)) {
    throw "Operator graph ELF was not produced: $elf"
}
& py.exe -3 $converter --elf $elf --output $memh
if ($LASTEXITCODE -ne 0) {
    throw "ELF-to-memory conversion failed with exit code $LASTEXITCODE"
}

Push-Location $simRoot
try {
    & $vlib work
    if ($LASTEXITCODE -ne 0) { throw "vlib failed with exit code $LASTEXITCODE" }
}
finally {
    Pop-Location
}

Push-Location $repo
try {
    & $vlog "-work" (Join-Path $simRoot "work") "+define+verilog_sim" "-lint" "-f" $filelist $testbench
    if ($LASTEXITCODE -ne 0) { throw "vlog failed with exit code $LASTEXITCODE" }
}
finally {
    Pop-Location
}

$simArgs = @(
    "-batch", "-modelsimini", $modelsimIni, "work.tb_tcm_regression",
    "-gENABLE_BRANCH_PREDICTOR=0", "-gENABLE_BRANCH_PREDICTOR_REDIRECT=0",
    "-gSUPPORT_MUL_E1_BYPASS=$SupportMulE1Bypass",
    "+MEMH=$memh", "+TESTNAME=ai/$Workload", "+OPERATOR_GRAPH_MODE=1",
    "+MAX_CYCLES=$MaxCycles", "-do", "run -all; quit -f"
)
Push-Location $simRoot
try {
    $output = (& $vsim @simArgs 2>&1 | Out-String)
    $rc = $LASTEXITCODE
}
finally {
    Pop-Location
}
$output | Write-Host

$passMarker = 'AI_OPERATOR_GRAPH_PASS'
$metricMarker = 'AI_OPERATOR_GRAPH_METRICS'
if ($Workload -eq 'micro_speech') {
    $passMarker = 'MICRO_SPEECH_INFERENCE_PASS fixtures=3'
    $metricMarker = 'MICRO_SPEECH_METRICS fixture=2'
}
if ($rc -ne 0 -or
    $output -notmatch $passMarker -or
    $output -notmatch $metricMarker -or
    $output -notmatch "MODELSIM_WORKLOAD_PROFILE cycles=" -or
    $output -notmatch "MODELSIM_TEST_PASS" -or
    $output -notmatch "MODELSIM_TEST_COMPLETE" -or
    $output -match "MODELSIM_TEST_FAIL") {
    throw "ModelSim operator graph smoke failed with exit code $rc"
}
Write-Host "MODELSIM_AI_WORKLOAD_PASS workload=$Workload MODEL_REPEAT=$ModelRepeat"
if ($Workload -eq 'operator_graph_smoke') { Write-Host 'MODELSIM_AI_OPERATOR_GRAPH_PASS' }
