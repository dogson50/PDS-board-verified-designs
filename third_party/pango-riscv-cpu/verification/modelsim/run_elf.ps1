param(
    [Parameter(Mandatory=$true)][string]$Elf,
    [string]$Expected = 'CONTROLLED_PASS',
    [string]$ModelSimHome = $env:MODELSIM_HOME,
    [int]$EnableCustomDot4 = 0,
    [int]$MaxCycles = 60000000,
    [string]$Name = 'elf',
    [switch]$SkipCompile
)
$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
. (Join-Path $PSScriptRoot 'common.ps1')
$ModelSimHome = Resolve-ModelSimHome $ModelSimHome
$build = Get-SimulationRoot 'elf-runner'
New-Item -ItemType Directory -Path $build -Force | Out-Null
$memh = Join-Path $build 'image.memh'
& py.exe -3 (Join-Path $PSScriptRoot 'elf_to_memh.py') --elf $Elf --output $memh
if ($LASTEXITCODE -ne 0) { throw 'ELF conversion failed' }
if (-not $SkipCompile) {
    & (Join-Path $ModelSimHome 'win64/vlib.exe') (Join-Path $build 'work')
    if ($LASTEXITCODE -ne 0) { throw 'vlib failed' }
    Push-Location $repo
    try {
        & (Join-Path $ModelSimHome 'win64/vlog.exe') -work (Join-Path $build 'work') +define+verilog_sim -f (Join-Path $PSScriptRoot 'filelist.f') (Join-Path $PSScriptRoot 'tb_tcm_regression.v')
        if ($LASTEXITCODE -ne 0) { throw 'vlog failed' }
    } finally { Pop-Location }
}
Push-Location $build
try {
    $output = (& (Join-Path $ModelSimHome 'win64/vsim.exe') -batch -modelsimini (Join-Path $ModelSimHome 'modelsim.ini') work.tb_tcm_regression "-gENABLE_CUSTOM_DOT4=$EnableCustomDot4" -gSUPPORT_MUL_E1_BYPASS=1 "+MEMH=$memh" "+TESTNAME=$Name" +OPERATOR_GRAPH_MODE=1 "+MAX_CYCLES=$MaxCycles" -do 'run -all; quit -f' 2>&1 | Out-String)
    $rc = $LASTEXITCODE
} finally { Pop-Location }
$output | Write-Output
if ($rc -ne 0 -or $output -notmatch [regex]::Escape($Expected) -or
    $output -notmatch 'MODELSIM_TEST_COMPLETE' -or $output -match 'MODELSIM_TEST_FAIL') {
    throw "ELF regression failed: $Name"
}
Write-Output "MODELSIM_ELF_PASS name=$Name"
