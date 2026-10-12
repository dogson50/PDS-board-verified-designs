# 数据流与软件约定

![数据流](dataflow.svg)

## 指令和数据

1. L1命中由CPU侧完成；L1行请求在同步边界后进入 `l2_axi_unified`。
2. L2命中返回32B行，由适配器转换为8拍32bit响应。L1 D脏行写回可在L2保留为dirty。
3. L2读未命中时，若 victim dirty，先经W1写DDR，确认成功后再通过R2填充。填充成功后才安装新tag。
4. MMIO、Boot、共享DMA单拍访问旁路。I旁路可经Imemory；D旁路经互连到Dmemory或外设。

本版一次接受一个统一事务；仲裁、后压、DRAM延迟都会影响实际收益，不能把缓存容量增长直接等同于CPU性能增长。

## UART / SD 大程序

- 上电或重新配置后，从BRAM的0x2000启动。先等待SD条件并尝试根目录APP.XBI，成功后跳转DDR入口；串口输出 `SD_AUTO_TRY / SD_BOOT_OK / DDR_APP_PASS`。
- 硬件UART加载器支持BREAK进入、PING/HALT/WRITE/RUN，可恢复BRAM boot。正常软件UART协议使用BEGIN/DATA/EXEC，将带CRC的XSBI镜像下载到DDR，完成校验与必要维护后运行。
- 本轮SD启动使用现有卡文件。SD FIFO/DMA测试均只读，未修改卡的分区、文件或原始扇区。
- SD DMA从FIFO经W2直接写DDR。1/8/9扇区测试逐字对照CPU FIFO参考值，并验证目标前后保护字。

## 缓存维护和共享缓冲

CPU的维护顺序为 **L1完成 → L2接受维护请求 → L2完成或报错 → CPU继续**。测试使用 CSR 0x3a0（全量flush）、0x3a1（逐行clean）、0x3a2（逐行invalidate），结合 `fence rw,rw`。代码更新需执行相应数据维护及FENCE.I。

标准L2是CPU私有缓存层次的一部分，SD/视频DMA不经过它。本轮DMA通过共享非缓存窗口使用；不得将DMA写入私有缓存区后直接假定CPU缓存同步更新。未来NPU同样需要明确缓冲区所有权及维护协议。

## 测得的复用收益

32KiB数据先预热，再访问24KiB独立缓冲驱逐16KiB L1 DCache；冷热组分别逐行失效数据区/无关区，维护在计时外。三轮的暖读中位数均87,573周期，冷读中位数289,308.5–289,959.5周期，约3.30×。

该对照说明此工作负载可利用L2保留数据；没有逐级命中计数器采样，也没有另建关闭L2的综合版本。不能据此声称整体应用或CoreMark得到相同加速。
