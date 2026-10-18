# RTL 中文旁注与代码入口

本页用于让后续维护者从顶层快速定位 D750 CPU。源码本身保持冻结，旁注不改变 RTL 语义。

源码目录还附有一份可随工程阅读的旁注：[project/snapshot/source/cpu/README_D750_CN.md](../project/snapshot/source/cpu/README_D750_CN.md)。

## 顶层

`project/snapshot/source/colorbar2hdmi_ddr_test.sv`

- 约 131 行：`soc_clk_170` 和 PLL 输出；约 217–219 行把 core clock 绑定到 170 MHz 用户时钟。
- 约 1015–1030 行：`cpu_ddr_storage_subsystem` 参数。这里明确了响应寄存、额外 decode、partial multiplier、branch redirect、L2 enable、L2 index bits=10 和 NPU=0。
- 顶层注释说明 CPU/cache 与 loader 共用 core clock，HALT 会先排空已接收事务，再复位 cache。
- `BOOT_INIT_FILE` 仍是历史工程绝对路径；迁移到新目录时只改工作副本路径。

## CPU 与 AXI

- `snapshot/source/d2el/VexiiRiscv.v`：VexiiRiscv 生成后的 CPU 主体；取指、译码、执行、LSU、分支预测、乘除法和寄存器文件都在这里。
- `snapshot/source/d2el/D2elCpuAxi.sv`：CPU I/D 存储端口到 AXI 的协议适配，包含响应寄存和同步 drain 边界。
- `snapshot/source/d2el/D2elAxiMerge.v`：I/D 请求与下游返回的合并、优先级和错误响应。
- `snapshot/source/d2el/d2el_axi64_l2_bridge.sv`：AXI64 beat 与 L2 line 请求、维护请求/完成/错误旁带的转换。

## L2 与存储

- `snapshot/source/cpu/l2/l2_cache_core.v`：tag、valid、dirty、way replacement、line fill、脏 victim writeback 和 maintenance FSM。
- `snapshot/source/cpu/l2/l2_axi_unified.v`：I/D AXI 统一入口和 cacheable/uncached 判定。
- `snapshot/source/cpu/l2/l2_line_axi_bridge.v`：完整 256-bit line 与下游 32-bit AXI 八拍事务之间的桥接。
- `snapshot/source/soc/Imemory_subsystem.v`、`Dmemory_subsystem.v`：Boot SRAM、非缓存端口和 DDR AXI 通道。
- `snapshot/source/soc/cpu_ddr_storage_subsystem.v`：CPU、L1/L2、外设、DMA 和 loader 的集成边界。
- `snapshot/source/ddr/DMA4DDR_ctrl_v1.v`：唯一物理 DDR AXI master；CPU cache miss、DMA 和 loader 在此汇聚。

## 阅读和修改规则

先阅读 `README.md`、`docs/architecture.md` 和 `docs/dataflow.md`，再修改 RTL。改变 CPU 参数、cache region、AXI response latency、CDC/reset 例外或任何约束后，必须重新做综合、P&R、STA、仿真和板级验证；本页的 D750 数值不能迁移到改动后的设计。
