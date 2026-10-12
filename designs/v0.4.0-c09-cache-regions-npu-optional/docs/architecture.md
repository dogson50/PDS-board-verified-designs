# 架构与模块连接

![模块连接](module-connections.svg)

## 缓存层次与存储端点

CPU保持本版S30来源配置：EXTRA_DECODE_STAGE=1、REGISTER_MEM_COMPLETE=1、REGISTERED_BRANCH_REDIRECT=1、REGISTER_DIV_COMPLETE=1；分支预测/redirect与load/mul bypass开启，MUL_E1_BYPASS=0。以冻结RTL和顶层参数为最终依据。

L1I与L1D各16KiB；统一L2为64KiB、2路×1024组×32B、物理标记、write-back/write-allocate、non-inclusive、单未完成事务。它是CPU的I/D下一级，视频/SD/NPU DMA不查该L2。

| 模块 | 上游与作用 | 下游 |
|---|---|---|
| cpu_subsystem / L1I / L1D | 指令、数据请求；L1维护 | I/D AXI与维护旁带 |
| l2_axi_unified | I/D行请求仲裁、响应分发、旁路 | l2_cache_core与存储AXI |
| l2_cache_core | tag/data/dirty/victim、替换与维护 | 整行读写请求 |
| l2_line_axi_bridge | 32B行与8拍AXI32转换 | D侧存储总线 |
| soc_interconnect | D侧及UART loader路由、地址/错误处理 | Dmemory与外设 |
| Imemory_subsystem | 非缓存I访问、Boot路径 | Boot端口与DMA R3 |
| Dmemory_subsystem | 统一L2行流量、普通D/Boot访问 | Boot端口与DMA R2/W1 |
| soc_boot_sram | 双端口共享64KiB Boot SRAM | 本地BRAM |
| DMA4DDR_ctrl_v1 | CPU R2/R3/W1、SD W2、视频W0/R0及可选NPU仲裁 | 唯一物理DDR AXI主通路 |
| axi32_async_cdc（本处DATA_WIDTH=256） | core_clk与DDR UI域桥接 | DDR3控制器/PHY |

缓存I miss若成为L2行请求，会和D行请求共同走L2后面的Dmemory/R2；不能把所有取指都理解成R3。R3保留非缓存I的DDR路径；Boot访问由本地BRAM完成。L2没有直接连DDR引脚，后面仍需总线端点、DMA/CDC和DDR控制器。

## 地址属性（CPU地址）

| 地址范围 | 属性 | 执行 |
|---|---|---|
| 0x00000000–0x0000FFFF | Boot，L1I/L1D，本地BRAM，绕过L2 | 允许 |
| 0x10000000–0x1FFFFFFF | MMIO，uncached | 禁止 |
| 0x80000000–0x83FFFFFF | 视频保留DDR窗口，uncached | 禁止 |
| 0x84000000–0x8FFFFFFF | private DDR，L1/L2 | 允许 |
| 0x90000000–0x97FFFFFF | 原共享区，uncached | 禁止 |
| 0x98000000–0x9BFFFFFF | managed cached-DMA，L1/L2，软件所有权 | 禁止 |
| 0x9C000000–0x9FFFFFFF | 原共享区剩余部分，uncached | 禁止 |
| 0xA0000000–0xBFFFFFFF | 其余DDR，默认uncached | 禁止 |

MMIO：UART 0x10000000、SD 0x10001000、LED 0x10002000、NPU 0x10003000。NPU关闭时对应窗口返回DECERR，CPU报告load/store access fault。

CPU DDR地址仅在CPU→DDR桥减一次0x80000000。例：CPU 0x98000000→DDR local 0x18000000；NPU共享映射为local 0x10000000+offset，因此该缓冲对应NPU offset 0x08000000。它们是不同主机对同一个物理地址的表达，不是CPU cached/uncached alias。

## NPU开关与时钟

仅ENABLE_NPU==1生成g_npu、50MHz PLL、双端复位同步、endpoint/CDC/DMA。0或其他值关闭NPU请求和IRQ，并旁路不存在PLL/link的复位依赖；DMA仲裁和外设译码用相同布尔条件。NPU=1源码与约束已准备，尚无本候选该分支的路由/板测验收。SoC/cache/CPU=200MHz，DDR native UI=125MHz；DDR PHY还有独立时钟域，不能把125MHz称为DDR芯片CK。
