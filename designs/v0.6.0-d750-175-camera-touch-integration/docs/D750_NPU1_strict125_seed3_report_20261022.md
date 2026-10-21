# D750 + NPU=1 严格 125 MHz 候选报告（已更新）

> 本文件中的早期“尚未生成 bitstream/CPU+NPU 未通过”结论已经被 2026-10-22 的后续验证 superseded。最终收尾报告见 [`docs/D750_NPU1_integrate_report_20261022.md`](D750_NPU1_integrate_report_20261022.md)。

## 当前有效结论

`npu125_strict_seed3` 是当前 NPU=1 整机候选。它使用真实 `cpu125_pll` 和匹配 FDC，已完成 PDS 综合、布局布线、Slow/Fast 多角 STA，报告为 `Design Summary : All Constraints Met`。`soc_clk_125` 的 P&R 估算为 131.6656 MHz，Setup WNS 为 +0.405 ns；`ref_clk` 估算为 147.6669 MHz，Setup WNS 为 +1.228 ns。

同一 routed ADF 已成功生成 bitstream：

- `evidence/pds_npu125_strict_seed3/d750_b044_lcd_touch_integration.sbit`
- SHA256：`305A095D3EA098E5C8C63AB4CB668B358BDAE67AC1AF2C386A728700D7DE115D`

ModelSim 已通过 CPU+NPU、NPU endpoint、共享 DMA、NPU SoC 和 DMA AXI BRAM 回归，原始日志位置和 PASS 行记录在最终收尾报告中。

## 尚未完成

本候选仍未完成共享板卡易失 JTAG 下载、实际测频、Boot、DDR stress、NPU 实际任务、USB 摄像头到 HDMI、LCD/GT911 并发和整机 CoreMark 实测。因此它是“P&R/仿真/bitstream 已具备、实板待验收”的正式候选，不能宣称整机已经上板通过。

175 MHz D750 CPU-only 实板结果仍是独立历史基线，不能外推为 NPU=1 整机频率。
