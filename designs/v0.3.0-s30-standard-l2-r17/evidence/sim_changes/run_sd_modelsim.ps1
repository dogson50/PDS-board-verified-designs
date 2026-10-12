$ErrorActionPreference='Stop'
Set-Location $PSScriptRoot
& D:/modeltech64_2020.4/win64/vlib.exe sd_work
& D:/modeltech64_2020.4/win64/vlog.exe -sv -work sd_work tb_sd_capture.sv sd_sectors_high_ref.v ../snapshot/source/sd/sd_sectors_high.v ../snapshot/source/sd/sdcmd_ctrl.v
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& D:/modeltech64_2020.4/win64/vsim.exe -batch -modelsimini D:/modeltech64_2020.4/modelsim.ini -L sd_work sd_work.tb_sd_capture -do 'run -all; quit -f' -l sd_modelsim_transcript.log
