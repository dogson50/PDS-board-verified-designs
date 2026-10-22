# D750 v0.6 SoC 当前进度

更新时间：2026-10-22

## 已完成（本地证据）

- 顶层已配置 `ENABLE_NPU=1`、CPU `cpu175_pll`、NPU `npu50_pll`。
- `main175_npu.fdc` 已声明真实 `npu_clk_50` generated clock。
- 完整顶层 RTL lint：PASS（0 errors / 0 warnings）。
- NPU endpoint、NPU SoC、shared DMA、CPU+NPU、视频 DMA AXI BRAM 仿真：PASS，证据见 `designs/v0.6.0-d750-175-camera-touch-integration/evidence/sim/`。
- YuNet 模型 SHA256：`8f7975fd...`（完整值见 `evidence/BASELINE_INPUTS.json`）。
- 本地分支 HEAD：`4c924af`；相对远端整合分支领先 10 个提交；尚未 push。
- PDS 2025.2 shell 和 ModelSim 可执行文件已确认存在。

## 当前状态

- RTL：PASS
- PDS 综合/P&R/多角 STA：PENDING（下一步执行真实 PDS 探测和综合）
- bitstream：PENDING
- FPGA CPU/DDR/CoreMark：PENDING
- FPGA NPU 实际计算：PENDING
- USB 摄像头→以太网→DDR→HDMI：PENDING
- LCD/GT911 及 CPU+NPU+视频并发：PENDING
- 主机 YuNet：Rubber 缺少 cv2，必须在真实远端 Windows 摄像头主机验证
- GitHub push：LOCKED，用户现场验收前禁止

## 当前执行与下一步

1. 保存 PDS 版本、许可证和命令行探测日志。
2. 审计原 175 MHz PDS/ADF 与 v0.6 RTL、PLL、FDC、RAM 映射、综合参数和物理结果差异。
3. 在原工程副本上尝试增量/位置继承，不改原始数据库。
4. 若继承不可行，运行 v0.6 NPU=1/175 MHz 综合并记录真实失败原因，再决定合法的整机降频候选。
5. 继续板级和视频整机验证；未达到现场演示条件前不结束主任务。

## 真实阻塞

- 当前尚未取得同一 v0.6 bitstream，因此不能进行整机板测。
- Rubber 本机没有远端 USB 摄像头主机的 `169.254.82.148` 和 cv2 环境，主机检测需要在远端 Windows 执行。
- 现有 `designs/v0.6.0-d750-175-camera-touch-integration/AGENTS.md` 是旧候选规则（要求 NPU=0）；本文件和用户最新指令明确当前 v0.6 必须 NPU=1。
