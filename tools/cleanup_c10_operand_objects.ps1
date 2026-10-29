param([switch]$Execute)
$ErrorActionPreference='Stop'
$repo=Split-Path $PSScriptRoot -Parent
$root='A:\PDS-D750-p125-c10-integration-20261028\experiments\operand_groups_r1\full74'
$cache=Join-Path $root 'obj'
$report=Join-Path $repo 'evidence/EXPERIMENT_CLEANUP_REPORT_20261029_OPERAND.json'
if(Test-Path -LiteralPath $report){throw 'Completed cleanup is immutable'}
$result=Get-Content -LiteralPath (Join-Path $root 'RESULT.json') -Raw -Encoding UTF8 | ConvertFrom-Json
if($result.status -ne 'PASS'){throw 'Full74 not complete'}
$externalHash=(Get-FileHash -LiteralPath (Join-Path $root 'RESULT.json')).Hash
$savedHash=(Get-FileHash -LiteralPath (Join-Path $repo 'evidence/C10_OPERAND_GROUPS_20261029/FULL74_RESULT.json')).Hash
if($externalHash -ne $savedHash){throw 'Archived Full74 qualification differs'}
$ancestor=$cache
while($ancestor){
 if((Get-Item -LiteralPath $ancestor -Force).Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'Linked ancestor'}
 $parent=Split-Path $ancestor -Parent
 if($parent -eq $ancestor){break}
 $ancestor=$parent
}
$active=@(Get-CimInstance Win32_Process | Where-Object {$_.CommandLine -and $_.CommandLine.Contains($root)})
if($active.Count){throw 'Windows process references this Full74 directory'}
$linuxSim='/mnt/a/PDS-D750-p125-c10-integration-20261028/experiments/operand_groups_r1/full74/obj/sim'
$start=New-Object Diagnostics.ProcessStartInfo
$start.FileName='wsl.exe'
$start.Arguments='-d Ubuntu-A -- fuser '+$linuxSim
$start.UseShellExecute=$false
$start.CreateNoWindow=$true
$start.RedirectStandardOutput=$true
$start.RedirectStandardError=$true
$check=[Diagnostics.Process]::Start($start)
$users=$check.StandardOutput.ReadToEnd()
$diagnostic=$check.StandardError.ReadToEnd()
$check.WaitForExit()
if($check.ExitCode -ne 1 -or $users.Trim()){throw 'Executable in use or fuser check failed'}
$files=@(Get-ChildItem -LiteralPath $cache -File | Where-Object {$_.Extension -in @('.o','.d','.a','.gch')})
$rows=@(foreach($file in $files){
 if($file.Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'Linked cache file'}
 if([IO.Path]::GetDirectoryName($file.FullName) -ne $cache){throw 'Outside exact cache'}
 [pscustomobject]@{path=$file.FullName;bytes=[int64]$file.Length;sha256=(Get-FileHash -LiteralPath $file.FullName).Hash.ToLower();removed=$false}
})
$bytes=[int64]($rows | Measure-Object bytes -Sum).Sum
if(!$Execute){[pscustomobject]@{files=$rows.Count;bytes=$bytes;status='AUDITED_NOT_REMOVED'}|ConvertTo-Json;exit}
$journal=$report.Replace('REPORT','PREREMOVAL')
if(Test-Path -LiteralPath $journal){throw 'Existing journal requires audit'}
$sim=Join-Path $cache 'sim'
$simHash=(Get-FileHash -LiteralPath $sim).Hash.ToLower()
$record=[ordered]@{status='AUDITED_NOT_REMOVED';source_commit=(git -C $repo rev-parse HEAD);
 cache=$cache;extensions=@('.o','.d','.a','.gch');files=$rows;planned_files=$rows.Count;planned_bytes=$bytes;
 executable_sha256=$simHash;full74_result_sha256=$externalHash.ToLower();free_before=@(Get-PSDrive A,C,D|Select-Object Name,Free);
 retained=@('obj/sim and generated C++/headers/makefiles','all RTL,firmware,Golden,input hashes,Full74 logs and RESULT',
 'all PDS inputs/databases/reports and active synthesis','V1/CPU175/main/upstream/Touch/Git/Codex');
 reproduction='Same-source executable remains usable with run_c10_single_stripe.py --reuse-obj; compilation objects regenerate with stored compile command';
 note='Exact top-level regular files only. No recursion/force. Removed file lengths, not unrelated volume-free delta.'}
$utf8=New-Object Text.UTF8Encoding($false)
[IO.File]::WriteAllText($journal,($record|ConvertTo-Json -Depth 8),$utf8)
foreach($row in $rows){
 if((Get-FileHash -LiteralPath $row.path).Hash.ToLower() -ne $row.sha256){throw 'Cache changed'}
 Remove-Item -LiteralPath $row.path
 if(Test-Path -LiteralPath $row.path){throw 'Removal not confirmed'}
 $row.removed=$true
}
if((Get-FileHash -LiteralPath $sim).Hash.ToLower() -ne $simHash){throw 'Retained executable changed'}
$record.status='PASS_EXACT_WHITELIST_COUNTS_BYTES_AND_ABSENCE'
$record.removed_files=@($rows|Where-Object removed).Count
$record.removed_file_bytes=[int64]($rows|Where-Object removed|Measure-Object bytes -Sum).Sum
if($record.removed_files -ne $rows.Count -or $record.removed_file_bytes -ne $bytes){throw 'Totals mismatch'}
$record.free_after=@(Get-PSDrive A,C,D|Select-Object Name,Free)
[IO.File]::WriteAllText($report,($record|ConvertTo-Json -Depth 8),$utf8)
[pscustomobject]@{status=$record.status;files=$record.removed_files;bytes=$record.removed_file_bytes}|ConvertTo-Json
