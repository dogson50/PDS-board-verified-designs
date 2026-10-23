# v0.6 125 MHz 现场演示与恢复

## V1正式入口（当前状态）

用户已完成现场功能确认，并另行授权仅V1分支上传及安全清理。演示已按授权停止、共享锁释放，保留远端runtime。下文早期“尚未授权/演示运行中”为历史记录。

在完整检出的V1仓库根目录，Windows主机先安装`host/requirements.txt`列出的依赖（路径以本设计目录为前缀）；模型和native sender已包含，不重复下载。默认Verify只查SHA/输入/CRC/依赖，不访问板卡。只有队友交还板卡后才运行BoardTest；必须先取得共享锁，原脚本自动完成。

```powershell
$v1='./designs/v0.6.0-d750-175-camera-touch-integration/host/run_v1_demo.ps1'
& $v1 -Mode Verify
# 真正连接USB摄像头的Windows主机：每次使用全新目录
& $v1 -Mode BoardTest -Python 'C:/Users/xj_desktop/AppData/Local/Programs/Python/Python312/python.exe' -Output ./board-new
& $v1 -Mode Demo -Python 'C:/Users/xj_desktop/AppData/Local/Programs/Python/Python312/python.exe' -BoardResult ./board-new/RESULT.json -Output ./demo-new
# 另一终端停止；摄像头退出后才释放锁
New-Item -ItemType File ./demo-new/STOP
```

`-PdsBin`默认远端真实安装`D:/pango/PDS_2025.2-ads/bin`；网卡默认if14/IP169.254.188.46/MAC A4-0C-66-16-EE-E1。换机器需明确提供真实`-BindIP`/`-InterfaceMac`，不能绕过身份检查。Demo要求20分钟内、同固件的板测结果且镜像未被其他任务更换；断电或身份不明必须重跑BoardTest。包装器复用已验收的板测与保持器，不改其实现逻辑。

远端保留目录`C:/Users/xj_desktop/d750_v06_runtime_20261022/soc125-hdmi180-qualified-r1`可按下文原命令恢复；不要重用旧RESULT冒充新板测，不写Flash/SD。仅V1上传已获授权，main/Tag/Release仍禁止。

当前是 NPU=1 完整 SoC 的阶段一功能版本，用户已确认物理HDMI实时/动态画框、连续画面和LCD触摸操作正常，尚未授权发布。CPU 目标125 MHz，实测约125.011 MHz；NPU50 MHz，Scratchpad4×128，CPU Cache不变，UDP/5001诊断回传关闭，DDR→HDMI主视频通道保留。175 MHz只属于受保护的历史独立CPU基线。匹配产物见`../artifacts/soc125_field_accepted_20261023/README_CN.md`。

## 本轮实板证据

正式测试记录：`../evidence/soc125_hdmi180_20261023/board-bringup-r11-gui-npu-video/RESULT.json`。

- 相同bitstream SHA256：`b4a55ebb7e06d7176e6a20d9362d78fe4471b2e851bf4ecfb7f4f5e053a4b2e9`；GUI r4 bundle：`2e4d1ff2360787dce0614257657ce1e41ed71c7dc403663d10d6a28e9b7a0ab5`。
- 易失JTAG、下载后DONE=1、真实UART/XSD1完整应用加载及CRC通过；不写Flash或SD。
- 实测CPU中点125.010987 MHz，上下界124.993254～125.028721 MHz；独立Windows QPC参考和64位mcycle计数，包含UART往返不确定度。
- 缓存及非缓存DDR各128KiB、两模式stress通过；NPU INT8算术、16×16×64 raw GEMM、native channels1/8/16、DDR DMA及实际RTOS中断/Golden通过。
- CoreMark Performance：11000次，2040609333周期，16324ms，5.390546746 CoreMark/MHz，673.877571 CoreMark/s。Validation：11000次，2052122563周期，16416ms，5.360303618 CoreMark/MHz。CRC、运行时长、tick和中断检查通过。这是FreeRTOS交互系统配置，不能与历史裸机数据直接宣称微架构提升。
- 真实USB摄像头/YuNet/CAM0提交903帧，约9.85 FPS；90秒窗口内49次NPU周期Golden，CPU心跳和IRQ均正常。当时无人脸；这不是物理HDMI、人脸框或完整SoC验收PASS。

## 现场检查

USB摄像头连接在Xiaojun Windows主机；HDMI显示器必须连接FPGA输出端并选择正确输入。主机YuNet检测并画框，RGB565经B044 Ethernet→FPGA DDR→HDMI显示。NPU独立执行真实INT8/GEMM及周期DMA Golden，**本版人脸模型不在FPGA NPU运行**。

请依次观察：真实摄像头视频、人脸进入出现框、移动跟随、离开消失、重入恢复，以及连续运行无明显花屏或中断；同时实际点击LCD/GT911，确认界面与触摸坐标正常。日志里的初始化和IRQ边沿不等于物理触摸验收。

本轮上述现场项目用户已回复“以上功能均正常”，不必重复请求。记录见`../evidence/soc125_hdmi180_20261023/USER_FIELD_CHECK_20261023.json`。保持器的自动化状态仍可能写`READY_FOR_USER_VIEW_NOT_ACCEPTED`，它不能自行记录用户反馈；以独立现场记录为准，不修改正在运行的保持器。

当前SD FAT/CHFONT.BIN字体CRC通过，但`SYSTEM/VERSION.TXT`缺失（FatFs FR_NO_FILE），完整图标/模型资源包未验收，不修改SD或隐藏此错误。Scratchpad4-bank不支持固定bank6/7自动卷积，不能声称已运行完整YOLO网络。

## Windows主机启动与停止

实际运行目录：`C:/Users/xj_desktop/d750_v06_runtime_20261022/soc125-hdmi180-qualified-r1`。先确认没有其他板卡会话；所有操作使用既有共享锁。

如果FPGA刚断电或镜像身份不确定，先在此目录重新验证（约数分钟），不要仅启动发送器：

```powershell
$py='C:/Users/xj_desktop/AppData/Local/Programs/Python/Python312/python.exe'
$root='C:/Users/xj_desktop/d750_v06_runtime_20261022'
$camera="$root/designs/v0.6.0-d750-175-camera-touch-integration/host/face_overlay_camera.py"
$tools="$root/designs/v0.5.0-d750-lcd-touch-freertos-o3/tools"
$attempt='board-check-'+(Get-Date -Format yyyyMMdd-HHmmss)
& $py -u run_soc_bringup.py loader.bin --selected-build selected_build.json --bitstream d750_b044_lcd_touch_integration.sbit --tools $tools --output $attempt --gui-firmware "$root/gui125-runtime-r4/source/software/freertos_demo/build/freertos_demo.bin" --gui-regression gui_regression_r4.json --camera-script $camera --camera-seconds 90
```

只有上述结果为`UART_BRINGUP_PASS_NOT_COMPLETE_SOC_ACCEPTANCE`，才在原镜像仍运行时启动演示保持器：

```powershell
$demo='live-demo-'+(Get-Date -Format yyyyMMdd-HHmmss)
& $py -u hold_live_demo.py --board-result "$attempt/RESULT.json" --bitstream d750_b044_lcd_touch_integration.sbit --camera-script $camera --tools $tools --output $demo
```

保持器占用共享板卡锁和COM7，持续记录`DEMO_STATUS.json`、`camera_status.json`、`live.uart`及`camera.log`。`READY_FOR_USER_VIEW_NOT_ACCEPTED`只表示新鲜视频帧、CPU心跳、NPU Golden达到自动化观察门槛，**不代表HDMI通过或用户已批准**。现场保持期间不要下载其他镜像。

在同一Windows主机运行以下命令可优雅停止，摄像头退出后才释放共享锁：

```powershell
New-Item -ItemType File -Path "$demo/STOP"
```

SSH会话关闭会终止其普通子进程；需要跨SSH保持时，使用隐藏的WMI `Win32_Process.Create`启动保持器，并检查独立会话中进程及`DEMO_STATUS.json`持续更新。仅看到进程创建成功不足以判定演示在运行。当前运行实例与PID以根目录`evidence/ACTIVE_PROGRESS.json`为准。

## 故障恢复与发布门禁

黑屏时先检查FPGA HDMI输出口、显示器输入和板卡网线；当前网卡必须为if14、1Gbps、`169.254.188.46/16`、MAC `A4-0C-66-16-EE-E1`，板卡永久邻居为`169.254.82.2 -> 02-00-00-00-56-40`。不要跳过网卡身份检查，也不要使用历史主机IP/MAC。R0回传关闭，主机发送统计不能证明FPGA接收或显示。

若出现NPU/IRQ异常、心跳停滞或摄像头退出，先保存上述日志并停止保持器，再用新输出目录重新执行完整验证；不得在演示会话持锁时并行JTAG，也不得烧写Flash/SD。

现场功能已确认，但用户尚未单独批准上传，GitHub Push、main合并、Tag/Release和分支删除仍全部禁止。任何影响RTL、PLL、FDC或固件的后续修改均须重新验证并获对应批准。分支删除需要发布后另外提交审计清单并取得确认。
