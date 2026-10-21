# D750 CPU/L2 RTL 中文旁注

本文件是 D750 发布包随源码提供的阅读旁注，不属于综合输入，也不修改任何冻结 Verilog/SystemVerilog 文件。D750 的实现身份是 D715-D635 CPU 的 170 MHz、NPU=0、L2 开启配置。

## 先看哪些文件

1. `../colorbar2hdmi_ddr_test.sv`：顶层时钟、CPU 参数和地址缓存属性。
2. `../d2el/VexiiRiscv.v`：VexiiRiscv 六级流水线生成体。
3. `../d2el/D2elCpuAxi.sv`、`D2elAxiMerge.v`：I/D AXI 响应寄存、合并和 drain。
4. `l2/l2_axi_unified.v`、`l2_cache_core.v`、`l2_line_axi_bridge.v`：统一 L2 的资格判断、tag/dirty/FSM 和 line-to-AXI 桥。

## D750 顶层参数旁注

顶层 `cpu_ddr_storage_subsystem` 实例中：`CPU_ASYNC_CLOCK=0` 表示 CPU 与 SoC 使用同一 core clock；I/D read/write response 和 memory complete 都寄存；额外 decode stage、partial multiplier、WB 乘法归约和 registered branch redirect 开启；MUL E1 bypass 关闭；branch predictor、execute check 和 `CPU_L2_ENABLE` 开启；`CPU_L2_INDEX_BITS=10` 对应 1024 sets；`ENABLE_NPU=0`。

`CPU_CACHE_ADDR_MIN/MAX` 将 `0x84000000–0x8fffffff` 标成 CPU 私有 cacheable DDR。Boot SRAM、MMIO、视频保留区和共享 DMA 窗口由地址策略旁路。L2 是 64 KiB、2-way、32-byte line、物理 tag、write-back/write-allocate、non-inclusive。

## 修改时的语义边界

- L2 只有 single outstanding line transaction；不要在未增加响应标识和回滚状态的情况下并发安装多条 line。
- 脏 victim 写回失败时必须保留原 dirty line；填充失败时不能安装新 tag。
- L1 maintenance 的请求、完成和错误旁带必须保持配对；CPU HALT 前要排空已接受的 AXI 事务。
- 共享 DMA 地址没有硬件 snoop，一致性由软件的 cache eviction、`fence.i` 和 L2 maintenance 流程保证。

改动 RTL、cache region、AXI latency、CDC/reset 例外或时序约束后，D750 的 6 ps setup 余量不能沿用，必须重新综合、P&R、STA、仿真和上板验证。
