# 星枢 FreeRTOS GUI

2026-10-19：当前 build target 已接入启动页、六入口首页、触摸导航、
模型目录扫描/选择、手写板、SD 图片/字库加载和缺卡重试。
黑屏修复版已上板通过 DDR 字节/半字/整字访问自检、GUI 首帧提交、字库 CRC
与触摸中断运行检查；当前 SD 卡缺少 SYSTEM/VERSION.TXT，完整图片资源仍待板测。
GUI/FatFs 工作区现位于 CPU 私有缓存 DDR，SD 使用 CPU/FIFO 读取。
实际 C 代码的主机适配测试重新通过。
CPU实测已接入真实CoreMark双模式校验、64位周期计时与UART报告，上板及独立CRC核对通过；
进入“CPU实测”点击开始即可，FreeRTOS与触摸保持运行。推理后端未接入。
已修复重测时自动校准选少迭代次数的问题：CRC正确但实际不足10秒时完整重跑，每组最多3次。
详细口径见 [CPU_MEASUREMENT.md](../../../../docs/xingshu_ui/CPU_MEASUREMENT.md)。安装/内存图/证据见
[FIRMWARE.md](../../../../docs/xingshu_ui/FIRMWARE.md)。

编译：工作区 `PDS: compile current CPU firmware`。
下载：`PDS: UART download current CPU firmware`，自动先编译。
CPU BIN 为 `build/freertos_demo.bin`，配套现有 seed5 touch IRQ2 bitstream。
SD 中需解压后的 SYSTEM 文件夹，不能直接放 ZIP。

以下保留早期服务固件说明，色带与根目录字库属于历史阶段。

## Historical service bring-up

This is an isolated first-stage FreeRTOS port for the current RV32IM machine-mode
CPU. It statically creates six service tasks and uses the CPU's non-standard `mtimecmp`
CSR (`0x7c0`) as a one-shot tick source. The existing FPGA bitstream already
contains this timer implementation; no new timer RTL is required for this
bring-up.

The first board test is deliberately small:

- `FREERTOS_BOOT` and `FREERTOS_SCHEDULER_START` prove kernel startup.
- `FREERTOS_HEARTBEAT` proves a 500 ms delayed task runs.
- `FREERTOS_STATUS tick=...` proves the tick interrupt and task scheduling.
- `GT911_ID=... RES=...` proves the touch task can read the product ID and
  resolution through the existing LCD MMIO window.
- `LCD_SERVICE_READY` proves the CPU-owned ST7796 service initialized the
  display and drew red/green/blue horizontal bands.
- `FAT_MOUNT_OK` and `CHFONT_LOAD_OK` prove the read-only FatFs adapter and
  SD-to-DDR path can load `CHFONT.BIN` without changing the bitstream.

The current GT911 firmware requires the touch-IRQ FPGA image (LCD MMIO +0x30,
+0x34 and +0x38). It reads GT911 Module_Switch1 at 0x804d and programs the same
trigger mode into IRQ2. The machine external ISR masks the touch source,
claims IRQ2, sends EOI, clears the CPU's sticky MEIP, and notifies the task.
The task reads coordinates and clears 0x814e over I2C, then re-arms IRQ2.
A 250 ms timeout provides status-read recovery if an edge is missed.
`FREERTOS_STATUS` includes `touch_irq` and `irq_faults` counters. A nonzero
touch counter is evidence of hardware IRQ entry; timeout reads alone do not
prove an interrupt. Software nesting is not enabled in the FreeRTOS ISR.
The latest software has been compiled; physical touch/FreeRTOS IRQ operation
still requires a board test with the matching bitstream and firmware.
The display, touch, and storage services are separate static FreeRTOS tasks.
The storage task expects a FAT12/FAT16/FAT32 volume with `CHFONT.BIN` in the
root directory and loads the 283136-byte image to uncached DDR at `0x90010000`.
