$ErrorActionPreference = 'Stop'
$repo = 'A:\PDS-D750-175-camera-touch'
$archive = 'A:\PDS-D750-p125-c10-integration-20261028\experiments\vision_video_r1\rc2\flow_query\root_invocation'
$report = Join-Path $repo 'evidence\C10_VIDEO_RC2_20261031\QUERY_ARTIFACT_ARCHIVE.json'
if (Test-Path -LiteralPath $report) { throw 'Archive ledger already exists' }
$files = @('stdout.log','stderr.log','temp_projects\Main_Flow\design_headers.json',
    'temp_projects\Main_Flow\sim_headers.json','temp_projects\Main_Flow\project_module.txt',
    'temp_projects\Main_Flow\Main_Flow.pds')
if ((Get-Content -LiteralPath (Join-Path $repo 'stdout.log') -Raw) -notmatch '^RC2_LOCAL_FLOW_QUERY') {
    throw 'Root logs are not the diagnosed query outputs'
}
$rows = @()
foreach ($relative in $files) {
    $path = [IO.Path]::GetFullPath((Join-Path $repo $relative))
    if (!$path.StartsWith($repo + '\')) { throw 'Archive source escaped repository' }
    $item = Get-Item -LiteralPath $path
    $ancestor = $item
    while ($null -ne $ancestor) {
        if ($ancestor.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Linked path rejected' }
        $ancestor = $ancestor.Parent
    }
    $handle = [IO.File]::Open($path, 'Open', 'Read', 'None')
    $handle.Dispose()
    $target = Join-Path $archive $relative
    if (Test-Path -LiteralPath $target) { throw 'Archive target already exists' }
    $rows += @{source=$path;target=$target;bytes=$item.Length;
        sha256=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()}
}
foreach ($row in $rows) {
    if ((Get-FileHash -LiteralPath $row.source -Algorithm SHA256).Hash.ToLowerInvariant() -ne $row.sha256) {
        throw 'Query artifact changed after preflight'
    }
    [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($row.target)) | Out-Null
    Move-Item -LiteralPath $row.source -Destination $row.target
    if ((Get-FileHash -LiteralPath $row.target -Algorithm SHA256).Hash.ToLowerInvariant() -ne $row.sha256) {
        throw 'Moved query artifact hash mismatch'
    }
}
$record = @{status='ARCHIVED_EXPLICIT_QUERY_OUTPUTS_NO_DELETION';files=$rows;deleted_count=0;freed_bytes=0;
    note='Six query outputs moved individually after exclusive-open/hash/link checks. Existing query project/lock and all physical databases retained. Empty directories retained.'}
[IO.File]::WriteAllText($report, ($record | ConvertTo-Json -Depth 8), (New-Object Text.UTF8Encoding($false)))
Write-Output "QUERY_ARTIFACTS_ARCHIVED count=$($rows.Count) deleted=0 freed=0"
