param([switch]$Execute)
$ErrorActionPreference='Stop'
$repo=Split-Path $PSScriptRoot -Parent
$root='A:\PDS-D750-p125-c10-integration-20261028\experiments\shared_dma_owner_r1'
$report=Join-Path $repo 'evidence/EXPERIMENT_CLEANUP_REPORT_20261029_DMA_OWNER.json'
$pre=Join-Path $repo 'evidence/EXPERIMENT_CLEANUP_PREREMOVAL_20261029_DMA_OWNER.json'
$indexPath=Join-Path $repo 'evidence/C10_DMA_OWNER_20261029/ARCHIVE_INDEX.json'
if(Test-Path -LiteralPath $report){throw 'Completed cleanup report is immutable'}
$index=Get-Content -Raw -Encoding UTF8 $indexPath | ConvertFrom-Json
if($index.status -ne 'PASS_ARCHIVED_INPUTS_LOGS_NETLISTS_HASHED' -or !$index.formal_dma_unchanged){throw 'Archive gate failed'}
foreach($entry in $index.files){
 if((Get-FileHash -LiteralPath $entry.retained -Algorithm SHA256).Hash.ToLower() -ne $entry.sha256){throw "Retained evidence changed: $($entry.retained)"}
}
$processes=@(Get-CimInstance Win32_Process | Where-Object {$_.Name -match 'vsim|vlog|vlib|pds'} | Select-Object ProcessId,Name,CommandLine)
if($processes | Where-Object {$_.CommandLine -and $_.CommandLine.Contains('shared_dma_owner_r1')}){throw 'Candidate still in use'}
$whitelist=@('directed_baseline/work','directed_baseline_r2/work','directed_baseline_r3/work','directed_candidate_r3/work')
$rows=New-Object Collections.Generic.List[object]
foreach($relative in $whitelist){
 $path=[IO.Path]::GetFullPath((Join-Path $root $relative))
 if(!$path.StartsWith($root+'\',[StringComparison]::OrdinalIgnoreCase)){throw 'Outside isolated candidate'}
 if(!(Test-Path -LiteralPath $path)){continue}
 $ancestor=$path
 while($ancestor){
  if((Get-Item -LiteralPath $ancestor -Force).Attributes -band [IO.FileAttributes]::ReparsePoint){throw "Linked ancestor: $ancestor"}
  $parent=Split-Path $ancestor -Parent
  if($parent -eq $ancestor){break}
  $ancestor=$parent
 }
 $queue=New-Object 'Collections.Generic.Queue[string]'
 $queue.Enqueue($path)
 while($queue.Count){
  foreach($item in Get-ChildItem -LiteralPath $queue.Dequeue() -Force){
   if($item.Attributes -band [IO.FileAttributes]::ReparsePoint){throw "Linked descendant: $($item.FullName)"}
   if($item.PSIsContainer){$queue.Enqueue($item.FullName);continue}
   if($item.Extension -in @('.sv','.v','.mem','.memh','.json','.fdc','.adf','.vm','.snr','.log','.tcl')){throw 'Unexpected source/evidence in cache'}
   if($index.files | Where-Object {$_.retained -eq $item.FullName}){throw 'Cache referenced as retained evidence'}
   $rows.Add([ordered]@{path=$item.FullName;bytes=[int64]$item.Length;sha256=(Get-FileHash -LiteralPath $item.FullName -Algorithm SHA256).Hash.ToLower();removed=$false})
  }
 }
}
$bytes=[int64]0
foreach($row in $rows){$bytes+=$row.bytes}
$snapshot=[ordered]@{scope='ONLY_FOUR_TERMINATED_MODELSIM_WORK_LIBRARIES';whitelist=$whitelist;
 archive_index_sha256=(Get-FileHash -LiteralPath $indexPath -Algorithm SHA256).Hash.ToLower();
 source_commit=(git -C $repo rev-parse HEAD);files=$rows;planned_files=$rows.Count;planned_bytes=$bytes;
 process_snapshot=$processes;volume_free_before=@(Get-Volume -DriveLetter A,C,D | Select-Object DriveLetter,SizeRemaining);
 reproduction='py tools/run_c10_dma_owner.py prepare --root <fresh> --evidence <fresh-evidence>; then directed with the same overrides';
 preserved=@('All PDS projects/netlists/ADF/SNR/PCF','Source snapshots/testbench/commands/logs/initial dependency failures','Frozen V1/CPU175/Golden/r17/main/upstream/Git/Codex')}
if(!$Execute){[pscustomobject]$snapshot|Select-Object planned_files,planned_bytes,whitelist|ConvertTo-Json;exit}
if(Test-Path -LiteralPath $pre){throw 'Preremoval journal exists; audit partial removal before retry'}
$utf8=New-Object Text.UTF8Encoding($false)
[IO.File]::WriteAllText($pre,($snapshot|ConvertTo-Json -Depth 10),$utf8)
$removedFiles=0;$removedBytes=[int64]0
foreach($row in $rows){
 if((Get-FileHash -LiteralPath $row.path -Algorithm SHA256).Hash.ToLower() -ne $row.sha256){throw 'Cache changed since audit'}
 Remove-Item -LiteralPath $row.path
 if(Test-Path -LiteralPath $row.path){throw 'Removal not confirmed'}
 $row.removed=$true;$removedFiles++;$removedBytes+=$row.bytes
}
if($removedFiles -ne $rows.Count -or $removedBytes -ne $bytes){throw 'Count/byte mismatch'}
$snapshot.status='PASS_WHITELIST_REMOVAL_COUNTS_BYTES_ABSENCE'
$snapshot.removed_files=$removedFiles;$snapshot.removed_file_bytes=$removedBytes
$snapshot.volume_free_after=@(Get-Volume -DriveLetter A,C,D | Select-Object DriveLetter,SizeRemaining)
[IO.File]::WriteAllText($report,($snapshot|ConvertTo-Json -Depth 10),$utf8)
[pscustomobject]$snapshot|Select-Object status,removed_files,removed_file_bytes|ConvertTo-Json
