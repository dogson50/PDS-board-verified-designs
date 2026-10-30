# 完整模型真实CPU/SD/DDR装载

CPU125执行生产c10_payload分区入口及真实FatFs/SDIO，经SD命令/数据引脚和共享DMA，按权重、Camera种子、部署空洞顺序展开整个72,378,368B模型。最后一项API兼容名为SCRATCH，不是graph74实际输出Tensor区。DUT DDR从A5开始，没有Golden预加载；18,342,912B DATA实际来自SD，54,035,456B ZERO由CPU实际写入。CPU uncached读回18,094,592word并通过三个分区CRC；全部DDR字节与原始MODEL.BIN独立逐地址相同，首尾guard保持。无low20-bit地址混叠。

耗时9036.968秒，CPU周期3145554319，AXI AW/B/AR=13544690/13544690/18094592。实际SD流数据、687段目的地址/顺序、B响应后完成、权重不触碰帧区及CRC读取顺序均由断言核对。

资格仅BAREMETAL_CPU125/RTL_DDR_MODEL全量正常装载。完整FreeRTOS→SD装载→C10 Full74尚未执行，不能与旧SIM_ONLY Full74拼接为同源PASS，更不是BOARD。r1诊断层级名编译失败、r2周期上限有符号常量启动前失败均保留；r3修复测试平台，未修改正式RTL、装载器、输入或Golden。窗口两项负向资格见跨工具加速证据。
