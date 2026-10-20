[CmdletBinding()]
param(
    [string]$Config,
    [switch]$Probe,
    [switch]$CameraOnly,
    [switch]$ProgramOnly,
    [switch]$StopCamera
)
$ErrorActionPreference = 'Stop'
$python = Join-Path $PSScriptRoot '.venv\Scripts\python.exe'
if (-not (Test-Path -LiteralPath $python)) { $python = 'python' }
$items = @((Join-Path $PSScriptRoot 'host\run_local.py'))
if ($Config) { $items += @('--config', $Config) }
if ($Probe) { $items += '--probe' }
if ($CameraOnly) { $items += '--camera-only' }
if ($ProgramOnly) { $items += '--program-only' }
if ($StopCamera) { $items += '--stop-camera' }
& $python @items
if ($LASTEXITCODE -ne 0) { throw "Local HDMI workflow failed: $LASTEXITCODE; inspect the printed evidence path." }
