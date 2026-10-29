# CPU/FatFs/SD 到实际 C10 首层

**KEEP 功能验证；尚非整模型 SD、FreeRTOS Full74 或 BOARD。** 同一固件/同一 Verilator 5.020 模型完成正常及两项负向。CPU/UI125、NPU50 为仿真时钟，不是物理 STA。

| 用例 | 实际结果 | 耗时 |
| --- | --- | ---: |
| 正常 | 18 条 SD 命令、6 扇区；1536 字节 CPU CRC；真实 op0 全量 Golden，CPU 读取16word输出 CRC | 179.125s |
| BRESP | 首次 SD DMA 写响应失败；固件拒绝，CRC读取0、NPU启动0 | 143.719s |
| ZERO破坏 | 实际写零后篡改一个 DDR 字节；完整 CRC 拒绝，NPU启动0 | 146.078s |

正常路径为实际 CPU 指令→生产 `ff.c/diskio.c/c10_payload.c/sdio.c`→原生 SD 引脚卡模型→生产共享 DMA→DDR 模型→CPU uncached CRC→真实 C10 op0→CPU 输出 CRC。FAT16 的文件簇4→6不连续；目标为 C10偏移`0x04000000`、控制器`0x14000000`、CPU uncached `0x94000000`。未修改地址语义或正式 RTL。

载入1024字节DATA（含432个op0 INT8权重及原始填充），另实际清零512字节，整体CRC `3a7d0dd8`。此前1536字节全部毒化，边界保护不变；128个有效清零word、128个CPU命令、1024个含padding的stream word分开计数。不是因文件零洞而省略DDR初始化。首层Bias、其余模型及Camera仍SIM_ONLY预加载，不能拼接为整模型SD PASS。

正常6614386个UI周期，AW/B/AR=4211/4211/4719；1536次payload读回、16次CPU输出读取、1次真实NPU权重AXI读取。逐值核对1,638,400个RAW/quant/activation及全部op0 DDR输出；错误路径均没有执行NPU。App8337字节，链接末`0x8430209c`，栈位于独立私有DDR，Cache保留。

首轮1.813秒elaborate失败仅因复用的诊断格式引用不存在的generation。首次执行11.359秒停在私有DDR取指`0x04300000`：新监控错误地将所有CPU DMA读都当payload。修正为有界私有DDR`0x04200000..0x043fffff`、payload及输出分别核对；payload越界/CRC/启动顺序/Golden/异常断言保留。首错源码、日志、SHA及独立失败可执行文件保留，详见RESULT.json的first_failures。未吞掉Trap或伪造SD响应。

正常编译79.906秒；监控分类修正后复用同目录构建缓存，编译73.859秒。两个失败不是DUT计算失败；全部历史证据保留。复现命令及源码/固件/ROM/输入SHA在PREPARED和各用例JSON，入口`tools/run_c10_fatfs_actual_op0.py`，使用`--revision r2`；不重跑不变PASS。外部数据库位于`experiments/deployment_r1/fatfs_actual_op0_r2`。

下一交付缺口仍是72,378,368字节完整模型在真实CPU/SD/FreeRTOS下装载及Full74、完整两帧scratch/Camera所有权和ISR重入。HOST全模型和本局部RTL证据各自有效，不能互相升级。物理参照仍392.5DRM、Place297.40%、旧Route中止，无新STA或bitstream。本阶段无新PDS。
