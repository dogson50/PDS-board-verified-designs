[CmdletBinding()]
param(
    [string]$ToolchainBin = $env:RISCV_TOOLCHAIN_BIN
)

# The current image is the Xingshu FreeRTOS GUI. Legacy font/demo builders
# remain available for reproduction but are not the current task target.
$ErrorActionPreference = "Stop"
$Builder = Join-Path $PSScriptRoot "build_freertos_demo.ps1"
if (-not (Test-Path -LiteralPath $Builder -PathType Leaf)) {
    throw "Xingshu firmware builder was not found: $Builder"
}

& $Builder -ToolchainBin $ToolchainBin
if ($LASTEXITCODE -ne 0) {
    throw "CPU firmware build failed with exit code $LASTEXITCODE"
}
