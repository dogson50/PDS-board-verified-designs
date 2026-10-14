param(
    [int]$Threads = 16,
    [string]$RunTime = '5us'
)

$ErrorActionPreference = 'Stop'
$simDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$candidate = Resolve-Path (Join-Path $simDir '..\..')
$evidenceDir = Join-Path $candidate 'evidence\sim'
New-Item -ItemType Directory -Force $evidenceDir | Out-Null

$vsimCmd = Get-Command vsim.exe -ErrorAction SilentlyContinue
if (-not $vsimCmd) {
    $fallback = 'A:\modletech64_2020.4\win64\vsim.exe'
    if (Test-Path $fallback) { $vsimCmd = Get-Item $fallback }
}
if (-not $vsimCmd) { throw 'ModelSim vsim.exe was not found; simulation is PENDING.' }
$vsim = $vsimCmd.Source
$vlog = Join-Path (Split-Path $vsim) 'vlog.exe'
$vlib = Join-Path (Split-Path $vsim) 'vlib.exe'
$vmap = Join-Path (Split-Path $vsim) 'vmap.exe'
$globalIni = Join-Path (Split-Path (Split-Path $vsim)) 'modelsim.ini'
$tempRoot = Join-Path $simDir '.modelsim_tmp'
$modelsimIni = Join-Path $tempRoot 'modelsim.ini'
$work = Join-Path $tempRoot 'work'
 $legacyWork = Join-Path $simDir 'work'
if (Test-Path $legacyWork) { Remove-Item -Recurse -Force $legacyWork }
if (Test-Path $tempRoot) { Remove-Item -Recurse -Force $tempRoot }
New-Item -ItemType Directory -Force $tempRoot | Out-Null
Copy-Item $globalIni $modelsimIni
Push-Location $tempRoot
& $vlib $work | Out-Null
& $vmap work $work | Out-Null

$compileLog = Join-Path $evidenceDir 'modelsim_compile.log'
$runLog = Join-Path $evidenceDir 'modelsim_run.log'
$sources = @(
    (Join-Path $simDir 'integration_stream_fabric.sv'),
    (Join-Path $simDir 'tb_integration_stream_fabric.sv')
)
"threads_requested=$Threads" | Set-Content -Encoding ascii $compileLog
"logical_processors=$([Environment]::ProcessorCount)" | Add-Content -Encoding ascii $compileLog
& $vlog -sv -work $work @sources 2>&1 | Tee-Object -FilePath $compileLog -Append
if ($LASTEXITCODE -ne 0) { throw "ModelSim compile failed: $LASTEXITCODE" }

& $vsim -batch -modelsimini $modelsimIni -lib work tb_integration_stream_fabric -do "run $RunTime" 2>&1 | Tee-Object -FilePath $runLog
if ($LASTEXITCODE -ne 0) { throw "ModelSim run failed: $LASTEXITCODE" }
if (-not (Select-String -Path $runLog -Pattern 'PASS: UDP/RGMII')) {
    throw 'Simulation completed without the required PASS marker.'
}
Pop-Location
if (Test-Path $tempRoot) { Remove-Item -Recurse -Force $tempRoot }
Write-Host "PASS: simulation evidence written to $evidenceDir"
