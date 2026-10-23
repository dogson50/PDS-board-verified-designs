# FATFS Chinese-font firmware

This directory is a self-contained RV32IM firmware build for the verified
LCD/SD bitstream. It copies the read-only FatFs adapter and the already tested
AXI2SD driver into the display project; the source files in `E:\PDS_CPU` are
not modified.

The application mounts the first FAT volume, opens the root file
`CHFONT.BIN`, reads the 283136-byte `ZJYGBK16` image into uncached shared DDR
at `0x90010000`, validates its header, and renders six GB2312 glyphs.

Build through the project task (the compiler path is auto-detected):

```powershell
$env:RISCV_TOOLCHAIN_BIN = 'D:\riscv_toolchains\xpack-riscv-none-elf-gcc-15.2.0-1\bin'
powershell -ExecutionPolicy Bypass -File E:\PDS_test_project\tasks\compile_cpu.ps1
```

Put `assets\CHFONT.BIN` on a FAT12/FAT16/FAT32 SD card as `CHFONT.BIN` before
running the firmware. The current FatFs configuration does not enable exFAT
and expects 512-byte sectors.
