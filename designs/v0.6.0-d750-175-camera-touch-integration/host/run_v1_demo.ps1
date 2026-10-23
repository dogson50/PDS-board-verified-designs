[CmdletBinding()]
param(
    [ValidateSet('Verify', 'BoardTest', 'Demo')][string]$Mode = 'Verify',
    [string]$Python = 'py',
    [string]$PdsBin = 'D:/pango/PDS_2025.2-ads/bin',
    [string]$Output,
    [string]$BoardResult,
    [string]$BindIP = '169.254.188.46',
    [string]$InterfaceMac = 'A4-0C-66-16-EE-E1'
)
$ErrorActionPreference = 'Stop'
$design = Split-Path $PSScriptRoot -Parent
$repo = Split-Path (Split-Path $design -Parent) -Parent
$artifacts = Join-Path $design 'artifacts/soc125_field_accepted_20261023'
$evidence = Join-Path $design 'evidence/soc125_hdmi180_20261023'
$tools = Join-Path $repo 'designs/v0.5.0-d750-lcd-touch-freertos-o3/tools'
$bit = Join-Path $artifacts 'd750_b044_lcd_touch_integration.sbit'
& $Python (Join-Path $design 'tools/verify_v1_handoff.py')
if ($LASTEXITCODE -ne 0) { throw 'Frozen V1 handoff validation failed' }
if ($Mode -eq 'Verify') { return }
if (-not $Output -or (Test-Path -LiteralPath $Output)) {
    throw 'Specify a new, non-existing output directory'
}
$camera = Join-Path $PSScriptRoot 'face_overlay_camera.py'
if ($Mode -eq 'BoardTest') {
    & $Python -u (Join-Path $PSScriptRoot 'run_soc_bringup.py') (Join-Path $artifacts 'loader.bin') `
        --selected-build (Join-Path $artifacts 'selected_build.json') --bitstream $bit `
        --pds-bin $PdsBin --tools $tools --output $Output `
        --gui-firmware (Join-Path $artifacts 'gui125_r4.bin') `
        --gui-regression (Join-Path $evidence 'sim-gui-config-r4/RESULT.json') `
        --camera-script $camera --camera-seconds 90 --bind-ip $BindIP --interface-mac $InterfaceMac
} else {
    if (-not $BoardResult -or -not (Test-Path -LiteralPath $BoardResult)) {
        throw 'A fresh BoardTest RESULT.json from the still-running FPGA image is required'
    }
    $board = Get-Content -LiteralPath $BoardResult -Raw -Encoding UTF8 | ConvertFrom-Json
    $age = [DateTimeOffset]::Now - [DateTimeOffset]::Parse($board.updated_at)
    $guiHash = (Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $artifacts 'gui125_r4.bin')).Hash.ToLowerInvariant()
    if ($age.TotalMinutes -gt 20 -or $age.TotalSeconds -lt 0 -or $board.gui_firmware_sha256 -ne $guiHash) {
        throw 'BoardTest is stale or used different firmware; rerun it before Demo'
    }
    & $Python -u (Join-Path $PSScriptRoot 'hold_live_demo.py') --board-result $BoardResult `
        --bitstream $bit --camera-script $camera --tools $tools --output $Output `
        --bind-ip $BindIP --interface-mac $InterfaceMac
}
if ($LASTEXITCODE -ne 0) { throw "V1 $Mode failed; keep the output logs" }
