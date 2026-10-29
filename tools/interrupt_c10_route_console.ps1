param([Parameter(Mandatory=$true)][int]$TargetPid,[switch]$Execute,[switch]$WaitForBudget)
$ErrorActionPreference='Stop'
$root='A:\PDS-D750-p125-c10-integration-20261028\experiments\capture_fanout_r1\diagnostic_route_r1'
$record=Get-Content -LiteralPath (Join-Path $root 'RESULT.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$elapsed=([DateTimeOffset]::Now-[DateTimeOffset]::Parse($record.started_at)).TotalSeconds
$target=Get-CimInstance Win32_Process -Filter "ProcessId=$TargetPid"
if(!$target -or $target.Name -ne 'pds_shell.exe' -or !$target.CommandLine.Contains($root.Replace('\','/')) -or $TargetPid -eq 63304){throw 'Not the isolated Route worker'}
if($WaitForBudget){
 while($elapsed -lt 2400){
  if(!(Get-Process -Id $TargetPid -ErrorAction SilentlyContinue)){Write-Output 'Router completed before interrupt budget';exit}
  Start-Sleep -Seconds 5
  $elapsed=([DateTimeOffset]::Now-[DateTimeOffset]::Parse($record.started_at)).TotalSeconds
 }
}
if($Execute -and $elapsed -lt 2400 -and !(Test-Path -LiteralPath (Join-Path $root 'STOP_REQUESTED'))){throw 'Budget or documented stagnation stop required'}
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class C10RouteConsole {
 [DllImport("kernel32.dll",SetLastError=true)] public static extern bool AttachConsole(uint id);
 [DllImport("kernel32.dll")] public static extern bool FreeConsole();
 [DllImport("kernel32.dll",SetLastError=true)] public static extern uint GetConsoleProcessList([Out] uint[] ids,uint count);
 [DllImport("kernel32.dll",SetLastError=true)] public static extern bool SetConsoleCtrlHandler(IntPtr callback,bool add);
 [DllImport("kernel32.dll",SetLastError=true)] public static extern bool GenerateConsoleCtrlEvent(uint kind,uint group);
}
'@
[void][C10RouteConsole]::FreeConsole()
if(![C10RouteConsole]::AttachConsole([uint32]$TargetPid)){throw 'Cannot attach isolated worker console'}
try{
 $ids=New-Object 'System.UInt32[]' 64
 $count=[C10RouteConsole]::GetConsoleProcessList($ids,64)
 if(!$count -or $count -gt 64){throw 'Console membership cannot be verified'}
 $members=@($ids[0..([int]$count-1)])
 if(@($members | Where-Object {$_ -ne $PID -and $_ -ne $TargetPid}).Count){throw 'Console contains unrelated processes; no signal sent'}
 $audit=[ordered]@{status='AUDITED_NO_SIGNAL';target_pid=$TargetPid;command=$target.CommandLine;elapsed_seconds=$elapsed;console_members=$members;
   reason='PDS wait timeout returns Tcl0; parent stop_flow -all returned1 and did not stop worker. This is a targeted console interrupt, not tree termination or force kill.'}
 $utf8=New-Object Text.UTF8Encoding($false)
 [IO.File]::WriteAllText((Join-Path $root 'CONSOLE_PROBE.json'),($audit|ConvertTo-Json -Depth 8),$utf8)
 if($Execute){
  $snapshot=Join-Path $root 'before_console_interrupt'
  New-Item -ItemType Directory -Path $snapshot -ErrorAction Stop | Out-Null
  $paths=@('route_shell.log','route.tcl','capacity_soc.pds','RESULT.json','prj_tasks/pnr_1/place_route/run_route.log','prj_tasks/pnr_1/place_route/pre_route.cgs')
  $audit.snapshots=@(foreach($relative in $paths){
   $source=Join-Path $root $relative
   if(Test-Path -LiteralPath $source){
    $dest=Join-Path $snapshot ($relative.Replace('/','_'))
    Copy-Item -LiteralPath $source -Destination $dest
    [ordered]@{source=$source;archive=$dest;sha256=(Get-FileHash -LiteralPath $dest).Hash.ToLower()}
   }
  })
  $audit.status='INTERRUPT_INTENT_SNAPSHOTS_PRESERVED'
  $utf8=New-Object Text.UTF8Encoding($false)
  [IO.File]::WriteAllText((Join-Path $root 'CONSOLE_INTERRUPT.json'),($audit|ConvertTo-Json -Depth 8),$utf8)
  [void][C10RouteConsole]::SetConsoleCtrlHandler([IntPtr]::Zero,$true)
  if(![C10RouteConsole]::GenerateConsoleCtrlEvent(0,0)){throw 'Console interrupt rejected'}
  $audit.status='CTRL_C_SENT_ONLY_TO_ISOLATED_WORKER_CONSOLE'
  [IO.File]::WriteAllText((Join-Path $root 'CONSOLE_INTERRUPT.json'),($audit|ConvertTo-Json -Depth 8),$utf8)
 }
}finally{[void][C10RouteConsole]::FreeConsole()}
[pscustomobject]$audit | ConvertTo-Json -Depth 8
