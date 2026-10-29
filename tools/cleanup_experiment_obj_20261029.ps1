$ErrorActionPreference = 'Stop'

$root = (Get-Location).Path
$evidence = Join-Path $root 'evidence'
$reportPath = Join-Path $evidence 'EXPERIMENT_CLEANUP_REPORT_20261029.json'
$priorReport = $null
if (Test-Path $reportPath) {
    try { $priorReport = Get-Content -Raw $reportPath | ConvertFrom-Json }
    catch { $priorReport = $null }
}
$priorRemovedCount = if ($priorReport) { [int]$priorReport.removed_count } else { 0 }
$priorRemovedBytes = if ($priorReport) { [int64]$priorReport.removed_obj_bytes } else { 0 }
$priorFirmwareBytes = if ($priorReport) { [int64]$priorReport.firmware_rebuildable_removed_bytes } else { 0 }
$priorHistorical = if ($priorReport -and $priorReport.historical_removed) {
    @($priorReport.historical_removed)
} else { @() }
$priorFirmware = if ($priorReport -and $priorReport.firmware_rebuildable_removed) {
    @($priorReport.firmware_rebuildable_removed)
} else { @() }
$protectedNames = @(
    'c10_freertos_sim_only_20261029_r4f',
    'c10_freertos_sim_only_20261029_r13',
    'c10_freertos_sim_only_20261029_r17_reuse',
    'c10_freertos_sim_only_20261029_r17_reuse_corrected'
)

$all = Get-ChildItem $evidence -Directory -Filter 'c10_freertos_sim_only_20261029_r*' |
    Sort-Object Name
$removed = @()
$skipped = @()

foreach ($d in $all) {
    $resultFile = Join-Path $d.FullName 'RESULT_CONTINUED.json'
    if (!(Test-Path $resultFile)) {
        $resultFile = Join-Path $d.FullName 'RESULT.json'
    }
    $status = 'NO_RESULT'
    $repro = ''
    if (Test-Path $resultFile) {
        try {
            $result = Get-Content -Raw $resultFile | ConvertFrom-Json
            $status = [string]$result.status
            $repro = [string]$result.reproduction
        } catch {
            $status = 'INVALID_JSON'
        }
    }

    $log = Join-Path $d.FullName 'run.log'
    $logSha = ''
    if (Test-Path $log) {
        try { $logSha = (Get-FileHash $log -Algorithm SHA256).Hash.ToLower() }
        catch { $logSha = 'LOCKED' }
    }
    $sourceHashes = [ordered]@{}
    foreach ($name in @('sources.f', 'tb_graph74_freertos.sv', 'compile.log')) {
        $path = Join-Path $d.FullName $name
        if (Test-Path $path) {
            $sourceHashes[$name] = (Get-FileHash $path -Algorithm SHA256).Hash.ToLower()
        }
    }

    $obj = Join-Path $d.FullName 'obj'
    $before = [int64]0
    $reparse = 0
    if (Test-Path $obj) {
        $before = [int64]((Get-ChildItem $obj -Recurse -File |
            Measure-Object Length -Sum).Sum)
        $reparse = @(
            Get-ChildItem $obj -Recurse -Force |
                Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint }
        ).Count
    }

    $record = [ordered]@{
        name = $d.Name
        status = $status
        result = $resultFile.Substring($root.Length + 1)
        run_log_sha256 = $logSha
        source_hashes = $sourceHashes
        reproduction = $repro
        obj_bytes_before = $before
        reparse_points = $reparse
        protected = ($protectedNames -contains $d.Name)
        action = 'RETAINED_NO_OBJ'
    }

    if ($record.protected) {
        $skipped += [pscustomobject]$record
        continue
    }
    if ($before -gt 0 -and $reparse -eq 0) {
        Remove-Item -LiteralPath $obj -Recurse -Force
        $record.action = 'REMOVED_REBUILDABLE_OBJ'
        $record.obj_bytes_after = 0
        $removed += [pscustomobject]$record
    } else {
        $record.action = if ($before -eq 0) { 'NO_OBJ' } else { 'SKIPPED_REPARSE_OR_UNSAFE' }
        $record.obj_bytes_after = $before
        $skipped += [pscustomobject]$record
    }
}

$firmwareBuild = Join-Path $evidence 'c10_firmware_build_20261029_r17/source/software/freertos_demo/build'
$firmwareRemoved = @()
if (Test-Path $firmwareBuild) {
    $firmwareFiles = @(
        Get-ChildItem $firmwareBuild -Filter '*.o' -File
        Get-ChildItem $firmwareBuild -Filter 'riscv-none-elf-*.exe' -File
    )
    foreach ($file in $firmwareFiles) {
        $firmwareHash = if ($file.Length -eq 0) { 'ZERO_BYTES' } else { (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLower() }
        $firmwareRemoved += [pscustomobject]@{
            path = $file.FullName.Substring($root.Length + 1)
            bytes = [int64]$file.Length
            sha256 = $firmwareHash
        }
        Remove-Item -LiteralPath $file.FullName -Force
    }
}

$removedBytes = [int64](($removed | Measure-Object obj_bytes_before -Sum).Sum)
$firmwareRemovedBytes = [int64](($firmwareRemoved | Measure-Object bytes -Sum).Sum)
$firmwareRebuildableBytes = $priorFirmwareBytes + $firmwareRemovedBytes
$report = [ordered]@{
    report = 'EXPERIMENT_CLEANUP_REPORT'
    updated_at = (Get-Date).ToString('o')
    worktree = $root
    policy = 'Whitelist-only; retain logs, RESULT, source/input hashes and protected r4f/r13/r17; no git clean or broad archive deletion'
    removed_count = $priorRemovedCount + $removed.Count
    skipped_count = $skipped.Count
    removed_obj_bytes = $priorRemovedBytes + $removedBytes
    removed_obj_gib = [math]::Round(($priorRemovedBytes + $removedBytes) / 1GB, 3)
    historical_removed = @($priorHistorical + $removed)
    firmware_rebuildable_removed = @($priorFirmware + $firmwareRemoved)
    firmware_rebuildable_removed_bytes = $firmwareRebuildableBytes
    protected_paths = @(
        'evidence/c10_freertos_sim_only_20261029_r4f',
        'evidence/c10_freertos_sim_only_20261029_r13',
        'evidence/c10_freertos_sim_only_20261029_r17_reuse_corrected',
        'evidence/c10_firmware_build_20261029_r17',
        'A:/PDS-D750-c10-golden-inputs-20261028',
        'A:/PDS-D750-lab-20261020/real175-seed2-decon0-route-h20-10'
    )
    removed = $removed
    latest_run = [ordered]@{
        removed_count = $removed.Count
        skipped_count = $skipped.Count
        obj_bytes = $removedBytes
        firmware_rebuildable_removed_bytes = $firmwareRemovedBytes
    }
    skipped = $skipped
    notes = @(
        'r4f was not modified',
        'r13 obj/sim was retained because r17 reuse depends on it',
        'r2/r3/r4b/r4c/r4d/r4e logs and results were retained',
        'no P&R, bitstream, board or protected CPU175 files were deleted'
    )
}

$json = $report | ConvertTo-Json -Depth 12
[IO.File]::WriteAllText(
    $reportPath,
    $json,
    [Text.UTF8Encoding]::new($false)
)
Write-Output "removed=$($removed.Count) skipped=$($skipped.Count) obj_bytes=$removedBytes firmware_bytes=$firmwareRemovedBytes gib=$([math]::Round(($removedBytes + $firmwareRemovedBytes) / 1GB, 3))"
