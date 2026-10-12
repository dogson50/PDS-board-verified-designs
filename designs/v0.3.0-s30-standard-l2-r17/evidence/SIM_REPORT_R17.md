# R17 新鲜RTL回归：11组PASS

本轮所有DUT均取R17 snapshot/source，源码哈希与综合清单一致。六组L2 directed/random/AXI bridge/I line/D line/bypass PASS；CSR两种特权配置各20000周期PASS；SD FIFO 30000周期PASS；ModelSim SD接收9块/4608字节PASS；完整CPU/L1/L2/互连/boot SRAM/外设的UART-DDR启动CWC PASS，用时约71秒；从R9/R17实际RTL提取的DCache地址组合块对照16384组PASS，穷举1024种四态控制组合并含X/Z载荷。

ICache改动仅综合属性，无RTL周期变化。完整集成使用DDR stream事务模型，不是DDR PHY模型；SD短测试采用强制内部状态激励，不替代完整SD卡启动协议。本轮未测CoreMark、未板测。仿真通过后进入性能模式P&R/bit生成。
