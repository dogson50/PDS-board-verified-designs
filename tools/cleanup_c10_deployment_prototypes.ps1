param([switch]$Execute,[switch]$RetirementCadence,[switch]$ActualPrefixRearm,[switch]$FatFsActualOp0,[switch]$FoldedFull74,[switch]$PayloadCrc,[switch]$NativeModelCard,[switch]$SegmentWindow,[switch]$ModelLifecycle)
$ErrorActionPreference='Stop'
if(([int]$RetirementCadence.IsPresent+[int]$ActualPrefixRearm.IsPresent+[int]$FatFsActualOp0.IsPresent+[int]$FoldedFull74.IsPresent+[int]$PayloadCrc.IsPresent+[int]$NativeModelCard.IsPresent+[int]$SegmentWindow.IsPresent+[int]$ModelLifecycle.IsPresent) -gt 1){throw 'Select exactly one experiment group'}
$repo=Split-Path $PSScriptRoot -Parent
$root='A:\PDS-D750-p125-c10-integration-20261028\experiments'
$report=Join-Path $repo 'evidence/EXPERIMENT_CLEANUP_REPORT_20261030_PROTOTYPES.json'
$journal=Join-Path $repo 'evidence/EXPERIMENT_CLEANUP_PREREMOVAL_20261030_PROTOTYPES.json'
$whitelist=@('deployment_r1/frame_rearm_r1/verilator/obj','folded_mac_feedback_r1/directed_r3/verilator/obj')
if($RetirementCadence){
 $report=Join-Path $repo 'evidence/EXPERIMENT_CLEANUP_REPORT_20261030_RETIREMENT.json'
 $journal=Join-Path $repo 'evidence/EXPERIMENT_CLEANUP_PREREMOVAL_20261030_RETIREMENT.json'
 $whitelist=@('folded_mac_feedback_r1/retirement_protocol_r1/verilator/obj',
              'folded_mac_feedback_r1/retirement_protocol_r1/verilator_r2/obj')
}
if($ActualPrefixRearm){
 $report=Join-Path $repo 'evidence/EXPERIMENT_CLEANUP_REPORT_20261030_ACTUAL_REARM.json'
 $journal=Join-Path $repo 'evidence/EXPERIMENT_CLEANUP_PREREMOVAL_20261030_ACTUAL_REARM.json'
 $whitelist=@('deployment_r1/actual_prefix_rearm_r2/obj')
 $archive=Get-Content -Encoding UTF8 -Raw -LiteralPath (Join-Path $repo 'evidence/C10_ACTUAL_PREFIX_REARM_20261030/ARCHIVE.json') | ConvertFrom-Json
 if($archive.status -ne 'PASS_ARCHIVE_IDENTITY_CHECK_NOT_NEW_SIMULATION'){throw 'Rearm evidence not archived'}
 foreach($entry in $archive.archived_sha256.PSObject.Properties){
  if((Get-FileHash -LiteralPath $entry.Name -Algorithm SHA256).Hash.ToLower() -ne $entry.Value){throw 'Archived evidence changed'}
 }
}
if($FatFsActualOp0){
 $report=Join-Path $repo 'evidence/EXPERIMENT_CLEANUP_REPORT_20261030_FATFS_OP0.json'
 $journal=Join-Path $repo 'evidence/EXPERIMENT_CLEANUP_PREREMOVAL_20261030_FATFS_OP0.json'
 $whitelist=@('deployment_r1/fatfs_actual_op0_r2/obj')
 $archive=Get-Content -Encoding UTF8 -Raw -LiteralPath (Join-Path $repo 'evidence/C10_FATFS_ACTUAL_OP0_20261030/RESULT.json') | ConvertFrom-Json
 if($archive.status -ne 'PASS_CPU_FATFS_NATIVE_SD_DDR_ACTUAL_OP0_WITH_NEGATIVES'){throw 'FatFs actual-op evidence not archived'}
 foreach($entry in $archive.archived_sha256.PSObject.Properties){
  if((Get-FileHash -LiteralPath $entry.Name -Algorithm SHA256).Hash.ToLower() -ne $entry.Value){throw 'Archived evidence changed'}
 }
}
if($FoldedFull74){
 $report=Join-Path $repo 'evidence/EXPERIMENT_CLEANUP_REPORT_20261030_FOLDED_FULL74.json'
 $journal=Join-Path $repo 'evidence/EXPERIMENT_CLEANUP_PREREMOVAL_20261030_FOLDED_FULL74.json'
 $whitelist=@('folded_mac_feedback_r1/full74_local_retirement_r5/obj')
 $gate=Get-Content -Encoding UTF8 -Raw -LiteralPath (Join-Path $root 'folded_mac_feedback_r1/FULL74_GATE.json') | ConvertFrom-Json
 $resultPath=Join-Path $root 'folded_mac_feedback_r1/full74_local_retirement_r5/RESULT.json'
 if($gate.status -ne 'PASS_NEW_FULL74_GOLDEN' -or
    (Get-FileHash -LiteralPath $resultPath -Algorithm SHA256).Hash.ToLower() -ne $gate.result_sha256){throw 'Full74 gate identity'}
 $result=Get-Content -Encoding UTF8 -Raw -LiteralPath $resultPath | ConvertFrom-Json
 if($result.status -ne 'PASS_NEW_FULL74_GOLDEN'){throw 'Full74 not complete'}
 foreach($pair in @(
  @('evidence/C10_FOLDED_LOCAL_RETIREMENT_20261030/FULL74_RESULT.json',$gate.result_sha256),
  @('evidence/C10_FOLDED_LOCAL_RETIREMENT_20261030/full74_run.log',$result.run.log_sha256),
  @('evidence/C10_FOLDED_LOCAL_RETIREMENT_20261030/full74_PREPARED.json',$result.manifest_sha256))){
  if((Get-FileHash -LiteralPath (Join-Path $repo $pair[0]) -Algorithm SHA256).Hash.ToLower() -ne $pair[1]){throw 'Full74 archive identity'}
 }
}
if($PayloadCrc){
 $report=Join-Path $repo 'evidence/EXPERIMENT_CLEANUP_REPORT_20261030_PAYLOAD_CRC.json'
 $journal=Join-Path $repo 'evidence/EXPERIMENT_CLEANUP_PREREMOVAL_20261030_PAYLOAD_CRC.json'
 $whitelist=@('deployment_r1/payload_crc_r1/freertos')
 $archive=Get-Content -Encoding UTF8 -Raw -LiteralPath (Join-Path $repo 'evidence/C10_PAYLOAD_CRC_20261030/RESULT.json') | ConvertFrom-Json
 if($archive.status -ne 'PASS_CPU_CRC_OPTIMIZATION_NOT_FULL_MODEL_SD'){throw 'CPU CRC qualification missing'}
 foreach($entry in $archive.evidence_sha256.PSObject.Properties){
  if((Get-FileHash -LiteralPath (Join-Path $repo ('evidence/C10_PAYLOAD_CRC_20261030/'+$entry.Name)) -Algorithm SHA256).Hash.ToLower() -ne $entry.Value){throw 'CRC archive identity mismatch'}
 }
}
if($NativeModelCard){
 $report=Join-Path $repo 'evidence/EXPERIMENT_CLEANUP_REPORT_20261030_NATIVE_CARD.json'
 $journal=Join-Path $repo 'evidence/EXPERIMENT_CLEANUP_PREREMOVAL_20261030_NATIVE_CARD.json'
 $whitelist=@('deployment_r1/native_full_card_r1','deployment_r1/native_full_card_r2',
              'deployment_r1/native_full_card_r3','deployment_r1/native_full_card_r4','deployment_r1/native_full_card_r5')
 $archive=Get-Content -Encoding UTF8 -Raw -LiteralPath (Join-Path $repo 'evidence/C10_NATIVE_MODEL_CARD_20261030/RESULT.json') | ConvertFrom-Json
 if($archive.status -ne 'PASS_REAL_CPU_NATIVE_SD_FULL_MODEL_FILE_TWO_WINDOWS_WITH_NEGATIVES'){throw 'Native card suite not archived'}
 foreach($entry in $archive.evidence_sha256.PSObject.Properties){
  if((Get-FileHash -LiteralPath (Join-Path $repo ('evidence/C10_NATIVE_MODEL_CARD_20261030/'+$entry.Name)) -Algorithm SHA256).Hash.ToLower() -ne $entry.Value){throw 'Native card archive identity mismatch'}
 }
}
if($SegmentWindow){
 $report=Join-Path $repo 'evidence/EXPERIMENT_CLEANUP_REPORT_20261030_SEGMENT_WINDOW.json'
 $journal=Join-Path $repo 'evidence/EXPERIMENT_CLEANUP_PREREMOVAL_20261030_SEGMENT_WINDOW.json'
 $whitelist=@('deployment_r1/segment_window_r1/freertos')
 $archive=Get-Content -Encoding UTF8 -Raw -LiteralPath (Join-Path $repo 'evidence/C10_SEGMENT_WINDOW_20261030/RESULT.json') | ConvertFrom-Json
 if($archive.status -ne 'PASS_CPU_SD_ORIGINAL_ADDRESS_DATA_ZERO_WINDOW_WITH_NEGATIVES'){throw 'Segment window suite not archived'}
 foreach($entry in $archive.evidence_sha256.PSObject.Properties){
  if((Get-FileHash -LiteralPath (Join-Path $repo ('evidence/C10_SEGMENT_WINDOW_20261030/'+$entry.Name)) -Algorithm SHA256).Hash.ToLower() -ne $entry.Value){throw 'Segment archive identity mismatch'}
 }
}
if($ModelLifecycle){
 $report=Join-Path $repo 'evidence/EXPERIMENT_CLEANUP_REPORT_20261030_MODEL_LIFECYCLE.json'
 $journal=Join-Path $repo 'evidence/EXPERIMENT_CLEANUP_PREREMOVAL_20261030_MODEL_LIFECYCLE.json'
 $whitelist=@('deployment_r1/model_lifecycle_r1/freertos')
 $archive=Get-Content -Encoding UTF8 -Raw -LiteralPath (Join-Path $repo 'evidence/C10_MODEL_LIFECYCLE_20261030/RESULT.json') | ConvertFrom-Json
 if($archive.status -ne 'PASS_MODEL_PARTS_REAL_FATFS_HOST_AND_FREERTOS_BUILD_ONLY'){throw 'Model lifecycle suite not archived'}
 foreach($entry in $archive.evidence_sha256.PSObject.Properties){
  if((Get-FileHash -LiteralPath (Join-Path $repo ('evidence/C10_MODEL_LIFECYCLE_20261030/'+$entry.Name)) -Algorithm SHA256).Hash.ToLower() -ne $entry.Value){throw 'Model lifecycle archive identity mismatch'}
 }
}
if(Test-Path -LiteralPath $report){throw 'Completed selected cleanup is immutable'}
$protected=New-Object Collections.Generic.List[object]
$retained=@('deployment_r1/frame_rearm_r1/RESULT.json','deployment_r1/frame_rearm_r1/verilator/obj/sim',
 'folded_mac_feedback_r1/DIRECTED.json','folded_mac_feedback_r1/SYNTHESIS.json',
 'folded_mac_feedback_r1/directed_r3/verilator/obj/sim','folded_mac_feedback_r1/directed_r3/INPUTS.json')
if($ActualPrefixRearm){
 $retained=@('deployment_r1/actual_prefix_rearm_r2/RESULT.json',
             'deployment_r1/actual_prefix_rearm_r2/PREPARED.json',
             'deployment_r1/actual_prefix_rearm_r2/compile.json',
             'deployment_r1/actual_prefix_rearm_r2/obj/sim',
             'deployment_r1/actual_prefix_rearm_r2/boot.memh',
             'deployment_r1/actual_prefix_rearm_r2/app.memh',
             'deployment_r1/actual_prefix_rearm_r1/obj/Vtb_graph74__ALL.a',
             'deployment_r1/actual_prefix_rearm_r1/observe_first')
}
if($FatFsActualOp0){
 $retained=@('deployment_r1/fatfs_actual_op0_r2/PREPARED.json',
             'deployment_r1/fatfs_actual_op0_r2/compile.json',
             'deployment_r1/fatfs_actual_op0_r2/nominal.json',
             'deployment_r1/fatfs_actual_op0_r2/bresp.json',
             'deployment_r1/fatfs_actual_op0_r2/zero_corrupt.json',
             'deployment_r1/fatfs_actual_op0_r2/obj/sim',
             'deployment_r1/fatfs_actual_op0_r2/private_monitor_failure/sim',
             'deployment_r1/fatfs_actual_op0_r2/boot.memh',
             'deployment_r1/fatfs_actual_op0_r2/app.memh')
}
if($FoldedFull74){
 $retained=@('folded_mac_feedback_r1/FULL74_GATE.json',
  'folded_mac_feedback_r1/full74_local_retirement_r5/RESULT.json',
  'folded_mac_feedback_r1/full74_local_retirement_r5/PREPARED.json',
  'folded_mac_feedback_r1/full74_local_retirement_r5/run.json',
  'folded_mac_feedback_r1/full74_local_retirement_r5/compile.json',
  'folded_mac_feedback_r1/full74_local_retirement_r5/obj/sim',
  'folded_mac_feedback_r1/full74_local_retirement_r5/boot.memh',
  'folded_mac_feedback_r1/full74_local_consumer_r4/obj/Vtb_graph74__ALL.a',
  'folded_mac_feedback_r1/full74_local_consumer_r4/obj/sim',
  'folded_mac_feedback_r1/full74_local_consumer_r4/read_only_timeline/observe')
}
if($PayloadCrc){
 $retained=@('deployment_r1/payload_crc_r1/PREPARED.json','deployment_r1/payload_crc_r1/baseline.json',
  'deployment_r1/payload_crc_r1/candidate.json','deployment_r1/payload_crc_r1/corrupt.json',
  'deployment_r1/payload_crc_r1/expected.bin','deployment_r1/payload_crc_r1/expected.memh',
  'deployment_r1/payload_crc_r1/baseline.c','deployment_r1/payload_crc_r1/candidate.c',
  'deployment_r1/payload_crc_r1/freertos/freertos_demo.elf',
  'deployment_r1/payload_crc_r1/freertos/freertos_demo.app.bin',
  'deployment_r1/payload_crc_r1/freertos/freertos_demo.bin',
  'deployment_r1/payload_crc_r1/freertos/freertos_demo.map',
  'deployment_r1/payload_crc_r1/freertos/C10_FIRMWARE_BUILD_RESULT.json')
}
if($NativeModelCard){
 $retained=@('deployment_r1/native_full_card_r1/fat16.img',
             'deployment_r1/payload_crc_r1/PREPARED.json','deployment_r1/payload_crc_r1/compile.json')
 foreach($revision in @('r1','r2','r3','r4','r5')){
  $directory='deployment_r1/native_full_card_'+$revision
  foreach($name in @('PREPARED.json','firmware.elf','firmware.bin','firmware.map','boot.memh',
                    'sd_file_card_model.sv','tb_model_seek.sv','compile.json','compile.log')){
   $retained+=$directory+'/'+$name
  }
 }
 foreach($case in @('nominal','bresp','corrupt')){
  $retained+='deployment_r1/native_full_card_r5/'+$case+'.log'
  $retained+='deployment_r1/native_full_card_r5/'+$case+'/qualification.done'
  $retained+='deployment_r1/native_full_card_r5/'+$case+'/metrics.json'
 }
}
if($SegmentWindow){
 $retained=@('deployment_r1/segment_window_r1/PREPARED.json',
             'deployment_r1/segment_window_r1/FIRMWARE.json',
             'deployment_r1/segment_window_r1/firmware.elf',
             'deployment_r1/segment_window_r1/firmware.bin',
             'deployment_r1/segment_window_r1/boot.memh',
             'deployment_r1/segment_window_r1/freertos/freertos_demo.elf',
             'deployment_r1/segment_window_r1/freertos/freertos_demo.app.bin',
             'deployment_r1/segment_window_r1/freertos/freertos_demo.bin',
             'deployment_r1/segment_window_r1/freertos/freertos_demo.map',
             'deployment_r1/segment_window_r1/freertos/C10_FIRMWARE_BUILD_RESULT.json',
             'deployment_r1/segment_window_r1/freertos/storage_service.c',
             'deployment_r1/payload_crc_r1/PREPARED.json',
             'deployment_r1/payload_crc_r1/compile.json')
 foreach($case in @('nominal','bresp','zero_corrupt')){
  $retained+='deployment_r1/segment_window_r1/'+$case+'.log'
  $retained+='deployment_r1/segment_window_r1/'+$case+'/qualification.done'
  $retained+='deployment_r1/segment_window_r1/'+$case+'/metrics.json'
 }
}
if($ModelLifecycle){
 $retained=@('deployment_r1/model_lifecycle_r1/PREPARED.json',
             'deployment_r1/model_lifecycle_r1/model_parts',
             'deployment_r1/model_lifecycle_r1/host.json',
             'deployment_r1/model_lifecycle_r1/host.log',
             'deployment_r1/model_lifecycle_r1/unit/run.log',
             'deployment_r1/model_lifecycle_r1/unit/c10_payload_host_test',
             'deployment_r1/model_lifecycle_r1/freertos/freertos_demo.elf',
             'deployment_r1/model_lifecycle_r1/freertos/freertos_demo.app.bin',
             'deployment_r1/model_lifecycle_r1/freertos/freertos_demo.bin',
             'deployment_r1/model_lifecycle_r1/freertos/freertos_demo.map',
             'deployment_r1/model_lifecycle_r1/freertos/C10_FIRMWARE_BUILD_RESULT.json',
             'deployment_r1/model_lifecycle_r1/freertos/storage_service.c')
}
if($RetirementCadence -or $ActualPrefixRearm -or $FatFsActualOp0 -or $FoldedFull74){
 if($RetirementCadence){
 $retained=@('folded_mac_feedback_r1/retirement_protocol_r1/RESULT.json',
             'folded_mac_feedback_r1/retirement_protocol_r1/PREPARED.json',
             'folded_mac_feedback_r1/retirement_protocol_r1/verilator/obj/sim',
             'folded_mac_feedback_r1/retirement_protocol_r1/verilator_r2/obj/sim',
             'folded_mac_feedback_r1/retirement_mirror_r1/RESULT.json',
             'folded_mac_feedback_r1/retirement_mirror_r1/verilator_r2/obj/Vtb_c10_retirement_mirror__ALL.a')
 }
 foreach($relative in $whitelist){
  foreach($item in Get-ChildItem -LiteralPath (Join-Path $root $relative) -File){
   if($item.Extension -in @('.cpp','.h','.mk') -or $item.Name -eq 'Makefile'){
    $retained+=$item.FullName.Substring($root.Length+1)
   }
  }
 }
}
foreach($relative in $retained){
 $path=Join-Path $root $relative
 $item=Get-Item -LiteralPath $path
 $protected.Add([ordered]@{path=$path;bytes=[int64]$item.Length;sha256=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLower()})
}
$processes=@(Get-CimInstance Win32_Process | Where-Object {$_.Name -match 'vsim|vlog|pds_shell|wsl.exe|verilator'} | Select-Object ProcessId,Name,CommandLine)
$inUsePattern=if($ModelLifecycle){'model_lifecycle_r1|run_c10_model_lifecycle.py'}elseif($SegmentWindow){'segment_window_r1|run_c10_segment_window.py'}elseif($NativeModelCard){'native_full_card|run_c10_native_model_card.py'}elseif($PayloadCrc){'payload_crc_r1[/\\]freertos|run_c10_payload_crc.py'}elseif($FoldedFull74){'full74_local_retirement_r5/obj|full74_local_retirement_r5\\obj|run_c10_folded_local_consumer.py'}elseif($FatFsActualOp0){'fatfs_actual_op0_r2'}elseif($ActualPrefixRearm){'actual_prefix_rearm_r2'}elseif($RetirementCadence){'retirement_protocol_r1'}else{'frame_rearm_r1|directed_r3'}
if($processes | Where-Object {$_.CommandLine -match $inUsePattern}){throw 'Selected completed prototype is in use'}
$rows=New-Object Collections.Generic.List[object]
foreach($relative in $whitelist){
 $path=[IO.Path]::GetFullPath((Join-Path $root $relative))
 if(!$path.StartsWith($root+'\',[StringComparison]::OrdinalIgnoreCase)){throw 'Outside experiment root'}
 $ancestor=$path
 while($ancestor){
  if((Get-Item -LiteralPath $ancestor -Force).Attributes -band [IO.FileAttributes]::ReparsePoint){throw "Linked ancestor: $ancestor"}
  $parent=Split-Path $ancestor -Parent
  if($parent -eq $ancestor){break}
  $ancestor=$parent
 }
 $queue=New-Object 'Collections.Generic.Queue[string]';$queue.Enqueue($path)
 while($queue.Count){
  foreach($item in Get-ChildItem -LiteralPath $queue.Dequeue() -Force){
   if($item.Attributes -band [IO.FileAttributes]::ReparsePoint){
    if(($PayloadCrc -or $SegmentWindow -or $ModelLifecycle) -and !$item.PSIsContainer -and $item.Name -in @('riscv-none-elf-gcc.exe','riscv-none-elf-objcopy.exe')){continue}
    throw "Linked descendant: $($item.FullName)"
   }
   if($item.PSIsContainer){if(!$NativeModelCard){$queue.Enqueue($item.FullName)};continue}
   if($NativeModelCard -and $item.Name -notin @('start.o','main.o')){continue}
   if($item.Extension -notin @('.o','.a','.d','.gch')){continue}
   $handle=[IO.File]::Open($item.FullName,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::None);$handle.Dispose()
   $rows.Add([ordered]@{path=$item.FullName;bytes=[int64]$item.Length;sha256=(Get-FileHash -LiteralPath $item.FullName -Algorithm SHA256).Hash.ToLower();removed=$false})
  }
 }
}
$fuser=New-Object Collections.Generic.List[object]
$linux=@($rows | ForEach-Object {'/mnt/a/'+$_.path.Substring(3).Replace('\','/')})
for($offset=0;$offset -lt $linux.Count;$offset+=64){
 $chunk=@($linux[$offset..([Math]::Min($offset+63,$linux.Count-1))])
 $saved=$ErrorActionPreference
 try{$ErrorActionPreference='Continue';$output=@(& wsl.exe -d Ubuntu-A -- fuser -s -- @chunk 2>&1 | ForEach-Object {"$_"});$code=$LASTEXITCODE}
 finally{$ErrorActionPreference=$saved}
 $fuser.Add([ordered]@{offset=$offset;files=$chunk.Count;exit_code=$code;output=$output})
 if($code -ne 1){throw 'WSL did not confirm all selected files unused'}
}
$bytes=[int64]0;foreach($row in $rows){$bytes+=$row.bytes}
$snapshot=[ordered]@{status='AUDITED_NOT_DELETED';whitelist=$whitelist;source_commit=(git -C $repo rev-parse HEAD);
 cleanup_script_sha256=(Get-FileHash -LiteralPath $PSCommandPath -Algorithm SHA256).Hash.ToLower();
 planned_files=$rows.Count;planned_bytes=$bytes;files=$rows;retained=$protected;processes=$processes;wsl_fuser=$fuser;
 free_before=@(Get-Volume -DriveLetter A,C,D | Select-Object DriveLetter,SizeRemaining);
 reproduce='Exact selected experiment command arrays and source SHA remain in RESULT/PREPARED and compile.json. Generated C++, Makefiles, linked sim, inputs and all pass/fail logs remain. Failed models and read-only observer archives are excluded.';
 protected_scope=@('Running full74 and every dependency untouched','All PDS VM/ADF/SNR/CGS/constraints/INIT','All pass/fail source and logs','Golden/V1/CPU175/main/Git/Codex/board')}
if(!$Execute){[pscustomobject]$snapshot | Select-Object planned_files,planned_bytes,whitelist | ConvertTo-Json;exit}
if(Test-Path -LiteralPath $journal){throw 'Existing preremoval journal must be audited'}
$utf8=New-Object Text.UTF8Encoding($false)
[IO.File]::WriteAllText($journal,($snapshot | ConvertTo-Json -Depth 12),$utf8)
$count=0;$removed=[int64]0
foreach($row in $rows){
 if((Get-FileHash -LiteralPath $row.path -Algorithm SHA256).Hash.ToLower() -ne $row.sha256){throw 'File changed after audit'}
 Remove-Item -LiteralPath $row.path
 if(Test-Path -LiteralPath $row.path){throw 'Removal not confirmed'}
 $row.removed=$true;$count++;$removed+=$row.bytes
}
foreach($row in $protected){if((Get-FileHash -LiteralPath $row.path -Algorithm SHA256).Hash.ToLower() -ne $row.sha256){throw 'Retained evidence changed'}}
if($count -ne $rows.Count -or $removed -ne $bytes){throw 'Count/byte accounting mismatch'}
$snapshot.status='PASS_WHITELIST_COUNTS_BYTES_ABSENCE_AND_RETAINED_SHA'
$snapshot.removed_files=$count;$snapshot.removed_file_bytes=$removed
$snapshot.free_after=@(Get-Volume -DriveLetter A,C,D | Select-Object DriveLetter,SizeRemaining)
$snapshot.space_note='Exact logical removed lengths; volume deltas also include unrelated ongoing writes and are not equated.'
[IO.File]::WriteAllText($report,($snapshot | ConvertTo-Json -Depth 12),$utf8)
[pscustomobject]$snapshot | Select-Object status,removed_files,removed_file_bytes | ConvertTo-Json
