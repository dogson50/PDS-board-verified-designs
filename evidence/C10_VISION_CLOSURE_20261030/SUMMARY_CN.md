# native SoC 交付收敛

- 冻结d3a2b9f原Route ADF：`c28d61098f138eaf90db98c79b58548d15386b3cb0f948413f8d06aedb58f36c`，本轮不覆盖。
- 新native50313702：真实D750/Cache/FreeRTOS/mtime/IRQ经原MMIO CDC提交全部Graph74，CPU读取4条实际检测并比对Golden。74算子、63卷积、943600组16通道RAW/Quant/Activation、4,371,456,000 MAC全量通过；AW=B119170并排空。
- 81,887,712 CPU周期、32,755,085 NPU周期；IRQ/EOI74/74、timer651。资格是SIM_ONLY原始Camera/静态权重与Bias＋共享DMA/AXI DDR模型；不是同次SD装载或BOARD。
- 实际故障：r1持续op1_visible、r2持续post_done分别造成IRQ风暴。修复注册IRQ源、完成沿/错误一次pending、W1C及ISR源ACK冲刷后EOI。全部原失败日志/SHA保留；两工具定向与真实CPU RRESP/BRESP拒绝通过，无算子完成。
- CDC：首级Gray精确datapath/skew与RAM来源稳定边界，保留第二级及同域地址路径。原数据库快速重STA，不给新RTL继承物理签核。
- DDR：保留实际PHASE_SHIFT=2、生成时钟和真实Hold检查；下一实现使用历史V1的PDS route_optimize真实Hold修复流程。
- IO：RGMII TX确实工作但尚无完整TX pad时序合同，不能豁免为静态。DDR DQ/低速LCD、I2C、UART等分开审查，不能补0ns掩盖。
- 新RTL整机综合/Boot INIT通过：54391LUT/46859FF/241.5DRM/156APM/5501LUTRAM；唯一Seed5/decon1 Place最坏272.75%、41/8超100/200窗口，线长726245。拥塞略差，线长下降，不标物理优化收益；新Route/STA仍待闭合。
- 综合后add的FDC未进入新Place时序，空RCF和不兼容FDC导出入口均为失败证据，改查后综合SCF入口。不用旧Route为新IRQ签核。同次FreeRTOS SD片段→native前缀正在验证；同次完整SD→Full74、连续帧/Camera→OSD、最终face checkpoint、bitstream/BOARD仍未通过。

入口：`experiments/vision_closure/README.md`；完整输入/固件/工具/源码SHA、首故障及结果见`CPU_QUALIFICATION.json`、`DIRECTED.json`。原始数据库和日志位于`A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_closure_r1`。
