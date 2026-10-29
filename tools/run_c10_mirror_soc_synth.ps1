param(
  [Parameter(Mandatory=$true)][string]$Candidate,
  [Parameter(Mandatory=$true)][string]$OutDir,
  [ValidateSet('Mirror','PairedA','BootPorts')][string]$Variant='Mirror',
  [switch]$BindBootImage
)
$ErrorActionPreference='Stop'
$repo=Split-Path $PSScriptRoot -Parent
$baseline='A:/PDS-D750-p125-c10-integration-20261028'
$candidatePath=[IO.Path]::GetFullPath($Candidate)
$out=[IO.Path]::GetFullPath($OutDir)
if(Test-Path -LiteralPath $out){throw 'Use a fresh output directory'}
if((git -C $repo branch --show-current) -ne 'feat/d750-soc-p125-c10-integration'){throw 'Wrong branch'}
$full74=Get-Content -Raw -Encoding UTF8 (Join-Path $candidatePath 'full74/RESULT.json') | ConvertFrom-Json
$moduleDir=if($Variant -eq 'PairedA'){'module_synth'}else{'candidate_synth'}
$expectedDrm=if($Variant -eq 'Mirror'){12}elseif($Variant -eq 'PairedA'){86}else{48}
$module=Get-Content -Raw -Encoding UTF8 (Join-Path $candidatePath "$moduleDir/RESULT.json") | ConvertFrom-Json
if($full74.status -ne 'PASS' -or $module.status -ne 'PASS_MODULE_SYNTHESIS_ONLY' -or $module.resources.drm -ne $expectedDrm){
  throw 'Functional/resource gate not met'
}
$fullLog=[IO.File]::ReadAllText((Join-Path $candidatePath 'full74/run.log'))
if($fullLog -notmatch 'PASS P125_CPU74.*ops=74 conv=63.*source_oracle_preloaded=0.*detections=4 verified_bytes=17555200 full74_function=1'){
  throw 'Complete non-oracle Full74 marker missing'
}
$manifest=Get-Content -Raw (Join-Path $candidatePath 'CANDIDATE.json') | ConvertFrom-Json
$utf8=New-Object Text.UTF8Encoding($false)
New-Item -ItemType Directory -Path $out | Out-Null
$tcl=[IO.File]::ReadAllText(($baseline+'/synth.tcl'))
$tcl=$tcl.Replace($baseline+'/SOC125_P125_C10.pds',($out+'/capacity_soc.pds').Replace('\','/'))
$inputs=New-Object Collections.Generic.List[object]
$replacements=if($Variant -eq 'Mirror'){@($manifest.source_hashes.PSObject.Properties.Name)}elseif($Variant -eq 'PairedA'){@('p125_graph74_frontend.sv')}else{@('soc_boot_sram.v')}
foreach($name in $replacements){
  $original=if($Variant -eq 'BootPorts'){$baseline+'/input/project/snapshot/source/soc/'+$name}else{$baseline+'/input/project/snapshot/npu/p125_c10/'+$name}
  $replacement=Join-Path $candidatePath $name
  if($Variant -eq 'Mirror' -and (Get-FileHash $original).Hash.ToLower() -ne $manifest.source_hashes.$name.baseline_sha256){throw "Baseline source changed: $name"}
  $hash=(Get-FileHash $replacement).Hash.ToLower()
  $expectedHash=if($Variant -eq 'Mirror'){$manifest.source_hashes.$name.candidate_sha256}else{$manifest.candidate_sha256}
  if($hash -ne $expectedHash -or $hash -ne $full74.overrides_sha256.$name){throw "Candidate source changed: $name"}
  if($Variant -ne 'Mirror' -and $module.source_sha256 -ne $hash){throw 'Module source differs from Full74'}
  if($Variant -eq 'BootPorts' -and (Get-FileHash $original).Hash.ToLower() -ne $manifest.baseline_sha256){throw 'Boot baseline source changed'}
  $local=Join-Path $out $name
  Copy-Item -LiteralPath $replacement -Destination $local
  if(!$tcl.Contains($original)){throw "Missing synthesis source: $name"}
  $tcl=$tcl.Replace($original,$local.Replace('\','/'))
}
# Reuse frozen baseline sources and constraints; replace only verified candidate files.
foreach($match in [regex]::Matches($tcl,'(?m)^add_(design|constraint) \{([^}]+)\}')){
  $path=$match.Groups[2].Value
  $inputs.Add([ordered]@{kind=$match.Groups[1].Value;path=$path;sha256=(Get-FileHash -LiteralPath $path).Hash.ToLower()})
}
Copy-Item -LiteralPath ($baseline+'/silu.mem') -Destination $out
New-Item -ItemType Directory -Path (Join-Path $out 'rtl/post') | Out-Null
foreach($name in @('cy_exp.mem','cy_sigmoid.mem')){
  Copy-Item -LiteralPath (Join-Path $repo "third_party/p125-npu/rtl/p125_npu_c10_20261028/post/$name") -Destination (Join-Path $out 'rtl/post')
}
$romInputs=New-Object Collections.Generic.List[object]
foreach($relative in @('silu.mem','rtl/post/cy_exp.mem','rtl/post/cy_sigmoid.mem')){
  $path=Join-Path $out $relative
  $romInputs.Add([ordered]@{relative_path=$relative;path=$path;sha256=(Get-FileHash -LiteralPath $path).Hash.ToLower()})
}
if($BindBootImage){
  $bootSource=Join-Path $baseline 'input/project/snapshot/source/soc/boot_image.memh'
  $bootTarget=Join-Path $out 'snapshot/source/soc/boot_image.memh'
  New-Item -ItemType Directory -Path (Split-Path $bootTarget -Parent) | Out-Null
  Copy-Item -LiteralPath $bootSource -Destination $bootTarget
  $bootHash=(Get-FileHash -LiteralPath $bootSource).Hash.ToLower()
  if((Get-FileHash -LiteralPath $bootTarget).Hash.ToLower() -ne $bootHash){throw 'Boot image copy mismatch'}
  $romInputs.Add([ordered]@{relative_path='snapshot/source/soc/boot_image.memh';path=$bootTarget;source=$bootSource;sha256=$bootHash})
}
$script=Join-Path $out 'run.tcl'
[IO.File]::WriteAllText($script,$tcl,$utf8)
$record=[ordered]@{
  status='RUNNING_SYNTHESIS_ONLY';baseline=$baseline;candidate=$candidatePath;
  cpu_hz=125000000;npu_hz=50000000;enable_npu=1;cpu_cache_changed=$false;
  max_threads=16;variant=$Variant;
  boot_image_bound=[bool]$BindBootImage;rom_inputs=$romInputs;
  hypothesis=$(if($Variant -eq 'Mirror'){'Single mirror slot deletes8 module DRM'}elseif($Variant -eq 'PairedA'){'32 physical A rows paired into16 banks; compact accesses serialized; module102 to86 DRM'}else{'Coalesce mutually exclusive Boot read addresses; preserve64KiB andAXI latency; module80 to48 DRM; CPU Cache unchanged'});
  exploratory_soc_drm_max=395;pnr_authorized=$false;inputs=$inputs;
  input_tcl_sha256=(Get-FileHash $script).Hash.ToLower();
  baseline_manifest_sha256=(Get-FileHash ($baseline+'/INPUT_MANIFEST.json')).Hash.ToLower()
}
$resultPath=Join-Path $out 'RESULT.json'
[IO.File]::WriteAllText($resultPath,($record|ConvertTo-Json -Depth 10),$utf8)
$timer=[Diagnostics.Stopwatch]::StartNew()
Push-Location $out
try{
  $ErrorActionPreference='Continue'
  & 'A:/pango/PDS_2025.2-ads/bin/pds_shell.exe' -file $script *> pds.log
  $code=$LASTEXITCODE
}finally{Pop-Location;$timer.Stop();$ErrorActionPreference='Stop'}
$log=[IO.File]::ReadAllText((Join-Path $out 'pds.log'))
$resources=[ordered]@{}
foreach($entry in @(@('lut','Total LUTs:\s+(\d+)'),@('lutram','LUTs as dram:\s+(\d+)'),
                   @('ff','Total Registers:\s+(\d+)'),@('drm','Total DRMs =\s+([\d.]+)'),
                   @('apm','Total APMs =\s+([\d.]+)'))){
  $matches=[regex]::Matches($log,$entry[1])
  if($matches.Count){$resources[$entry[0]]=[double]$matches[$matches.Count-1].Groups[1].Value}
}
$record.resources=$resources
$record.exit_code=$code
$record.seconds=[math]::Round($timer.Elapsed.TotalSeconds,3)
$initErrors=@([regex]::Matches($log,'(?m)^.*Cannot open specified data file.*$') | ForEach-Object {$_.Value.Trim()})
$record.initialization_errors=$initErrors
$record.initialization_status=if($initErrors.Count){'FAIL_MISSING_DATA_FILE'}elseif($BindBootImage){'FILES_BOUND_MAPPED_INIT_AUDIT_PENDING'}else{'NOT_AUDITED'}
$record.status=if($code -eq 0 -and $resources.Count -eq 5 -and $log -notmatch 'Memory alloc failed|Program Error Out' -and !$initErrors.Count){'PASS_SYNTHESIS_ONLY'}else{'FAIL_OR_INCOMPLETE'}
[IO.File]::WriteAllText($resultPath,($record|ConvertTo-Json -Depth 10),$utf8)
[pscustomobject]$record|Select-Object status,resources,seconds,exit_code|ConvertTo-Json -Depth 5
exit $code
