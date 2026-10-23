[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$Root=Split-Path -Parent $PSScriptRoot
$Project=Join-Path $Root 'project'
$Evidence=Join-Path $Root ('evidence\pds_route_'+(Get-Date -Format 'yyyyMMdd_HHmmss'))
$null=New-Item -ItemType Directory -Path $Evidence
$Stdout=Join-Path $Evidence 'stdout.log'
[IO.File]::WriteAllText($Stdout,'')
$Python='C:\Users\xj_desktop\AppData\Local\Programs\Python\Python312\python.exe'
$LeasePath='E:\PDS_fpga_projects\npu_200pro_50m50k_goal_20261007\logs\standalone_pds_lease.lock'
$Lease=$null
$Result=@{stage='route';exit_code=1;max_threads=8;lease_released=$false;orchestrator=$PSCommandPath}
function Invoke-PhysicalProof([string[]]$ProofArguments) {
    $ProofOutput=& $Python @ProofArguments 2>&1
    $ProofCode=$LASTEXITCODE
    $ProofOutput | Add-Content -LiteralPath $Stdout -Encoding utf8
    $ProofOutput | Write-Host
    if($ProofCode -ne 0){throw "Physical proof failed ($ProofCode): $($ProofArguments[0])"}
}
try {
    $Deadline=(Get-Date).AddHours(2)
    $Notice=(Get-Date).AddMinutes(-1)
    while($null -eq $Lease) {
        try {$Lease=[IO.File]::Open($LeasePath,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)}
        catch [IO.IOException] {
            if((Get-Date)-gt $Deadline){throw 'Shared PDS lease wait timeout'}
            if(((Get-Date)-$Notice).TotalSeconds -ge 30){Write-Host 'Waiting for shared PDS lease...';$Notice=Get-Date}
            Start-Sleep -Seconds 1
        }
    }
    while(@(Get-CimInstance Win32_Process | Where-Object {$_.Name -in @('pds_shell.exe','ads.exe','fabric_compiler.exe')}).Count) {
        if((Get-Date)-gt $Deadline){throw 'Existing PDS job did not finish'}
        Start-Sleep -Seconds 1
    }
    $Config=Get-Content -LiteralPath (Join-Path $Root 'evidence\ACTIVE_FLOORPLAN.json') -Raw | ConvertFrom-Json
    foreach($ManifestName in @('RTL_INPUTS_SHA256.json','COMPLETE_INPUTS_SHA256.json','PHYSICAL_EXTRA_INPUTS_SHA256.json')) {
        $Frozen=Get-Content -LiteralPath (Join-Path $Root ('evidence\'+$ManifestName)) -Raw | ConvertFrom-Json
        foreach($Entry in $Frozen.PSObject.Properties) {
            if((Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $Root $Entry.Name)).Hash.ToLowerInvariant() -ne $Entry.Value){throw "Frozen input drift: $($Entry.Name)"}
        }
    }
    $Flow=Join-Path $Root $Config.route_flow
    $Result.flow=$Flow
    $Result.flow_sha256=(Get-FileHash -Algorithm SHA256 -LiteralPath $Flow).Hash.ToLowerInvariant()
    $Result.orchestrator_sha256=(Get-FileHash -Algorithm SHA256 -LiteralPath $PSCommandPath).Hash.ToLowerInvariant()
    # The template only restores official full-flow action state; mapped data remain frozen.
    Copy-Item -LiteralPath (Join-Path $Root $Config.template_project) -Destination (Join-Path $Project 'D750_LCD_TOUCH.pds') -Force
    Invoke-PhysicalProof -ProofArguments @((Join-Path $Root $Config.overlay_applier))
    Invoke-PhysicalProof -ProofArguments @((Join-Path $Root $Config.checker),'map','--pcf',(Join-Path $Project 'prj_tasks\pnr_1\device_map\colorbar2hdmi_ddr_test.pcf'),'--output',(Join-Path $Root $Config.map_check))
    Write-Host ('Stable physical implementation started; evidence: '+$Evidence)
    $EdaOut=Join-Path $Evidence 'eda.stdout.log'
    $EdaErr=Join-Path $Evidence 'stderr.log'
    $Process=Start-Process -FilePath 'D:\pango\PDS_2025.2-ads\bin\pds_shell.exe' -ArgumentList @('-file',$Flow) -WorkingDirectory $Project -WindowStyle Hidden -PassThru -Wait -RedirectStandardOutput $EdaOut -RedirectStandardError $EdaErr
    $Result.pid=$Process.Id
    $Result.native_exit_code=$Process.ExitCode
    $Output=[IO.File]::ReadAllText($EdaOut)
    [IO.File]::AppendAllText($Stdout,$Output)
    if($Process.ExitCode -ne 0 -or $Output -match '(?m)^E: |Run process "[^"]+" failed|(?m)^W: Public-4023:'){throw 'PDS reported a physical-stage error'}
    if($Output -notmatch 'D750_LCD_ROUTED_REPORTS_DONE'){throw 'Missing physical-stage completion marker'}
    $PhysicalDir=Split-Path -Parent (Join-Path $Root $Config.placed_check)
    Invoke-PhysicalProof -ProofArguments @((Join-Path $Root $Config.checker),'placed','--pcf',(Join-Path $PhysicalDir 'placed.pcf'),'--ddr-region',(Join-Path $PhysicalDir 'placed_ddr_region.fdc'),'--output',(Join-Path $Root $Config.placed_check))
    $Result.exit_code=0
    $Result.status='PHYSICAL_STAGES_AND_PLACEMENT_CHECK_COMPLETE_TIMING_GATE_PENDING'
} catch {
    $Result.error=$_.Exception.Message
    throw
} finally {
    if($null -ne $Lease){$Lease.Dispose()}
    $Result.lease_released=$true
    $Result | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $Evidence 'PROCESS.json') -Encoding utf8
    Write-Host ('Shared PDS lease released; evidence: '+$Evidence)
}
