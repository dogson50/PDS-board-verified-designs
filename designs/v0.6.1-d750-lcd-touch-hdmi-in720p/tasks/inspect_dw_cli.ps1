[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$Root=Split-Path -Parent $PSScriptRoot
$Out=Join-Path $Root ('evidence\dw_help_'+(Get-Date -Format 'yyyyMMdd_HHmmss'))
New-Item -ItemType Directory -Path $Out | Out-Null
$LeasePath='E:\PDS_fpga_projects\npu_200pro_50m50k_goal_20261007\logs\standalone_pds_lease.lock'
$Lease=$null
$Process=$null
try {
    $Deadline=(Get-Date).AddHours(2)
    while($null -eq $Lease) {
        try {$Lease=[IO.File]::Open($LeasePath,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)}
        catch [IO.IOException] {if((Get-Date)-gt $Deadline){throw 'PDS lease wait timeout'};Start-Sleep -Seconds 1}
    }
    while(@(Get-CimInstance Win32_Process | Where-Object {$_.Name -in @('pds_shell.exe','ads.exe','fabric_compiler.exe')}).Count) {
        if((Get-Date)-gt $Deadline){throw 'PDS wait timeout'}
        Start-Sleep -Seconds 1
    }
    $Process=Start-Process 'D:\pango\PDS_2025.2-ads\bin\dw.exe' -ArgumentList @('-help') -WorkingDirectory $Out -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $Out 'stdout.log') -RedirectStandardError (Join-Path $Out 'stderr.log')
    if(-not $Process.WaitForExit(15000)){Stop-Process -Id $Process.Id;throw 'DW help did not exit in 15 seconds'}
    Get-Content -LiteralPath (Join-Path $Out 'stdout.log')
    Get-Content -LiteralPath (Join-Path $Out 'stderr.log')
    Write-Host ('DW runtime help saved: '+$Out)
} finally {
    if($null -ne $Lease){$Lease.Dispose()}
}
