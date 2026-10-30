# native SoC 交付收敛

- 原图→零图真实D750/Cache/FreeRTOS双帧978.390秒最终通过：148算子/126卷积、CPU实读检测4→0、IRQ/EOI148；CPU/NPU周期163627766/65451107，AR/AW/B=444540/238298/238298。原图完整数值Golden，零图仅metamorphic，无独立数值Golden。静态权重不重载、Tensor毒化后重新产生，CPU/DDR/共享DMA不复位。RTL/固件/工作负载/工具身份复核，见`DYNAMIC_TWO_FRAME.json`；SIM_ONLY输入，不是同次全SD加载、真实Camera或BOARD。
- 当前可比较物理版本为`pin_repair_r2`：恢复4位TXD历史板脚，153个端口全绑定；同IRQ RTL和Boot，整机54391LUT/46859FF/241.5DRM/156APM/5501LUTRAM不变。自己的Route287.312秒、94359网络全通、最终0未布线，Hold优化90.188秒。新ADF `2e4754d795dc15204ab0ce882aafc6c5f1685d2f41cb1ec4421abef6cdc0e660`，不含rearm。
- 新数据库Slow/Fast Setup/Hold/Recovery/Removal、MPW/skew零报告失败：CPU/NPU慢Setup +0.551/+1.104ns、快Hold +0.020/+0.033ns，DDR PHY最紧Setup/Hold +0.179/+0.021ns。14条启动旧SCF别名诊断保留；显式source后的14个数据FIFO/32个Gray/IRQ实际报告覆盖通过，首次收集失败仅只读恢复、不重STA。47/112项IO delay及真实PHY/板级合同仍阻塞完整签核和bitstream。见`PIN_REPAIR*.json`。
- 必要管脚纠错的Place并未改善：272.75→345.65%、超100/200窗口41/8→44/8、线长726245→771437；实际Route成功优先于Place估计。原SCF不支持IO属性的失败与全部旧物理数据库保留，不Seed Sweep。
- 冻结d3a2b9f原Route ADF：`c28d61098f138eaf90db98c79b58548d15386b3cb0f948413f8d06aedb58f36c`，本轮不覆盖。
- 新native50313702：真实D750/Cache/FreeRTOS/mtime/IRQ经原MMIO CDC提交全部Graph74，CPU读取4条实际检测并比对Golden。74算子、63卷积、943600组16通道RAW/Quant/Activation、4,371,456,000 MAC全量通过；AW=B119170并排空。
- 81,887,712 CPU周期、32,755,085 NPU周期；IRQ/EOI74/74、timer651。资格是SIM_ONLY原始Camera/静态权重与Bias＋共享DMA/AXI DDR模型；不是同次SD装载或BOARD。
- 实际故障：r1持续op1_visible、r2持续post_done分别造成IRQ风暴。修复注册IRQ源、完成沿/错误一次pending、W1C及ISR源ACK冲刷后EOI。全部原失败日志/SHA保留；两工具定向与真实CPU RRESP/BRESP拒绝通过，无算子完成。
- CDC：首级Gray精确datapath/skew与RAM来源稳定边界，保留第二级及同域地址路径。原数据库快速重STA，不给新RTL继承物理签核。
- DDR：保留实际PHASE_SHIFT=2、生成时钟和真实Hold检查。一次95.266秒真实route_optimize后，Slow/Fast Setup/Hold/Recovery/Removal、脉宽及最大偏斜均零失败；CPU/NPU慢角Setup +0.275/+1.048ns、快角Hold +0.009/+0.015ns。DDR PHY最差快角Hold -0.829→+0.010ns，慢角最紧Setup +0.042ns，余量较紧。
- IO：RGMII TX确实工作但尚无完整TX pad时序合同，不能豁免为静态。DDR DQ/低速LCD、I2C、UART等分开审查，不能补0ns掩盖。
- 新RTL整机综合/Boot INIT通过：54391LUT/46859FF/241.5DRM/156APM/5501LUTRAM；唯一Seed5/decon1 Place最坏272.75%、41/8超100/200窗口，线长726245。必要IRQ修复不宣称物理优化；自己的Route270.797秒，0未布线/0过用，原Route不动。
- SCF Map96条约束零诊断，但复用外部Place仍继承旧时序；最终同源STA明确source精确CDC/IRQ约束。空RCF及所有失败入口保留。47/112项IO delay仍需按真实外部合同签核，不能把报告零失败等同完整STA/bitstream资格。
- 同次真实D750/FreeRTOS/FatFs→SD引脚/共享DMA→1536B(DATA1024+ZERO512)→CPU uncached CRC→native op0/op1原Golden通过；BRESP与CRC破坏均在计算前拒绝。其他模型/Bias/Camera仍SIM_ONLY，非同次完整SD→Full74或BOARD。首轮host遗漏3ns卡事件仅修精确事件调度，同RTL/固件不变。见`SD_NATIVE_SUITE.json`。
- 优化后物理ADF：`f69be0316a19600087fc47d46a2c5e218e734a8721e0d6aba1f10b47df4fd4e0`。完整矩阵与原始数据库/约束SHA见`STA_CLOSURE_MATRIX.json`；不得把该物理资格继承给后续rearm原型。
- 新50313703隔离rearm：真实D750/Cache/FreeRTOS两次相同原始输入Full74通过，148算子/126卷积/8检测、1,887,200组RAW/Quant/Activation、8,742,912,000 MAC；163,480,336 CPU周期、65,392,135 NPU周期，AW=B238290、IRQ/EOI148。帧间毒化中间Tensor，静态权重/Camera CRC不变且不重载，CPU/DDR/共享DMA不复位。四相排空/ACK/reset原型两工具通过；仍为SIM_ONLY相同输入，非动态Camera、SD同次全图或物理rearm签核。
- 只读管脚审查发现新旧native的4位TXD未约束，实际在J19/AD24/U26/Y2；两份历史板级约束均为E20/B21/C21/D21，目标脚空闲。原Route保持成功但禁止据此上板。`POSTROUTE_AUDIT.json`保留原证据；独立修复已完成自己的Route及报告时序，见页首，不更改V1。PDS当前workspace没有公开DRC命令，不将私有check函数或退出0冒充DRC PASS。

入口：`experiments/vision_closure/README.md`；完整输入/固件/工具/源码SHA、首故障及结果见`CPU_QUALIFICATION.json`、`DIRECTED.json`。原始数据库和日志位于`A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_closure_r1`。

本地物理里程碑`85e9135`；当前无重任务，CPU175 GUI63304不动。白名单清理复核222项、4,901,623逻辑字节/5,545,984分配字节、176项保留SHA一致；未新增删除。下一项唯一优先工作：获得真实PHY/PCB/供应商IO合同，闭合当前正确管脚数据库STA/DRC。其后仍须给rearm RTL独立物理签核、同次全模型装载/推理、真实Camera/HDMI及最终face模型，不能跨版本拼接PASS。
