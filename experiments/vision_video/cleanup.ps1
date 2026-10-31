param([switch]$Execute, [switch]$ScanoutOnly, [switch]$RearmOnly)
$ErrorActionPreference = 'Stop'
$root = 'A:\PDS-D750-p125-c10-integration-20261028\experiments\vision_video_r1'
$repo = 'A:\PDS-D750-175-camera-touch'
$report = Join-Path $repo 'evidence\C10_VIDEO_DDR_20261031\EXPERIMENT_CLEANUP_REPORT.json'
$names = @('modelsim_r2','lease_modelsim_r2','osd_modelsim_r1','w0_modelsim_r2','pipeline_modelsim_r1',
           'readout_modelsim_r1')
if ($ScanoutOnly) {
    $names = @('scanout_modelsim_r1')
    $report = Join-Path $repo 'evidence\C10_VIDEO_DDR_20261031\EXPERIMENT_CLEANUP_REPORT_SCANOUT.json'
}
if ($RearmOnly) {
    if ($ScanoutOnly) { throw 'Choose one explicit cleanup whitelist' }
    $names = @('rearm_idle_modelsim_r1','rearm_idle_modelsim_r2','rearm_idle_modelsim_r3')
    $report = Join-Path $repo 'evidence\C10_VIDEO_DDR_20261031\EXPERIMENT_CLEANUP_REPORT_REARM.json'
}
if ($Execute -and (Test-Path -LiteralPath $report) -and
    (Get-Content -LiteralPath $report -Raw | ConvertFrom-Json).status -eq 'COMPLETED_WHITELIST_FILE_CLEANUP') {
    throw 'Completed cleanup report is immutable; do not overwrite its deletion ledger'
}
if (Get-CimInstance Win32_Process | Where-Object { $_.Name -match '^vsim' }) {
    throw 'ModelSim process still active; no cache cleanup'
}
$before = @{}
foreach ($drive in @('A','C','D')) { $before[$drive] = (Get-PSDrive $drive).Free }
$files = @()
$proof = @()
foreach ($name in $names) {
    $folder = Join-Path $root $name
    $library = [IO.Path]::GetFullPath((Join-Path $folder 'work'))
    if (!(Test-Path -LiteralPath $library)) { continue }
    if (!$library.StartsWith($root + '\', [StringComparison]::OrdinalIgnoreCase) -or
        [IO.Path]::GetFileName($library) -ne 'work') { throw 'Whitelist path escaped root' }
    $ancestor = Get-Item -LiteralPath $library
    while ($null -ne $ancestor) {
        if ($ancestor.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Linked ancestor rejected' }
        $ancestor = $ancestor.Parent
    }
    $evidenceFiles = @('compile.json','compile.log','run.json','run.log','RESULT.json','qualification.done')
    if ($RearmOnly) {
        $evidenceFiles = @('library.json','library.log','compile.json','compile.log','execute.json','execute.log','tb_rearm_idle.sv','run.do')
        if (Test-Path -LiteralPath (Join-Path $folder 'qualification.done')) { $evidenceFiles += 'qualification.done' }
    }
    foreach ($entry in $evidenceFiles) {
        $path = Join-Path $folder $entry
        if (!(Test-Path -LiteralPath $path)) { throw "Missing retained evidence: $path" }
        $proof += @{path=$path;sha256=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()}
    }
    if ($RearmOnly) {
        $version = [int]$name.Substring($name.Length-1)
        $terminalName = if ($version -eq 1) { 'REARM_IDLE_MODELSIM.json' } else { "REARM_IDLE_MODELSIM_r$version.json" }
        $terminalPath = Join-Path $repo ('evidence\C10_VIDEO_DDR_20261031\' + $terminalName)
        $terminal = Get-Content -LiteralPath $terminalPath -Raw | ConvertFrom-Json
        if ($terminal.status -notlike 'PASS*' -and $terminal.status -notlike 'FAIL*') { throw 'Rearm test not terminal' }
        foreach ($record in $terminal.source_sha256.PSObject.Properties) {
            if ((Get-FileHash -LiteralPath $record.Name -Algorithm SHA256).Hash.ToLowerInvariant() -ne $record.Value) {
                throw 'Rearm source no longer matches terminal evidence'
            }
        }
        if ($terminal.steps.Count -ne 3) { throw 'Incomplete ModelSim terminal ledger' }
        $stepNames = @('library','compile','execute')
        for ($index=0; $index -lt 3; $index++) {
            $log = Join-Path $folder ($stepNames[$index] + '.log')
            if ((Get-FileHash -LiteralPath $log -Algorithm SHA256).Hash.ToLowerInvariant() -ne $terminal.steps[$index].log_sha256) {
                throw 'Rearm terminal log changed'
            }
        }
        $proof += @{path=$terminalPath;sha256=(Get-FileHash -LiteralPath $terminalPath -Algorithm SHA256).Hash.ToLowerInvariant()}
    } else {
        if ((Get-Content -LiteralPath (Join-Path $folder 'run.json') -Raw | ConvertFrom-Json).exit_code -ne 0 -or
            (Get-Content -LiteralPath (Join-Path $folder 'RESULT.json') -Raw | ConvertFrom-Json).status -notlike 'PASS*') {
            throw 'Only finished PASS work libraries are eligible'
        }
    }
    $stack = New-Object 'Collections.Generic.Stack[string]'
    $stack.Push($library)
    while ($stack.Count -gt 0) {
        $dir = $stack.Pop()
        foreach ($item in Get-ChildItem -LiteralPath $dir -Force) {
            if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Linked descendant rejected' }
            if ($item.PSIsContainer) { $stack.Push($item.FullName); continue }
            if ($item.Attributes -band [IO.FileAttributes]::ReadOnly) { throw 'Readonly cache retained' }
            # No running simulator owns any eligible file. Open exclusively too.
            $handle = [IO.File]::Open($item.FullName, 'Open', 'Read', 'None')
            $handle.Dispose()
            $files += @{path=$item.FullName;bytes=$item.Length;
                sha256=(Get-FileHash -LiteralPath $item.FullName -Algorithm SHA256).Hash.ToLowerInvariant()}
        }
    }
}
$removed = @()
if ($Execute) {
    foreach ($file in $files) {
        if ((Get-FileHash -LiteralPath $file.path -Algorithm SHA256).Hash.ToLowerInvariant() -ne $file.sha256) {
            throw 'Cache changed after preflight'
        }
        Remove-Item -LiteralPath $file.path
        if (Test-Path -LiteralPath $file.path) { throw 'Deletion did not complete' }
        $removed += $file
    }
}
foreach ($record in $proof) {
    if ((Get-FileHash -LiteralPath $record.path -Algorithm SHA256).Hash.ToLowerInvariant() -ne $record.sha256) {
        throw 'Retained source/result/log changed'
    }
}
$bytes = [int64]0
foreach ($file in $removed) { $bytes += $file.bytes }
$after = @{}
foreach ($drive in @('A','C','D')) { $after[$drive] = (Get-PSDrive $drive).Free }
$row = @{status=$(if ($Execute) {'COMPLETED_WHITELIST_FILE_CLEANUP'} else {'DRY_RUN_NO_DELETION'});
    root=$root;whitelist=$names;removed_count=$removed.Count;removed=$removed;freed_file_bytes=$bytes;
    candidates=$files.Count;disk_free_before=$before;disk_free_after=$after;retained_proof=$proof;
    retained=@('RC1 all source/ADF/Route/STA','RC2/current CPU joint build and all dependencies',
        'all source/Golden/ROM/firmware/logs/RESULT/SHA','all PDS databases','all Linux obj/cache (retained for reproducibility)',
        'Frozen V1/CPU175/main/worktrees/Git/Codex history');
    note='Only individual files under explicit ended ModelSim work libraries removed. No recursive deletion, no links followed, no force. Empty cache directories remain. File bytes are exact; free-volume delta also reflects concurrent activity.'}
[IO.File]::WriteAllText($report, ($row | ConvertTo-Json -Depth 12), (New-Object Text.UTF8Encoding($false)))
Write-Output "CLEANUP removed=$($removed.Count) freed_bytes=$bytes"
