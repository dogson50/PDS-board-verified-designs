param(
  [Parameter(Mandatory=$true)][ValidateSet('baseline','lut16')][string]$Mode,
  [Parameter(Mandatory=$true)][ValidateSet('modelsim','verilator','synth')][string]$Stage,
  [Parameter(Mandatory=$true)][string]$OutDir,
  [string]$CandidateSource = 'A:\PDS-D750-p125-c10-uppersppf-lut16-20261029\p125_upper_sppf_storage_pool_lut16.sv',
  [string]$Testbench = '',
  [switch]$VerilatorNoDfg
)
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
$out = [IO.Path]::GetFullPath($OutDir)
if (Test-Path $out) { throw 'Use a fresh output directory to avoid stale PASS markers' }
New-Item -ItemType Directory -Path $out | Out-Null
$source = if ($Mode -eq 'baseline') {
  Join-Path $repo 'third_party\p125-npu\rtl\p125_npu_c10_20261028\p125_upper_sppf_storage_pool.sv'
} else { [IO.Path]::GetFullPath($CandidateSource) }
if (!$Testbench) { $Testbench = Join-Path $repo 'tests\tb_upper_sppf_storage_lut16.sv' }
$tb = [IO.Path]::GetFullPath($Testbench)
function WslPath([string]$path) {
  '/mnt/' + $path.Substring(0,1).ToLower() + '/' + $path.Substring(3).Replace('\','/')
}
$sw = [Diagnostics.Stopwatch]::StartNew()
$code = 1
Push-Location $out
try {
  $ErrorActionPreference = 'Continue'
  if ($Stage -eq 'modelsim') {
    $bin = 'A:\modletech64_2020.4\win64'
    # ModelSim 2020.4 rejects q's forward declaration in the RGB selector.
    # Reorder that declaration only in the local simulation copy for both modes.
    $modelSource = Join-Path $out 'model_source.sv'
    $text = [IO.File]::ReadAllText($source)
    $declaration = 'wire[31:0][71:0]s_wd,q;'
    if (!$text.Contains($declaration)) { throw 'Unexpected source declaration' }
    $text = $text.Replace($declaration, '').Replace('wire[31:0]p_we,p_re;', "$declaration`n wire[31:0]p_we,p_re;")
    [IO.File]::WriteAllText($modelSource, $text, (New-Object Text.UTF8Encoding($false)))
    & "$bin\vlib.exe" work *> vlib.log
    & "$bin\vlog.exe" -sv -work work $modelSource $tb *> compile.log
    $code = $LASTEXITCODE
    if ($code -eq 0) {
      & "$bin\vsim.exe" -c -voptargs=+acc -displaymsgmode tran -msgmode tran -onfinish stop work.tb_upper_sppf_storage_lut16 -do 'transcript on; run -all; quit -code 0' *> run.log
      $code = $LASTEXITCODE
    }
  } elseif ($Stage -eq 'verilator') {
    $arguments = @('-d', 'Ubuntu-A', '--cd', (WslPath $out), '--exec', 'verilator',
      '--binary', '--timing', '-Wno-TIMESCALEMOD', '-j', '8', '--Mdir', 'obj',
      '-o', 'sim', '--top-module', 'tb_upper_sppf_storage_lut16')
    if ($VerilatorNoDfg) { $arguments += '-fno-dfg' }
    $arguments += @((WslPath $source), (WslPath $tb))
    & wsl.exe @arguments *> compile.log
    $code = $LASTEXITCODE
    if ($code -eq 0) {
      & wsl.exe -d Ubuntu-A --cd (WslPath $out) --exec ./obj/sim *> run.log
      $code = $LASTEXITCODE
    }
  } else {
    $project = ($out + '\upper_sppf.pds').Replace('\','/')
    $src = $source.Replace('\','/')
    $tcl = @"
create_project {$project} -project_type rtl -force -syn_tool ads -in_process
set_arch -family Logos2 -device PG2L200H -speedgrade -6 -package FBB676
set_option max_threads 4
add_design {$src} -library work
set_option -options {top_module p125_upper_sppf_storage_pool top_library work verilog_standard SystemVerilog compiler_directives {SYNTHESIS=1} loop_limit 8192} [get_filesets design_1]
launch_tasks [get_tasks syn_1] -to_action compile
wait_on_tasks [get_tasks syn_1] -to_action compile
launch_tasks [get_tasks syn_1] -to_action synthesize
wait_on_tasks [get_tasks syn_1] -to_action synthesize
save_project
exit
"@
    [IO.File]::WriteAllText((Join-Path $out 'run.tcl'), $tcl, (New-Object Text.UTF8Encoding($false)))
    & 'A:\pango\PDS_2025.2-ads\bin\pds_shell.exe' -file (Join-Path $out 'run.tcl') *> pds.log
    $code = $LASTEXITCODE
  }
} finally { Pop-Location; $sw.Stop(); $ErrorActionPreference = 'Stop' }
$marker = if (Test-Path (Join-Path $out 'run.log')) {
  Select-String -Path (Join-Path $out 'run.log') -Pattern 'UPPER_SPPF_LUT16_PROTOCOL_PASS' -Quiet
} else { $false }
if (Test-Path (Join-Path $out 'edge_trace.log')) {
  $marker = $marker -or (Select-String -Path (Join-Path $out 'edge_trace.log') -Pattern 'UPPER_SPPF_LUT16_PROTOCOL_PASS' -Quiet)
}
$fatalSeen = $false
foreach ($name in @('compile.log', 'run.log')) {
  if (Test-Path (Join-Path $out $name)) {
    $fatalSeen = $fatalSeen -or (Select-String -Path (Join-Path $out $name) -Pattern '\*\* (Fatal|Error)|%Error|%Fatal' -Quiet)
  }
}
if ($fatalSeen -and $code -eq 0) { $code = 1 }
if ($Stage -ne 'synth' -and !$marker -and $code -eq 0) { $code = 1 }
$result = [ordered]@{
  mode=$Mode; stage=$Stage; exit_code=$code; elapsed_seconds=[math]::Round($sw.Elapsed.TotalSeconds,3)
  source=$source; source_sha256=(Get-FileHash $source -Algorithm SHA256).Hash.ToLower()
  testbench=$tb; testbench_sha256=(Get-FileHash $tb -Algorithm SHA256).Hash.ToLower()
  protocol_pass_marker=$marker; scope='MODULE_ONLY_NO_FULL74_SOC_PNR_STA_OR_BOARD_QUALIFICATION'
  fatal_or_error_seen=$fatalSeen
  verilator_no_dfg=[bool]$VerilatorNoDfg
  modelsim_declaration_order_only=($Stage -eq 'modelsim')
}
$result | ConvertTo-Json -Depth 5 | Set-Content (Join-Path $out 'RUN_RESULT.json') -Encoding UTF8
$result | ConvertTo-Json -Depth 5
exit $code
