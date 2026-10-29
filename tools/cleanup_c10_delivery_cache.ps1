param([switch]$Execute)
$ErrorActionPreference='Stop'
$repo=Split-Path $PSScriptRoot -Parent
$root='A:\PDS-D750-p125-c10-integration-20261028\experiments'
$report=Join-Path $repo 'evidence/EXPERIMENT_CLEANUP_REPORT_20261029_DELIVERY.json'
$pre=Join-Path $repo 'evidence/EXPERIMENT_CLEANUP_PREREMOVAL_20261029_DELIVERY.json'
$utf8=New-Object Text.UTF8Encoding($false)
if(Test-Path -LiteralPath $report){throw 'Completed cleanup immutable'}
$sd=Get-Content -LiteralPath (Join-Path $repo 'evidence/C10_SD_CPU_PAYLOAD_20261029/RESULT.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$directed=Get-Content -LiteralPath (Join-Path $root 'operand_groups_r1/directed/RESULT.json') -Raw -Encoding UTF8 | ConvertFrom-Json
if($sd.status -ne 'PASS_CPU_SD_RAW_LBA_DDR_MODEL_CRC_WITH_TWO_NEGATIVES' -or $directed.status -notlike 'PASS_*'){throw 'Evidence gate missing'}
$whitelist=@('sd_cpu_payload_r1/work','sd_cpu_payload_r1/exit_gate/work',
 'operand_groups_r1/directed/work','operand_groups_r1/directed_rejected_outside_frozen_defer_contract/work')
$processes=@(Get-CimInstance Win32_Process | Where-Object {$_.Name -match 'vsim|vlog|vlib'} | Select-Object ProcessId,CommandLine)
function NoLinks([string]$path){
 $ancestor=$path
 while($ancestor){
  if((Get-Item -LiteralPath $ancestor -Force).Attributes -band [IO.FileAttributes]::ReparsePoint){throw "Linked ancestor: $ancestor"}
  $parent=Split-Path $ancestor -Parent
  if($parent -eq $ancestor){break}
  $ancestor=$parent
 }
}
$rows=New-Object Collections.Generic.List[object]
foreach($relative in $whitelist){
 $path=[IO.Path]::GetFullPath((Join-Path $root $relative))
 if(!$path.StartsWith($root+'\',[StringComparison]::OrdinalIgnoreCase)){throw 'Outside experiment root'}
 NoLinks $path
 $experiment=Split-Path $path -Parent
 if($processes | Where-Object {$_.CommandLine -and $_.CommandLine.Contains($experiment)}){throw 'Active simulator dependency'}
 $queue=New-Object 'Collections.Generic.Queue[string]'
 $queue.Enqueue($path)
 while($queue.Count){
  foreach($item in Get-ChildItem -LiteralPath $queue.Dequeue() -Force){
   if($item.Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'Linked cache child'}
   if($item.PSIsContainer){$queue.Enqueue($item.FullName);continue}
   if($item.Extension -notin @('','.qdb','.qpg','.qtl')){throw "Unexpected cache file: $($item.FullName)"}
   $rows.Add([ordered]@{path=$item.FullName;bytes=[int64]$item.Length;sha256=(Get-FileHash -LiteralPath $item.FullName).Hash.ToLower();removed=$false})
  }
 }
}
$bytes=[int64]0
foreach($row in $rows){$bytes+=$row.bytes}
$snapshot=[ordered]@{status='AUDITED_NOT_REMOVED';whitelist=$whitelist;files=$rows;planned_files=$rows.Count;planned_bytes=$bytes;
 source_commit=(git -C $repo rev-parse HEAD);volume_free_before=@(Get-PSDrive A,C,D | Select-Object Name,Free);
 retained=@('Original/diagnostic Map and placed ADF,VM,SNR,all PDS databases','CPU firmware,SD payload,all logs,first failures,source SHA',
 'Operand RTL candidate and mapped synthesis inputs','r17/Full74/Golden','V1/CPU175/main/upstream/Touch/Git/Codex');
 reproduction=@('py -3 tools/run_c10_sd_cpu.py --refresh-fixture --run','py -3 tools/test_modelsim_exit_gate.py','ModelSim commands in operand_groups_r1/directed/RESULT.json');
 note='File lengths measure removed data, not unrelated volume-free change. Empty cache directories retained. No recursive deletion.'}
if(!$Execute){[pscustomobject]$snapshot|Select-Object status,planned_files,planned_bytes|ConvertTo-Json;exit}
if(Test-Path -LiteralPath $pre){throw 'Existing journal requires audit'}
[IO.File]::WriteAllText($pre,($snapshot|ConvertTo-Json -Depth 10),$utf8)
$removedFiles=0;$removedBytes=[int64]0
foreach($row in $rows){
 if((Get-FileHash -LiteralPath $row.path).Hash.ToLower() -ne $row.sha256){throw 'Cache changed'}
 Remove-Item -LiteralPath $row.path
 if(Test-Path -LiteralPath $row.path){throw 'Deletion not confirmed'}
 $row.removed=$true;$removedFiles++;$removedBytes+=$row.bytes
}
if($removedFiles -ne $rows.Count -or $removedBytes -ne $bytes){throw 'Count/bytes mismatch'}
$snapshot.status='PASS_WHITELIST_COUNTS_BYTES_AND_ABSENCE'
$snapshot.removed_files=$removedFiles;$snapshot.removed_file_bytes=$removedBytes
$snapshot.volume_free_after=@(Get-PSDrive A,C,D | Select-Object Name,Free)
[IO.File]::WriteAllText($report,($snapshot|ConvertTo-Json -Depth 10),$utf8)
[pscustomobject]$snapshot|Select-Object status,removed_files,removed_file_bytes|ConvertTo-Json
