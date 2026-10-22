# v0.6 D750 175 MHz + NPU + 摄像头/HDMI/LCD 整合候选

这是当前唯一的 v0.6 SoC 整合工程。它在本地 `feat/d750-175-camera-touch-integration` 分支开发，保留历史 verified 工程、main、v0.5 和独立 175 MHz CPU 物理基线。

## 当前配置

- D750 CPU、AXI、Boot、SD、UART：`cpu175_pll`，目标 175 MHz
- PF26 NPU：`ENABLE_NPU=1`，`npu50_pll` 为 50 MHz
- B044：RGMII/UDP CAM0、DDR 视频 DMA、HDMI 和 R0 回传
- LCD/GT911/FreeRTOS：沿用 D750 LCD/触摸工程
- 人脸检测：远端 Windows USB 摄像头由 OpenCV 读取，YuNet 在主机运行并把框画进 RGB565 图像；FPGA NPU 的计算验证单独记录，不能把主机 YuNet 结果当作 NPU 推理

## 验证状态

当前已通过 NPU=1 顶层 RTL lint、NPU endpoint、NPU SoC、shared DMA、CPU+NPU directed 和视频 DMA AXI BRAM 仿真。完整 PDS/STA、匹配 bitstream、整机 FPGA、CoreMark、DDR stress、真实摄像头到 HDMI、LCD/触摸和并发稳定性仍为 PENDING，详见 [中文状态报告](docs/INTEGRATION_STATUS_CN_20261022.md) 和 `evidence/sim/rtl_20261022_npu1_175/RESULT.json`。

## 启动主机端演示

在连接真实 USB 摄像头的远端 Windows 电脑上运行：

```powershell
python host/face_overlay_camera.py --camera 0 --target-ip 169.254.82.2 --target-port 5000 --bind-ip 169.254.82.148 --status-json .\\face_overlay_status.json
```

演示前先用确定性 RGB565 测试帧检查网卡、CAM0/5000、R0/5001 和帧统计，再切换到摄像头。主机端 YuNet 模型路径和 SHA256 会写入运行记录。Rubber 电脑没有摄像头时，不得用离线视频或截图冒充现场验收。

## 构建与板测

PDS 入口为 `project/run_integration.tcl`，约束为 `project/main175_npu.fdc`。只有在综合、布局布线、多角 STA、CDC、DDR、RGMII、HDMI 和 bitstream 全部对应同一份 RTL 后，才可进行共享板卡易失 JTAG 下载。禁止写 Flash/SD。

## 发布门禁

PDS 或仿真 PASS 不等于整机通过。最终必须由用户在真实板卡前看到实时人脸画框并明确回复：

> 我确认 v0.6 实板人脸画框效果没问题，可以上传。

在这句话之前禁止任何 GitHub push、main 合并、Tag 或 Release。当前只允许本地修改、仿真、PDS、易失板测和本地 commit；验收后若修改影响功能的文件，必须重新验收。
