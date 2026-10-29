param([ValidatePattern('^[a-z0-9_]+$')][string]$Label='control_test_r2')
$ErrorActionPreference='Stop'
$repo=Split-Path $PSScriptRoot -Parent
$root='A:\PDS-D750-p125-c10-integration-20261028\experiments\capture_fanout_r1'
$out=Join-Path $root $Label
if(Test-Path -LiteralPath $out){throw 'Refusing to repeat completed control test'}
$manifest=Get-Content -Raw -Encoding UTF8 (Join-Path $root 'positive/CANDIDATE.json') | ConvertFrom-Json
$source=Join-Path $root 'positive/P125AdaptiveCompute.sv'
if((Get-FileHash -LiteralPath $source).Hash.ToLower() -ne $manifest.candidate_sha256){throw 'Candidate changed'}
if(!$manifest.reverse_only_alias_and_conditional_reproduces_baseline_exactly){throw 'Source restore proof missing'}
$tb=Join-Path $repo 'tests/tb_c10_capture_control.sv'
$ms='A:\modletech64_2020.4\win64'
New-Item -ItemType Directory -Path $out | Out-Null
$ini=Join-Path $out 'modelsim.ini'
[IO.File]::WriteAllText($ini,('[Library]'+"`nwork = "+($out+'/work').Replace('\','/')+"`n"))
$timer=[Diagnostics.Stopwatch]::StartNew()
Push-Location $out
try {
 & (Join-Path $ms 'vlib.exe') work *> compile.log
 if($LASTEXITCODE){throw 'vlib failed'}
 & (Join-Path $ms 'vlog.exe') -sv -modelsimini $ini -work work $tb *>> compile.log
 if($LASTEXITCODE){throw 'vlog failed'}
 $ErrorActionPreference='Continue'
 & (Join-Path $ms 'vsim.exe') -batch -modelsimini $ini -onfinish stop work.tb_c10_capture_control -do 'onerror {quit -code 1}; run -all; quit -code 0' *> run.log
 $code=$LASTEXITCODE
} finally { Pop-Location; $timer.Stop(); $ErrorActionPreference='Stop' }
$log=[IO.File]::ReadAllText((Join-Path $out 'run.log'))
$passed=$code -eq 0 -and $log -match 'PASS C10_CAPTURE_CONTROL cases=59049' -and $log -notmatch '\*\* (Fatal|Error)'
$result=[ordered]@{
 scope='LOCAL_CAPTURE_DECISION_AND_SNAPSHOT_UPDATE_NOT_MAC_FULL74_OR_BOARD';
 status=$(if($passed){'PASS_CONTROL_4STATE_59049_CASES'}else{'FAIL'});
 seconds=[math]::Round($timer.Elapsed.TotalSeconds,3);exit_code=$code;
 testbench_sha256=(Get-FileHash -LiteralPath $tb).Hash.ToLower();
 candidate_sha256=$manifest.candidate_sha256;
 run_log_sha256=(Get-FileHash -LiteralPath (Join-Path $out 'run.log')).Hash.ToLower();
 marker=([regex]::Match($log,'PASS C10_CAPTURE_CONTROL[^\r\n]+')).Value;
 full74='REUSE_UNCHANGED_FUNCTIONAL_SEMANTICS_NOT_A_NEW_FULL74_RUN'
}
[IO.File]::WriteAllText((Join-Path $out 'RESULT.json'),($result|ConvertTo-Json),(New-Object Text.UTF8Encoding($false)))
$result | ConvertTo-Json
if(!$passed){exit 1}
