param([switch]$Execute)
$ErrorActionPreference='Stop'
$repo=Split-Path $PSScriptRoot -Parent
$root='A:\PDS-D750-p125-c10-integration-20261028\experiments\serial_retire_r1'
$report=Join-Path $repo 'evidence/EXPERIMENT_CLEANUP_REPORT_20261029_SERIAL_RETIRE.json'
$journal=Join-Path $repo 'evidence/EXPERIMENT_CLEANUP_PREREMOVAL_20261029_SERIAL_RETIRE.json'
if(Test-Path -LiteralPath $report){throw 'Completed cleanup is immutable'}
$full=Get-Content -LiteralPath (Join-Path $root 'full74_r2/RESULT.json') -Raw | ConvertFrom-Json
$directed=Get-Content -LiteralPath (Join-Path $root 'directed_r4/RESULT.json') -Raw | ConvertFrom-Json
if($full.status -ne 'PASS' -or $directed.status -ne 'PASS_TRANSACTION_EQUIVALENT_NOT_CYCLE_EXACT'){throw 'Qualification missing'}
$retained=New-Object Collections.Generic.List[object]
foreach($relative in @('P125AdaptiveCompute.sv','baseline.sv','CANDIDATE.json','directed_r4/tb.sv',
 'directed_r4/RESULT.json','directed_r4/compile.log','directed_r4/simulate.log',
 'full74/RESULT.json','full74/run.log','full74/sources.f','full74/obj/sim',
 'full74_r2/RESULT.json','full74_r2/run.log','full74_r2/sources.f','full74_r2/obj/sim',
 'serial_full74_test/tb_graph74_freertos.sv','module_synth/RESULT.json','module_synth/pds.log')){
 $path=Join-Path $root $relative
 $item=Get-Item -LiteralPath $path
 $retained.Add([ordered]@{path=$path;bytes=[int64]$item.Length;sha256=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLower()})
}
$processes=@(Get-CimInstance Win32_Process | Where-Object {$_.Name -match 'vsim|vlog|vlib|pds_shell'} | Select-Object ProcessId,Name,CommandLine)
if($processes | Where-Object {$_.CommandLine -and $_.CommandLine.Contains('serial_retire_r1')}){throw 'Wait until this candidate has no active EDA process'}
$whitelist=@('directed_r4/work','full74/obj','full74_r2/obj')
$rows=New-Object Collections.Generic.List[object]
foreach($relative in $whitelist){
 $path=[IO.Path]::GetFullPath((Join-Path $root $relative))
 if(!$path.StartsWith($root+'\',[StringComparison]::OrdinalIgnoreCase)){throw 'Outside isolated experiment'}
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
   if($relative -like '*/obj' -and $item.Extension -notin @('.o','.a','.d','.gch')){continue}
   if($relative -like '*/work' -and $item.Extension -in @('.sv','.v','.svh','.mem','.memh','.json','.fdc','.adf','.vm','.snr','.log','.tcl')){throw 'Unexpected evidence inside library cache'}
   if($retained | Where-Object {$_.path -eq $item.FullName}){throw 'Retained artifact selected'}
   $handle=[IO.File]::Open($item.FullName,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::None)
   $handle.Dispose()
   $rows.Add([ordered]@{path=$item.FullName;bytes=[int64]$item.Length;sha256=(Get-FileHash -LiteralPath $item.FullName -Algorithm SHA256).Hash.ToLower();removed=$false})
  }
 }
}
# Check the WSL kernel too; Windows process enumeration cannot see Linux file users.
$linuxPaths=@($rows | ForEach-Object {'/mnt/a/'+$_.path.Substring(3).Replace('\','/')})
$fuserChecks=New-Object Collections.Generic.List[object]
for($offset=0;$offset -lt $linuxPaths.Count;$offset+=64){
 $chunk=@($linuxPaths[$offset..([Math]::Min($offset+63,$linuxPaths.Count-1))])
 $previousPreference=$ErrorActionPreference
 try {
  $ErrorActionPreference='Continue'
  $diagnostics=@(& wsl.exe -d Ubuntu-A -- fuser -s -- @chunk 2>&1 | ForEach-Object {"$_"})
  $fuserExit=$LASTEXITCODE
 } finally {$ErrorActionPreference=$previousPreference}
 $fuserChecks.Add([ordered]@{offset=$offset;files=$chunk.Count;exit_code=$fuserExit;diagnostics=$diagnostics})
 if($fuserExit -eq 0){throw 'WSL has a selected cache file open'}
 if($fuserExit -ne 1){throw 'WSL fuser did not prove unused'}
}
$bytes=[int64]0
foreach($row in $rows){$bytes+=$row.bytes}
$snapshot=[ordered]@{scope='ONE_COMPLETED_MODELSIM_LIBRARY_AND_TWO_COMPLETED_VERILATOR_LINK_OBJECT_CACHES';
 source_commit=(git -C $repo rev-parse HEAD);whitelist=$whitelist;retained=$retained;files=$rows;
 planned_files=$rows.Count;planned_bytes=$bytes;process_snapshot=$processes;wsl_fuser_checks=$fuserChecks;
 volume_free_before=@(Get-Volume -DriveLetter A,C,D | Select-Object DriveLetter,SizeRemaining);
 reproduction='Recorded compile commands in directed_r4/RESULT.json and full74*/RESULT.json; generated C++/Makefiles/source manifests and linked sim executables remain.';
 preserved=@('Earlier directed failure caches with uncertain source reconstruction','All source/Golden/raw logs/failed and passed runs','All PDS/INIT/VM/ADF/PCF/SNR/CGS/STA data','Frozen V1/CPU175/main/Git/Codex')}
if(!$Execute){[pscustomobject]$snapshot | Select-Object planned_files,planned_bytes,whitelist | ConvertTo-Json;exit}
if(Test-Path -LiteralPath $journal){throw 'Preremoval journal exists; audit partial removal'}
$utf8=New-Object Text.UTF8Encoding($false)
[IO.File]::WriteAllText($journal,($snapshot|ConvertTo-Json -Depth 12),$utf8)
$removedFiles=0;$removedBytes=[int64]0
foreach($row in $rows){
 if((Get-FileHash -LiteralPath $row.path -Algorithm SHA256).Hash.ToLower() -ne $row.sha256){throw 'Cache changed after audit'}
 Remove-Item -LiteralPath $row.path
 if(Test-Path -LiteralPath $row.path){throw 'File removal not confirmed'}
 $row.removed=$true;$removedFiles++;$removedBytes+=$row.bytes
}
foreach($row in $retained){if((Get-FileHash -LiteralPath $row.path -Algorithm SHA256).Hash.ToLower() -ne $row.sha256){throw 'Retained evidence changed'}}
if($removedFiles -ne $rows.Count -or $removedBytes -ne $bytes){throw 'Removal count/byte mismatch'}
$snapshot.status='PASS_WHITELIST_REMOVAL_HASHES_COUNTS_BYTES_ABSENCE'
$snapshot.removed_files=$removedFiles;$snapshot.removed_file_bytes=$removedBytes
$snapshot.volume_free_after=@(Get-Volume -DriveLetter A,C,D | Select-Object DriveLetter,SizeRemaining)
$snapshot.space_accounting='Removed file lengths are exact. Volume delta is separately recorded and may include concurrent external writes; it is not claimed as identical to logical file bytes.'
[IO.File]::WriteAllText($report,($snapshot|ConvertTo-Json -Depth 12),$utf8)
[pscustomobject]$snapshot | Select-Object status,removed_files,removed_file_bytes | ConvertTo-Json
