param([int]$Threads = 16)
$ErrorActionPreference = 'Stop'
$candidate = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$src = Join-Path $candidate 'project\snapshot\source'
$evidence = Join-Path $candidate 'evidence\build'
$scratch = Join-Path $candidate ('project\.modelsim_tmp\lint_' + (Get-Date -Format 'yyyyMMdd_HHmmss_ffff'))
New-Item -ItemType Directory -Force $scratch | Out-Null
$tool = Get-Command vlog.exe -ErrorAction SilentlyContinue
$vlog = if ($tool) { $tool.Source } else { 'A:\modletech64_2020.4\win64\vlog.exe' }
if (!(Test-Path -LiteralPath $vlog)) { throw 'ModelSim vlog.exe not found.' }
$vlib = Join-Path (Split-Path $vlog) 'vlib.exe'
$library = Join-Path $scratch 'work'
& $vlib $library | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'vlib failed' }
$sources = Get-ChildItem $src -Recurse -File | Where-Object {
    $_.Extension.ToLower() -in '.v','.sv' -and
    $_.Name -notin 'colorbar2hdmi_ddr_test.sv','colorbar_gen.sv' -and
    $_.FullName -notmatch '[\\/]source[\\/]ethernet[\\/]'
} | Sort-Object FullName | ForEach-Object FullName
$inc = @("+incdir+$(Join-Path $src 'cpu\core')", "+incdir+$(Join-Path $src 'ethernet_b044')", "+incdir+$(Join-Path $src 'soc')")
$output = & $vlog -sv -lint -work $library @inc @sources 2>&1
$code = $LASTEXITCODE
$header = "syntax_only=true; threads_requested=$Threads; source_files=$($sources.Count)`r`n"
[System.IO.File]::WriteAllText((Join-Path $evidence 'rtl_compile_check.log'),$header + ($output -join "`r`n"),(New-Object System.Text.UTF8Encoding $false))
if ($code -ne 0) { throw "RTL compile failed: $code" }
Write-Host "PASS: syntax check of $($sources.Count) files; elaboration is covered by the RTL regressions."
