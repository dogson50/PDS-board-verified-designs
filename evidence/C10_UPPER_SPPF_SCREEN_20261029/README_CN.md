# Upper SPPF 有限预算筛选

结论见`DECISION.json`：ModelSim下原版与lut16的相同激励均通过，Verilator完整模块存在动态读使能调度差异，最小generate表达式不复现，关闭DFG也未解决。精确触发条件未定位，不修改正式RTL。暂停该候选的Full74及整机综合，不继续局部重编。

模块PDS实测32→16 DRM，总LUT3566→15172，LUTRAM0→9216，FF213→1365。尚无整机收益，独立模块默认1MHz/未约束IO不能证明SoC时序。原PDS网表、ADF和日志保留于`A:/PDS-D750-p125-c10-uppersppf-lut16-20261029/pds-{baseline,lut16}`。

相同激励对照的输入为`inputs/tb_upper_sppf_storage_lut16.sv`，SHA在`DECISION.json`中。ModelSim副本仅前移q声明。`baseline/modelsim/RUN_RESULT.json`原始marker字段曾只读stdout；真实PASS保存在`edge_trace.log`，未修改原始记录来制造PASS。

在工作树根目录使用全新输出目录复现单个对照：

```powershell
powershell -NoProfile -File tools/run_upper_sppf_screen.ps1 -Mode baseline -Stage modelsim -OutDir A:/PDS-D750-p125-c10-uppersppf-lut16-20261029/reproduce-baseline -Testbench evidence/C10_UPPER_SPPF_SCREEN_20261029/inputs/tb_upper_sppf_storage_lut16.sv
```

lut16使用`-Mode lut16 -CandidateSource evidence/C10_UPPER_SPPF_SCREEN_20261029/inputs/p125_upper_sppf_storage_pool_lut16.sv`；`-Stage synth`用于原同口径PDS模块筛选。没有为本次报告重复这些实验。Verilator5.020原始失败、no-DFG失败及最小表达式结果均保留。

17个已结束obj的生成C++、头文件和Makefile恢复包在`A:/PDS-D750-p125-c10-integration-20261028/experiments/screen-20261029-rebuild-sources`，对应路径及ZIP SHA见清理报告；原始诊断SV被覆盖的旧轮次只能从这些生成源恢复，不能把最终TB的SHA反标为旧轮次输入。
