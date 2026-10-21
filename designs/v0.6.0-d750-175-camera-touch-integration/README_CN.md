# D750 175 MHz + USB 摄像头人脸画框 + HDMI/LCD/GT911 整合候选

本目录是独立整合候选，基线为已验证的 D750 175 MHz CPU、`origin/main` 中已验证的 LCD/GT911/FreeRTOS 工程，以及 B044 以太网摄像头到 HDMI 的冻结输入。

当前阶段先固定主机端视频链路：

```text
远端 Windows USB 摄像头 index=0
  -> OpenCV 人脸检测
  -> 在 BGR 帧上绘制矩形
  -> RGB565
  -> 已验证 B044 native Winsock CAM0 UDP :5000
  -> FPGA W0 / DDR / R0 / HDMI
```

`host/face_overlay_camera.py` 只增加主机端处理，继续调用 B044 已验证的 native sender，不改变 CAM0 包格式、UDP 端口或 FPGA 接收 RTL。默认模型是随本候选固定的 OpenCV Zoo YuNet `host/models/face_detection_yunet_2023mar.onnx`；运行记录会写入模型 SHA256、OpenCV 版本、协商分辨率、检测框数量、帧率和错误。Haar 只作为显式回退，不能与 YuNet 的性能数据混用。

`project/` 是从 D750 LCD/触摸发布版复制的独立 PDS 输入。`project/imports/b044/` 保存 B044 以太网视频岛和 DMA/诊断源，作为下一阶段顶层合并的输入。当前没有把 B044 top 直接替换 D750 top，也没有生成新的 bitstream；这样可以避免把 C09 200 MHz 或 B044 独立工程的资格误继承给 D750 整合版。

## 当前证据边界

| 项目 | 状态 |
|---|---|
| D750 175 MHz CPU-only | 已有独立实板证据，见 `evidence/BASELINE_INPUTS.json` |
| D750 LCD/GT911/FreeRTOS | `origin/main` 已验证，仍作为冻结输入 |
| B044 USB 摄像头到 HDMI | 独立 bitstream 已有 30/60 秒证据，不能代表本整合版 |
| 主机端人脸画框工具 | 本目录已实现，需在远端 Windows 摄像头主机运行 |
| D750+B044+LCD/触摸 PDS | 尚未完成，必须重新综合、P&R、STA 和功能验证 |
| 整合版 bitstream/实板 | 尚未生成，不能宣称已打通 |

所有硬件实验只在本分支进行。不得修改 `main`、历史 verified 目录、v0.5 工程或队友的 D750 175 MHz 分支。
