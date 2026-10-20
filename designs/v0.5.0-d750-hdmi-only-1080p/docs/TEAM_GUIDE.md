# 换电脑使用指南：本地下载 + 摄像头 HDMI 显示

这套程序运行在**实际连接开发板 JTAG 和 HDMI_IN 的 Windows 电脑**上，不需要 SSH、Tailscale、固定用户名或固定主屏型号。仓库中的 D7500003 bit 已完成时序检查、JTAG 下载和短时摄像头显示验证。

## 1. 接线和软件

1. 开发板上电，USB JTAG 连接本机。器件必须匹配 PG2L200H-6FBB676 / 对应 PGL200Pro 板卡。
2. 本机 HDMI 输出接板卡 **HDMI_IN**；板卡 **HDMI_OUT** 接用于观看结果的显示器。
3. 本机另外保留一个主工作屏，把 FPGA 这路设为 Windows **扩展显示器**。不要镜像主屏。
4. USB 摄像头接本机，关闭 Windows 相机等占用设备的软件。以太网不需要连接。
5. 安装 PDS 2025.2 ADS 和 JTAG 驱动。打开 PDS 下载服务，确认其本地服务为 `127.0.0.1:65420`。运行脚本时不要同时在 GUI 点下载。
6. 安装 Python 3.11 或 3.12。在本版本目录打开 PowerShell：

```powershell
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r .\host\requirements.txt
Copy-Item .\host\config.example.json .\host\config.local.json
notepad .\host\config.local.json
```

解压/克隆目录可以不同；所有工程输入相对于版本目录解析。建议短路径，例如 `D:\FPGA\hdmi-only`，避免旧版 PDS 的长路径限制。

## 2. 修改本机配置

| 字段 | 如何填写 |
| --- | --- |
| `programmer` | 本机 `cdt_cfg_shell.exe` 的实际路径；JSON 用 `/` 或 `\\` |
| `programmer_port` | 本机下载服务端口，通常 65420；程序只连接 127.0.0.1 |
| `cable_index` / `device_index` | JTAG 链中的实际索引，单板通常都是 0 |
| `camera_index` | 摄像头索引，通常 0；有内置摄像头时 USB 摄像头可能为 1 |
| `camera_fps` | 默认 30；摄像头须支持原生 1920×1080 MJPEG。程序检查实际帧率，不只读设备宣称值 |
| `monitor_name` | 默认 PDS1080P；按 `-Probe` 的输出识别 FPGA 这一路 |
| `display` | 一般保持 null；多台同名屏时填实际源名，例如 JSON 字符串 `"\\\\.\\DISPLAY2"`，不要照搬别人的 DISPLAY 编号 |
| `uart_port` | 默认 null，不采串口；要留 UART 记录时填写本机实际 COM 号，不能照搬 COM7 |
| `uart_baud` / `uart_seconds` | 可选 UART 配置，默认 115200 / 8 秒，最长 15 秒、最大 256 KiB |
| `lease_path` | 默认 `C:/PDS-BoardAgent/r0_board_lease.json`。同一板卡的本地和远程程序必须使用同一路径 |
| `wait_seconds` | 板卡忙时最多等待多少秒，默认 300；不会终止其他任务 |

主工作屏无需是 AOC。程序不自动调整显示布局，也不强行把应用窗口移走。`config.local.json` 和运行日志已加入 Git 忽略规则。

## 3. 首次使用

先检查冻结文件和本机显示器列表（不下载、不打开摄像头）：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\run_local.ps1 -Probe
```

如果旧 bit 尚未初始化 HDMI 接收器，Windows 可能还看不到 PDS1080P。此时先只下载：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\run_local.ps1 -ProgramOnly
```

下载后进入 Windows“设置 → 系统 → 显示”，将 FPGA 输出设为扩展屏。在高级显示中检查这一路的**活动信号模式为 1920×1080、60 Hz**。脚本还会校验 148.5 MHz 像素时钟、2200×1125 对应的信号；仅看到桌面分辨率 1080p 不够，曾出现桌面 1080p、实际输出 4K30 导致板端噪点的问题。59.94 Hz 不属于这次固定 60 Hz 检查范围。

再启动摄像头：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\run_local.ps1 -CameraOnly
```

## 4. 日常一键运行

完成首次接线与显示设置后，用一条命令完成“校验 → 等待板卡 → 下载 bit → 检查 Done → 可选 UART → 启动摄像头 → 验证源端帧率和 HDMI 模式”：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\run_local.ps1
```

它固定使用本发布包的 `artifacts/hdmi_in2out_top.sbit`，不会寻找 latest 或重新综合，也不写启动 Flash。CPU Boot SRAM 镜像已经包含在 bit 中；显示摄像头不需要再下载额外 CPU 应用程序。

命令返回后摄像头继续运行。预览只覆盖 FPGA 扩展屏，不置顶、不抢焦点、不捕获键鼠。手机/其他外部设备摄像头不属于此工具的输入类型。

停止本包的摄像头：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\run_local.ps1 -StopCamera
```

## 5. 如何确认成功

`runs/<时间>/RESULT.json` 分别记录下载和摄像头检查，`program.log` 保留 PDS 输出，`camera_verified.json` 保留帧率和活动信号信息。成功下载必须同时满足正确的 bit SHA256、返回码 0、`The done bit is 1` 和脚本成功标记。

摄像头源端检查会核对原生 1080p MJPG、帧计数增长、实际帧率达到配置值的 75%、独立扩展输出和 1080p60 活动信号。最后仍要看**板卡 HDMI_OUT 接的显示器**，确认画面正常；电脑源窗口截图不能代替板端图像验证。本设计没有 UART IDEN 协议，串口没有 IDEN 不代表 JTAG 下载失败。

## 6. 常见问题

- **连接 65420 被拒绝**：检查本机 PDS 下载服务是否开启、端口是否与配置一致、USB JTAG 驱动是否安装。
- **板卡/lease 忙**：等待其他任务结束。不要删除有效 lease、强占串口或结束别人的下载进程；本地和远程共用同一锁协议。
- **找不到 PDS1080P**：确认 HDMI 方向、先执行 `-ProgramOnly`、重新查看 Windows 显示列表；有多个同名输出时用 `display` 精确选择。
- **程序拒绝主屏全屏**：设置独立扩展输出，把工作屏保留为主屏。
- **摄像头打不开**：关闭其他相机软件，检查摄像头隐私权限及 `camera_index`。
- **帧率只有约 5 fps / 协商成 YUY2**：使用支持 1080p MJPEG 的摄像头。脚本已将 MJPG 设置放到宽、高、FPS 设置之后。
- **全屏噪点或黑屏**：先检查活动信号确实为 1080p60 和 HDMI 接线，再检查 PDS 日志；不要仅依据源窗口判定板卡正常。
- **源码或 bit 哈希不一致**：重新取得完整发布包，不要修改校验清单绕过检查。自改 RTL 要重新构建、冻结并验证自己的版本。

远程操作使用同一个本地入口，见 [REMOTE.md](REMOTE.md)。重建 FPGA 工程见版本根目录 README。
