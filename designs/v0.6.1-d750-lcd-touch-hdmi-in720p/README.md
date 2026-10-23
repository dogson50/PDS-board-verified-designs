# D750 LCD/触摸 + HDMI 输入到 HDMI 输出（720p60）

本目录是 D750/D715-D635 CPU170 SoC 与 HDMI 输入链路的独立发布版本。台式机摄像头由电脑 HDMI 输出送入开发板，FPGA 在 1280x720@60Hz 下完成 HDMI RX、DDR 帧缓存和 HDMI TX；CPU 同时保留 LCD、GT911 触摸、FreeRTOS、FatFs 和 UART 服务。

本版本不包含以太网 RX/TX，也不启用 R0 分叉。这样可以把验证范围限定在摄像头 HDMI 输入、DDR 视频通路、HDMI 输出和 LCD/触摸软件。

## 版本身份

| 项目 | 值 |
| --- | --- |
| 发布目录 | `v0.6.1-d750-lcd-touch-hdmi-in720p` |
| FPGA 顶层 | `colorbar2hdmi_ddr_test` |
| 视频模式 | 1280x720，60 Hz，74.25 MHz |
| FPGA bit | `bitstream/colorbar2hdmi_ddr_test_720p_txfix.sbit` |
| bit SHA256 | `1828dc13f681ba76a2d454768bffa1829e6c30c7ee4fbde9288519ef4e279ca6` |
| CPU 固件 | `software/freertos_demo/build/freertos_demo.bin` |
| 固件 SHA256 | `fc806f4e5851a67328595b02e88144f93f46171ef8cfc1890aec6b24dbf82825` |
| UART | COM7，921600，8-N-1，DTR/RTS=false |
| 板卡 | Logos2 PG2L200H-6FBB676 |

## 本次修复

`source/ms72xx_ctl.v` 的 RX 初始化完成信号会阻塞 MS7210 TX 初始化。修复版固定 `init_over_rx=1'b1`，并断开 RX FSM 对共享 `init_over` 的驱动，让 TX 配置可以独立完成。该改动不会伪造 RX 锁定状态；本版本的 HDMI 输入仍由 `ms7200_ctl.v` 按 720p EDID 配置。

## 队友本地使用

1. 克隆仓库后切换到 `release/v0.6.1-d750-lcd-touch-hdmi-in720p` 分支。
2. 安装 PDS 2025.2、RISC-V GCC 15.2，并确认开发板 JTAG/UART 未被其他任务占用。
3. 打开 `Xingshu-D750.code-workspace`。先按 `tasks/compile_cpu.ps1` 编译软件，再按项目约定下载 CPU 固件。
4. 使用 `bitstream/colorbar2hdmi_ddr_test_720p_txfix.sbit` 下载 FPGA SRAM；下载前核对 `evidence/RELEASE.json` 和 `SHA256SUMS.json`。
5. 电脑 HDMI 输出设为 1280x720@60Hz，再把 HDMI 接到开发板输入；开发板 HDMI 输出连接显示器。
6. UART 只用于短时日志采集。板上验证时保留 `evidence/` 中的原始日志，不要把功能验收写成仅有下载成功。

## 台式机直接运行摄像头

本仓库不依赖远程桌面。台式机本地运行摄像头预览程序，把窗口放到物理 HDMI 输出对应的 1280x720 屏幕即可。摄像头应以 MJPG、1280x720、约 30 fps 采集；不要把 ToDesk 虚拟屏当作 FPGA HDMI 输出。

## 验证边界

`evidence/RELEASE.json` 记录了时序、bit/固件 SHA、远程下载返回值、Done bit、UART 原始记录和摄像头源检查。`functional_acceptance` 仍需由连接在开发板 HDMI 输出上的物理显示器人工确认；下载成功不等于完整功能验收。

## 目录说明

- `project/`：可复现的 PDS 输入、约束和 `project/snapshot/source/` RTL 快照。
- `software/`：FreeRTOS/LCD/触摸软件和已验证 UART 下载包。
- `bitstream/`：本版本唯一发布 bit。
- `evidence/`：时序、构建、下载、UART 和摄像头检查证据。
- `tools/`、`tasks/`：编译、下载和检查脚本；脚本中的中文注释说明了锁、CRC 和边界条件。

