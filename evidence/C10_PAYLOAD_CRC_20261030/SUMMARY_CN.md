# 完整模型装载 CRC 加速

KEEP，仅修改生产 c10_payload 的读回实现，无 RTL、PLL、FDC 或物理工程变化。逐地址 DATA/ZERO 初始化、uncached 范围检查、fence 和 IEEE CRC32 语义保持；所有 DDR 字节仍实际读取，未用数学零 CRC 代替读回。

CPU125、相同 CPU/Cache/共享 DMA/DDR 模型、真实权重 4096B：基线 CRC 274426 周期/4096 次 AXI AR；新版65705周期/1024次AR，周期减少约76.06%，4.177倍。完整运行13.953→3.469秒，含启动开销；非整模型耗时预测。新版实际CPU损坏用例3.484秒正确拒绝。1KiB只读CRC表使完整FreeRTOS应用140948→141972B，链接和栈保留检查通过，ELF及XSFWDDR1 bundle已生成。

独立bitwise oracle、标准向量、0..3偏移/0..1024长度、guard page通过；24项loader用例通过。72,378,368字节完整模型在真实FatFs宿主测试逐字节一致，DATA及ZERO破坏均拒绝；这不是整模型CPU/SD/FreeRTOS执行资格。CPU性能测试使用SIM_ONLY预载4KiB，无SD/NPU启动，不继承为SD加载或BOARD PASS。

精确源文件、ELF/Boot/SHA、工具命令和每项日志见RESULT.json、PREPARED.json及外部deployment_r1/payload_crc_r1。入口：`py -3 tools/run_c10_payload_crc.py prepare|host|build|run|archive`，run指定`--case baseline/candidate/corrupt`；已完成目录不可覆盖。实际模型SD全量装载、正式多帧FreeRTOS、Route/STA/bitstream/BOARD仍PENDING。
