[CmdletBinding()]
param(
    [ValidateSet('Projects', 'Untracked', 'Caches', 'CachesExtra', 'IgnoredCaches', 'PdsCaches')][string]$Pass = 'Projects',
    [switch]$Execute
)
$ErrorActionPreference = 'Stop'
$repo = [IO.Path]::GetFullPath((Split-Path $PSScriptRoot -Parent))
$archiveRoot = 'A:\PDS-D750-local-archive-20261023'
$evidence = Join-Path $repo 'designs/v0.6.0-d750-175-camera-touch-integration/evidence/soc125_hdmi180_20261023'
$projectNames = @(
    'PDS-D750-pds-scratch-150-fix1-20261022',
    'PDS-D750-pds-scratch-150-fix2-20261022',
    'PDS-D750-pds-scratch-20261022',
    'PDS-D750-pds-scratch-native4lane-20261022',
    'PDS-D750-pds-scratch-nativepacked8-20261022',
    'PDS-D750-pds-scratch-npu4x128-20261022',
    'PDS-D750-pds-scratch-r0off-npu150-20261022',
    'PDS-D750-soc125-accfix-20261022-b4d128',
    'PDS-D750-soc150-accfix-20261022-b4d128',
    'PDS-D750-soc150-bootstage-20261022-b4d128',
    'PDS-D750-soc150-cdc-cell-20261022-r1',
    'PDS-D750-soc150-cdc-dw-20261022-r1',
    'PDS-D750-soc150-cdc-review-20261022-r1',
    'PDS-D750-soc150-cdc-workspace-20261022-r1',
    'PDS-D750-soc150-fifo-fix-20261022-b4d128',
    'PDS-D750-soc150-fifo-fix-20261022-b4d256',
    'PDS-D750-soc150-fifo-fix-20261022-b8d128',
    'PDS-D750-soc150-meminit-20261022',
    'PDS-D750-soc150-meminit-20261022-r1'
)
function Assert-Idle {
    if (@(Get-Process pds_shell,vsim,vlog,vopt -ErrorAction SilentlyContinue).Count) {
        throw 'A PDS/ModelSim process is active; no cleanup performed'
    }
}
function File-Sha([string]$Path) {
    return (Get-FileHash -Algorithm SHA256 -LiteralPath $Path).Hash.ToLowerInvariant()
}
function Assert-NoAlias([string]$Path) {
    $item = Get-Item -LiteralPath $Path -Force
    while ($null -ne $item) {
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            throw "Refusing reparse point or aliased ancestor: $($item.FullName)"
        }
        if ($item -is [IO.FileInfo]) { $item=$item.Directory } else { $item=$item.Parent }
    }
}
function Get-Files([string]$Path) {
    Assert-NoAlias $Path
    $entries = @(Get-ChildItem -LiteralPath $Path -Recurse -Force)
    if (@($entries | Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint }).Count) {
        throw "Reparse point found: $Path"
    }
    return @($entries | Where-Object { -not $_.PSIsContainer })
}
function Save-Archive([string]$Name, [string]$Base, $Files, $Omitted) {
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zipPath = Join-Path $archiveRoot ($Name + '.zip')
    $manifestPath = Join-Path $archiveRoot ($Name + '.files.json')
    if ((Test-Path -LiteralPath $zipPath) -or (Test-Path -LiteralPath $manifestPath)) {
        throw "Archive already exists; do not overwrite: $Name"
    }
    $retained = @()
    $zip = [IO.Compression.ZipFile]::Open($zipPath, [IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($file in $Files) {
            $relative = $file.FullName.Substring($Base.TrimEnd('\').Length + 1).Replace('\','/')
            $hash = File-Sha $file.FullName
            [IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
                $zip, $file.FullName, $relative, [IO.Compression.CompressionLevel]::Optimal) > $null
            $retained += [ordered]@{path=$relative;bytes=$file.Length;sha256=$hash}
        }
    } finally { $zip.Dispose() }
    $zip = [IO.Compression.ZipFile]::OpenRead($zipPath)
    try {
        foreach ($record in $retained) {
            $entry = $zip.GetEntry($record.path)
            if ($null -eq $entry -or $entry.Length -ne $record.bytes) { throw 'Archive length mismatch' }
            $stream = $entry.Open()
            $digest = [Security.Cryptography.SHA256]::Create()
            try { $hash = [BitConverter]::ToString($digest.ComputeHash($stream)).Replace('-','').ToLowerInvariant() }
            finally { $stream.Dispose(); $digest.Dispose() }
            if ($hash -ne $record.sha256) { throw "Archive verification failed: $($record.path)" }
        }
    } finally { $zip.Dispose() }
    [ordered]@{original_root=$Base;retained=$retained;omitted_rebuildable=$Omitted} |
        ConvertTo-Json -Depth 7 | Set-Content -Encoding UTF8 -LiteralPath $manifestPath
    return [ordered]@{
        archive=$zipPath;sha256=(File-Sha $zipPath);archive_bytes=(Get-Item -LiteralPath $zipPath).Length
        file_manifest=$manifestPath;file_manifest_sha256=(File-Sha $manifestPath)
        file_manifest_bytes=(Get-Item -LiteralPath $manifestPath).Length
        retained_files=$retained.Count;omitted_files=@($Omitted).Count;verified=$true
    }
}
Assert-Idle
$tracked = @(git -C $repo -c core.quotePath=false ls-files)
if ($LASTEXITCODE -ne 0) { throw 'Git audit failed' }
$records = @()
if ($Execute) { New-Item -ItemType Directory -Path $archiveRoot -Force > $null }
if ($Pass -eq 'Projects') {
    foreach ($name in $projectNames) {
        $path = [IO.Path]::GetFullPath((Join-Path 'A:\' $name))
        if ($path -ne ('A:\' + $name) -or (Test-Path -LiteralPath (Join-Path $path '.git'))) {
            throw "Not an audited standalone experiment: $path"
        }
        if (-not (Test-Path -LiteralPath $path)) { continue }
        $files = @(Get-Files $path)
        $keep = @(); $omit = @()
        foreach ($file in $files) {
            $rel = $file.FullName.Substring($path.Length+1).Replace('\','/')
            # Preserve raw reports and useful placement/route checkpoints; mapping/netlist caches rebuild.
            $generated = $rel -match '(^|/)(prj_tasks|work|__pycache__)(/|$)'
            $report = $file.Extension -match '^\.(log|rtr|rpt|json|txt|csv|sbit|bgr|fdc|scf|tcl|pds)$'
            $physical = $file.Extension -eq '.adf' -and $rel -match '/place_route/'
            if (-not $generated -or $report -or $physical) { $keep += $file }
            else { $omit += [ordered]@{path=$rel;bytes=$file.Length;reason='Rebuildable PDS/ModelSim intermediate'} }
        }
        $record = [ordered]@{path=$path;original_bytes=($files|Measure-Object Length -Sum).Sum;retain_count=$keep.Count;omit_count=$omit.Count;action='PLANNED'}
        if ($Execute) {
            $bundle = Save-Archive $name $path $keep $omit
            Assert-Idle
            if ([IO.Path]::GetFullPath($path) -ne ('A:\'+$name)) { throw 'Delete target changed' }
            Remove-Item -LiteralPath $path -Recurse -Force
            $record.archive=$bundle
            $record.reclaimed_bytes=$record.original_bytes-$bundle.archive_bytes-$bundle.file_manifest_bytes
            $record.action='ARCHIVED_VERIFIED_AND_REMOVED'
        }
        $records += $record
        Write-Host ($name + ': ' + $record.action)
    }
} elseif ($Pass -eq 'Untracked') {
    $names = @(git -C $repo -c core.quotePath=false ls-files --others --exclude-standard)
    if ($LASTEXITCODE -ne 0) { throw 'Untracked audit failed' }
    $files = @($names | ForEach-Object { Get-Item -LiteralPath (Join-Path $repo $_) })
    foreach ($file in $files) { Assert-NoAlias $file.FullName }
    if (@($files | Where-Object {$_.PSIsContainer -or $_.Attributes -band [IO.FileAttributes]::ReparsePoint}).Count) { throw 'Unexpected untracked type' }
    $record = [ordered]@{path=$repo;original_bytes=($files|Measure-Object Length -Sum).Sum;files=$files.Count;action='PLANNED_ARCHIVE_UNTRACKED'}
    if ($Execute -and $files.Count) {
        $bundle = Save-Archive 'repository-untracked' $repo $files @()
        Assert-Idle
        $again = @(git -C $repo -c core.quotePath=false ls-files --others --exclude-standard)
        if (@(Compare-Object $names $again).Count) { throw 'Untracked set changed' }
        foreach ($file in $files) {
            if (-not $file.FullName.StartsWith($repo+'\',[StringComparison]::OrdinalIgnoreCase)) { throw 'Outside worktree' }
            Remove-Item -LiteralPath $file.FullName -Force
        }
        $record.archive=$bundle
        $record.reclaimed_bytes=$record.original_bytes-$bundle.archive_bytes-$bundle.file_manifest_bytes
        $record.action='ARCHIVED_VERIFIED_UNTRACKED_FILES_REMOVED'
    }
    $records += $record
} elseif ($Pass -eq 'IgnoredCaches') {
    $names = @(git -C $repo -c core.quotePath=false ls-files --others --ignored --exclude-standard)
    if ($LASTEXITCODE -ne 0) { throw 'Ignored file audit failed' }
    foreach ($name in $names) {
        $path=Join-Path $repo $name
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { continue }
        $file=Get-Item -LiteralPath $path
        if ($file.Extension -notin @('.qpg','.wlf','.vcd','.pyc')) { continue }
        Assert-NoAlias $path
        $record=[ordered]@{path=$path;original_bytes=$file.Length;reason='Ignored compiled ModelSim/wave/Python cache; source and reports archived separately';action='PLANNED_GENERATED_FILE'}
        if ($Execute) {
            Assert-Idle
            if (-not [IO.Path]::GetFullPath($path).StartsWith($repo+'\',[StringComparison]::OrdinalIgnoreCase)) { throw 'Outside worktree' }
            Remove-Item -LiteralPath $path -Force
            $record.action='GENERATED_FILE_REMOVED';$record.reclaimed_bytes=$file.Length
        }
        $records += $record
    }
} elseif ($Pass -eq 'PdsCaches') {
    $design = Join-Path $repo 'designs/v0.6.0-d750-175-camera-touch-integration'
    $names = @('addropt','fanoutopt','npu125','npu125_strict','npu125_strict_seed3','npu150','npu150b','npu150c','npu150d','npu150d_strict')
    $targets = @($names | ForEach-Object { Join-Path $design "experiments/$_/prj_tasks" })
    $targets += Join-Path $design 'project/prj_tasks'
    foreach ($path in $targets) {
        if (-not (Test-Path -LiteralPath $path)) { continue }
        $path = [IO.Path]::GetFullPath($path)
        $rel = $path.Substring($repo.Length+1).Replace('\','/')
        if (@($tracked | Where-Object {$_.StartsWith($rel+'/')}).Count) { throw 'Tracked PDS input under cache' }
        $files = @(Get-Files $path)
        $keep=@();$omit=@()
        foreach ($file in $files) {
            $name=$file.FullName.Substring($path.Length+1).Replace('\','/')
            if ($file.Extension -match '^\.(log|rtr|rpt|json|txt|csv|sbit|bgr|fdc|scf|tcl|pds)$' -or
                ($file.Extension -eq '.adf' -and $name -match '/place_route/')) { $keep += $file }
            else { $omit += [ordered]@{path=$name;bytes=$file.Length;reason='Rebuildable PDS intermediate'} }
        }
        $record=[ordered]@{path=$path;original_bytes=($files|Measure-Object Length -Sum).Sum;retain_count=$keep.Count;omit_count=$omit.Count;action='PLANNED_PDS_CACHE'}
        if ($Execute) {
            $archiveName='inrepo-'+(Split-Path (Split-Path $path -Parent) -Leaf)+'-prj_tasks'
            $bundle=Save-Archive $archiveName $path $keep $omit
            Assert-Idle
            if (-not [IO.Path]::GetFullPath($path).StartsWith($design+'\',[StringComparison]::OrdinalIgnoreCase)) { throw 'Outside design' }
            Remove-Item -LiteralPath $path -Recurse -Force
            $record.archive=$bundle
            $record.reclaimed_bytes=$record.original_bytes-$bundle.archive_bytes-$bundle.file_manifest_bytes
            $record.action='PDS_REPORTS_CHECKPOINTS_ARCHIVED_CACHE_REMOVED'
        }
        $records += $record
        Write-Host ($path + ': ' + $record.action)
    }
} else {
    $folders = @(Get-ChildItem -LiteralPath $repo -Directory -Recurse -Force |
        Where-Object { ((Test-Path -LiteralPath (Join-Path $_.FullName '_info')) -and
            ((Test-Path -LiteralPath (Join-Path $_.FullName '_vmake')) -or
             @(Get-ChildItem -LiteralPath $_.FullName -File -Filter '*.qdb').Count)) -or $_.Name -eq '__pycache__' })
    foreach ($folder in $folders) {
        $path=$folder.FullName
        $rel=$path.Substring($repo.Length+1).Replace('\','/')
        if (@($tracked | Where-Object { $_.StartsWith($rel+'/') }).Count) { continue }
        $files = @(Get-Files $path)
        if (@($files | Where-Object {$_.Extension -match '^\.(sv|v|py|c|h|tcl|ps1|fdc|scf|pds|adf|sbit)$'}).Count) { continue }
        $record=[ordered]@{path=$path;original_bytes=($files|Measure-Object Length -Sum).Sum;action='PLANNED_CACHE'}
        if ($Execute) {
            Assert-Idle
            if (-not [IO.Path]::GetFullPath($path).StartsWith($repo+'\',[StringComparison]::OrdinalIgnoreCase)) { throw 'Outside worktree' }
            Remove-Item -LiteralPath $path -Recurse -Force
            $record.action='REBUILDABLE_CACHE_REMOVED';$record.reclaimed_bytes=$record.original_bytes
        }
        $records += $record
    }
}
$result=[ordered]@{recorded_at=(Get-Date).ToString('o');pass=$Pass;executed=[bool]$Execute;records=$records;protected=@('main worktree','CPU175 baseline','accepted SoC125 physical project','historical verified','teammate projects','remote runtime')}
if ($Execute) {
    $result | ConvertTo-Json -Depth 10 | Set-Content -Encoding UTF8 -LiteralPath (Join-Path $archiveRoot ($Pass+'.cleanup.json'))
} else {
    $result | ConvertTo-Json -Depth 10 | Set-Content -Encoding UTF8 -LiteralPath (Join-Path $evidence ($Pass+'.cleanup-plan.json'))
}
$records | ForEach-Object {[pscustomobject]$_} | Select-Object path,original_bytes,retain_count,omit_count,action | Format-Table -AutoSize
