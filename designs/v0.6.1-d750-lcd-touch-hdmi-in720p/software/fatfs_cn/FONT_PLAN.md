# Current firmware and font layout

This directory is the active CPU firmware for the LCD project. The firmware
mounts a FAT12/FAT16/FAT32 SD card, opens the root file `CHFONT.BIN`, reads the
283136-byte GB2312 16x16 image into uncached DDR at `0x90010000`, validates the
`ZJYGBK16` header, and draws six Chinese glyphs.

The current source face is Windows `simhei.ttf`, rasterized at 16 px and
thresholded to a 1-bit bitmap. This preserves thin strokes better than the
previous variable Noto Sans face at the panel's native glyph size. The source
asset is [CHFONT.BIN](assets/CHFONT.BIN). Copy it to the SD card
root without changing its name. `tools/gen_gb2312_font.py` regenerates this
asset and `assets/CHFONT.json`.

Build and download the current image:

```powershell
python E:\PDS_test_project\lcd_zjy350p20ctg21\software\fatfs_cn\tools\gen_gb2312_font.py
powershell -ExecutionPolicy Bypass -File E:\PDS_test_project\tasks\compile_cpu.ps1
powershell -ExecutionPolicy Bypass -File E:\PDS_test_project\tasks\uart_download_cpu.ps1 -MonitorSeconds 30
```

The firmware reports `FAT_MOUNT_OK`, `CHFONT_BIN_OK`, and
`CHINESE_GLYPH_OK` over UART. `FATFS_FONT_ERROR=...` means that the LCD is
alive but the FATFS or font stage failed.
