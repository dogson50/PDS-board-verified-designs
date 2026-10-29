param(
  [Parameter(Mandatory=$true)][ValidateSet('baseline','join72')][string]$Mode,
  [Parameter(Mandatory=$true)][string]$OutDir
)

$ErrorActionPreference = 'Stop'
$pds = 'A:\pango\PDS_2025.2-ads\bin\pds_shell.exe'
$out = [IO.Path]::GetFullPath($OutDir)
New-Item -ItemType Directory -Force -Path $out | Out-Null
$srcBase = 'A:\PDS-D750-p125-c10-integration-20261028\input\project\snapshot\npu\p125_c10'
if ($Mode -eq 'baseline') {
  $job = Join-Path $srcBase 'p125_graph74_job.sv'
  $fifo = Join-Path $srcBase 'p125_stream_fifo.sv'
} else {
  $job = 'A:\PDS-D750-p125-c10-join72-20261029\p125_graph74_job.sv'
  $fifo = 'A:\PDS-D750-p125-c10-join72-20261029\p125_stream_fifo.sv'
}
$pdsFile = (Join-Path $out ("join_fifo_$Mode.pds")) -replace '\\','/'
$job = $job -replace '\\','/'
$fifo = $fifo -replace '\\','/'
$tcl = @"
create_project {$pdsFile} -project_type rtl -force -syn_tool ads -in_process
set_arch -family Logos2 -device PG2L200H -speedgrade -6 -package FBB676
set_option max_threads 4
add_design {$fifo} -library work
add_design {$job} -library work
set_option -options {top_module p125_join_write_batch top_library work verilog_standard SystemVerilog compiler_directives {SYNTHESIS=1} loop_limit 8192} [get_filesets design_1]
launch_tasks [get_tasks syn_1] -to_action compile
wait_on_tasks [get_tasks syn_1] -to_action compile
launch_tasks [get_tasks syn_1] -to_action synthesize
wait_on_tasks [get_tasks syn_1] -to_action synthesize
save_project
exit
"@
$tclPath = Join-Path $out "run_$Mode.tcl"
[IO.File]::WriteAllText($tclPath, $tcl, (New-Object Text.UTF8Encoding($false)))
$log = Join-Path $out 'pds.log'
$sw = [Diagnostics.Stopwatch]::StartNew()
& $pds -file $tclPath *> $log
$code = $LASTEXITCODE
$sw.Stop()
$summary = [ordered]@{
  mode = $Mode
  status = if ($code -eq 0) { 'PDS_SYNTHESIS_COMPLETED' } else { 'PDS_SYNTHESIS_FAILED' }
  exit_code = $code
  elapsed_seconds = [math]::Round($sw.Elapsed.TotalSeconds,2)
  job_source = $job
  fifo_source = $fifo
  pds = $pdsFile
  log = $log
}
$summary | ConvertTo-Json -Depth 4 | Set-Content (Join-Path $out 'RUN_RESULT.json') -Encoding UTF8
Get-Content (Join-Path $out 'RUN_RESULT.json')
exit $code
