# v0.6 D750 SoC 整合状态（2026-10-22）

本目录是唯一的 v0.6 整合候选，当前工作树为 `A:\PDS-D750-175-camera-touch`，分支为 `feat/d750-175-camera-touch-integration`。正式顶层已经固定为 `ENABLE_NPU=1`，CPU 使用 `cpu175_pll`，NPU 使用真实 `npu50_pll`。175 MHz CPU-only 物理实现和 B044 视频版本仍作为独立历史基线引用，不能外推为整机通过。

## 当前模块配置

- 顶层：`d750_b044_lcd_touch_integration`
- CPU/AXI/Boot/SD/UART 应用时钟：`cpu175_pll`，目标 175 MHz
- NPU 时钟：`npu50_pll`，由 125 MHz `ref_clk` 生成 50 MHz
- NPU：`ENABLE_NPU=1`，包含 PF26 native tensor、MMIO CDC、shared DMA、IRQ 和 DDR 接口
- 视频：远端 Windows USB 摄像头 → 主机 YuNet 画框 → RGB565 CAM0/UDP 5000 → B044 RGMII → DDR W0/R0 → HDMI
- LCD/GT911/FreeRTOS/UART/SD：保留在 D750 整合顶层
- 主机人脸检测：`host/face_overlay_camera.py`，YuNet 运行在远端 Windows 主机；这不代表 FPGA NPU 已完成人脸推理

## 已完成（PASS）

| 项目 | 结果 | 证据 |
|---|---|---|
| NPU=1 完整顶层 RTL lint | PASS，0 errors / 0 warnings | `evidence/sim/rtl_20261022_npu1_175/full_top_vlog_npu1_175.log` |
| NPU endpoint | PASS，16 通道 native tensor、读写错误注入、保护区、IRQ | `evidence/sim/rtl_20261022_npu1_175/endpoint_clean/run_final_vopt.log` |
| NPU SoC 子系统 | PASS，MMIO、native tensor、共享 DDR、错误恢复、fence | `evidence/sim/rtl_20261022_npu1_175/npu_soc/run_complete.log` |
| shared DMA | PASS，CPU/SD/NPU 并发、ownership、4 KiB 和最大长度 | `evidence/sim/rtl_20261022_npu1_175/shared_dma/simulation.log` |
| CPU+NPU directed 回归 | PASS，CPU MMIO、NPU 命令、IRQ、DDR 模型 | `evidence/sim/rtl_20261022_npu1_175/cpu_npu/simulation.log` |
| 视频 DMA AXI BRAM 控制回归 | PASS，256 像素、0 bubble、0 error | `evidence/sim/rtl_20261022_npu1_175/dma_axi_bram/simulation.log` |

机器可读汇总见 `evidence/sim/rtl_20261022_npu1_175/RESULT.json`。这些是 RTL/子系统仿真结果，不能替代完整 SoC 的 P&R、bitstream 或 FPGA 实测。

## 尚未通过（PENDING）

- 当前环境尚未提供可用的 `pds_shell.exe`，所以 NPU=1/175 MHz 的完整综合、布局布线、Slow/Fast Setup/Hold、Recovery/Removal、CDC、DDR、RGMII 和 HDMI 时序仍为 PENDING。
- 没有与当前 RTL、PLL、FDC 和 PDS 数据库匹配的新 bitstream。
- 尚未对当前候选执行共享板卡易失 JTAG 下载、实际 CPU 测频、Boot、DDR stress、NPU 任务、CoreMark/CRC 和长时间稳定性测试。
- 尚未在真实 USB 摄像头 Windows 主机上运行 YuNet，并通过 B044 输出到物理 HDMI；LCD/GT911 和 CPU/NPU/视频并发也未验收。
- Rubber 本机缺少 cv2，主机端 --self-test 尚未在真实摄像头 Windows 主机执行；安装 host/requirements.txt 后再测。
- `npu125_strict_seed3` 的 P&R/bitstream/JTAG 阶段记录和 175 MHz CPU-only 实测，只能作为对照或调试输入，不能作为当前 v0.6 整机证据。

## 现场演示门禁

最终交付以用户在真实 FPGA 板卡前亲自看到“USB 摄像头实时画面、人脸框跟随、离开后消失、重新进入后恢复”的 HDMI 效果为准。完成 PDS、bitstream 和初步板测后，必须先停止会影响演示环境的修改，并通知用户现场验收。只有收到明确文字：

> 我确认 v0.6 实板人脸画框效果没问题，可以上传。

之后才允许推送 GitHub、创建 Tag 或发布 Release。当前规则下，所有提交仅保留在本地；`evidence/sim/rtl_20261022_npu1_175/RESULT.json` 中的 `github_push_allowed` 必须保持 `false`，直到用户确认。验收后若修改 RTL、PLL、FDC、固件或脚本，必须重新验收。

## 可复现入口

1. 在 PDS 2025.2 主机执行 `project/run_integration.tcl`，确认它引用 `main175_npu.fdc`。
2. 运行 `project/snapshot/npu/tests/npu_endpoint_sources_fixed.f` 对应的 endpoint 回归；当前正式结果已归档在 `evidence/sim/rtl_20261022_npu1_175/endpoint_clean/`。
3. 具备 PDS 后，重新生成与当前 RTL、`cpu175_pll`、`npu50_pll` 和 `main175_npu.fdc` 完全匹配的 bitstream，再申请共享板卡锁进行易失 JTAG 测试；禁止写 Flash/SD。
4. 远端 Windows 主机运行 `host/face_overlay_camera.py`，确认 YuNet 模型哈希、摄像头 index、UDP 5000/5001、帧率和丢帧统计后再连接物理 HDMI。


