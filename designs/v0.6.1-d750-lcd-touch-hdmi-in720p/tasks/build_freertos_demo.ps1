[CmdletBinding()]
param(
    [string]$ToolchainBin = $env:RISCV_TOOLCHAIN_BIN,
    [switch]$Gt911CintOe
)

$ErrorActionPreference = "Stop"
# 本脚本只构建当前 720p HDMI 输入版本的软件；硬件 bit 不在此处重生成。
# 编译完成后还会由 package_firmware.py 生成 XSFWDDR1，并检查 loader/app CRC。
$ProjectRoot = Split-Path -Parent $PSScriptRoot
$DemoRoot = Join-Path $ProjectRoot "software\freertos_demo"
$KernelRoot = Join-Path $DemoRoot "FreeRTOS-Kernel"
$Build = Join-Path $DemoRoot "build"

if ([string]::IsNullOrWhiteSpace($ToolchainBin)) {
    $ToolchainBin = "D:\riscv_toolchains\xpack-riscv-none-elf-gcc-15.2.0-1\bin"
}

function Find-Tool([string]$Name) {
    $candidate = Join-Path $ToolchainBin $Name
    if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $candidate }
    $found = Get-Command $Name -ErrorAction SilentlyContinue
    if ($found) { return $found.Source }
    throw "Required tool was not found: $Name"
}

$gcc = Find-Tool "riscv-none-elf-gcc.exe"
$objcopy = Find-Tool "riscv-none-elf-objcopy.exe"
$objdump = Find-Tool "riscv-none-elf-objdump.exe"
New-Item -ItemType Directory -Force -Path $Build | Out-Null

$common = @(
    "-march=rv32im_zicsr", "-mabi=ilp32", "-mno-relax", "-mno-save-restore",
    "-ffreestanding", "-fno-builtin", "-fno-pic", "-fno-pie",
    "-msmall-data-limit=0", "-O3", "-flto", "-g", "-Wall", "-Wextra",
    "-ffunction-sections", "-fdata-sections", "-fno-common",
    "-nostdlib", "-nostartfiles", "-nodefaultlibs",
    "-include", (Join-Path $DemoRoot "FreeRTOSConfig.h"),
    "-I", $DemoRoot,
    "-I", (Join-Path $DemoRoot "include"),
    "-I", (Join-Path $DemoRoot "app"),
    "-I", (Join-Path $DemoRoot "benchmark"),
    "-I", (Join-Path $DemoRoot "benchmark\coremark"),
    "-DITERATIONS=0", "-DTOTAL_DATA_SIZE=2000",
    "-I", (Join-Path $ProjectRoot "software\fatfs_cn\drivers"),
    "-I", (Join-Path $ProjectRoot "software\fatfs_cn\include"),
    "-I", (Join-Path $ProjectRoot "software\fatfs_cn\fs\fatfs"),
    "-I", (Join-Path $ProjectRoot "software\fatfs_cn\include"),
    "-I", (Join-Path $DemoRoot "port"),
    "-I", (Join-Path $KernelRoot "include"),
    "-I", (Join-Path $KernelRoot "portable\GCC\RISC-V"),
    "-T", (Join-Path $DemoRoot "linker.ld"),
    "-Wl,--gc-sections,--no-relax,--build-id=none,-Map=$Build\freertos_demo.map"
)

if ($Gt911CintOe) {
    $common += "-DGT911_HAS_CINT_OE=1"
}

$sources = @(
    (Join-Path $DemoRoot "startup\start.S"),
    (Join-Path $DemoRoot "app\main.c"),
    (Join-Path $DemoRoot "app\console.c"),
    (Join-Path $DemoRoot "app\gt911.c"),
    (Join-Path $DemoRoot "app\lcd_service.c"),
    (Join-Path $DemoRoot "app\storage_service.c"),
    (Join-Path $DemoRoot "app\xingshu_ui.c"),
    (Join-Path $DemoRoot "app\benchmark_service.c"),
    (Join-Path $DemoRoot "benchmark\core_main_entry.c"),
    (Join-Path $DemoRoot "benchmark\core_portme.c"),
    (Join-Path $DemoRoot "benchmark\ee_printf.c"),
    (Join-Path $DemoRoot "benchmark\coremark\core_list_join.c"),
    (Join-Path $DemoRoot "benchmark\coremark\core_matrix.c"),
    (Join-Path $DemoRoot "benchmark\coremark\core_state.c"),
    (Join-Path $DemoRoot "benchmark\coremark\core_util.c"),
    (Join-Path $ProjectRoot "software\fatfs_cn\drivers\sdio.c"),
    (Join-Path $ProjectRoot "software\fatfs_cn\runtime\memory.c"),
    (Join-Path $ProjectRoot "software\fatfs_cn\fs\fatfs\diskio.c"),
    (Join-Path $ProjectRoot "software\fatfs_cn\fs\fatfs\ff.c"),
    (Join-Path $ProjectRoot "software\fatfs_cn\fs\fatfs\ffsystem.c"),
    (Join-Path $KernelRoot "tasks.c"),
    (Join-Path $KernelRoot "list.c"),
    (Join-Path $DemoRoot "port\port.c"),
    (Join-Path $DemoRoot "port\portASM.S")
)

$elf = Join-Path $Build "freertos_demo.elf"
$bin = Join-Path $Build "freertos_demo.bin"
Write-Host "Building Xingshu FreeRTOS GUI firmware..."
$CanonicalRoot = Join-Path $DemoRoot "benchmark\coremark"
$Canonical = Get-Content -Raw -LiteralPath (Join-Path $CanonicalRoot "CANONICAL_MANIFEST.json") | ConvertFrom-Json
foreach ($Entry in $Canonical.files.PSObject.Properties) {
    $ActualHash = (Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $CanonicalRoot $Entry.Name)).Hash.ToLowerInvariant()
    if ($ActualHash -ne $Entry.Value) { throw "Canonical CoreMark source changed: $($Entry.Name)" }
}
$BenchmarkSources = @($sources | Where-Object { $_.StartsWith((Join-Path $DemoRoot "benchmark\")) })
$SystemSources = @($sources | Where-Object { $_ -notin $BenchmarkSources })
$BenchmarkFlags = @($common | Where-Object { $_ -notin @("-O3", "-flto") })
$BenchmarkFlags += @("-O3", "-fno-lto", "-finline-functions", "-finline-limit=1000", "-funroll-loops", "-funroll-all-loops")
$BenchmarkBuild = Join-Path $Build "benchmark_o3"
New-Item -ItemType Directory -Force -Path $BenchmarkBuild | Out-Null
$BenchmarkObjects = @()
foreach ($Source in $BenchmarkSources) {
    $Object = Join-Path $BenchmarkBuild (([IO.Path]::GetFileNameWithoutExtension($Source)) + ".o")
    & $gcc @BenchmarkFlags -c $Source -o $Object
    if ($LASTEXITCODE -ne 0) { throw "CoreMark O3 compilation failed: $Source" }
    $BenchmarkObjects += $Object
}
& $gcc @common @SystemSources @BenchmarkObjects "-lgcc" "-o" $elf
if ($LASTEXITCODE -ne 0) { throw "GCC compile/link failed." }
& $objcopy -O binary $elf (Join-Path $Build "freertos_demo.app.bin")
if ($LASTEXITCODE -ne 0) { throw "objcopy failed." }
& python (Join-Path $ProjectRoot "tools\package_firmware.py") $Build $ToolchainBin
if ($LASTEXITCODE -ne 0) { throw "Staged DDR firmware generation failed." }
& $objdump -d -S $elf | Set-Content -Encoding utf8 (Join-Path $Build "freertos_demo.lst")
$length = (Get-Item -LiteralPath $bin).Length
$SourceInputs = @($sources) + @(Get-ChildItem -LiteralPath (Join-Path $DemoRoot "app") -Filter "*.h" | ForEach-Object { $_.FullName })
$SourceInputs += @((Join-Path $DemoRoot "FreeRTOSConfig.h"), (Join-Path $DemoRoot "linker.ld"), $PSCommandPath)
$SourceInputs += @((Join-Path $ProjectRoot "tools\package_firmware.py"), (Join-Path $ProjectRoot "tools\uart_download.py"))
$SourceInputs += @(Get-ChildItem -LiteralPath (Join-Path $DemoRoot "startup") -File | ForEach-Object { $_.FullName })
$SourceInputs += @(Get-ChildItem -LiteralPath (Join-Path $DemoRoot "benchmark") -Recurse -File | Where-Object { $_.Extension -in @('.c','.h','.json') } | ForEach-Object { $_.FullName })
$Identity = [ordered]@{
    name = "Xingshu D750 FreeRTOS GUI"
    binary = $bin
    binary_bytes = $length
    binary_sha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $bin).Hash.ToLowerInvariant()
    elf_sha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $elf).Hash.ToLowerInvariant()
    load_address = "0x00002000"
    cpu_config_hz = 170000000
    npu_enabled = $false
    intended_bitstream = "D750_LCD_TOUCH.sbit"
    intended_bitstream_sha256 = $null
    resource_version = 2
    optimization = "All application sources: -O3; system: LTO; CoreMark: no-LTO -finline-functions -finline-limit=1000 -funroll-loops -funroll-all-loops"
    benchmark_objects = @($BenchmarkObjects | ForEach-Object { [ordered]@{ path = $_; sha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $_).Hash.ToLowerInvariant() } })
    coremark_commit = $Canonical.upstream.commit
    coremark_canonical_hashes_verified = $true
    benchmark_profile = "O3 FreeRTOS interactive measurement; IRQ/touch/navigation enabled throughout timed loops; calibration + performance + validation; raw 64-bit mcycle includes all preemption/interaction"
    application_address = "0x84300000"
    application_bytes = (Get-Item -LiteralPath (Join-Path $Build "freertos_demo.app.bin")).Length
    application_sha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $Build "freertos_demo.app.bin")).Hash.ToLowerInvariant()
    image_format = "XSFWDDR1 staged UART bundle"
    download = Get-Content -Raw -LiteralPath (Join-Path $Build "DDR_PACKAGE_RESULT.json") | ConvertFrom-Json
    private_ddr_workspace = "0x84200000..0x8420ffff: static task stacks and bounded CoreMark arena"
    board_verified = $false
    sources = @($SourceInputs | Sort-Object -Unique | ForEach-Object {
        [ordered]@{ path = $_; sha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $_).Hash.ToLowerInvariant() }
    })
}
$Identity | ConvertTo-Json -Depth 6 | Set-Content -Encoding utf8 (Join-Path $Build "FIRMWARE_RESULT.json")
Write-Host ("FreeRTOS image ready: {0} ({1} bytes)" -f $bin, $length)
