param(
    [string]$ToolchainBin = $env:RISCV_TOOLCHAIN_BIN,
    [string]$BuildDir = ""
)

$ErrorActionPreference = "Stop"
$SoftwareRoot = (Resolve-Path (Join-Path $PSScriptRoot ".."))
$Build = if ($BuildDir) { [System.IO.Path]::GetFullPath($BuildDir) } else { Join-Path $SoftwareRoot "build" }
New-Item -ItemType Directory -Force $Build | Out-Null

function Find-Tool([string[]]$names) {
    $searchDirs = @()
    if ($ToolchainBin) {
        $searchDirs += $ToolchainBin
        # xPack keeps gcc in bin/ but target binutils in bin/riscv-none-elf/bin/.
        $searchDirs += (Join-Path $ToolchainBin "riscv-none-elf\bin")
    }
    foreach ($dir in $searchDirs) {
        foreach ($name in $names) {
            $candidate = Join-Path $dir $name
            if (Test-Path -LiteralPath $candidate) { return $candidate }
        }
    }
    foreach ($name in $names) {
        $found = Get-Command $name -ErrorAction SilentlyContinue
        if ($found) { return $found.Source }
    }
    return $null
}

$gcc = Find-Tool @("riscv-none-elf-gcc.exe", "riscv64-unknown-elf-gcc.exe", "riscv32-unknown-elf-gcc.exe")
if (-not $gcc) {
    throw "RISC-V GCC not found. Install an RV32IM/ILP32 toolchain and set RISCV_TOOLCHAIN_BIN or pass -ToolchainBin."
}
$objcopy = Find-Tool @("riscv-none-elf-objcopy.exe", "riscv64-unknown-elf-objcopy.exe", "riscv32-unknown-elf-objcopy.exe", "objcopy.exe")
$objdump = Find-Tool @("riscv-none-elf-objdump.exe", "riscv64-unknown-elf-objdump.exe", "riscv32-unknown-elf-objdump.exe", "objdump.exe")
$size = Find-Tool @("riscv-none-elf-size.exe", "riscv64-unknown-elf-size.exe", "riscv32-unknown-elf-size.exe", "size.exe")
if (-not $objcopy -or -not $objdump) {
    throw "The toolchain must provide objcopy and objdump."
}

$common = @(
    "-march=rv32im", "-mabi=ilp32", "-mno-relax", "-mno-save-restore",
    "-ffreestanding", "-fno-builtin", "-fno-pic", "-fno-pie",
    "-msmall-data-limit=0", "-O2", "-g", "-Wall", "-Wextra",
    "-ffunction-sections", "-fdata-sections", "-nostdlib", "-nostartfiles",
    "-nodefaultlibs", "-I", (Join-Path $SoftwareRoot "include"),
    "-T", (Join-Path $SoftwareRoot "linker.ld"),
    "-Wl,--gc-sections,--no-relax,-Map=$Build\app.map"
)

$elf = Join-Path $Build "app.elf"
$bin = Join-Path $Build "app.bin"
$lst = Join-Path $Build "app.lst"

& $gcc @common (Join-Path $SoftwareRoot "startup\start.S") (Join-Path $SoftwareRoot "app\main.c") "-o" $elf
if ($LASTEXITCODE -ne 0) { throw "GCC compile/link failed." }
& $objcopy -O binary $elf $bin
if ($LASTEXITCODE -ne 0) { throw "objcopy failed to create app.bin." }
& $objdump -d -S $elf | Set-Content -Encoding utf8 $lst
if ($size) { & $size $elf }

$length = (Get-Item -LiteralPath $bin).Length
if ($length -gt 0xE000) {
    throw "app.bin is $length bytes, larger than the 0xE000 bytes available from 0x2000."
}
Write-Host "Build complete: $bin ($length bytes)"
Write-Host "Download: python tools/uart_download.py COMx $bin --address 0x2000"
