# PPA 与验证

## 布局布线后的结果

| 指标 | 值 |
|---|---:|
| soc_clk_200周期 | 5.000ns |
| slow setup / hold WNS | +0.008 / +0.055ns |
| fast setup / hold WNS | +1.144 / +0.042ns |
| slow recovery / removal | +0.111 / +0.223ns |
| 时序汇总 | 94行通过，All Constraints Met |
| LUT物理总计 | 25,827 |
| FF物理总计 | 25,689 |
| DRM36K / DRM18K | 142 / 6 |
| DRM容量等效36K | 145 |
| 物理DRM网格 | 147/415 ≈35.42% |

LUT口径包含常量、旁路、存储等物理类别，不与仅逻辑LUT的综合数直接混用。以上是整个SoC总量，不能当作L2增量。归档没有同条件关闭L2的差分实现，因此不报告臆测的L2独占资源。未实测板级功耗，PPA中的Power暂无测量；200MHz是已约束并通过的频率，不是最高Fmax搜索结果。

P&R采用 **normal + seed 4**。本工具/器件配置拒绝 `performance`，历史脚本文件名中的perf不等于实际使用performance。没有靠改名将normal结果包装成性能模式。

原综合阶段为LUT21,663、FF25,799、DRM145，WNS−0.024ns、TNS−0.048ns、2条失败；最终路由阶段通过。使用最终物理结果评估时序，保留两个阶段口径。

## 验证证据

实板三轮主测试，累计405,624次可靠性检查；4种SD扩展用例各三轮；额外24个标准L2冷热样本。最终第四次配置恢复SD自动启动。原始UART与事务记录见 [board_r1](../evidence/board_r1)。

11组仿真包括6个L2测试、CSR比较、SD FIFO比较、SD接收测试、完整CPU/L1/L2/UART/DDR模型集成测试，以及16,384组D-cache地址逻辑对照。DDR为模型而非PHY；SD接收小测试使用force，不冒充完整卡协议验证。实际SD协议另由本轮实卡测试覆盖。

- [最终资格状态](../evidence/CURRENT_QUALIFICATION.json)
- [完整上板报告](../evidence/BOARD_REPORT.md)
- [时序汇总](../evidence/ALL_CLOCK_ROWS.json)
- [物理结果](../evidence/PHYSICAL_RESULTS.json)
- [完整路由报告 gzip](../evidence/colorbar2hdmi_ddr_test.rtr.gz)
- [仿真结果](../evidence/SIM_RESULTS_R17.json)

8ps setup余量较小。本轮属于有界功能验收，没有长时间老化、温压扫描、完整掉电循环或穷举覆盖。CoreMark未重测，不能沿用别的CPU/内存布局成绩充当本版本结果。
