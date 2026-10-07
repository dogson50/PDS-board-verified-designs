param(
    [string]$Bitstream = "",
    [string]$PdsInstall = "D:\pango\PDS_2025.2-ads",
    [string]$ServerIp = "127.0.0.1",
    [int]$ServerPort = 65420,
    [switch]$ListOnly
)

$ErrorActionPreference = "Stop"
$ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot ".."))
$LogDir = Join-Path $ProjectRoot "log"
$TempDir = Join-Path $ProjectRoot "build\program"
New-Item -ItemType Directory -Force $LogDir | Out-Null
New-Item -ItemType Directory -Force $TempDir | Out-Null

function Resolve-Bitstream {
    param([string]$Requested)

    if ($Requested) {
        $resolved = (Resolve-Path -LiteralPath $Requested -ErrorAction Stop).Path
        if ([IO.Path]::GetExtension($resolved).ToLowerInvariant() -ne ".sbit") {
            throw "The selected bitstream must have a .sbit extension: $resolved"
        }
        return Get-Item -LiteralPath $resolved
    }

    $candidates = Get-ChildItem -LiteralPath $ProjectRoot -Recurse -File -Filter *.sbit |
        Where-Object {
            $_.FullName -notmatch "\\(?:backups|validation|third_party)\\" -and
            $_.Length -gt 0
        } |
        Sort-Object LastWriteTime -Descending
    if (-not $candidates) {
        throw "No .sbit file was found below $ProjectRoot. Generate a PDS bitstream first."
    }
    return $candidates[0]
}

$selected = Resolve-Bitstream $Bitstream
$hash = (Get-FileHash -LiteralPath $selected.FullName -Algorithm SHA256).Hash.ToUpperInvariant()
Write-Host "Selected bitstream: $($selected.FullName)"
Write-Host ("Size: {0:N0} bytes; modified: {1}; SHA256: {2}" -f $selected.Length, $selected.LastWriteTime.ToString("yyyy-MM-dd HH:mm:ss"), $hash)

if ($ListOnly) {
    exit 0
}

$CfgExe = Join-Path $PdsInstall "bin\cdt_cfg.exe"
if (-not (Test-Path -LiteralPath $CfgExe)) {
    throw "PDS configuration executable was not found: $CfgExe"
}

# cdt_cfg evaluates Tcl in a separate process.  Passing the path through the
# environment avoids quoting problems when the workspace contains spaces.
$scriptPath = Join-Path $TempDir "program_latest_bit.tcl"
$tcl = @'
puts "PDS_PROGRAM_START"
if {![info exists ::env(PDS_BITSTREAM)]} { puts "PDS_BITSTREAM_ENV_MISSING"; exit 1 }
set bitfile [file normalize $::env(PDS_BITSTREAM)]
if {![file exists $bitfile]} { puts "PDS_BITSTREAM_NOT_FOUND=$bitfile"; exit 1 }
puts "PDS_BITSTREAM=$bitfile"
if {[catch {cfg_connect -ip $::env(PDS_SERVER_IP) -port $::env(PDS_SERVER_PORT)} e]} {
    puts "CFG_CONNECT_ERROR=$e"
    exit 2
}
if {[catch {cfg_scan_chain} e]} {
    puts "CFG_SCAN_ERROR=$e"
    catch {cfg_disconnect}
    exit 3
}
if {[catch {cfg_assign_file -file $bitfile -device_index 0} e]} {
    puts "CFG_ASSIGN_ERROR=$e"
    catch {cfg_disconnect}
    exit 4
}
puts "CFG_ASSIGN_OK"
if {[catch {cfg_reset_fpga -device_index 0} e]} {
    puts "CFG_RESET_ERROR=$e"
    catch {cfg_disconnect}
    exit 5
}
puts "CFG_RESET_OK"
if {[catch {cfg_program -device_index 0} e]} {
    puts "CFG_PROGRAM_ERROR=$e"
    catch {cfg_disconnect}
    exit 6
}
puts "CFG_PROGRAM_OK"
if {[catch {cfg_disconnect} e]} {
    puts "CFG_DISCONNECT_ERROR=$e"
    exit 7
}
puts "PDS_PROGRAM_OK"
exit 0
'@
[IO.File]::WriteAllText($scriptPath, $tcl, [Text.Encoding]::ASCII)

$env:PDS_BITSTREAM = $selected.FullName
$env:PDS_SERVER_IP = $ServerIp
$env:PDS_SERVER_PORT = [string]$ServerPort
$stamp = Get-Date -Format "yyyyMMdd_HHmmss"
$logPath = Join-Path $LogDir "program_latest_bit_$stamp.log"
Write-Host "Programming through $CfgExe (server $ServerIp`:$ServerPort)..."

& $CfgExe -file $scriptPath -work_dir $TempDir 2>&1 | Tee-Object -FilePath $logPath
$exitCode = $LASTEXITCODE
if ($exitCode -ne 0) {
    throw "PDS programming failed with exit code $exitCode. See $logPath"
}
Write-Host "Programming complete. Log: $logPath"
