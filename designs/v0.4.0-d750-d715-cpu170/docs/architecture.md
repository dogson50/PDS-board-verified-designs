# D750 CPU 与 SoC 架构

![模块连接图](module-connections.svg)

顶层实际是 `project/snapshot/source/colorbar2hdmi_ddr_test.sv`。`soc_clk_170` 同时驱动 CPU、L1、L2、AXI 适配器和大部分 SoC 控制逻辑；DDR PHY、视频像素域和外部接口使用各自时钟，通过 FIFO、DMA 和复位同步边界跨域。

## CPU 参数

| 参数 | D750 配置 |
|---|---|
| ISA / 核 | VexiiRiscv，RV32，D715-D635 六级流水实现 |
| CPU / 总线 | 170 MHz / 170 MHz，`CPU_ASYNC_CLOCK=0` |
| I/D 响应 | I-read、D-read、D-write response 均寄存；memory complete 寄存 |
| 执行级 | 额外 decode stage；partial multiplier；WB 处乘法归约 |
| bypass | load bypass、MUL bypass；MUL E1 bypass 关闭 |
| 控制流 | branch predictor、registered branch redirect、registered DIV complete |
| 寄存器文件 | distributed register file 参数值 2 |
| 中断 / 检查 | execute check 开启；NPU 关闭 |

顶层参数原文位于 `colorbar2hdmi_ddr_test.sv` 约 1015–1030 行，归档以冻结源文件为准。

## 缓存与地址

L1 I/D 均为 16 KiB、2-way、32-byte line。统一 L2 的容量为 `1024 sets × 2 ways × 32 bytes = 64 KiB`，采用物理 tag；普通 CPU 私有 DDR 访问走 L1+L2，Boot SRAM、MMIO、视频保留区和共享 DMA 窗口旁路。

| CPU 地址 | 用途 | 缓存策略 |
|---|---|---|
| `0x00000000–0x0000ffff` | 64 KiB Boot SRAM，reset vector=`0x2000` | bypass |
| `0x10000000` / `0x10001000` / `0x10002000` | UART / SD / LED MMIO | bypass |
| `0x80000000–0x83ffffff` | 视频保留 DDR 区 | bypass |
| `0x84000000–0x8fffffff` | CPU 私有 DDR | L1 + L2 |
| `0x90000000–0x9fffffff` | CPU/DMA/NPU 共享窗口 | uncached，无硬件 snoop |

DDR 适配器将 CPU 地址减去 `0x80000000` 形成 local 地址；DMA 已经使用 local 地址，因此不能重复减基址。

## 模块职责

| 模块 | 职责 |
|---|---|
| `cpu_ddr_storage_subsystem` | CPU、L1 I/D、AXI 同步、缓存维护、Boot/DDR/外设汇聚 |
| `VexiiRiscv.v` | 六级 CPU、取指、译码、执行、LSU、分支预测、乘除法、寄存器文件 |
| `D2elCpuAxi.sv` / `D2elAxiMerge.v` | CPU I/D AXI 适配、仲裁与响应合并 |
| `d2el_axi64_l2_bridge.sv` | AXI64 请求转换为统一 L2 line 请求与维护旁带 |
| `l2_cache_core.v` | tag/valid/dirty、替换、命中、填充、脏行写回、维护状态机 |
| `l2_line_axi_bridge.v` | 256-bit cache line 与 32-bit AXI 八拍读写转换 |
| `Imemory_subsystem.v` / `Dmemory_subsystem.v` | Boot SRAM、非缓存访问和 DDR AXI 路由 |
| `DMA4DDR_ctrl_v1.v` | 唯一物理 DDR AXI master，负责 DDR3 PHY 侧访问 |

统一 L2 的 I-cache miss 填充也使用 Dmemory 的 R2 通道；`m_i` 主要保留 Boot/非缓存指令旁路。历史文件头部若仍写着旧的 I-fill R3 路径，应以本版顶层实际连线为准。
