param([string]$ModelSimHome=$env:MODELSIM_HOME)
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$runner=Join-Path $repo 'verification/modelsim/run_elf.ps1'
$out=Join-Path $repo '.build/int8-custom'
$first=$true
foreach ($workload in 0..3) {
    foreach ($backend in 0..2) {
        $stem="w$workload-b$backend"
        & $runner -ModelSimHome $ModelSimHome -Elf (Join-Path $out "$stem.elf") -Name $stem -EnableCustomDot4 1 -SkipCompile:(-not $first) |
            Tee-Object -FilePath (Join-Path $out "$stem-modelsim.log")
        $first=$false
    }
}
foreach ($enabled in 0..1) {
    & $runner -ModelSimHome $ModelSimHome -Elf (Join-Path $out "contract-$enabled.elf") -Name "dot4-contract-$enabled" -EnableCustomDot4 $enabled -Expected DOT4_CONTRACT_PASS -SkipCompile |
        Tee-Object -FilePath (Join-Path $out "contract-$enabled-modelsim.log")
}
Write-Output 'DOT4_MODELSIM_EXPERIMENT_PASS'
