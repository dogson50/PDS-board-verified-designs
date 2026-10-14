param([int]$Threads = 16, [string]$Bitstream = '', [string]$TimingStatus = 'UNASSESSED')
$ErrorActionPreference = 'Stop'
$candidate = Resolve-Path (Join-Path $PSScriptRoot '..')
$evidence = Join-Path $candidate 'evidence\build'
New-Item -ItemType Directory -Force $evidence | Out-Null

$roots = @(
    (Join-Path $candidate '.gitattributes'),
    (Join-Path $candidate 'project\snapshot\source'),
    (Join-Path $candidate 'project\snapshot\ipcore'),
    (Join-Path $candidate 'constraints'),
    (Join-Path $candidate 'project\pds'),
    (Join-Path $candidate 'project\sim'),
    (Join-Path $candidate 'project\source'),
    (Join-Path $candidate 'project\C09_B044_INTEGRATED.pds'),
    (Join-Path $candidate 'tools'),
    (Join-Path $candidate 'project\tests'),
    (Join-Path $candidate 'docs'),
    (Join-Path $candidate 'README.md'),
    (Join-Path $candidate 'evidence\STATUS.md')
)
$files = foreach ($root in $roots) {
    if (Test-Path $root -PathType Leaf) { Get-Item $root; continue }
    if (Test-Path $root -PathType Container) {
        Get-ChildItem $root -Recurse -File | Where-Object {
            $_.FullName -notmatch '[\\/]work[\\/]' -and
            $_.Name -notmatch '^(modelsim\.ini|transcript)$'
        }
    }
}
$files = $files | Sort-Object FullName -Unique
$records = foreach ($file in $files) {
    $hash = Get-FileHash -Algorithm SHA256 -LiteralPath $file.FullName
    [ordered]@{
        path = $file.FullName.Substring($candidate.Path.Length + 1).Replace('\','/')
        bytes = [int64]$file.Length
        sha256 = $hash.Hash.ToLowerInvariant()
    }
}
$bitRecord = [ordered]@{ status = 'PENDING'; timing_status = $TimingStatus; sha256 = $null; path = $null }
if ($Bitstream) {
    $bitFile = Get-Item -LiteralPath (Join-Path $candidate $Bitstream)
    $bitRecord.status = 'CANDIDATE_UNVERIFIED'
    $bitRecord.sha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $bitFile.FullName).Hash.ToLowerInvariant()
    $bitRecord.path = $Bitstream.Replace('\','/')
}
$manifest = [ordered]@{
    candidate = 'v0.5.0-cpu-ethernet-hdmi-integrated'
    generated_utc = (Get-Date).ToUniversalTime().ToString('o')
    logical_processors = [Environment]::ProcessorCount
    threads_requested = $Threads
    pds_bitstream = $bitRecord
    files = @($records)
}
$jsonPath = Join-Path $evidence 'INPUTS_SHA256.json'
$manifest | ConvertTo-Json -Depth 6 | Set-Content -Encoding UTF8 $jsonPath
$records | ForEach-Object { '{0}  {1}' -f $_.sha256, $_.path } | Set-Content -Encoding ascii (Join-Path $evidence 'INPUTS_SHA256SUMS.txt')
Write-Host "PASS: wrote $($records.Count) input hashes to $jsonPath"
