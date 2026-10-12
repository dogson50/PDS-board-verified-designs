# C09 可选 NPU SoC：ENABLE_NPU=0 实板验收

本候选由冻结 C09 独立复制，仅在顶层新增 `ENABLE_NPU` 参数及对应 generate/tie-off，Boot 镜像路径改为本工程内的相同内容。CPU、L1/L2、SD、UART、DDR、视频 RTL 未改。原 C09 保留。

## 工程与参数

- PDS 工程：`D:/PDS_builds/C09_NPU_OPTIONAL_20261013/C09_NPU0_SOC.pds`，可写。
- 顶层：`snapshot/source/colorbar2hdmi_ddr_test.sv`，`parameter integer ENABLE_NPU = 0`。
- 仅 `ENABLE_NPU == 1` 实例化 NPU 核心/子系统、NPU PLL、两端复位同步及 CDC/DMA；其他值均关闭。DMA 仲裁器和外设译码使用同一布尔条件。
- 关闭时 NPU DDR 请求/中断为零，NPU PLL lock 和 link-reset 门控旁路，避免 DDR/DMA 永久复位。NPU MMIO 地址返回 AXI DECERR，CPU 产生正常 load/store access fault。
- 关闭版本：`run_all.tcl`（综合、布局、布线、优化、时序报告、bit）。16 线程，ADS 默认共享/Retiming 配置，P&R normal、seed 1；本器件不使用不支持的 performance 字符串。
- 开启版本：`run_synth_npu1.tcl` 使用 PDS 文档支持的 `compile -defined_parameters {ENABLE_NPU 1}`，选择 `main200_npu1.fdc`，生成独立 `npu1_build/C09_NPU1_SOC.pds`。已通过真实 PDS compile，尚未进行该分支的新综合/P&R/实板验收。不要在关闭版本工程仅改参数而继续使用关闭分支 FDC。
- NPU1 generated clock 的实际实例路径为 `g_npu.u_npu_pll/clkout0`。关闭版本仅移除此不存在的时钟约束；CPU 5 ns、DDR、IO、原时序例外与 SD 布局约束保持原值。

## 本次生成的 bit

`D:/PDS_builds/C09_NPU_OPTIONAL_20261013/prj_tasks/pnr_1/generate_bitstream/colorbar2hdmi_ddr_test.sbit`

SHA256：`fa3fe08b10523ce4f05da21ae0888423d5b4b0866d014a7e8af06d6b5e06217f`；大小 9188552 字节。通过 JTAG 临时配置，未写 FPGA Flash，未改写 SD 文件。

## PPA 和布局布线

PDS 2025.2 ADS，PG2L200H -6 FBB676，SoC 200 MHz。

| 阶段 | LUT | FF | BRAM | DSP |
|---|---:|---:|---:|---:|
| 综合 | 21,561 / 159,800（13.49%） | 24,892 / 319,600（7.79%） | 141 DRM36K 等效 / 415（33.98%） | 4 / 740 |
| 布局布线 | 25,373 全物理 LUT 槽（15.88%） | 24,780 | 142 DRM 网格；138 DRM36K + 6 DRM18K | 4 APM |

物理 LUT 包含逻辑、RAM、常量和旁路，不与综合 LUT 混作同阶段收益。未测板级功耗。

时序报告 **All Constraints Met**；94 条 Slow/Fast 时序汇总无负值、无失败端点。soc_clk_200 Slow setup **+0.103 ns**，Fast setup **+1.086 ns**；Slow hold **+0.062 ns**，Fast hold **+0.049 ns**。Recovery/removal/minimum pulse width 均通过。`PHYSICAL_RESULTS.json`、`ALL_CLOCK_ROWS.json` 和原始 `.rtr` 保留全部角及 DDR/IO 域结果。综合主域 setup +0.118 ns 是独立阶段数据。

综合网表检查无 NPU 实例。相比含 NPU 的 C09 同阶段综合 82,065 LUT / 83,392 FF / 331.5 等效 BRAM / 261 DSP，关闭版减少约 73.73% LUT、70.15% FF、57.47% BRAM、98.47% DSP。

## 实板结果

- 3 次重新配置同一 SHA256 bit，均出现 `XINGSHU_BOOT_V1 READY`、`SD_BOOT_OK`、`DDR_APP_PASS`；最后恢复原 Boot 软件并再次由 SD 自动启动大程序，累计 4 次。
- 3 轮 × 5 个应用：132,020 字节 UART 大程序、L2 维护诊断、缓存可靠性、缓存扫描、复用收益测试，全部 PASS。负例覆盖包 CRC、镜像 CRC、非法地址、截断执行、乱序传输；重复首包应正常处理。
- 缓存可靠性总计 **405,624 次检查**。L2 诊断包括 DDR 校验、全局 flush、line clean/invalidate、L2 数据校验。
- 12 次 SD PIO/SD DMA 测试，以及 9 次 `0x98020000` managed cached-DMA 区 SD DMA 测试。覆盖 1/8/9 扇区、0/4/28 字节偏移、前后 guard，使用本版 `soc_dma_buffer.h` 进行 CPU/device 所有权交接。
- 关闭 NPU 的 3 轮实板测试共触发 48 次 load access fault、48 次 store access fault，地址/原因符合预期，未挂死。
- 标准 L2 数据复用测试：先以 24 KiB 数据驱逐 L1，再对比 L2 冷/热读；三轮 cold/warm 倍数为 3.1647, 3.1925, 3.1911。这是特定复用工作负载的收益，不代表所有程序加速。
- 同一 ELF/BIN 的 3 轮 CoreMark 短测均 **484,215 cycles / 248,230 retired / 2.065198 CM/MHz**，五 CRC 正确，与本候选新 ModelSim 仿真计数一致。1 iteration、2,000 字节、Boot SRAM 程序及数据、L1 开启且 Boot 不进入 L2；计时为算法窗口 mcycle 差值，不含加载。**短测不满足官方至少 10 秒要求，不作为正式 CoreMark 成绩**。原始日志保留 EEMBC 的 duration ERROR 提示。

首次扩展测试采集器误将上述短测要求为正式成绩，断言失败；`board_r1/extra_console.log` 和 `EXTRA_R1_DISPOSITION.json` 保留。修正仅针对资格分类及预期唯一 duration 提示，五 CRC/计数仍严格检查；`board_extra_r2` 完整重新进行了三轮实板测试，RTL/bit 未改变。

## 证据

`INPUTS_SHA256.json` 固定综合/实现输入，`PARENT_SHA256.json` 固定父版内容；唯一 RTL 差异为顶层。`changes.diff` 为完整代码 diff。`BOARD_RESULT.json` 汇总绑定本 bit 的时序、参数、三轮实板结果和短测资格。`checks_r1` 包含参数 0/1/2 展开及 ModelSim 原始日志，`board_r1` 和 `board_extra_r2` 包含串口原始记录、协议交互和固件构建。测试为上述有限工作负载，不宣称覆盖全部状态或断电重启/温压极限。
