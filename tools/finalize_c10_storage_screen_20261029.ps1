param([switch]$RecoverCompletedRemoval)
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
if ((git -C $repo branch --show-current) -ne 'feat/d750-soc-p125-c10-integration') { throw 'Wrong branch' }
$upper = 'A:\PDS-D750-p125-c10-uppersppf-lut16-20261029'
$join = 'A:\PDS-D750-p125-c10-join72-20261029'
$exp = 'A:\PDS-D750-p125-c10-integration-20261028\experiments'
$archive = Join-Path $exp 'screen-20261029-rebuild-sources'
$reportPath = Join-Path $repo 'evidence\EXPERIMENT_CLEANUP_REPORT_20261029_STORAGE.json'
if (Test-Path $reportPath) { throw 'Refusing to overwrite a completed cleanup report' }
$utf8 = New-Object Text.UTF8Encoding($false)
function JsonFile($path, $value) {
  [IO.File]::WriteAllText($path, ($value | ConvertTo-Json -Depth 15), $utf8)
}
function NoLinkAncestors([string]$path) {
  $cursor = [IO.Path]::GetFullPath($path)
  while ($cursor) {
    if (Test-Path -LiteralPath $cursor) {
      if ((Get-Item -LiteralPath $cursor -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Linked ancestor: $cursor" }
    }
    $parent = Split-Path $cursor -Parent
    if ($parent -eq $cursor) { break }
    $cursor = $parent
  }
}
function SafeTree([string]$path) {
  NoLinkAncestors $path
  $queue = New-Object 'Collections.Generic.Queue[string]'
  $queue.Enqueue($path)
  while ($queue.Count) {
    foreach ($item in Get-ChildItem -LiteralPath $queue.Dequeue() -Force) {
      if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Linked child: $($item.FullName)" }
      $item
      if ($item.PSIsContainer) { $queue.Enqueue($item.FullName) }
    }
  }
}
$copies = New-Object Collections.Generic.List[object]
function CopyVerified([string]$source, [string]$target) {
  NoLinkAncestors $source
  NoLinkAncestors $target
  New-Item -ItemType Directory -Force -Path (Split-Path $target -Parent) | Out-Null
  Copy-Item -LiteralPath $source -Destination $target
  $hash = (Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash.ToLower()
  if ((Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash.ToLower() -ne $hash) { throw 'Archive hash mismatch' }
  $copies.Add([ordered]@{source=$source; archive=$target; sha256=$hash; bytes=(Get-Item -LiteralPath $source).Length})
}
$before = @(Get-PSDrive A,C,D | Select-Object Name,Free)
$head = git -C $repo rev-parse HEAD
New-Item -ItemType Directory -Force -Path $archive | Out-Null
$ErrorActionPreference = 'Continue'
$psText = (& wsl.exe -d Ubuntu-A --exec ps -eo pid,comm,args 2>$null) -join "`n"
$psExit = $LASTEXITCODE
$ErrorActionPreference = 'Stop'
if ($psExit) { throw 'Cannot check WSL processes' }
[IO.File]::WriteAllText((Join-Path $archive 'wsl_processes_before.txt'), $psText, $utf8)
if ($psText -match '(?m)^\s*\d+\s+(sim|verilator_bin|cc1plus|make)\s') { throw 'Simulation/build still active; inspect process evidence before cleanup' }

# Compact evidence goes into Git; original netlists/databases remain local.
foreach ($mode in @('baseline','lut16')) {
  $dst = Join-Path $repo "evidence\C10_UPPER_SPPF_SCREEN_20261029\$mode"
  foreach ($name in @('edge_trace.log','compile.log','run.log','model_source.sv','RUN_RESULT.json')) {
    CopyVerified (Join-Path $upper "oracle-$mode-trace\$name") (Join-Path $dst "modelsim\$name")
  }
  foreach ($name in @('run.tcl','pds.log','RUN_RESULT.json')) {
    CopyVerified (Join-Path $upper "pds-$mode\$name") (Join-Path $dst "pds\$name")
  }
  $synth = Join-Path $upper "pds-$mode\prj_tasks\syn_1\synthesize"
  foreach ($name in @('p125_upper_sppf_storage_pool.snr','apm_drm_hrm_lutram_utilization.log')) {
    CopyVerified (Join-Path $synth $name) (Join-Path $dst "pds\$name")
  }
}
foreach ($name in @('p125_upper_sppf_storage_pool_lut16.sv','tb_upper_sppf_storage_lut16.sv','run_base2.log','run6.log')) {
  CopyVerified (Join-Path $upper $name) (Join-Path $repo "evidence\C10_UPPER_SPPF_SCREEN_20261029\inputs\$name")
}
foreach ($name in @('compile.log','run.log','RUN_RESULT.json','edge_trace.log')) {
  CopyVerified (Join-Path $upper "verilator-baseline-nodfg\$name") (Join-Path $repo "evidence\C10_UPPER_SPPF_SCREEN_20261029\verilator-nodfg\$name")
}
foreach ($name in @('compile.log','run.log')) {
  CopyVerified (Join-Path $upper "minimal\$name") (Join-Path $repo "evidence\C10_UPPER_SPPF_SCREEN_20261029\minimal\$name")
}
foreach ($name in @('RESULT.json','nominal.log','bresp_error.log','corrupt_readback.log','compile.log','metrics.json','feature_2k.memh')) {
  CopyVerified (Join-Path $exp "sd_axi_ddr_r3\$name") (Join-Path $repo "evidence\C10_SD_AXI_DDR_20261029\$name")
}
foreach ($name in @('p125_graph74_job.sv','p125_stream_fifo.sv','tb_p125_join_write_batch.sv')) {
  CopyVerified (Join-Path $join $name) (Join-Path $repo "evidence\C10_JOIN72_SCREEN_20261029\inputs\$name")
}
foreach ($name in @('RESULT.json','run.log','compile.log','sources.f')) {
  CopyVerified (Join-Path $join "full74\$name") (Join-Path $repo "evidence\C10_JOIN72_SCREEN_20261029\full74\$name")
}
$relocated = @()
foreach ($name in @('run_baseline.pds','run_join72.pds')) {
  $source = Join-Path $repo $name
  if (!(Test-Path $source)) {
    $target = Join-Path $join "archived-root-projects\$name"
    if ($RecoverCompletedRemoval -and (Test-Path $target)) {
      $relocated += [ordered]@{source=$source; archive=$target; sha256=(Get-FileHash $target).Hash.ToLower(); status='RECOVERED_VERIFIED_ARCHIVE'}
    }
    continue
  }
  $tracked = git -C $repo ls-files -- $name
  if ($tracked) { throw 'Refusing to remove tracked project' }
  [xml]$project = [IO.File]::ReadAllText($source)
  if (!$project.project) { throw 'Unexpected PDS XML' }
  $target = Join-Path $join "archived-root-projects\$name"
  CopyVerified $source $target
  Remove-Item -LiteralPath $source
  $relocated += [ordered]@{source=$source; archive=$target; sha256=(Get-FileHash $target).Hash.ToLower()}
}

$targets = @('obj','obj2','sd_obj','sd_obj3','sd_obj4','sd_obj5','sd_obj6','sd_test_obj','full74\obj') | ForEach-Object { Join-Path $join $_ }
$targets += @('obj','objbase','verilator-baseline-o0\obj','verilator-baseline-nodfg\obj','minimal\obj') | ForEach-Object { Join-Path $upper $_ }
$targets += @('sd_axi_ddr_r1\obj','sd_axi_ddr_r2\obj','sd_axi_ddr_r3\obj') | ForEach-Object { Join-Path $exp $_ }
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$removed = @()
$counter = 0
foreach ($target in $targets) {
  $full = [IO.Path]::GetFullPath($target)
  $zipPath = Join-Path $archive ("generated-$counter.zip")
  if (!(Test-Path -LiteralPath $full)) {
    if ($RecoverCompletedRemoval -and (Test-Path -LiteralPath $zipPath)) {
      $zip = [IO.Compression.ZipFile]::OpenRead($zipPath)
      $saved = @()
      try {
        foreach ($entry in $zip.Entries) {
          $stream = $entry.Open(); $algorithm = [Security.Cryptography.SHA256]::Create()
          try { $hash = [BitConverter]::ToString($algorithm.ComputeHash($stream)).Replace('-','').ToLower() }
          finally { $stream.Dispose(); $algorithm.Dispose() }
          $saved += [ordered]@{path=$entry.FullName; sha256=$hash; bytes=$entry.Length}
        }
      } finally { $zip.Dispose() }
      $removed += [ordered]@{path=$full; bytes_before=$null; bytes_after=0; generated_archive=$zipPath;
        generated_archive_sha256=(Get-FileHash $zipPath).Hash.ToLower(); archive_bytes=(Get-Item $zipPath).Length;
        saved_generated_inputs=$saved; deleted_files=$null;
        audit_status='REMOVAL_CONFIRMED_BYTE_INVENTORY_UNAVAILABLE_AFTER_SUMMARY_SCRIPT_ERROR'}
      $counter++
    }
    continue
  }
  if ($RecoverCompletedRemoval) { throw 'Recovery mode performs no new deletions' }
  if ($full -notin $targets -or $full -match 'r13|r17|CPU-work|real175|soc125-hdmi180') { throw 'Out-of-scope deletion' }
  $items = @(SafeTree $full)
  $files = @($items | Where-Object { !$_.PSIsContainer })
  if (Test-Path $zipPath) { throw 'Archive already exists' }
  $zip = [IO.Compression.ZipFile]::Open($zipPath, [IO.Compression.ZipArchiveMode]::Create)
  $saved = @()
  try {
    foreach ($file in $files | Where-Object { $_.Extension -in @('.cpp','.h','.mk','.dat','.json','.f','.txt','.log','.v','.sv') }) {
      $rel = $file.FullName.Substring($full.Length+1).Replace('\','/')
      [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $file.FullName, $rel) | Out-Null
      $saved += [ordered]@{path=$rel; sha256=(Get-FileHash -LiteralPath $file.FullName).Hash.ToLower()}
    }
  } finally { $zip.Dispose() }
  if (!$saved.Count) { throw "No recoverable generated sources in $full" }
  $check = [IO.Compression.ZipFile]::OpenRead($zipPath)
  try {
    foreach ($entry in $saved) {
      $stream = $check.GetEntry($entry.path).Open()
      $algorithm = [Security.Cryptography.SHA256]::Create()
      try { $hash = [BitConverter]::ToString($algorithm.ComputeHash($stream)).Replace('-','').ToLower() }
      finally { $stream.Dispose(); $algorithm.Dispose() }
      if ($hash -ne $entry.sha256) { throw 'Generated-source archive mismatch' }
    }
  } finally { $check.Dispose() }
  $bytes = [int64](($files | Measure-Object Length -Sum).Sum)
  $record = [ordered]@{path=$full; bytes_before=$bytes; bytes_after=0; generated_archive=$zipPath;
    generated_archive_sha256=(Get-FileHash $zipPath).Hash.ToLower(); archive_bytes=(Get-Item $zipPath).Length;
    saved_generated_inputs=$saved; deleted_files=@($files | ForEach-Object { [ordered]@{path=$_.FullName; bytes=$_.Length} });
    reproduction='Original compile.log or archived __verFiles.dat command; generated C++/headers/Makefile archived for overwritten diagnostic source variants'}
  JsonFile (Join-Path $archive "removal-$counter.json") $record
  # Whole tree and every ancestor were checked before this bounded removal.
  Remove-Item -LiteralPath $full -Recurse
  if (Test-Path -LiteralPath $full) { throw "Incomplete removal: $full" }
  $removed += $record
  $counter++
}
$deletedBytes = [int64](($removed | ForEach-Object { $_.bytes_before } | Measure-Object -Sum).Sum)
$archiveBytes = [int64](($removed | ForEach-Object { $_.archive_bytes } | Measure-Object -Sum).Sum)
$auditComplete = ![bool]$RecoverCompletedRemoval
$report = [ordered]@{report='EXPERIMENT_CLEANUP_REPORT'; updated_at=(Get-Date).ToString('o'); base_commit=$head;
  status=if($auditComplete){'COMPLETED_WHITELIST_STORAGE_SCREEN_CACHE_CLEANUP'}else{'REMOVAL_CONFIRMED_SIZE_AUDIT_INCOMPLETE'}; removed_count=$removed.Count;
  deleted_file_count=if($auditComplete){@($removed | ForEach-Object {$_.deleted_files}).Count}else{$null};
  removed_obj_bytes=if($auditComplete){$deletedBytes}else{$null};
  recovery_archives_bytes=$archiveBytes; net_cache_file_bytes_released=if($auditComplete){$deletedBytes-$archiveBytes}else{$null};
  audit_complete=$auditComplete;
  audit_note=if($auditComplete){'Before-removal inventory journaled per directory'}else{'The first finalizer removed 17 checked caches after verifying recovery ZIPs, then Measure-Object failed on OrderedDictionary keys. Per-file sizes were only in that exited process. Paths/ZIP/source evidence recovered; bytes and deleted-file counts intentionally unknown. No rerun of EDA or invented totals. Future removals journal inventories BEFORE deletion.'};
  removed=$removed; relocated=$relocated; copied_evidence=$copies; disk_free_observation_start=$before;
  disk_free_after=@(Get-PSDrive A,C,D | Select-Object Name,Free);
  retained=@('All original logs/input/GOLDEN data','PDS synthesis netlists/ADF/SNR/utilization','ModelSim comparison libraries and traces',
    'V1 and CPU175 physical evidence','r13 executable used by frozen r17 Full74','All Git/Codex history','All protected and unknown-dependency projects');
  policy='Exact whitelist, process check, ancestor and child reparse-point rejection, SHA-verified recovery ZIP and evidence before removal; no whole-drive search, P&R or board access'}
JsonFile $reportPath $report
JsonFile (Join-Path $repo 'evidence\C10_UPPER_SPPF_SCREEN_20261029\ARCHIVE_MANIFEST.json') $copies
Write-Output "removed_dirs=$($removed.Count) recovery_zip_bytes=$archiveBytes size_audit_complete=$auditComplete"
