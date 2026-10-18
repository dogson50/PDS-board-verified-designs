# D750：D635 派生 170 MHz 时序通过并已上板

保留版本：`D750_D715_HOLD_MARGIN_100_50`。CPU 与总线标称 170 MHz，NPU 关闭。继承 D715 的 RTL、综合网表、布局和初始布线，仅重跑最后的 hold 优化与时序分析。

## 改动及原因

D715 的原始布线 CPU setup 为 +0.010 ns，但默认 hold 优化后 DDR PHY 跨时钟 setup 降至 −0.034 ns。D750 保持 hold 修复开启，将额外修复目标从 cross-SRB/clock-tree 的 200/100 ps 改为 100/50 ps。实际 STA 时钟、setup/hold 要求、CDC/reset 例外及区域约束全部未变。不是关闭 hold 检查，也没有新增 false path 或 multicycle。

全新全流程复现参数见 `full_rebuild_NOT_RUN.tcl`（仅准备，未运行；新 P&R 不保证重现同样余量）。精确恢复请使用归档 `frozen_project.zip`、`database/`、原运行 `run.tcl` 和 `generate_bit.tcl`。源文件与约束在 `frozen_source.zip`，逐文件 SHA256 见 `SOURCE_HASHES.json`。

## 最终多角布线报告

PDS ADS 2025.2 / PG2L200H-6-FBB676，报告显示 **All Constraints Met**。12 组 summary（快慢角 setup、hold、recovery、removal、skew、minimum pulse width）全部无失败端点。

| 项目 | 最差余量 |
|---|---:|
| CPU setup，slow | +0.010 ns |
| DDR PHY 跨时钟 setup，slow | +0.006 ns |
| 全部 hold，slow/fast | +0.021 ns |
| recovery，slow | +0.257 ns |
| removal，所有角 | +0.164 ns |
| skew，所有角 | +0.211 ns |
| minimum pulse width，所有角 | +0.035 ns |

TNS/THS 均为 0。原始报告完整无损压缩存档；`timing_summary.txt` 可直接阅读。现有外部未约束 IO 与 CDC/reset 例外保持原样，不能把此结果扩展为所有外部接口均已签核。

## 新鲜上板结果

- 下载确切 D750 `.sbit` 至 FPGA SRAM，JTAG done bit=1，工具确认成功。
- 四次 64 位周期采样跨三个 10 秒区间，PC QPC 给出的 CPU 频率交集为 170.204729–170.247939 MHz，约 170.23 MHz；它是独立实测见证，不是实验室校准结果。
- 私有 DDR 地址 `0x84000000` 运行原版 EEMBC CoreMark 算法（固定 commit，2K，10000 次），端口按 170000000 Hz 换算；两组均 >10 秒且五项 CRC 与既有原生主机 oracle 一致。
- performance：1,868,713,708 cycles，**5.351274493 CoreMark/MHz**，标称 170 MHz 换算 909.716664 CoreMark；validation：1,877,820,794 cycles，CRC 全通过。非官方认证提交。
- DDR `0x86000000` 的 1 MiB 区域经过全 0、全 1、地址相关图案、反相图案四轮写读校验。通过 disjoint 256 KiB eviction + fence.i 排空 L1，再执行 65536 次 L2 clean/invalidate 并确认完成，确保验证覆盖 backing DDR。
- 首版压力固件曾使用此 CPU 不支持的 `cbo.flush`，触发 illegal-instruction trap；该失败完整保留在 `board/stress_board/`，兼容版本及通过记录在 `board/ddr_stress_r2/`、`board/stress_board_r2/`。未因此改动 RTL。

板上保留 D750 FPGA 配置，最后恢复该比特流原本的 10 次 CoreMark 初始化程序（其 `Errors detected` 来自运行不足 10 秒，不作跑分证据）。未写 Flash/SD。`board/program_0/boot.uart` 在重新配置前捕获到旧 FreeRTOS 输出，之后的长版测试均经 BREAK/PING/HALT 和独立固件下载，评分只来自对应新日志。

## 保留范围

这是当前 NPU0 配置的时序通过、功能上板验证版本；6 ps setup 余量很小，不代表已做温压扫描或长时间稳定性验证。保留比特流、输入/最终路由数据库、源代码、约束、完整报告、ELF/BIN、工具日志和复现入口。后续 NPU 打开或改动 RTL/约束必须重新做实现和验证。
