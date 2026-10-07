# Shared, configurable tool discovery and ASCII simulator workspace.
function Resolve-ModelSimHome([string]$Requested) {
    if ($Requested) { return (Resolve-Path -LiteralPath $Requested).Path }
    if ($env:MODELSIM_HOME) { return (Resolve-Path -LiteralPath $env:MODELSIM_HOME).Path }
    $tool = Get-Command vsim.exe -ErrorAction SilentlyContinue
    if ($tool) { return Split-Path (Split-Path $tool.Source -Parent) -Parent }
    throw 'Set MODELSIM_HOME or pass -ModelSimHome to the ModelSim installation directory.'
}

function Get-SimulationRoot([string]$Name) {
    $root = if ($env:RISCV_SIM_ROOT) { $env:RISCV_SIM_ROOT } else {
        Join-Path $env:ProgramData 'pango-riscv-sim'
    }
    $root = [IO.Path]::GetFullPath($root)
    if ($root -match '[^\x00-\x7f]') { throw 'ModelSim 2020.4 requires an ASCII RISCV_SIM_ROOT.' }
    return Join-Path $root $Name
}

function Clear-SimulationDirectory([string]$Path) {
    $base = [IO.Path]::GetFullPath((Get-SimulationRoot '')).TrimEnd('\', '/') + '\'
    $full = [IO.Path]::GetFullPath($Path)
    if (-not $full.StartsWith($base, [StringComparison]::OrdinalIgnoreCase) -or $full -eq $base.TrimEnd('\')) {
        throw "Refusing to clear a directory outside the simulator workspace: $full"
    }
    if (Test-Path -LiteralPath $full) { Remove-Item -LiteralPath $full -Recurse -Force }
}
