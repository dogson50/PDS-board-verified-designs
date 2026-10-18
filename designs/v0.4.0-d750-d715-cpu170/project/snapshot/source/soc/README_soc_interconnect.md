# CPU D AXI 一对二路由

`soc_interconnect` 是 CPU D 口的地址路由外壳，内部只例化一个
`soc_axi_master_mux`。它把一笔 CPU AXI4 事务送到两个目标中的一个：

* `mem_axi_*`：`0x0000_0000–0x0000_FFFF` Boot SRAM，以及
  `0x8000_0000–0xBFFF_FFFF` CPU DDR 窗口；
* `periph_axi_*`：`0x1000_0000–0x1FFF_FFFF` MMIO 外设窗口（当前接 UART）。

I 口不经过这里，而是由 `Imemory_subsystem` 直接连接 CPU I AXI 和 Boot/DDR
指令存储通路。这样 I/D 两条路径保持独立，D 口上的存储和外设也不会共享
一个“两个 mux 再 OR 响应”的隐含仲裁器。

路由器一次只保留一笔事务。CPU 先完成 AW 或 AR 握手，地址、ID、长度和
AXI sideband 被锁存到本地寄存器；随后才向选中的下游发出 VALID。下游
READY 为低时，VALID 及地址载荷保持不变。AW 和 AR 同时有效时 AW 优先，
ARREADY 为低，避免报告一个实际没有发出的读地址握手。

写事务按 AW → W → B 状态推进，W 只送到 AW 选中的目标，B 只从该目标
返回。读事务按 AR → R 状态推进，R 只从 AR 选中的目标返回；合法多拍读
只有在 `RVALID && RREADY && RLAST` 后才释放路由器。非法地址、非法 burst
形状或不支持的 sideband 在本地返回 DECERR，不会访问任何下游。

当前译码器接受对齐的 32 位 INCR 传输，存储窗口支持单拍或 8 拍，MMIO
窗口只支持单拍；事务不得跨越 4 KiB AXI 边界。更高吞吐的多 outstanding
和多 master 仲裁留给后续 NPU/ DMA 接入时单独增加，不改变本模块的目标
锁存边界。

独立验证：

```powershell
python validation/soc_interconnect/run_validation.py sim
python validation/soc_interconnect/run_validation.py pds
```

测试覆盖 Boot/DDR 存储读写、MMIO 读写、AR 下游反压、8 拍读的 RLAST、以及
非法地址 DECERR。完整 CPU-DMA-AXIS 回归位于
`validation/cpu_ddr_storage/run_validation.py`。
