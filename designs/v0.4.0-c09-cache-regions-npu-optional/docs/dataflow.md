# 数据流、启动与非一致DMA

![数据流](dataflow.svg)

## CPU缓存读写

private DDR读取：CPU→L1→统一L2；L2 hit直接返回，miss经行桥→Dmemory R2→DMA→CDC→DDR，成功返回后填充。脏L1D写回→L2；L2脏victim或clean请求→行桥→Dmemory W1→DDR，写响应完成后方可确认维护成功。错误路径不安装失败填充、不丢弃未写回的脏victim。MMIO与uncached请求走旁路，Boot由本地BRAM响应。

## DMA所有权交接

设备不通过CPU L2，没有硬件snoop。对managed cached-DMA窗口，使用`project/software/soc_dma_buffer.h`：缓冲区32B对齐、长度32B倍数、完整位于专用窗口，禁止与其他活跃缓冲重叠。CPU与中断处理程序也必须遵守同一所有权约定。

1. CPU拥有缓冲时读写；调用`soc_dma_buffer_release`，先fence，再逐行clean；设备将写入时另做invalidate。CSR完成包含L1D→L2→DDR写响应。
2. 交给DEVICE后，CPU不得继续读写或复用该区域；启动DMA并等设备明确完成。
3. 调用`soc_dma_buffer_acquire(..., device_completed=1)`；设备写入方向再次invalidate，fence后恢复CPU所有权，再读取结果。

TO_DEVICE需clean；FROM_DEVICE/BIDIRECTIONAL需在交出时clean+invalidate、完成后invalidate。直接把DMA目的地址改进cached范围而省略协议，会读到旧数据或被脏缓存覆盖。该软件协议不等于硬件多主机一致性。

## UART和SD大程序

复位从Boot SRAM 0x2000运行加载器。UART按XBU1/XSBI协议接收镜像，验证头/包/整镜像CRC、地址、顺序和长度；目标为private DDR，再完成缓存维护和代码同步后跳转。SD自动寻找APP.XBI，读取并装载DDR应用；SD读取路径与SD→DDR W2 DMA是两类能力，不能把所有SD启动都画成W2。

实板大程序载荷132,020字节，大于Boot SRAM；测试包括错误包、非法地址、乱序、截断、重复首包处理。SD PIO/DMA覆盖1/8/9扇区及0/4/28字节偏移，超8扇区由驱动分批；guard检查保护前后边界。

NPU=0时只保留CPU/SD/视频DDR负载；开启NPU后，NPU DDR流量仍经DMA4DDR统一存储通路和共享物理DDR主接口，CPU用MMIO配置与IRQ收尾，NPU不穿过CPU L2。开启分支的系统级吞吐与一致性需独立验证。
