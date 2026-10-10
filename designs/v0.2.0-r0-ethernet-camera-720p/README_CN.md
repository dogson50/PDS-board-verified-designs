# v0.2.0 R0 以太网摄像头到 HDMI（B044）

这是 PGL200Pro / PG2L200H 开发板的 **B044 R0 实用验收版本**。
PC 端通过以太网发送 1280×720、RGB565 摄像头图像，板端接收后经过 W0 和 DDR，输出到物理 HDMI；同时板端将已接收的视频流回传到 PC 显示。

## 固化硬件

- 固件 ID：`0928B044`
- 顶层模块：`ethernet_video_hdmi_top`
- Bit 文件：`artifacts/build/ethernet_video_hdmi_top.sbit`
- Bit SHA256：`459a98e9f89b7e4ba9f0db7d75cf094521b1000edd25238bed3a82c4f5ba4540`
- 下载记录：`artifacts/evidence/programming.json`，Done=1
- PC 网卡：`169.254.82.148`
- 板卡网口：`169.254.82.2`

RTL、IP、约束、工程输入、时序审计和构建来源记录位于 `project/` 与 `artifacts/`。

## 打开 PDS 工程

使用 PDS 2025.2 时，请在 project/ 目录中打开：

~~~text
ethernet_rx_r0_hdmi_b044.pds
~~~

BUILD_INPUT_PROJECT.pds 是本次构建使用的输入工程副本，也可以打开。不要打开 colorbar2hdmi_ddr_test.fdc：.fdc 是约束文件，不是 PDS 工程文件，误打开会提示 “is not PDS project file”。
## 一键运行

在 Windows PowerShell 中进入本目录后运行：

```powershell
& C:\Users\xj235\miniconda3\python.exe -u tools\run_camera_fpga_live_quality.py
```

脚本会：

1. 打开一次摄像头并关闭 DirectShow 自动曝光；
2. 根据当前场景校准并锁定曝光，默认增益为 0；
3. 使用轻度空间降噪，降低过曝和噪点；
4. 使用已验证的 native Winsock 发送器发送 UDP；
5. 打开 PC 端 `FPGA HDMI mirror` 接收窗口；
6. 同时驱动开发板物理 HDMI 输出。

停止方式：在窗口按 `Esc` 或 `q`，也可以在终端按 `Ctrl+C`。

参数示例：

```powershell
# 场景较亮时降低曝光
python tools\run_camera_fpga_live_quality.py --exposure -7

# 对比不使用空间降噪的传输效果
python tools\run_camera_fpga_live_quality.py --denoise none
```

程序采用有界帧队列，不会为每一帧创建文件；只保留状态信息和少量启动诊断图，避免内存和磁盘持续增长。

## 验收结果

使用同一份 B044 Bit 和已验证的 20 微秒发送节拍完成实测：

| 测试窗口 | 完整新帧 | 平均帧率 | 丢帧 | RGB565 像素差异 |
|---|---:|---:|---:|---:|
| 60.012 秒 | 1744/1800 | 29.0609 fps | 0.933 帧/秒 | 0 |
| 30 秒复测 | 857/900 | 28.5667 fps | 1.433 帧/秒 | 0 |

详细证据位于：

- `artifacts/evidence/native_camera_60s.json`
- `artifacts/evidence/native_camera_30s_repeat.json`
- `artifacts/evidence/reset_10fps_control.json`
- `artifacts/ACCEPTANCE.md`

本版本按“PC 实时窗口和开发板物理 HDMI 均可显示、约每秒丢 1～2 帧”的实用目标验收。严格零 FCS 错误、PVT 和外部 HDMI 采集等项目仍作为独立工程门槛保留，不改变本版本的 Bit 文件。
## 数据流走向图

这是可缩放的 SVG 矢量图，展示一帧图像从 PC 摄像头、以太网、FPGA 接收与 DDR，到 HDMI 输出和 R0 回传 PC 的完整路径。

<p align="center"><img src="diagrams/B044_data_flow.svg" alt="B044 数据流走向图" width="100%"></p>

## 模块结构图

<p align="center"><img src="diagrams/B044_module_structure.svg" alt="B044 FPGA 模块结构图" width="100%"></p>

## 形象化系统架构图

<p align="center"><img src="diagrams/B044_architecture.svg" alt="B044 实时视频系统架构图" width="100%"></p>

三张图均为 SVG 矢量图，可在 GitHub 页面中直接缩放查看。源文件位于：

- diagrams/B044_data_flow.svg
- diagrams/B044_module_structure.svg
- diagrams/B044_architecture.svg

图中对应 B044 当前冻结实现：PC 端负责采集与预处理，FPGA 端负责以太网接收、W0 准入、DDR 缓存、HDMI 输出和 R0 回传。