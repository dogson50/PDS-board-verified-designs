# 主机端人脸画框发送器

在装有 USB 摄像头和 B044 网卡的远端 Windows 主机上运行。默认输入为 DirectShow camera index 0，默认输出为 `169.254.82.2:5000`，绑定 `169.254.82.148`。程序把检测框直接绘制到发送帧，FPGA 端无需知道人脸检测协议。

默认模型是 OpenCV Zoo 的 YuNet `host/models/face_detection_yunet_2023mar.onnx`，文件大小约 227 KiB，SHA256 和来源记录在同目录的 `MODEL.json`。YuNet 是轻量级人脸检测模型，适合在摄像头主机 CPU 上做实时推理；本候选只使用检测框，不做身份识别或人脸特征存储。

```powershell
<python> .\host\face_overlay_camera.py --self-test
<python> .\host\face_overlay_camera.py --duration 30 --status-json .\log\face_overlay_30s.json
```

安装依赖前可以先运行无依赖的模型完整性检查：

```powershell
<python> .\host\verify_model.py
```

它会核对 ONNX 文件大小和 SHA256；输出 `PASS` 只说明模型文件完整，不代表摄像头或 FPGA 已经通过实测。

真实板测前不要使用 `--skip-link-check`。`--self-test` 只验证模型加载、画框处理和 RGB565 帧长度，不代表摄像头或 FPGA 实测通过。

程序默认复用仓库中 B044 的 `native_winsock_wirepaced_v2_sender.exe` 和共享内存接口。模型、发送器和每次运行的状态 JSON 都带 SHA256，便于与视频 CRC、帧数和丢帧统计关联。

如果远端 OpenCV 版本不支持 `FaceDetectorYN_create`，先按 `host/requirements.txt` 安装 OpenCV；临时回退可显式指定 OpenCV 自带的 Haar cascade 和 `--model-type haar`，但验收记录必须写明实际使用的模型。
