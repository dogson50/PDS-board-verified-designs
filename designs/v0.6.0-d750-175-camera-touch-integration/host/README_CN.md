# 主机端 USB 摄像头人脸画框发送器

正式V1入口为`run_v1_demo.ps1`，默认Verify不触碰硬件；BoardTest/Demo见[启动说明](../docs/LIVE_DEMO_125_CN.md)。用户已现场确认并授权独立分支上传。演示已安全停止、锁释放，保留远端环境，不重新占用队友板卡。下文早期PENDING为历史状态。

这个工具运行在真正连接 USB 摄像头的远端 Windows 主机上。OpenCV 读取 DirectShow camera index 0，YuNet 在主机 CPU 上检测人脸并把矩形画到 BGR 帧，再转换成 RGB565，通过已验证的 B044 native Winsock sender 发送到 FPGA 的 CAM0 UDP 5000。FPGA 不参与这一步的人脸检测；NPU 的实际计算验证另有独立回归和板测门禁。

板卡为`169.254.82.2:5000`。当前已确认的Xiaojun主机绑定IP为`169.254.188.46`、网卡MAC为`A4-0C-66-16-EE-E1`；历史`169.254.82.148`不作为当前主机身份。发送前脚本只读核对网卡和永久邻居。当前SoC候选关闭UDP/5001诊断回传，保留FPGA DDR到HDMI的视频读通道。

## 安装和模型检查

```powershell
python -m pip install -r .\host\requirements.txt
python .\host\verify_model.py
```

模型是 OpenCV Zoo YuNet：`host/models/face_detection_yunet_2023mar.onnx`。`MODEL.json` 固定记录来源、大小和 SHA256；现场运行记录也会写入模型和 native sender 的 SHA256。

## 离线自检

不连接摄像头时，只检查模型加载、画框函数和 RGB565 帧长度：

```powershell
python .\host\face_overlay_camera.py --self-test
```

这个自检不能代替网络、摄像头、FPGA 或 HDMI 验收。

## 现场运行

连接 USB 摄像头、板卡网线并确认主机网卡地址后运行：

```powershell
python .\host\face_overlay_camera.py `
  --camera 0 `
  --target-ip 169.254.82.2 `
  --target-port 5000 `
  --bind-ip 169.254.188.46 `
  --interface-mac A4-0C-66-16-EE-E1 `
  --duration 0 `
  --status-json .\face_overlay_status.json
```

现场不得使用 `--skip-link-check`。需要切换摄像头、分辨率或发送器时，先记录实际参数，再观察 HDMI 画面是否连续、人脸框是否跟随、离开画面后是否消失以及重新进入后是否恢复。

`--model-type haar` 只是在 OpenCV 不支持 `FaceDetectorYN_create` 时的显式回退，不能与 YuNet 的性能数据混用。最终 v0.6 发布必须由用户本人在物理 HDMI 前确认效果；截图、录屏、自检和仿真都不能替代现场确认。

## SoC125/150 板测入口

`run_soc_bringup.py`在真实Windows主机运行，复用v0.5工具目录中的共享访问锁和硬件SRAM Loader。在同一次独占会话中执行易失JTAG下载、UART测试及测频，避免两次取锁之间被其他任务重新配置：

```powershell
python host/run_soc_bringup.py loader/loader.bin `
  --selected-build selected_build.json `
  --bitstream candidate.sbit `
  --output board_uart_checks
```

`selected_build.json`必须记录真实`timing_status=PASS`、`timing_coverage_status=PASS`、`rtl_sim_status=PASS`、`enable_npu=1`、`cpu_hz`、bitstream的`sha256`和匹配测试镜像的`loader_sha256`；不能在验收项未通过时手填PASS。时序覆盖审查必须包括时钟、CDC和IO，报告内部检查PASS不足以解除门禁。运行期间不得有其他板卡任务；镜像旁必须有`LOADER_IMAGE.json`。脚本只接受`.sbit`、校验哈希、检查唯一PG2L200H器件并记录DONE=1，拒绝复用一次旧下载结果冒充本次配置。PDS配置工具默认位于远端`D:/pango/PDS_2025.2-ads/bin`，可用`--pds-bin`指定现有安装。不会生成bitstream或写Flash/SD。

镜像以地址0、256B包实际加载，低8KiB为显式零填充、CPU入口保留0x2000，与RTL回归一致。脚本检查DDR stress、NPU算术/raw GEMM/DMA/IRQ标记；用64位mcycle和Windows QPC的UART往返时间上下界测频，测量跨度覆盖32位计数器回卷。失败立即保留原始UART与JSON，不把基础测试当成物理HDMI、LCD/触摸或完整SoC PASS。

2026-10-23的SoC125 r11已有真实Boot/DDR/NPU/测频、GUI完整加载/CRC、CoreMark双模式以及90秒真实摄像头发送和CPU/NPU并发证据。通过GUI/回归参数可执行上述完整自动化检查；现场画框、触摸与用户批准仍PENDING。详见[现场演示与恢复](../docs/LIVE_DEMO_125_CN.md)。

`hold_live_demo.py`在完整自动化结果与bitstream哈希通过门禁后取得共享锁，保持摄像头发送并监视真实CPU心跳、NPU IRQ Golden和触摸坐标。用输出目录下`STOP`文件优雅停止；`READY_FOR_USER_VIEW_NOT_ACCEPTED`绝不是整机PASS。演示期应使用该保持器，避免单独发送器与JTAG任务争用板卡。
