param([string]$ModelSimHome=$env:MODELSIM_HOME)
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
. (Join-Path $repo 'verification/modelsim/common.ps1')
$ModelSimHome=Resolve-ModelSimHome $ModelSimHome
$out=Join-Path $repo '.build/preboard-modelsim'
New-Item -ItemType Directory -Force -Path $out | Out-Null
git -C $repo rev-parse HEAD | Set-Content (Join-Path $out 'commit.txt')
$worktreeState = @(git -C $repo status --porcelain)
if ($LASTEXITCODE -ne 0) { throw 'Unable to record Git worktree state.' }
[IO.File]::WriteAllText((Join-Path $out 'worktree.txt'), ($worktreeState -join "`n"), [Text.UTF8Encoding]::new($false))
function Run-Gate([string]$Name,[string]$Script,[object[]]$Arguments=@()) {
    $log=Join-Path $out "$Name.log"
    $savedPreference=$ErrorActionPreference
    $ErrorActionPreference='Continue'
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $repo $Script) -ModelSimHome $ModelSimHome @Arguments > $log 2>&1
    $rc=$LASTEXITCODE
    $ErrorActionPreference=$savedPreference
    if ($rc -ne 0) { throw "Gate $Name failed; see $log" }
    Write-Output "PREBOARD_MODELSIM_GATE_PASS $Name"
}
Run-Gate baseline 'verification/modelsim/run_tcm_baseline.ps1'
Run-Gate isa 'verification/modelsim/run_riscv_regression.ps1' @('-MaxCycles',200000)
& py.exe -3 (Join-Path $PSScriptRoot 'check_log.py') isa (Join-Path $out 'isa.log')
if ($LASTEXITCODE -ne 0) { throw 'ISA matrix totals changed.' }
Run-Gate competition 'verification/modelsim/run_competition.ps1'
Run-Gate coremark 'verification/coremark/run_modelsim_coremark.ps1'
Run-Gate coremark-free 'verification/coremark/run_modelsim_coremark.ps1' @('-ProfileMarkers',0)
& py.exe -3 (Join-Path $PSScriptRoot 'check_log.py') coremark-free (Join-Path $out 'coremark-free.log')
if ($LASTEXITCODE -ne 0) { throw 'Marker-free CoreMark measurement changed.' }
Run-Gate coremark-long 'verification/coremark/run_modelsim_coremark.ps1' @('-Iterations',16,'-MaxCycles',12000000)
& py.exe -3 (Join-Path $PSScriptRoot 'check_log.py') coremark-long (Join-Path $out 'coremark-long.log')
if ($LASTEXITCODE -ne 0) { throw 'Longer-run CPI measurement failed.' }
Run-Gate coremark-uart 'verification/modelsim/run_coremark_uart.ps1'
Run-Gate kernels 'verification/ai_microbench/run_modelsim_ai_microbench.ps1'
Run-Gate graph 'verification/ai_model/run_modelsim_operator_graph_smoke.ps1'
Run-Gate graph-long 'verification/ai_model/run_modelsim_operator_graph_smoke.ps1' @('-ModelRepeat',32,'-MaxCycles',12000000)
& py.exe -3 (Join-Path $PSScriptRoot 'check_log.py') graph-long (Join-Path $out 'graph-long.log')
if ($LASTEXITCODE -ne 0) { throw 'Longer-run AI CPI measurement failed.' }
Run-Gate micro-speech 'verification/ai_model/run_modelsim_operator_graph_smoke.ps1' @('-Workload','micro_speech','-MaxCycles',60000000)
Run-Gate cache-compile 'verification/modelsim/run_cache_compile.ps1'
Run-Gate dot4 'verification/int8_custom/run_modelsim.ps1'
Write-Output PREBOARD_MODELSIM_PASS
