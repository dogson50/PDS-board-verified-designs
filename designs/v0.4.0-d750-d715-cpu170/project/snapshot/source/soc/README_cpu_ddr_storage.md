# CPU 存储路径

`cpu_ddr_storage_subsystem` 是 CPU 与板级 DMA/DDR 之间的边界。它不拥有物理 DDR AXI 主口，唯一的 DDR AXI 主设备是顶层的 `DMA4DDR_ctrl_v1`。CPU 的缓存和 AXI 仍然有效，AXI 请求在这里转换成 DMA 能理解的三条 AXIS 通道。

```text
cpu_subsystem (RV32IM + I-Cache + D-Cache)
  ├─ I AXI ──> Imemory_subsystem ──> Boot SRAM I 端口
  │                                  └─ DMA R3 命令 + 32-bit AXIS
  └─ D AXI ──> soc_interconnect ──> Dmemory_subsystem ──> Boot SRAM D 端口
                                                     ├─ DMA R2 命令 + 32-bit AXIS
                                                     └─ DMA W1 命令 + 32-bit AXIS

DMA4DDR_ctrl_v1 (W0/R0 视频 + W1/R2/R3 CPU)
  └─ 唯一 256-bit M_AXI ──> ddr3_bist
```

## 地址与事务

| CPU 地址 | 目标 | 处理方式 |
|---|---|---|
| `0x00000000-0x0000ffff` | Shared Boot SRAM | I and D AXI ports use the same logical window backed by replicated physical BRAM images `mem_i`/`mem_d`; reset entry is `0x00002000` |
| `0x80000000–0xbfffffff` | DDR | 减去 `0x80000000` 一次，形成 DMA 本地字节地址 |
| 其它地址 | 非法目标 | 返回 AXI `DECERR` |

I-cache 的 DDR cache-line 读由 R3 传输，当前配置为 32-bit AXIS，每个 CPU beat 对应一个 DMA beat。D-cache 或非缓存数据读由 R2 传输，D-cache 写回由 W1 传输。W1 目前没有 `TKEEP/TSTRB`，适配器只接受完整的 `WSTRB=4'b1111`；因此整字和整 cache-line 写回可以使用，字节/半字写的 DDR 路径还需要后续读改写支持。

DMA 的 R2/R3/W1 接口没有 AXI `RRESP/BRESP` sideband。当前适配器可以依据 `TLAST`、`done` 和协议检查返回错误，但不能传递 DDR 控制器的完整错误码。后续如需严格错误传播，应扩展 DMA 通道状态反馈。

## Boot SRAM

`soc_boot_sram` exposes one logical Boot SRAM address window and replicates it into two physical BRAM images, `mem_i` and `mem_d`. The I port fetches from `mem_i`; the D port reads and writes `mem_d`; every completed D write updates both copies so UART-loaded or CPU-written instructions remain visible to the I port. This keeps one shared I/D address space while matching the FPGA BRAM inference pattern. Boot SRAM holds the reset vector, loader, and small diagnostic data; it is not a DDR replacement.

## 当前文件

- `cpu_ddr_storage_subsystem.v`：CPU、矩阵、I/D 存储端点和共享 Boot SRAM 的封装。
- `Imemory_subsystem.v`：Boot I 旁路和 R3 读适配。
- `Dmemory_subsystem.v`：Boot D 旁路、R2 读适配和 W1 写适配。
- `axi32_dma_axis_adapter.v`：AXI32 与 DMA AXIS 的事务转换。
- `soc_axi_addr_decoder.v`：纯组合地址窗口和 AXI 突发形状译码。
- `soc_axi_master_mux.v`：D 侧 AXI 事务保持、AW/AR 优先级和 DECERR 生成。
- `soc_interconnect.v`：CPU D AXI 的存储/MMIO 路由；CPU I AXI 直接连接 `Imemory_subsystem`。
- `source/uart/`：UART PHY、BREAK+PING 下载会话、TX 仲裁和 UART MMIO 从设备。

旧的 `cpu_axi32_to_ddr256.v` 与 `ddr_shared_interconnect.v` 保留在仓库中供历史参考，但已从活动 `soc_sources.f` 和 PDS 工程注销。旧 `memory_subsystem.v` 已删除。

## 验证

```text
python validation/cpu_ddr_storage/run_validation.py pds
python validation/cpu_ddr_storage/run_axis_integration.py
python validation/cpu_ddr_storage/run_main_compile.py
```

AXIS 集成仿真会让 CPU 从 Boot SRAM 启动，执行 DDR `sw/lw`，检查 W1/R2 的命令地址、字数和 AXIS 握手，并报告 `CPU_DDR_AXIS_PASS`。

## W1/W2 写响应和 SD 直达 DDR

W1 和 W2 现在都保留 32 位 AXIS 的 `TSTRB`：对非 32 字节对齐的起始地址，
适配器在首尾补零掩码字，中间载荷字使用全字节使能。`DMA4DDR_ctrl_v1`
对所有写通道统一执行 32 字节 `AWADDR` 对齐，`WFIFOdma_v1` 将数据和掩码
成对写入 FIFO，`uiFDMA` 在收到最后一个 W 拍后继续等待 AXI `B` 响应。
`BRESP` 错误会通过 W1 的 CPU `SLVERR` 或 W2 的 `DMA_STATUS.ERROR` 报告。

SD 到 DDR 的完整链路和寄存器说明见 [`docs/SD_TO_DDR_DMA.md`](../../docs/SD_TO_DDR_DMA.md)。
