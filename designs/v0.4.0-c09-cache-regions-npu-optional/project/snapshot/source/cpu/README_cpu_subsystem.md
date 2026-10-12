# `cpu_subsystem` 检查说明

`cpu_subsystem` 是 SoC 中的 RV32IM CPU、I-Cache、D-Cache 和两个 32 位 AXI 主口的封装。它不包含 DDR 控制器、AXIS DMA、Boot SRAM 或外设译码。当前板级存储边界由 `cpu_ddr_storage_subsystem` 连接，物理 DDR AXI 主口只属于 `DMA4DDR_ctrl_v1`。

## 当前存储架构

```mermaid
flowchart LR
    CPU[cpu_subsystem<br/>RV32IM + I/D Cache]
    IM[Imemory_subsystem<br/>I AXI -> Boot-I / R3 AXIS]
    X[soc_interconnect<br/>仅 CPU D AXI]
    DM[Dmemory_subsystem<br/>Boot-D / R2 AXIS / W1 AXIS]
    SRAM[soc_boot_sram<br/>mem_i + mem_d BRAM]
    DMA[DMA4DDR_ctrl_v1<br/>R3 / R2 / W1，32-bit AXIS]
    DDR[唯一物理 DDR AXI<br/>256-bit ddr3_bist]

    CPU -->|I AXI 读| IM
    CPU -->|D AXI 读写| X
    X --> DM
    IM -->|Boot 地址| SRAM
    DM -->|Boot 地址| SRAM
    IM -->|R3 命令 + AXIS| DMA
    DM -->|R2 命令 + AXIS| DMA
    DM -->|W1 命令 + AXIS| DMA
    DMA --> DDR
```

I 侧不经过 `soc_interconnect`，直接进入 `Imemory_subsystem`。D 侧才经过 `soc_interconnect`，由译码器和事务保持模块选择 `Dmemory_subsystem` 或 UART/后续外设。这样 I-cache 取指和 D-cache 数据访问拥有独立路径，同时不会把 CPU 指令口误接到 D 侧存储端点。

`Imemory_subsystem` 把 DDR 指令 cache-line 读转换为 DMA R3；`Dmemory_subsystem` 把 D-cache/非缓存数据读转换为 R2，把 D-cache 写回和非缓存数据写转换为 W1。R3、R2、W1 当前均为 32 位 AXIS，DMA 控制器再把这些通道汇聚为自己的 256 位 DDR AXI。这里不再存在 CPU 直接连接 256 位 DDR AXI 的接口。

### Boot SRAM 的作用

Boot SRAM 是 CPU 的低地址启动和小容量本地存储窗口，不是 DDR 替代品。CPU 地址 `0x00000000–0x0000ffff` 在逻辑上由 I/D 共用，但 `soc_boot_sram` 用两份可推断 BRAM 保存同一份内容：I 口读取 `mem_i`，D 口读取/写入 `mem_d`。每次完成 D 侧写入时同时更新两份存储，因此 UART 下载的程序或 CPU 写入的指令可以被 I-cache 看到；两份数组是物理复制，不是两个不同的 CPU 地址空间。

## CPU 内部层级

```text
cpu_subsystem
└── u_cpu : riscv_top
    ├── u_core   : riscv_core       RV32IM，machine mode
    ├── u_icache : icache            16 KiB，2-way，32-byte line
    └── u_dcache : dcache            16 KiB，2-way，32-byte line，write-back
```

I-cache 只发起读事务；D-cache 对可缓存数据执行读/写缺失分配和写回。CPU 的 AXI 地址为 32 位字节地址，数据为 32 位，ID 为 4 位。Cache line 是 32 字节，即 8 个 32 位 AXI beat；未缓存访问通常为单 beat。I/D 本地 ID 默认都为 0，外部互连必须按端口来源保存事务上下文，不能只用 ID 区分 I 和 D。

## 地址约定

| CPU 地址 | 属性和用途 |
| --- | --- |
| `0x00000000–0x0000ffff` | Boot SRAM；复位入口默认 `0x00002000` |
| `0x10000000–0x1fffffff` | 非缓存 MMIO 窗口；UART 从 `0x10000000` 开始，未来外设在 `soc_interconnect` 扩展 |
| `0x80000000–0xbfffffff` | CPU DDR 窗口；转换为 DMA 使用的本地 DDR 字节地址时只减去 `0x80000000` 一次 |
| `0x82000000–0x8fffffff` | 当前板级配置的 CPU 私有 D-cache 区 |
| `0x90000000–0x9fffffff` | CPU/DMA/NPU 共享区，保持非缓存，交给软件进行缓冲区同步 |
| 其它地址 | 由对应端点返回 AXI `DECERR` |

当前没有硬件 Cache 一致性协议。NPU、视频 DMA 与 CPU 共享数据时，应使用 `0x90000000` 共享非缓存窗口；CPU 私有缓存区不能直接作为 DMA 写入后立即读取的共享缓冲区。自修改程序还需要按软件约定执行 Cache 维护。

## 当前应用时序配置

板级 `cpu_subsystem` 使用以下默认值；这些参数保持 RV32IM 指令语义不变，代价是相关指令可能增加停顿周期：

| 参数 | 当前值 | 作用和代价 |
| --- | ---: | --- |
| `EXTRA_DECODE_STAGE` | `1` | 在取指和 issue 之间加入寄存级，缩短 I-cache 到 issue 的组合路径；前端多一拍，分支/取指吞吐会受影响。 |
| `SUPPORT_LOAD_BYPASS` | `0` | 不从 E2 直接旁路 load 结果，等待已寄存的访存完成结果；load 相关依赖多等待周期，但切断 D-cache 数据到 issue 的长路径。 |
| `SUPPORT_MUL_BYPASS` | `0` | 不旁路 E2 乘法结果，等待寄存结果；乘法后相关指令增加停顿，减少乘法器到 issue 的组合路径。 |
| `SUPPORT_MUL_E1_BYPASS` | `0` | 不使用 E1 乘法旁路；乘法依赖等待 E2/写回，换取更短的时序路径。 |
| `REGISTER_MEM_COMPLETE` | `1` | 在 pipe_ctrl 的 E2 访存完成边界锁存数据/异常并下一拍释放停顿；保持 DCache/AXI 握手不变，load/store 完成多一拍。 |
| `ENABLE_BRANCH_PREDICTOR` | `0` | 当前应用关闭预测器；打开前需单独验证预测器与分支重定向的同拍目标约束。 |
| `ENABLE_BRANCH_PREDICTOR_REDIRECT` | `0` | 当前关闭预测器重定向；只有在预测器启用并完成专门验证后才使用。 |
| `ENABLE_CUSTOM_DOT4` | `0` | 可选 RV32 自定义 int8 点积指令；它是 CPU 扩展，不是 NPU，也不能替代外部 NPU 的张量 DMA。 |

The retained timing configuration now enables `USE_PARTIAL_MULTIPLIER=1`. Full P&R measured `ddrphy_sysclk` at **131.1647 MHz** with WNS **+0.376 ns** and zero setup failures in the 125 MHz CPU/DDR system-clock domain. The only remaining setup violation is a DDR PHY cross-domain endpoint at **-0.005 ns**; it is outside the CPU multiplier path.


## 控制与 AXI 接口

| 信号/参数 | 约定 |
| --- | --- |
| `clk_i` | CPU、两个 Cache、AXI 和当前存储适配器使用的时钟 |
| `rst_i` | 高有效异步复位；外部释放必须同步，并协调尚未完成的 AXI/DMA 事务 |
| `reset_vector_i` | 4 字节对齐的字节地址；板级默认 `0x00002000` |
| `intr_i` / `timer_intr_i` | 已同步到 CPU 时钟域的 machine external/timer 电平中断 |
| `axi_i_*` | I-cache AXI 主口；写通道保留但 `AWVALID/WVALID` 无效 |
| `axi_d_*` | D-cache 和未缓存数据 AXI 主口；由 `soc_interconnect` 接到存储/MMIO |

启动时先准备 Boot SRAM 内容和启动地址，再释放 CPU 复位。板级 UART 下载会在下载会话期间保持 CPU 停止，将数据写入 Boot SRAM；普通 UART 收发和 UART MMIO 由外层 `cpu_ddr_storage_subsystem`/外设端点处理，不属于本模块内部。

## 检查与验证

当前主 PDS 工程顶层仍为 `colorbar2hdmi_ddr_test`，最近一次 CPU 子系统编译记录显示完整工程为 **99 个 design inputs**；CPU 独立检查和完整工程编译均以 PDS `PG2L200H-6FBB676` 为目标。CPU/AXIS/互连的验证入口如下：

```powershell
python validation/cpu_subsystem/run_validation.py pds
python validation/cpu_subsystem/run_validation.py sim
python validation/soc_interconnect/run_validation.py sim
python validation/cpu_ddr_storage/run_axis_integration.py
python validation/cpu_ddr_storage/run_main_compile.py
```

CPU 仿真覆盖 I/D AXI 背压、Cache 回填、数据访问和中断；AXIS 集成仿真覆盖 Boot 启动以及 R3/R2/W1 的命令、数据和握手。上述仿真不是完整 ISA compliance，也不替代实板 DDR 和 UART 验证。当前 P&R 报告仍有 ddrphy_sysclk setup 违例；CPU 功能、AXIS 集成和 PDS Compile 已通过，但不能把当前 bitstream 当作 125 MHz 时序收敛版本。

需要重新注册 CPU 设计源时，在项目 PDS Tcl Console 执行：

```tcl
source {D:/PDS_FPGA_COM/PC2hdmi_720p60_colorbar/tools/register_cpu_subsystem.tcl}
```

这个脚本只维护 PDS 的设计输入登记；CPU 子系统、存储边界、AXIS DMA 和 UART 下载的源代码分别位于 `source/cpu/`、`source/soc/`、`source/ddr/` 与 `source/uart/`。

## ????????2026-10-07?

?????? `USE_PARTIAL_MULTIPLIER=1`?`riscv_multiplier` ? 33x33 ???????? 17x17 ????????? E2 ???????????? RV32M ????????????????256 ? MUL?MULH?MULHSU?MULHU ModelSim ?????

???? P&R ?? `ddrphy_sysclk` ? **131.1647 MHz**?WNS **+0.376 ns**?125 MHz CPU ??? setup ????? 0??????? DDR PHY ??? setup ?? `-0.005 ns`?????????????????????? CPU ???????????? `artifacts/CPU_MULTIPLIER_PARTIAL_PRODUCT_20261007.md`?
