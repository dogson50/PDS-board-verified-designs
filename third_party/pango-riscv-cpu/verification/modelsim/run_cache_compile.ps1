param([string]$ModelSimHome=$env:MODELSIM_HOME)
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
. (Join-Path $PSScriptRoot 'common.ps1')
$ModelSimHome=Resolve-ModelSimHome $ModelSimHome
$build=Get-SimulationRoot 'cache-compile'
New-Item -ItemType Directory -Force -Path $build | Out-Null
& (Join-Path $ModelSimHome 'win64/vlib.exe') (Join-Path $build 'work')
if ($LASTEXITCODE -ne 0) { throw 'vlib failed' }
$files=@((Get-ChildItem (Join-Path $repo 'core/riscv/*.v')).FullName)+@((Get-ChildItem (Join-Path $repo 'top_cache_axi/src_v/*.v')).FullName)
& (Join-Path $ModelSimHome 'win64/vlog.exe') -work (Join-Path $build 'work') "+incdir+$repo/core/riscv" -lint @files
if ($LASTEXITCODE -ne 0) { throw 'Cache compile failed' }
Push-Location $build
try {
    $log=(& (Join-Path $ModelSimHome 'win64/vsim.exe') -batch -modelsimini (Join-Path $ModelSimHome 'modelsim.ini') work.riscv_top -do 'run 0; quit -f' 2>&1 | Out-String)
    $rc=$LASTEXITCODE
} finally { Pop-Location }
$log | Write-Output
if ($rc -ne 0 -or $log -match '\*\* Error') { throw 'Cache elaboration failed' }
Write-Output 'CACHE_MODELSIM_COMPILE_ELAB_PASS (no CPU execution claim)'
