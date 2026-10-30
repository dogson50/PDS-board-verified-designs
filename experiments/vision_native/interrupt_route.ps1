param([Parameter(Mandatory=$true)][int]$TargetPid)
$ErrorActionPreference = 'Stop'
$root = 'A:\PDS-D750-p125-c10-integration-20261028\experiments\vision_native_r1\diagnostic_route_r1'
$record = Get-Content -LiteralPath (Join-Path $root 'RESULT.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$target = Get-CimInstance Win32_Process -Filter "ProcessId=$TargetPid"
if (!(Test-Path -LiteralPath (Join-Path $root 'STOP_REQUESTED'))) { throw 'No documented stop request' }
if (!$target -or $target.Name -ne 'pds_shell.exe' -or $TargetPid -eq 63304 -or
    $target.ParentProcessId -ne $record.pid -or !$target.CommandLine.Contains($root.Replace('\','/'))) {
    throw 'Not the isolated native Route worker'
}
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class NativeRouteConsole {
 [DllImport("kernel32.dll",SetLastError=true)] public static extern bool AttachConsole(uint id);
 [DllImport("kernel32.dll")] public static extern bool FreeConsole();
 [DllImport("kernel32.dll")] public static extern uint GetConsoleProcessList([Out] uint[] ids,uint count);
 [DllImport("kernel32.dll")] public static extern bool SetConsoleCtrlHandler(IntPtr callback,bool add);
 [DllImport("kernel32.dll")] public static extern bool GenerateConsoleCtrlEvent(uint kind,uint group);
}
'@
[void][NativeRouteConsole]::FreeConsole()
if (![NativeRouteConsole]::AttachConsole([uint32]$TargetPid)) { throw 'Cannot attach isolated worker console' }
try {
    $ids = New-Object 'System.UInt32[]' 64
    $count = [NativeRouteConsole]::GetConsoleProcessList($ids,64)
    if (!$count -or $count -gt 64) { throw 'Console membership cannot be verified' }
    $members = @($ids[0..([int]$count-1)])
    if (@($members | Where-Object { $_ -ne $PID -and $_ -ne $TargetPid }).Count) {
        throw 'Unrelated console members: no signal sent'
    }
    $audit = [ordered]@{status='VERIFIED_ISOLATED_WORKER_CONSOLE';target_pid=$TargetPid;
        parent_pid=$target.ParentProcessId;command=$target.CommandLine;members=$members;
        stop_reason=$record.stop_reason;method='Console Ctrl-C; no process tree or force termination'}
    $utf8 = New-Object Text.UTF8Encoding($false)
    [IO.File]::WriteAllText((Join-Path $root 'CONSOLE_INTERRUPT.json'),($audit|ConvertTo-Json -Depth 8),$utf8)
    [void][NativeRouteConsole]::SetConsoleCtrlHandler([IntPtr]::Zero,$true)
    if (![NativeRouteConsole]::GenerateConsoleCtrlEvent(0,0)) { throw 'Console interrupt rejected' }
    $audit.status='CTRL_C_SENT_ONLY_TO_VERIFIED_WORKER'
    [IO.File]::WriteAllText((Join-Path $root 'CONSOLE_INTERRUPT.json'),($audit|ConvertTo-Json -Depth 8),$utf8)
} finally {
    [void][NativeRouteConsole]::FreeConsole()
}
$audit | ConvertTo-Json -Depth 8
