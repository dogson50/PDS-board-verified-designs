# C10 分段模型部署

**KEEP 软件候选，尚非整模型SD RTL或BOARD。** 复用生产c10_payload/ff.c/diskio.c；不新增Loader地址语义，不改冻结SD/UI代码。

- MODEL.BIN逻辑72,378,368字节、CRC32 `ecb31740`不变。687个连续DATA/ZERO段，MODEL.SEG为18,342,912字节、显式ZERO 54,035,456字节；短零隙保留在DATA中以控制段表及小命令数量。原66,447,664字节是稀疏源未列出的字节，不等于本方案全部可省SD的扇区。
- 段表编译进固件，不从SD接受任意目标地址。写前验证全表种类、对齐、长度覆盖与文件大小；仍使用原uncached地址检查和每次4096字节以内f_read。ZERO通过实际uncached32bit写入，最后对全部72MB真实内存读回CRC；不把数学零替代DDR初始化。失败保持PAYLOAD_FAILED，不能启动NPU。
- 真实FatFs/Diskio宿主测试：虚拟FAT16卡故意隔簇放置文件，4478个碎片边界、38次元数据PIO、8049次DMA后端调用、35826扇区；72,378,368字节逐地址对照密集原文件一致。正常4.548秒，数据篡改4.857秒、先前已清零的scratch篡改4.506秒均CRC拒绝。24项有界Loader宿主检查通过。SD后端为宿主扇区模型，不是SD引脚/CPU指令/RTL资格。
- 文件扇区141364→35826（-74.66%）；连续且对齐FAT布局预计4691次命令，但故意碎片测试实际8049次，不能称4691为通用上限。仍有13,508,864次CPU清零word store和72MB CRC读回；宿主秒数不能预测板级加载时长。
- 真正RISC-V FreeRTOS构建13.781秒PASS，非预加载INFERENCE_RUN；App140948字节、ELF714596字节、Boot bundle142556字节。链接末0x84323280，App剩118144字节；workspace末0x842064f0，初始栈下限0x8420f000，间余35600字节。准确ELF/App/bundle及源SHA见RESULT。未运行该新镜像的CPU Full74，不继承旧固件运行资格。

## 生命周期与一致性

以下均为 C10 payload 偏移，**不是 DDR 控制器地址**；加`0x10000000`才是控制器/共享DMA地址，加`0x90000000`是CPU uncached地址。`0x02800000..0x02aa3000`是每帧RGB888 Camera输入（2,764,800字节），已另导出CAMERA.BIN。`0x02aa3000..0x04000000`含scratch/panel（0x03000000），初始为零但运行后可变，不能当静态权重。`0x04000000..0x06d06800`是静态权重/Bias及填充，可在证明无写入、DMA已Fence及帧间reset后常驻DDR；片上prefetch/cache仍需重新建立。正式多帧尚未支持，不能据此跳过scratch的每帧初始化证明。

当前loader只接受CPU `0x92800000..0x96d06800`，拒绝与显式cached窗口`0x98000000..0x9bffffff`相交。FatFs的f_read会在簇边界分割请求；验证覆盖真实链解析和DMA/PIO选择。`sdio_read_to_ddr`等待DMA DONE，先查ERROR；已有真实512B SD/共享DMA/BRESP/CRC RTL证据独立保存。Fence用于顺序，不推定Cache清理，视频缓存别名不得写入此payload区。

## 下一步

整模型FatFs＋真实CPU＋SD控制器联合/板载验证仍缺；不能将宿主FAT测试和独立512B RTL测试拼成端到端PASS。正式镜像已改为明确读取`C10/MODEL.SEG`，缺文件/CRC失败不回退到预加载。连续帧先隔离验证DMA/MMIO drain与UI/NPU双方reset，然后才接正式endpoint。

复现入口：`tools/pack_c10_segments.py`、`tools/run_c10_segmented_deployment.py`；命令数组、输入/文件SHA和原始日志在本目录及RESULT索引的外部`deployment_r1/segmented_r2`。r1过多碎片失败、缺include编译错误、归档CRLF/WSL链接问题均保留记录；无重复EDA或P&R。
