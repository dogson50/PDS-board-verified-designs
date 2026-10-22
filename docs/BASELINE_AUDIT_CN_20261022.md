# 175 MHz 物理基线与 v0.6 整合审计

审计日期：2026-10-22。详细机器可读数据见 [`evidence/BASELINE_AUDIT_20261022.json`](../evidence/BASELINE_AUDIT_20261022.json)。

原 175 MHz 成功工程的顶层是 `colorbar2hdmi_ddr_test`，约束文件是 `main170.fdc`，其已布线 ADF、route netlist 和多角时序报告哈希已记录，CPU-only 实测 175.014607 MHz、Slow CPU setup slack +84 ps。当前 v0.6 顶层是 `d750_b044_lcd_touch_integration`，使用同一份 `cpu175_pll`（哈希一致），新增 `npu50_pll`、`main175_npu.fdc`、NPU=1、LCD/GT911 和 B044 视频/以太网资源。因此两个工程的顶层网表、时钟集合和资源占用不相同，原 route ADF 不能直接作为 v0.6 成果；只能在副本中验证合法的增量/位置继承。

工作树中已经存在一份此前 v0.6 P&R 报告，但它明确失败：`soc_clk_175` 目标 175 MHz，估算 134.6915 MHz，总 slack -0.855 ns；Slow setup 的 `soc_clk_175→soc_clk_175` WNS -1.290 ns、`soc_clk_175→ref_clk` -1.586 ns、`ref_clk→soc_clk_175` -1.843 ns，4104 个同域端点失败，Recovery 也有 -0.643 ns。它不能被标成 175 MHz PASS。

本轮首次在真实 PDS 2025.2 环境启动了隔离 scratch 综合：license checkout 和 compile PASS，16 线程，`mod-gen` 已完成（1321.899 s，峰值约 4.2 GB），当前仍在综合优化。日志出现大量 `Adm-4088: Not enough DRM resource`，涉及 NPU scratchpad/tensor ROM、CPU L1/L2、Ethernet packet RAM 和视频 FIFO，工具退化为 LUT RAM；这提示资源容量是当前整合的首要瓶颈。P&R/STA/bitstream 尚未因此获得任何 PASS。

下一步依据综合最终资源汇总：如果资源超限，优先收敛 NPU 存储映射和视频 FIFO/DDR 缓冲，保留真实 NPU=1；如果综合通过，再在 scratch 中执行 map/place/route 和多角 STA。原始 175 MHz PDS 数据库保持只读。
