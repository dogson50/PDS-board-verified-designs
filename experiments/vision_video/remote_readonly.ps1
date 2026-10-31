$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
$result = [ordered]@{
    scope = 'READ_ONLY_NO_PROGRAM_NO_RESET_NO_SERIAL_OPEN_NO_LOCK_ACQUISITION'
    host_name = $env:COMPUTERNAME
    user_name = [Environment]::UserName
    captured_at = [DateTimeOffset]::Now.ToString('o')
    errors = @()
}
try {
    Write-Output 'PREFLIGHT_STAGE_SERVICES'
    $result.services = @(Get-Service | Where-Object { $_.Name -match 'sshd|tailscale|pds|pango|jtag' } |
        Select-Object Name,Status,StartType)
} catch { $result.errors += 'services: ' + $_.Exception.Message }
try {
    Write-Output 'PREFLIGHT_STAGE_PROCESSES'
    $result.processes = @(Get-Process | Where-Object {
        $_.ProcessName -match '^(pds|pds_shell|cdt_cfg_shell|openocd|putty|TeraTerm|python|pythonw|python3|serialplot)$'
    } | Select-Object Id,ProcessName,Path,StartTime)
} catch { $result.errors += 'processes: ' + $_.Exception.Message }
try {
    Write-Output 'PREFLIGHT_STAGE_PNP'
    $result.devices = @(Get-PnpDevice -PresentOnly -Class USB,Ports | Where-Object {
        $_.FriendlyName -match 'Cable II|JTAG|USB.Blaster|USB Serial|USB-SERIAL|CP210|CH340|FTDI|CH910'
    } | Select-Object FriendlyName,Status,InstanceId,Class)
    $result.serial_ports = @([IO.Ports.SerialPort]::GetPortNames())
    $result.serial_registry = @(Get-ItemProperty 'HKLM:\HARDWARE\DEVICEMAP\SERIALCOMM' -ErrorAction SilentlyContinue |
        Select-Object * -ExcludeProperty PSPath,PSParentPath,PSChildName,PSDrive,PSProvider)
} catch { $result.errors += 'devices: ' + $_.Exception.Message }
$roots = @('E:\PDS_CPU\handoff_20261009\work',
    'C:\Users\xj_desktop\d750_v06_runtime_20261022')
$result.workspace_listing = @()
Write-Output 'PREFLIGHT_STAGE_LOCKS_ARCHIVES'
$result.locks = @()
foreach ($root in $roots) {
    if (Test-Path -LiteralPath $root) {
        $result.workspace_listing += @(Get-ChildItem -LiteralPath $root -Force |
            Select-Object FullName,Mode,LastWriteTime,Length)
        $dirs = @((Get-Item -LiteralPath $root)) + @(Get-ChildItem -LiteralPath $root -Directory -Force)
        foreach ($dir in $dirs) {
            $result.locks += @(Get-ChildItem -LiteralPath $dir.FullName -File -Filter '*lock*' -Force |
                Select-Object FullName,Length,LastWriteTime,@{n='Content';e={
                    if ($_.Length -le 16384) { Get-Content -LiteralPath $_.FullName -Raw -Encoding UTF8 }
                    else { 'NOT_READ_OVER_16K' }
                }})
        }
    }
}
$result.tool_files = @()
foreach ($bin in @('D:\pango\PDS_2025.2-ads\bin','E:\pango\PDS_2025.2-ads\bin','C:\pango\PDS_2025.2-ads\bin')) {
    foreach ($name in @('pds.exe','pds_shell.exe','cdt_cfg_shell.exe')) {
        $path = Join-Path $bin $name
        if (Test-Path -LiteralPath $path) {
            $item = Get-Item -LiteralPath $path
            $result.tool_files += [ordered]@{path=$item.FullName;version=$item.VersionInfo.FileVersion;bytes=$item.Length}
        }
    }
}
$result.archive_files = @()
$runtime = 'C:\Users\xj_desktop\d750_v06_runtime_20261022'
foreach ($relative in @('host\run_v1_demo.ps1','host\run_soc_bringup.py',
    'soc125-hdmi180-qualified-r1\selected_build.json',
    'soc125-hdmi180-qualified-r1\d750_b044_lcd_touch_integration.sbit')) {
    $path = Join-Path $runtime $relative
    if (Test-Path -LiteralPath $path) {
        $item = Get-Item -LiteralPath $path
        $result.archive_files += [ordered]@{path=$path;bytes=$item.Length;
            sha256=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()}
    }
}
$result.power = 'UNKNOWN: USB enumeration alone does not prove FPGA core rails or a live JTAG chain'
$result.uart_policy = 'No open/read/write or baud changes; historical COM7/921600 contract must be rechecked under a permitted board session'
Write-Output 'PREFLIGHT_RESULT'
$result | ConvertTo-Json -Depth 9 -Compress
