# 主机端 USB 摄像头人脸画框发送器

这个工具运行在真正连接 USB 摄像头的远端 Windows 主机上。OpenCV 读取 DirectShow camera index 0，YuNet 在主机 CPU 上检测人脸并把矩形画到 BGR 帧，再转换成 RGB565，通过已验证的 B044 native Winsock sender 发送到 FPGA 的 CAM0 UDP 5000。FPGA 不参与这一步的人脸检测；NPU 的实际计算验证另有独立回归和板测门禁。

默认网络参数与 B044 现场配置一致：主机 `169.254.82.148`，板卡 `169.254.82.2`，目标端口 `5000`。R0 回传端口由 B044 native sender 的既有配置处理，脚本本身不接受 `--board-ip`、`--port` 或 `--return-port` 这些别名。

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
  --bind-ip 169.254.82.148 `
  --duration 0 `
  --status-json .\face_overlay_status.json
```

现场不得使用 `--skip-link-check`。需要切换摄像头、分辨率或发送器时，先记录实际参数，再观察 HDMI 画面是否连续、人脸框是否跟随、离开画面后是否消失以及重新进入后是否恢复。

`--model-type haar` 只是在 OpenCV 不支持 `FaceDetectorYN_create` 时的显式回退，不能与 YuNet 的性能数据混用。最终 v0.6 发布必须由用户本人在物理 HDMI 前确认效果；截图、录屏、自检和仿真都不能替代现场确认。