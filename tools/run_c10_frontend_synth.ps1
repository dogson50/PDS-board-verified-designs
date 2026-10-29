param(
  [Parameter(Mandatory=$true)][string]$Source,
  [Parameter(Mandatory=$true)][string]$OutDir,
  [ValidateSet('p125_graph74_frontend','p125_mirror_storage_pool','paired_a_store','soc_boot_sram')]
  [string]$Top='p125_graph74_frontend'
)
$ErrorActionPreference='Stop'
$repo=Split-Path $PSScriptRoot -Parent
$out=[IO.Path]::GetFullPath($OutDir)
if(Test-Path -LiteralPath $out){throw 'Use a fresh output directory'}
New-Item -ItemType Directory -Path $out | Out-Null
$original=[IO.Path]::GetFullPath($Source)
$text=[IO.File]::ReadAllText($original)
if($Top -eq 'p125_graph74_frontend'){
  if(!$text.Contains('EXTERNAL_UPPER=0,')){throw 'External upper parameter anchor changed'}
  $text=$text.Replace('EXTERNAL_UPPER=0,','EXTERNAL_UPPER=1,')
}
$local=Join-Path $out ($Top+'.sv')
[IO.File]::WriteAllText($local,$text,(New-Object Text.UTF8Encoding($false)))
$rtl=Join-Path $repo 'third_party/p125-npu/rtl/p125_npu_c10_20261028'
Copy-Item -LiteralPath (Join-Path $rtl 'silu.mem') -Destination $out
if($Top -eq 'soc_boot_sram'){
  Copy-Item -LiteralPath (Join-Path (Split-Path $original -Parent) 'soc_address_map.vh') -Destination $out
}
$fdc=Join-Path $out 'frontend.fdc'
$clockLine=if($Top -eq 'soc_boot_sram'){'create_clock -name cpu_clk_125 -period 8 [get_ports clk_i]'}else{'create_clock -name npu_clk_50 -period 20 [get_ports clk]'}
[IO.File]::WriteAllText($fdc,$clockLine+"`n")
$project=($out+'/frontend.pds').Replace('\','/')
$src=$local.Replace('\','/')
$post=($rtl+'/p125_post_stream.sv').Replace('\','/')
$clock=$fdc.Replace('\','/')
$extraDesign=if($Top -eq 'p125_graph74_frontend'){'add_design {'+$post+'} -library work'}else{''}
$tcl=@"
create_project {$project} -project_type rtl -force -syn_tool ads -in_process
set_arch -family Logos2 -device PG2L200H -speedgrade -6 -package FBB676
set_option max_threads 4
add_design {$src} -library work
$extraDesign
add_constraint {$clock}
set_option -options {top_module $Top top_library work verilog_standard SystemVerilog compiler_directives {SYNTHESIS=1} loop_limit 8192} [get_filesets design_1]
launch_tasks [get_tasks syn_1] -to_action compile
wait_on_tasks [get_tasks syn_1] -to_action compile
launch_tasks [get_tasks syn_1] -to_action synthesize
wait_on_tasks [get_tasks syn_1] -to_action synthesize
save_project
exit
"@
$script=Join-Path $out 'run.tcl'
[IO.File]::WriteAllText($script,$tcl,(New-Object Text.UTF8Encoding($false)))
$sw=[Diagnostics.Stopwatch]::StartNew()
Push-Location $out
try {
  $ErrorActionPreference='Continue'
  & 'A:/pango/PDS_2025.2-ads/bin/pds_shell.exe' -file $script *> pds.log
  $code=$LASTEXITCODE
} finally {Pop-Location;$sw.Stop();$ErrorActionPreference='Stop'}
$result=[ordered]@{
  scope='MODULE_SYNTHESIS_ONLY_NO_SOC_PLACEMENT_STA_OR_BOARD';top=$Top;clock_constraint=$clockLine;
  source=$original;source_sha256=(Get-FileHash -LiteralPath $original -Algorithm SHA256).Hash.ToLower();
  synthesis_copy_sha256=(Get-FileHash -LiteralPath $local -Algorithm SHA256).Hash.ToLower();
  fdc_sha256=(Get-FileHash -LiteralPath $fdc -Algorithm SHA256).Hash.ToLower();
  max_threads=4;exit_code=$code;seconds=[math]::Round($sw.Elapsed.TotalSeconds,3)
}
$log=[IO.File]::ReadAllText((Join-Path $out 'pds.log'))
$resources=[ordered]@{}
foreach($entry in @(@('lut','Total LUTs:\s+(\d+)'),@('lutram','LUTs as dram:\s+(\d+)'),
                   @('ff','Total Registers:\s+(\d+)'),@('drm','Total DRMs =\s+([\d.]+)'),
                   @('apm','Total APMs =\s+([\d.]+)'))){
  $matches=[regex]::Matches($log,$entry[1])
  if($matches.Count -gt 0){$resources[$entry[0]]=[double]$matches[$matches.Count-1].Groups[1].Value}
}
$result.resources=$resources
$result.status=if($code -eq 0 -and $resources.Count -eq 5){'PASS_MODULE_SYNTHESIS_ONLY'}else{'FAIL_OR_INCOMPLETE'}
$result | ConvertTo-Json -Depth 5 | Set-Content -Encoding UTF8 (Join-Path $out 'RESULT.json')
$result | ConvertTo-Json -Depth 5
exit $code
