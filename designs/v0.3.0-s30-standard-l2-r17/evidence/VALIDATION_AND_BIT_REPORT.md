# R17 仿真、布局布线及bit交付

结论：11组新鲜RTL回归通过；实际布局布线后全部约束通过；PDS .sbit已生成。尚未上板，未重新测量CoreMark。RTL和约束与R17综合时SHA256清单一致。

## 仿真

6组L2核心/随机/AXI背压和错误/I行/D行/旁路；CSR两个特权配置各20000周期；SD FIFO 30000周期；SD接收9块；真实CPU+L1/L2+boot SRAM+互连/外设的UART/DDR启动；R9/R17实际DCache地址组合块16384组四态对照，合计11组PASS。独立测试并行运行，集成测试约71秒。集成测试10416339周期，与R9历史回归周期一致；并非CoreMark测量。

集成仿真DDR采用stream事务模型，未包含DDR PHY模型；SD接收短测试使用内部状态激励，未覆盖完整SD大程序启动协议。Warnings=9均为测试台未连接输出；集成仿真Errors=0。详见SIM_REPORT_R17.md与SIM_RESULTS_R17.json。

## 物理时序

PDS 2025.2，PG2L200H-6 FBB676，seed=4，normal布局/布线，线程上限16，日志确认布线实际最多10进程。没有改频率、约束或例外。

|soc_clk_200项目|Slow/ns|Fast/ns|
|---|---:|---:|
|Setup|+0.008|+1.144|
|Hold|+0.055|+0.042|
|Recovery|+0.111|+1.991|
|Removal|+0.223|+0.153|
|Minimum pulse width|+1.155|+1.702|

全时钟域94条汇总行，包括DDR setup/hold、recovery/removal、skew和最小脉宽，均无负裕度、无违例端点。工具明确报告All Constraints Met。主时钟周期5ns，工具估算最高频率200.3205MHz。最小setup裕度仅8ps，属于紧裕度通过，不是宽裕量设计。

### 模式说明

最初按历史脚本请求performance，set_option及直接place命令均被当前工具拒绝，合法值只有fast/normal。当前用户手册也仅列出fast/normal，Tcl手册的performance描述不适用于本次实际工具配置。因此实际采用normal，开启optimize_dp_recovery、optimize_rp_recovery、planning_before_place，保留refineplacement_iteration=50。没有把normal冒充performance。错误尝试日志保留在physical_invalid_mode.log、physical_direct*.log；最终流程为run_physical_normal.tcl和physical_normal.log。

工具最终报告compile至bit累计7分17秒；布局3分34秒。该计时不含前面的测试准备、参数核对和仿真。

## 物理资源

按route_optimize报告：CLMA LUT19602 + CLMS LUT6225 = 25827（含常量、旁路及存储用途），FF20283+5406=25689；DRM36K142、DRM18K6，相当145个36K容量；实际DRM网格147/415（约35.4%）；APM4。与综合LUT21663的统计口径不同，不能直接当成逻辑增长率。

## 文件

- 工程：S30_L2_R17_COMBINED.pds
- bit：prj_tasks/pnr_1/generate_bitstream/colorbar2hdmi_ddr_test.sbit，9188552字节
- bit SHA256：91679660ef6d7532032f690b5659015655c44efabadfd5897ce7a819d8a3b230
- 物理报告：prj_tasks/pnr_1/report_timing/colorbar2hdmi_ddr_test.rtr
- 机器可读汇总：PHYSICAL_RESULTS.json、ALL_CLOCK_ROWS.json、CURRENT_QUALIFICATION.json
- 交付哈希：DELIVERY_HASHES.json

本次未进行FPGA下载或Flash写入。原综合项目及日志备份保留在physical_input_backup，源代码未改。
