# FatFs 与 SD 软件层

这里的 `ff.c`、`ff.h`、`ffconf.h`、`ffsystem.c` 来自旧工程
`D:\FPGA\ARM_TD_KEIL\keil` 中的 FatFs R0.15 patch1，并保留原文件的版权与许可证头。
旧工程的 `sdio.c` 和 `diskio.c` 没有直接复制：它们使用旧的 AHB `0x40000000`
寄存器、无限轮询以及未完成的写路径，不能直接连接当前 SoC。

当前 `diskio.c` 通过 `software/drivers/sdio.c` 访问 AXI2SD 的
`0x10001000` CSR，暂时只支持 FAT 读操作。`FF_FS_READONLY=1`、固定 512 字节扇区，
并且 AXI2SD 尚未提供 SD 写命令和 CSD 容量寄存器，因此写请求和容量查询会返回错误。
`FF_USE_LFN=0` 时不需要 `ffunicode.c`。
