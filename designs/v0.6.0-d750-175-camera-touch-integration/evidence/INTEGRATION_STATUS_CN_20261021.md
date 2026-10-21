# D750 175 MHz + B044 摄像头 + LCD/GT911 整合状态（2026-10-21）

## 本轮完成

本轮在 `feat/d750-175-camera-touch-integration` 工作树完成了候选顶层的真实 RTL 接线：

- 顶层模块改为 `d750_b044_lcd_touch_integration`。
- CPU/AXI/SD/UART 使用 `cpu175_pll`，CPU 时钟约束改为 175 MHz（125 MHz 参考时钟的 35/25 倍频）。
- D750 的 LCD、GT911、DDR、HDMI、SD、UART 保留在同一顶层。
- 远端 USB 摄像头链路接入：
  `RGMII -> ethernet_video_link -> UDP CAM0/5000 parser -> pc_w0_admission -> B044 DMA W0 -> DDR -> DMA R0 -> HDMI`。
- R0 帧序号接口接入 Ethernet 回传镜像；NPU 参数保持默认关闭（`ENABLE_NPU=0`）。
- W0 使用 B044 `DMA4DDR_ctrl_v1` 的 `W0_PACKET_MODE=1`、abort/commit 诊断接口；R0 使用 `R0_FRAME_DESCRIPTOR_ENABLE=1`。
- PDS 文件清单改为 B044 packet-mode DMA、B044 Ethernet/CDC/PHY 源码、175 MHz PLL，并设置整合顶层。
- 新增 `main175.fdc`：175 MHz CPU 时钟、125 MHz DDR 参考/UI、74.25 MHz HDMI、RGMII RX 7.2 ns 时钟与板级 PHY 引脚/输入延迟约束。

## 已执行的检查

以下日志保存在本目录的 `evidence/sim/rtl_20261021_candidate/`：

| 检查 | 结果 |
|---|---|
| D750 整合顶层 ModelSim `vlog -sv -lint` | PASS，0 errors / 0 warnings |
| CPU PLL + Ethernet/RGMII/UDP/CDC + packet admission + B044 DMA + 整合顶层联合编译 | PASS，0 errors / 0 warnings |
| B044 DMA 全部 Verilog 源码 `vlog -sv -lint` | PASS，0 errors / 0 warnings |
| 约束引用的脚本文件存在性检查 | PASS，所有 `run_integration.tcl` 文件存在 |

这些是 RTL 编译/静态检查和模块级接线证据，不能等同于整机 P&R 或实板证据。

## 尚未完成，必须重新执行

当前 Rubber 环境没有 `pds_shell.exe`，所以本轮没有执行：

- PDS 综合、布局布线；
- Slow/Fast 多角 Setup/Hold、Recovery/Removal、DDR/CDC/RGMII STA；
- 175 MHz 整合版 bitstream；
- FPGA 下载、实测 CPU 时钟、DDR stress、LCD/GT911；
- 真实 HDMI 物理输出；
- 远端 Windows USB 摄像头 + YuNet 30/60 秒运行；
- CPU + 视频 + 触摸并发回归。

D750 CPU-only 175 MHz、B044 视频独立测试、LCD/GT911 独立测试均不作为本整合候选的通过证据。整合版必须在 PDS 和共享板卡上重新验收。

## 下一步执行顺序

1. 在有 PDS 2025.2 的主机上运行 `project/run_integration.tcl`，先完成综合，再完成完整 P&R/多角 STA；任何约束异常先修复，不以 false-path 或放宽时序替代收敛。
2. 生成与 `cpu175_pll.v`、`main175.fdc`、当前 RTL 完全匹配的 bitstream，并记录综合/P&R/STA 报告和 SHA256。
3. 通过共享锁在板卡上做易失 JTAG 下载，依次检查 CPU Boot、DDR、LCD/GT911、HDMI、RGMII/UDP 接收和 R0 回传。
4. 在真正连接 USB 摄像头的远端 Windows 主机运行 `host/face_overlay_camera.py`，确认 YuNet 画框后的 RGB565 CAM0 帧可稳定传到 HDMI。
5. 做 CPU+视频+触摸并发、多次复位恢复和长时间稳定性测试，再决定是否冻结候选。

当前结论：RTL 整合候选已经形成并通过本地联合编译，175 MHz 的整机频率、功能和实板资格仍为 **PENDING**。
