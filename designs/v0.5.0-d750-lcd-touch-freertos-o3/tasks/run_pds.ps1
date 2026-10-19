[CmdletBinding()]
param([ValidateSet('synth','route','bit','inspect')][string]$Stage='synth',[string]$FlowPath='')
$ErrorActionPreference='Stop'
$Root=Split-Path -Parent $PSScriptRoot
$Project=Join-Path $Root 'project'
$Evidence=Join-Path $Root ('evidence\pds_'+$Stage+'_'+(Get-Date -Format 'yyyyMMdd_HHmmss'))
New-Item -ItemType Directory -Path $Evidence | Out-Null
# Same FileShare.None lease used by the other PanGu PDS conversation.
$LeasePath='E:\PDS_fpga_projects\npu_200pro_50m50k_goal_20261007\logs\standalone_pds_lease.lock'
$Lease=$null
try {
    $Deadline=(Get-Date).AddHours(2)
    while($null -eq $Lease) {
        try { $Lease=[IO.File]::Open($LeasePath,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None) }
        catch [IO.IOException] { if((Get-Date)-gt $Deadline){throw 'PDS lease wait timeout'}; Start-Sleep -Seconds 1 }
    }
    while(@(Get-CimInstance Win32_Process | Where-Object {$_.Name -in @('pds_shell.exe','ads.exe','fabric_compiler.exe')}).Count) {
        if((Get-Date)-gt $Deadline){throw 'Existing PDS job did not finish'}
        Start-Sleep -Seconds 1
    }
    $env:XINGSHU_PDS_STAGE=$Stage
    $Flow=Join-Path $Project 'run_integration.tcl'
    if($Stage -eq 'route') {
        if(-not (Test-Path -LiteralPath (Join-Path $Project 'D750_LCD_TOUCH.pds'))) {throw 'Run synthesis before route.'}
        $Flow=Join-Path $Project 'resume_route.tcl'
    }
    if($Stage -eq 'bit') {
        $Gate=Get-Content -Raw -LiteralPath (Join-Path $Root 'evidence\BIT_GATE.json') | ConvertFrom-Json
        if($Gate.status -ne 'PASS'){throw 'Bit generation gate has not passed.'}
        $Flow=Join-Path $Project 'generate_bit.tcl'
        if((Get-FileHash -Algorithm SHA256 -LiteralPath $Flow).Hash.ToLowerInvariant() -ne $Gate.generated_flow_sha256) {throw 'Bit generation flow changed after gate.'}
        if((Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $Root $Gate.routed_database)).Hash.ToLowerInvariant() -ne $Gate.routed_database_sha256){throw 'Routed database changed after timing gate.'}
    }
    if($FlowPath) {
        if($Stage -notin @('synth','route','inspect')){throw 'Custom flow is only supported for synthesis, physical route trials or inspection.'}
        $Flow=(Resolve-Path -LiteralPath $FlowPath).Path
        if(-not $Flow.StartsWith($Project+[IO.Path]::DirectorySeparatorChar,[StringComparison]::OrdinalIgnoreCase)){throw 'Flow must be inside this integration project.'}
    }
    foreach($ManifestName in @('RTL_INPUTS_SHA256.json','PHYSICAL_EXTRA_INPUTS_SHA256.json')) {
        $ManifestPath=Join-Path $Root ('evidence\'+$ManifestName)
        if(-not (Test-Path -LiteralPath $ManifestPath)) {
            if($ManifestName -eq 'RTL_INPUTS_SHA256.json'){throw 'Missing RTL input manifest'}
            continue
        }
        $Frozen=Get-Content -Raw -LiteralPath $ManifestPath | ConvertFrom-Json
        foreach($Entry in $Frozen.PSObject.Properties) {
            if((Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $Root $Entry.Name)).Hash.ToLowerInvariant() -ne $Entry.Value) {throw "Frozen PDS input changed: $($Entry.Name)"}
        }
    }
    $Arguments=@('-file',$Flow)
    Write-Host ('PDS '+$Stage+' started; evidence: '+$Evidence)
    $Process=Start-Process -FilePath 'D:\pango\PDS_2025.2-ads\bin\pds_shell.exe' -ArgumentList $Arguments -WorkingDirectory $Project -WindowStyle Hidden -PassThru -Wait -RedirectStandardOutput (Join-Path $Evidence 'stdout.log') -RedirectStandardError (Join-Path $Evidence 'stderr.log')
    @{stage=$Stage;exit_code=$Process.ExitCode;pid=$Process.Id;max_threads=8;project=$Project;flow=$Flow;flow_sha256=(Get-FileHash -Algorithm SHA256 -LiteralPath $Flow).Hash.ToLowerInvariant();lease_released=$false} | ConvertTo-Json | Set-Content -Encoding utf8 (Join-Path $Evidence 'PROCESS.json')
    if($Process.ExitCode -ne 0){throw "PDS exited with code $($Process.ExitCode); see $Evidence"}
    $Marker=switch($Stage){'synth'{'D750_LCD_SYNTH_DONE'}'route'{'D750_LCD_ROUTED_REPORTS_DONE'}'bit'{'D750_LCD_BIT_DONE'}'inspect'{'D750_LCD_INSPECT_DONE'}}
    $Output=Get-Content -Raw -LiteralPath (Join-Path $Evidence 'stdout.log')
    if($Output -match '(?m)^E: |Run process "[^"]+" failed|(?m)^W: Public-4023:') {
        throw "PDS reported a fatal stage error despite exit code $($Process.ExitCode); see $Evidence"
    }
    if($Output -notmatch [regex]::Escape($Marker)){throw "PDS did not emit completion marker $Marker; see $Evidence"}
    if($Stage -eq 'synth') {
        $SynDb=Join-Path $Project 'prj_tasks\syn_1\synthesize\colorbar2hdmi_ddr_test_syn.adf'
        if(-not (Test-Path -LiteralPath $SynDb)){throw 'Synthesis did not produce its database.'}
        if((Get-Item -LiteralPath $SynDb).LastWriteTimeUtc -lt (Get-Item -LiteralPath (Join-Path $Evidence 'stdout.log')).CreationTimeUtc){throw 'Synthesis database is stale.'}
    }
} finally {
    if($null -ne $Lease){$Lease.Dispose()}
    if(Test-Path -LiteralPath (Join-Path $Evidence 'PROCESS.json')) {
        $Result=Get-Content -Raw -LiteralPath (Join-Path $Evidence 'PROCESS.json') | ConvertFrom-Json
        $Result.lease_released=$true
        $Result | ConvertTo-Json | Set-Content -Encoding utf8 (Join-Path $Evidence 'PROCESS.json')
    }
    Write-Host 'Shared PDS lease released.'
}
