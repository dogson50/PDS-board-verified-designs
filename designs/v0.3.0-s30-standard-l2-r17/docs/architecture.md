# 架构与模块连接

![模块连接](module-connections.svg)

实际集成顶层为 `colorbar2hdmi_ddr_test.sv`。CPU、L1、L2、存储端点与外设均使用 `soc_clk_200` 对应的 core_clk；本版 `CPU_ASYNC_CLOCK=0`。DDR PHY/用户端和视频像素域由各自时钟驱动，多通道 DMA/FIFO 负责数据跨域。外设 reset-release 独立寄存，DDR 请求等待初始化完成。

| 模块/边界 | 输入 | 输出/职责 |
|---|---|---|
| cpu_subsystem | S30 RISC-V 核、L1 I/D；L1均为16KiB/2路/32B行 | 独立32bit I/D AXI；缓存维护旁带 |
| axi32_sync_drain_port 等同步边界 | CPU I/D AXI | 响应寄存与HALT时已接收事务排空 |
| l2_axi_unified | I/D AXI、维护旁带 | 仲裁与缓存资格判断；缓存行进入统一核，非缓存访问旁路 |
| l2_cache_core | 256bit完整行请求 | tag/valid/dirty/替换、命中、填充、脏行写回和维护 |
| l2_line_axi_bridge | 完整行内存请求 | 32bit AXI八拍读/写及错误响应 |
| soc_interconnect | L2下游D端与硬件加载器写端 | Boot/DDR存储与MMIO解码路由；非法请求响应 |
| Imemory_subsystem | 下游I端旁路 | Boot SRAM读端、非缓存指令DDR读→R3 |
| Dmemory_subsystem | 存储D端 | Boot SRAM、DDR读R2与写W1 |
| soc_boot_sram | I/D及加载器间接访问 | 64KiB共享Boot SRAM，复位向量0x2000 |
| soc_peripheral_subsystem | MMIO | UART、SD寄存器与FIFO、LED |
| sd_dma_axis_writer | SD FIFO数据、目的地址 | SD→DDR W2；填充字采用零WSTRB保护边界 |
| DMA4DDR_ctrl_v1 | W0/W1/W2、R0/R2/R3 | 唯一物理DDR AXI master，256bit AXI→DDR3 IP |

**统一 L2 的 I-cache miss 也使用 Dmemory 的 R2 通道填充**，不是再接一层 L1，也不是直接连接 DDR 引脚。`m_i` 主要保留 Boot/非缓存指令旁路；所有缓存行的内存读写集中在 `m_d`。部分历史模块头注释仍描述接入L2前的“I fill走R3”，应以此版实际连线为准。

## 地址图

| CPU字节地址 | 用途 | 缓存策略 |
|---|---|---|
| 0x00000000–0x0000ffff | Boot SRAM，reset=0x2000 | bypass |
| 0x10000000 | UART | MMIO bypass |
| 0x10001000 | SD | MMIO bypass |
| 0x10002000 | LED | MMIO bypass |
| 0x80000000–0x83ffffff | 视频保留区，对应DDR local 0–0x03ffffff | bypass |
| 0x84000000–0x8fffffff | CPU私有DDR | L1 + L2 |
| 0x90000000–0x9fffffff | 共享DMA DDR窗口 | bypass，无硬件snoop |
| 其余DDR范围至0xbfffffff | DDR映射其余地址 | 不在本版CPU缓存区；本轮不作全面容量验证 |

DDR local 地址在存储适配器中由 CPU 地址减 `0x80000000` 得到；DMA 已经使用 local 地址，不可重复减基址。SD扩展测试目标 `0x97020000` 对应 local `0x17020000`，不与运行镜像或视频区重叠。

64KiB L2 容量为 `1024组 × 2路 × 32B`，不等于实际物理 BRAM 占用；tag、dirty、valid、端口和映射粒度也占资源。实际资源见 PPA 文档。
