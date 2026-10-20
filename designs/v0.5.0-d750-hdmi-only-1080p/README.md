# D750 SoC HDMI 输入 / DDR3 / HDMI 输出

本次构建：**All Constraints Met.**。最小 setup 裕量 +0.016 ns，BRAM36K 使用 164 块。新 bit 已完成 JTAG 下载和摄像头源检查，用户确认板卡 HDMI 摄像头画面正常。

基于 [PDS-board-verified-designs D750 CPU170 工程](https://github.com/dogson50/PDS-board-verified-designs/tree/d750-release/designs/v0.4.0-d750-d715-cpu170)，将电脑 HDMI 视频输入开发板，经 DDR3 缓冲后输出到 HDMI 显示器。

```text
电脑摄像头 → 电脑独立 HDMI 扩展输出 → MS7200 → W0 → DDR3 → R0 → MS7210 → 显示器
```

本版本移除以太网 RX、以太网 TX 和 R0 网络分叉。R0 是 HDMI 显示所需的 DDR 读通道，继续保留。PHY TX 数据、控制、时钟及 MDC 固定为低，MDIO 高阻；没有 MAC、UDP 发送器或 PHY 管理状态机。网口链路灯不代表本版本具备以太网功能。

**队友先读：[换电脑使用指南](docs/TEAM_GUIDE.md)**。在实际连接开发板的台式机上直接运行，无需 SSH：

```powershell
# 首次先按指南安装依赖、填写 host/config.local.json 并配置独立 HDMI 扩展屏。
powershell -NoProfile -ExecutionPolicy Bypass -File .\run_local.ps1
```

该入口包含本地下载和摄像头启动；支持 `-Probe`、`-ProgramOnly`、`-CameraOnly` 和 `-StopCamera`。[可选远程方案](docs/REMOTE.md) 使用同一个本地入口，不绑定作者电脑。

## 配置

| 项目 | 配置 |
| --- | --- |
| FPGA | Pango PG2L200H，FBB676，速度等级 -6 |
| 工具 | PDS 2025.2 ADS，build 211867 |
| 顶层 | `hdmi_in2out_top` |
| 构建身份 | `D7500003`（源码标记，无 UART IDEN 协议） |
| HDMI 输入和输出 | 1920×1080，60 Hz，148.5 MHz |
| 电脑摄像头 | 实测原生 1920×1080 MJPEG，约 30 fps；区别于 HDMI 的 60 Hz 刷新率 |
| CPU / SoC | D750/D715 CPU170，170 MHz，NPU 禁用 |
| 启动镜像 | `boot_image.memh`，随综合初始化 Boot SRAM |

## 构建

在本目录用 PowerShell 执行，按安装位置修改 PDS 路径：

```powershell
& 'D:\pango\PDS_2025.2-ads\bin\pds_shell.exe' -file .\build_hdmi_only.tcl
```

脚本从自身目录解析输入，创建工程，依次执行综合、布局布线、时序报告和比特流生成。所需 RTL、约束、IP 文件和 Boot SRAM 镜像都在此目录内；不依赖原作者本地工作区。PDS 可能在内部任务失败时仍返回进程码 0，应同时检查日志中的 `E:`、最终时序报告和新生成的 bit。

输出位置：

- 比特流：`prj_tasks/pnr_1/generate_bitstream/hdmi_in2out_top.sbit`
- 时序报告：`prj_tasks/pnr_1/report_timing/hdmi_in2out_top.rtr`
- 本次冻结产物及验证状态：`artifacts/`、`evidence/BUILD_SUMMARY.json`

`SOURCE_HASHES.json` 记录本次 bit 对应的全部构建输入。修改源码后须重新构建，不能将原 bit 当作修改后的结果。

## 摄像头送视频

电脑主显示器用于工作，连接开发板 HDMI_IN 的输出设置为独立扩展屏。Windows 的**活动信号模式**必须为 1920×1080、60 Hz、148.5 MHz；仅设置桌面分辨率不能排除实际输出为 4K30。接收端 EDID 已限定为 RGB 1080p60。

电脑安装 Python、OpenCV 和 NumPy 后，在交互式桌面运行：

```powershell
python -m pip install opencv-python numpy
python .\host\desktop_hdmi_camera.py --fullscreen-secondary
```

单独运行相机时，默认索引为 0，输出为 PDS1080P；可通过 `--camera-index`、`--monitor-name`、`--display`、`--fps` 修改。推荐通过 `run_local.ps1` 读取本机配置。预览窗口不抢前台、不置顶、不捕获键鼠，不更改 Windows 显示布局。MJPG 必须在宽、高和 FPS 设置之后设置，否则此摄像头可能退回低帧率 YUY2。

状态保存在 `host/hdmi_camera_status.json`，不连续保存视频。创建 `host/hdmi_camera.stop` 可停止预览；再次启动前删除该标记。

## 验证边界

D7500003 已实际下载到 FPGA，远端 bit SHA256 与冻结文件一致，下载返回 0 且 Done=1。电脑摄像头实测约 30.26 fps，FPGA 输入为 1080p60；用户随后确认开发板 HDMI 显示器上的摄像头画面正常。记录见 `evidence/HARDWARE_CHECK.json`。这是本次短时显示检查结果，不代表全面功能验收。

另外已在台式机交互式桌面实测本地入口：直接调用本机 PDS 下载、检查 Done、启动摄像头均通过，实际摄像头约 30.26 fps，见 `evidence/LOCAL_RUNNER_CHECK.json`。五项无硬件检查可用 `python -m unittest discover -s tests -v` 重跑。

本版本的构建、时序和上板状态分别记录在 `evidence/BUILD_SUMMARY.json`；未执行的检查明确标记为未验证。

SoC CPU、UART 下载器和 SD 控制保留；本次没有增加 CPU 应用程序，也没有把 CPU/SD/NPU 的历史测试当作本版本的新验收结果。HDMI 视频路径由硬件驱动。

## 源码来源

SoC 基础来源、已修改模块及参考文件哈希见 `PROVENANCE.md`。保留各源码内已有版权和许可声明；生成的 Pango IP 使用其原有许可条款，本目录不为第三方源码重新指定统一许可证。
