param([switch]$Execute)
$ErrorActionPreference='Stop'
$repo=Split-Path $PSScriptRoot -Parent
$root='A:\PDS-D750-p125-c10-integration-20261028\experiments\capture_fanout_r1'
$evidence=Join-Path $repo 'evidence/C10_CAPTURE_FANOUT_20261029'
$report=Join-Path $repo 'evidence/EXPERIMENT_CLEANUP_REPORT_20261029_CAPTURE.json'
$pre=Join-Path $repo 'evidence/EXPERIMENT_CLEANUP_PREREMOVAL_20261029_CAPTURE.json'
if(Test-Path -LiteralPath $report){throw 'Completed report is immutable'}
$passed=Get-Content -Raw -Encoding UTF8 (Join-Path $evidence 'control_test_r2/RESULT.json') | ConvertFrom-Json
if($passed.status -ne 'PASS_CONTROL_4STATE_59049_CASES'){throw 'Archive control PASS before cleanup'}
$whitelist=@('control_test/work','control_test_r2/work')
$processes=@(Get-CimInstance Win32_Process | Where-Object {$_.Name -match 'vsim|vlog|vlib'} | Select-Object ProcessId,Name,CommandLine)
$rows=New-Object Collections.Generic.List[object]
foreach($relative in $whitelist){
 $path=[IO.Path]::GetFullPath((Join-Path $root $relative))
 if(!$path.StartsWith($root+'\',[StringComparison]::OrdinalIgnoreCase)){throw 'Outside candidate root'}
 if(!(Test-Path -LiteralPath $path)){continue}
 $ancestor=$path
 while($ancestor){
  if((Get-Item -LiteralPath $ancestor -Force).Attributes -band [IO.FileAttributes]::ReparsePoint){throw "Linked ancestor: $ancestor"}
  $parent=Split-Path $ancestor -Parent
  if($parent -eq $ancestor){break};$ancestor=$parent
 }
 if($processes | Where-Object {$_.CommandLine -and $_.CommandLine.Contains((Split-Path $path -Parent))}){throw "Active ModelSim dependency: $path"}
 $queue=New-Object 'Collections.Generic.Queue[string]'
 $queue.Enqueue($path)
 while($queue.Count){
  foreach($item in Get-ChildItem -LiteralPath $queue.Dequeue() -Force){
   if($item.Attributes -band [IO.FileAttributes]::ReparsePoint){throw "Linked descendant: $($item.FullName)"}
   if($item.PSIsContainer){$queue.Enqueue($item.FullName);continue}
   if($item.Extension -in @('.sv','.v','.mem','.memh','.json','.fdc','.adf','.vm','.snr')){throw 'Unexpected source/evidence in cache'}
   $rows.Add([ordered]@{path=$item.FullName;bytes=[int64]$item.Length;sha256=(Get-FileHash -LiteralPath $item.FullName).Hash.ToLower();removed=$false})
  }
 }
}
$bytes=[int64]0
foreach($row in $rows){$bytes+=$row.bytes}
$snapshot=[ordered]@{scope='ONLY_TWO_TERMINATED_LOCAL_MODELSIM_WORK_LIBRARIES';whitelist=$whitelist;
 evidence_result_sha256=(Get-FileHash -LiteralPath (Join-Path $evidence 'control_test_r2/RESULT.json')).Hash.ToLower();
 source_commit=(git -C $repo rev-parse HEAD);files=$rows;planned_files=$rows.Count;planned_bytes=$bytes;
 volume_free_before=@(Get-Volume -DriveLetter A,C,D | Select-Object DriveLetter,SizeRemaining);
 reproduction='powershell -NoProfile -File tools/run_c10_capture_control.ps1 -Label control_test_rebuild_fresh';
 preserved=@('All PDS compile/synthesis/physical databases','Both control test logs and source SHA','Original392.5DRM initialized candidate','Frozen V1/CPU175/main/upstream/r17/Golden/Git/Codex')}
if(!$Execute){[pscustomobject]$snapshot|Select-Object planned_files,planned_bytes,whitelist|ConvertTo-Json;exit}
if(Test-Path -LiteralPath $pre){throw 'Existing preremoval journal requires audit'}
$utf8=New-Object Text.UTF8Encoding($false)
[IO.File]::WriteAllText($pre,($snapshot|ConvertTo-Json -Depth 10),$utf8)
$removedFiles=0;$removedBytes=[int64]0
foreach($row in $rows){
 if((Get-FileHash -LiteralPath $row.path).Hash.ToLower() -ne $row.sha256){throw 'Cache changed since audit'}
 Remove-Item -LiteralPath $row.path
 if(Test-Path -LiteralPath $row.path){throw 'Removal not confirmed'}
 $row.removed=$true;$removedFiles++;$removedBytes+=$row.bytes
}
if($removedFiles -ne $rows.Count -or $removedBytes -ne $bytes){throw 'Count/bytes mismatch'}
$snapshot.status='PASS_WHITELIST_REMOVAL_COUNTS_BYTES_ABSENCE'
$snapshot.removed_files=$removedFiles;$snapshot.removed_file_bytes=$removedBytes
$snapshot.volume_free_after=@(Get-Volume -DriveLetter A,C,D | Select-Object DriveLetter,SizeRemaining)
[IO.File]::WriteAllText($report,($snapshot|ConvertTo-Json -Depth 10),$utf8)
[pscustomobject]$snapshot|Select-Object status,removed_files,removed_file_bytes|ConvertTo-Json
