# 整合执行记录

## 已完成的审查

1. 核对 `origin/main`、`origin/feat/d750-l2-fmax` 和 B044 发布目录。仓库没有一份已经同时包含 D750 175 MHz、LCD/GT911、B044 HDMI、真实 USB 摄像头和 NPU 的已验证工程。
2. 确认远端 USB 摄像头路径是电脑端 `cv2.VideoCapture(camera, cv2.CAP_DSHOW)`，默认 index 0；电脑网卡为 `169.254.82.148`，FPGA 为 `169.254.82.2`，CAM0 UDP 5000，R0 回传 UDP 5001。
3. 建立独立分支 `feat/d750-175-camera-touch-integration`，不使用 Rubber 本地 main 的未推送历史，也没有触碰 `PDS-D750-verify` 和 `PDS-D750-merge-tmp`。
4. 复制 D750 LCD/触摸 PDS 输入，并将 B044 的 RGMII、UDP、W0 准入、R0 回传、视频 DMA 和诊断源保存到 `project/imports/b044/`。
5. 增加主机端人脸检测和画框工具 `host/face_overlay_camera.py`。它通过已有两槽共享内存接口把画框后的 RGB565 帧交给已验证 native sender，避免重新实现 UDP 分片和节拍。
6. 从 OpenCV Zoo 引入 YuNet `face_detection_yunet_2023mar.onnx`，以 MIT 许可证和 SHA256 固定在 `host/models/`；工具记录模型、OpenCV 版本和每帧检测统计。该功能是人脸检测画框，不执行身份识别。

## 下一阶段顺序

### A. 远端主机预检

- 在实际插着 USB 摄像头的 Windows 主机运行网卡、邻居、端口和摄像头预检。
- 先发送确定性 RGB565 图案，再打开 camera index 0；确认 CAM0/R0 的 CRC、帧计数和丢帧统计。
- 不修改网卡地址、不写 Flash/SD、不占用已有实验端口。

### B. 主机画框功能验收

- 固定模型文件和 SHA256，记录 OpenCV、摄像头协商分辨率、检测 FPS、框数量和传输 FPS。
- 优先运行 YuNet；若 OpenCV 版本不支持 `FaceDetectorYN_create`，必须在状态记录中明确标记 Haar 回退，不得把两种模型的性能数据混在一起。
- 使用 `--self-test` 做离线格式检查，再做 30 秒和 60 秒摄像头窗口。
- 画框后的 R0 回传像素 CRC 应与 FPGA 接收/回传路径一致；检测失败只影响框，不应中断视频发送。

### C. 硬件顶层整合

- 以 D750 LCD/触摸 top 和其 W1/R2/R3 CPU DDR ownership 为基础，接入 B044 的 RGMII RX、W0 whole-frame admission 和 R0 mirror TX。
- 维持 W0/R0 给视频，W1/R2/R3 给 CPU；不得复用同一 AXI 写槽或 DDR 帧缓冲地址。
- 将 CPU PLL/IP 替换为已验证 D750 175 MHz 对应的 PLL 输入，保留 170 MHz LCD 版本的 DDR/外设时钟关系，重新生成完整时钟约束。
- NPU 固定为 0；不把 C09 NPU 或 200 MHz 结果写入该候选。
- 添加 B044 RGMII 引脚约束、PHY 时钟 CDC 约束和 HDMI/LCD/GT911 原有引脚约束，逐项检查约束命中。

### D. 验证门禁

1. ModelSim/Verilator：CPU Boot、LCD/GT911 directed、DDR 初始化、W0/R0 视频帧、AXI/CDC 和 CoreMark。
2. PDS：完整综合、布局布线、12 组多角 Setup/Hold/Recovery，检查 CPU 175 MHz、DDR、RGMII 和 HDMI 相关时钟域。
3. 生成 bitstream 前保存 RTL/IP/FDC/PDS 输入 SHA256；不接受只修改 FDC 或继承旧报告的 PASS。
4. 共享板卡只做 SRAM/易失配置，按锁流程下载；先 Boot/DDR stress，再发送确定性图案，最后远端 USB 摄像头 30/60 秒和人脸画框窗口。
5. 单独记录“D750 CPU-only 175 MHz”“B044 独立视频”“整合版”的结果，不能互相继承资格。

## 当前阻塞与止损条件

- Rubber 当前没有 `169.254.82.148` 网卡，也没有可直接调用的 `python` 命令；主机端实测必须在远端摄像头电脑执行。
- D750 LCD top 目前仍是 `colorbar2hdmi_ddr_test`，虽然工程中保存了普通以太网源，但没有接入 B044 的 RGMII/W0/R0 链路。下一步必须做真实顶层合并和重新 P&R，不能只复制源码后宣称整合完成。
- 如果 B044 RGMII/视频岛与 D750 DDR/CPU 的 AXI ownership 或引脚约束冲突，保留当前候选和完整失败日志，回退到独立视频岛，不修改已验证发布目录。
