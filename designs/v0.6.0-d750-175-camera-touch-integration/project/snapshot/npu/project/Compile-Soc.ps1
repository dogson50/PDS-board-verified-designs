param()
$ErrorActionPreference='Stop'
$SocRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$TaskDir=Join-Path $SocRoot 'npu\project_compile'
New-Item -ItemType Directory -Path $TaskDir -Force | Out-Null
$LeasePath='E:\PDS_fpga_projects\npu_200pro_50m50k_goal_20261007\logs\standalone_pds_lease.lock'
$Lease=$null
try {
 $Lease=[IO.File]::Open($LeasePath,[IO.FileMode]::Open,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
 if(@(Get-CimInstance Win32_Process | Where-Object {$_.Name -eq 'pds_shell.exe'}).Count){throw 'Another PDS shell is active'}
 $env:PANGO_LICENSE_FILE=[Environment]::GetEnvironmentVariable('PANGO_LICENSE_FILE','User')
 $Project=(Join-Path $SocRoot 'S30_R17_NPU_SOC_V2.pds').Replace('\','/')
 $Tcl=Join-Path $TaskDir 'compile_soc.tcl'
 @"
open_project {$Project}
set_option max_threads 16
set_option -options {compiler_directives {SYNTHESIS=1}} [get_filesets design_1]
compile -top_module colorbar2hdmi_ddr_test -verilog_standard SystemVerilog -force_to_run
puts "NPU_SOC_V2_COMPILE_PASS"
"@ | Set-Content -LiteralPath $Tcl
 $Args=@('-work_dir',$TaskDir,'-project_name','NPU_SOC_V2_COMPILE','-file',$Tcl)
 $Quoted=($Args|ForEach-Object{'"'+$_+'"'}) -join ' '
 $Proc=Start-Process -FilePath 'D:\pango\PDS_2025.2-ads\bin\pds_shell.exe' -ArgumentList $Quoted -WorkingDirectory $SocRoot -WindowStyle Hidden -RedirectStandardOutput (Join-Path $TaskDir 'stdout.log') -RedirectStandardError (Join-Path $TaskDir 'stderr.log') -PassThru -Wait
 $Text=(Get-Content (Join-Path $TaskDir 'stdout.log') -Raw)+(Get-Content (Join-Path $TaskDir 'stderr.log') -Raw)
 $Bad=$Text -match '(?im)^\s*(?:E|ERROR):\s|Program Error Out\.|Parsing ERROR\.|Process\s+"[^"]+"\s+failed\.|fatal error|Error occurred during'
 $Passed=$Proc.ExitCode -eq 0 -and -not $Bad -and $Text.Contains('NPU_SOC_V2_COMPILE_PASS')
 @{passed=$Passed;stage='full_board_top_compile';synthesis=$false;place_route=$false;project=$Project;exit_code=$Proc.ExitCode} | ConvertTo-Json | Set-Content (Join-Path $TaskDir 'RESULT.json')
 if(-not $Passed){throw 'PDS compile failed; inspect project_compile logs'}
 Write-Output 'NPU_SOC_V2_COMPILE_PASS'
} finally {if($null -ne $Lease){$Lease.Dispose()}}
