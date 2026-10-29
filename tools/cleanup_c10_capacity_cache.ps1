param([switch]$Execute)
$ErrorActionPreference='Stop'
$repo=Split-Path $PSScriptRoot -Parent
$root='A:\PDS-D750-p125-c10-integration-20261028\experiments'
$archive=Join-Path $repo 'evidence/C10_CAPACITY_PORTS_20261029/RESULTS.json'
$report=Join-Path $repo 'evidence/EXPERIMENT_CLEANUP_REPORT_20261029_CAPACITY.json'
$pre=Join-Path $repo 'evidence/EXPERIMENT_CLEANUP_PREREMOVAL_20261029_CAPACITY.json'
$utf8=New-Object Text.UTF8Encoding($false)
if(!(Test-Path -LiteralPath $archive)){throw 'Archive and verify key evidence first'}
if(Test-Path -LiteralPath $report){throw 'Completed cleanup is immutable'}
if((git -C $repo branch --show-current) -ne 'feat/d750-soc-p125-c10-integration'){throw 'Wrong branch'}
$whitelist=@(
 'single_stripe_r1/baseline_ms/work','single_stripe_r1/baseline_ms2/work',
 'single_stripe_r1/baseline_ms3/work','single_stripe_r1/candidate_ms/work',
 'single_stripe_r1/baseline_vlt/obj','single_stripe_r1/candidate_vlt/obj',
 'single_stripe_r1/candidate_vlt2/obj','single_stripe_r1/full74/obj',
 'sd_controller_r1/work','sd_controller_r2/work','sd_controller_r3/work',
 'sd_controller_r4/work','sd_controller_r5/work',
 'sd_axi_ddr_controller_regression/obj','sd_axi_ddr_controller_regression2/obj'
)
function NoLinks([string]$path){
 $p=[IO.Path]::GetFullPath($path)
 while($p){
  if((Test-Path -LiteralPath $p) -and ((Get-Item -LiteralPath $p -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)){
   throw "Linked ancestor: $p"
  }
  $parent=Split-Path $p -Parent
  if($parent -eq $p){break};$p=$parent
 }
}
function SafeFiles([string]$path){
 NoLinks $path
 $queue=New-Object 'Collections.Generic.Queue[string]'
 $queue.Enqueue($path)
 while($queue.Count){
  foreach($item in Get-ChildItem -LiteralPath $queue.Dequeue() -Force){
   if($item.Attributes -band [IO.FileAttributes]::ReparsePoint){throw "Linked child: $($item.FullName)"}
   if($item.PSIsContainer){$queue.Enqueue($item.FullName)}else{$item}
  }
 }
}
$processes=@(Get-CimInstance Win32_Process | Where-Object {$_.Name -match 'vsim|vlog|verilator|pds_shell'} | Select-Object ProcessId,Name,CommandLine)
$ErrorActionPreference='Continue'
$wsl=(& wsl.exe -d Ubuntu-A --exec ps -eo pid,comm,args 2>$null)-join "`n"
$wslExit=$LASTEXITCODE
$ErrorActionPreference='Stop'
if($wslExit -or $wsl -match '(?m)^\s*\d+\s+(sim|verilator_bin|cc1plus|make)\s'){throw 'Active or unverified WSL build/simulation'}
$rows=New-Object Collections.Generic.List[object]
foreach($relative in $whitelist){
 $path=[IO.Path]::GetFullPath((Join-Path $root $relative))
 if(!$path.StartsWith($root+'\',[StringComparison]::OrdinalIgnoreCase)){throw 'Outside experiment root'}
 if(!(Test-Path -LiteralPath $path)){continue}
 if($processes | Where-Object {$_.CommandLine -and $_.CommandLine.Contains((Split-Path $path -Parent))}){throw "Active dependency: $path"}
 foreach($file in SafeFiles $path){
  # full74_romfixed reuses this executable. Keep every sim executable as well.
  if($file.Name -eq 'sim'){continue}
  if($file.Extension -in @('.sv','.v','.mem','.memh','.bin','.fdc','.json')){throw "Unexpected input in cache: $($file.FullName)"}
  $rows.Add([ordered]@{path=$file.FullName;bytes=[int64]$file.Length;sha256=(Get-FileHash -LiteralPath $file.FullName).Hash.ToLower();removed=$false})
 }
}
$before=@(Get-PSDrive A,C,D | Select-Object Name,Free)
$plannedBytes=[int64]0
foreach($row in $rows){$plannedBytes+=$row.bytes}
$snapshot=[ordered]@{scope='WHITELIST_REBUILDABLE_CACHES_ONLY';archive_sha256=(Get-FileHash $archive).Hash.ToLower();
 whitelist=$whitelist;planned_files=$rows.Count;planned_bytes=$plannedBytes;files=$rows;volume_free_before=$before;
 processes=$processes;reproduction='Archived RESULT commands and committed generators/tests; full74 executable retained';
 retained=@('single_mirror_r1 including Full74 obj and all PDS databases','single_stripe_r1/full74/obj/sim',
 'All raw logs/source/Golden/netlists/constraints','r13/r17','Frozen V1/CPU175/main/upstream C10','Git/Codex data')}
if(!$Execute){[pscustomobject]$snapshot|Select-Object planned_files,planned_bytes,whitelist|ConvertTo-Json -Depth 5;exit}
if(Test-Path -LiteralPath $pre){throw 'Existing preremoval journal; audit before retry'}
[IO.File]::WriteAllText($pre,($snapshot|ConvertTo-Json -Depth 12),$utf8)
$removedBytes=[int64]0;$removedFiles=0
foreach($row in $rows){
 if((Get-FileHash -LiteralPath $row.path).Hash.ToLower() -ne $row.sha256){throw 'Cache changed since audit'}
 Remove-Item -LiteralPath $row.path
 if(Test-Path -LiteralPath $row.path){throw 'Deletion not confirmed'}
 $row.removed=$true;$removedBytes+=$row.bytes;$removedFiles++
}
if($removedFiles -ne $rows.Count -or $removedBytes -ne $plannedBytes){throw 'Removal totals disagree'}
$snapshot.status='COMPLETED_WHITELIST_FILE_CLEANUP'
$snapshot.removed_files=$removedFiles
$snapshot.removed_file_bytes=$removedBytes
$snapshot.volume_free_after=@(Get-PSDrive A,C,D | Select-Object Name,Free)
$snapshot.note='Removed bytes are independently summed file lengths; volume free delta may include unrelated concurrent activity. Empty cache directories and sim executables retained.'
[IO.File]::WriteAllText($report,($snapshot|ConvertTo-Json -Depth 12),$utf8)
[pscustomobject]$snapshot|Select-Object status,removed_files,removed_file_bytes|ConvertTo-Json
