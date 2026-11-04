# R17 + PF26 共享 DMA 集成合同（V2）

本子工程独立于已上板 R17 与已交付 V1。计算 RTL、容量、精度、原寄存器和 background writer 保留。本轮验收为接口和真实模块集成仿真、PDS 编译；综合、时序、上板、完整 YOLO CPU pair 另行验收。

- 控制：CPU 200 MHz 的 0x10003000–0x10003fff，32 位整字访问，部分写返回 SLVERR 且不产生写副作用。读副作用在 NPU 域只执行一次，响应保持至 CPU 接收。IRQ 同步回 CPU。
- NPU：先使用独立 PLL 50 MHz；命令、64 位数据、完成均经现有 Gray FIFO + elastic channel 跨域，禁止直接同步多位命令或脉冲。复位同时清空两域队列并各自同步释放；CPU loader 的软复位不单独重置在途 NPU/DMA。
- 地址：NPU 寄存器继续保存 PF26 虚拟 DDR offset；后端统一增加 0x10000000，CPU 对应地址为 0x90000000 + offset。仅允许 offset 0–0x0fffffff，完整跨度必须在此范围，不允许截断溢出。与视频 local 0–0x03ffffff、CPU private local 0x04000000–0x0fffffff 隔离。
- 数据：字节地址、字节长度，地址 8B 对齐、长度非零。64bit keep/last；首尾 padding 屏蔽写 strobe，读移除 padding。每方向一个在途命令；background 使用同写通道的独立 owner，word 单位为 8B。
- DDR：只扩展原 DMA4DDR_ctrl_v1 内部通道，仍只有一个 256bit AXI master / uiFDMA。NPU 每次物理请求最多 16 个 beat，不跨 4KiB；写 burst 先完整收齐再申请共享通道；读完整 chunk 缓冲后逐字输出。
- 调度：所有原通道与 NPU 两方向采用轮转授予，事务中 owner 锁定，完成后再换 owner。NPU 不持续占有整个大命令。公平性是有界的授予次数；外部 DDR 或消费者永久停顿时不承诺绝对时钟等待上限。
- 完成：NPU 写 done 只在该物理 burst 的 BRESP 返回后产生；错误按当前 owner 汇总，CPU/SD 错误不能污染 NPU，NPU 错误不能污染其他通道。NPU fenced 等待命令、读返回、写完成及 background 排空。pending_b 是仅 NPU 的响应占用同步观察值，不是全局计数；fence 还由本地命令 owner 约束，不能依靠跨域观察值提前成立。
- 验证：异频/相位、后压、首尾字节、4KiB、多 chunk、BRESP 延迟与错误、RRESP 错误、错误恢复、background、复位、旧通道并发与仲裁；真实 PF26 native 转换独立 byte golden；保留旧计算源哈希。不会用历史 YOLO 周期或独立 NPU 编译代替新 SoC 证明。

代价计划：两份 16×256bit chunk 缓冲、少量命令/完成 FIFO 和 64bit 流 FIFO，预计数个 BRAM 等效；不修改 PF26 计算存储。实际 PPA 待综合映射。此版本以正确集成为第一门禁，吞吐量尚未优化。
