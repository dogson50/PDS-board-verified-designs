# v0.3.0 · S30 + 标准统一 L2 · R17

**200MHz 时序通过，R17 已完成实板功能验证。** 器件为 Logos2 **PG2L200H-6FBB676**，工具为 **PDS 2025.2 build 211867**。这是本仓库新增的完整 SoC 验证归档，不替换既有视频/以太网版本。

![SoC 架构](docs/soc-architecture.svg)

## 本版更新

相对仓库此前的 UART 下载/基础 SoC 归档，本版集中交付以下能力；这些能力是在多轮迭代中形成的，并非都由 R17 单次实验引入。

1. **标准统一 L2**：单 CPU 的 I/D 共同使用 64KiB、2 路、1024 组、32B 行的物理标记缓存；write-back/write-allocate，non-inclusive，单未完成事务。完整脏行写回未命中可直接安装，避免无用读分配。替换写回失败保留脏 victim，填充失败不安装新 tag。
2. **分层维护**：L1 D-cache 操作完成后，通过请求/完成/错误旁带驱动 L2；支持全量及逐行维护。MMIO、Boot SRAM、共享 DMA 区绕过缓存；不提供 DMA 硬件 snoop 一致性。
3. **DDR 大程序启动**：64KiB Boot SRAM 运行加载器；UART 接收 XSBI/XBU1 镜像到 DDR，具备头/包/整镜像 CRC、范围检查和重传恢复；支持从现有 SD 卡 APP.XBI 自动启动。实板载荷 132,020 字节，超过 Boot SRAM 容量。
4. **SD 数据搬运**：支持 FIFO 读取和 SD→DDR DMA，32bit 字对齐而非必须32B对齐，超过8扇区由驱动分批。本版验证了1/8/9扇区及边界保护。
5. **200MHz 集成与时序收敛**：S30 CPU 配置集成统一 L2，并对缓存、维护、响应和 SD 路径做流水优化。R17 最终合并 R14 I-cache 独立无CE查找地址寄存器与 R16 D-cache 普通/驱逐地址预计算、后级选择；参见 [实验沿革](evidence/LINEAGE.json) 和 [R17 差异](evidence/changes.diff)。
6. **可追溯验证**：11组仿真、冻结源码哈希、实际下载 bit、原始串口、协议负向用例、405,624次可靠性检查，以及新的 L2 冷热对照测量。

未集成 NPU；未在本版本重新测量 CoreMark，不宣称 CoreMark/MHz 达到新目标。视频 W0/R0 通路保留在 RTL 中，本轮没有新增物理 HDMI 图像验收。

## 文档导航

- [模块连接图与接口表](docs/architecture.md) · [模块连接 SVG](docs/module-connections.svg)
- [数据流、启动与缓存维护](docs/dataflow.md) · [数据流 SVG](docs/dataflow.svg)
- [PPA 与验证口径](docs/ppa-validation.md)
- [工程打开、重建和上板使用](docs/reproduce.md)
- [完整实板报告](evidence/BOARD_REPORT.md) · [机器可读上板结果](evidence/board_r1/BOARD_RESULT.json)

## 验收摘要

| 项目 | 实测/报告结果 |
|---|---|
| SoC 主时钟 | 200MHz |
| P&R | normal，seed 4；全部94条时序汇总行通过 |
| soc slow setup WNS | +0.008ns |
| soc 最小 hold WNS | +0.042ns |
| 物理 LUT / FF | 25,827 / 25,689 |
| 块 RAM | 142×DRM36K + 6×DRM18K；物理网格147/415 |
| UART、缓存维护、可靠性 | 三轮通过 |
| SD 自动启动 | 三轮主测试 + 一次最终恢复通过 |
| SD FIFO / DMA | 四种用例×三轮，通过 |
| 32KiB 受控缓存复用负载 | 暖读约3.30×快；不等同CoreMark加速 |

## 目录与版本绑定

```text
project/       原始已验证 PDS、393项源文件/约束及原始构建脚本
bitstream/     R17_soc200_verified.sbit（实际下载的原文件）
evidence/      原始报告、压缩完整路由时序报告、仿真及上板记录
docs/          中文说明与3张独立SVG
tools/         发布校验和工程迁移脚本
SHA256SUMS.json 发布文件清单
```

已验证 bit 的 SHA256：

```text
91679660ef6d7532032f690b5659015655c44efabadfd5897ce7a819d8a3b230
```

`project/S30_L2_R17_COMBINED.pds` 是原始工程入口。原始 top 有一处固定 boot 镜像路径；在其他目录使用时，先运行迁移脚本生成工作副本，详见复现说明。本归档没有修改原始 RTL。迁移后的重新布局布线不能自动继承原 bit 的时序/上板资格。

证据里的本机路径、COM7 和编译器路径保留用于追溯；部分原始报告产生于上板前，其 `board_programmed=false` 是当时状态，最终状态以 `evidence/CURRENT_QUALIFICATION.json` 和 `evidence/board_r1/BOARD_RESULT.json` 为准。

许可沿用源码中的 SPDX/Copyright 和仓库 [LICENSING.md](../../LICENSING.md)，PDS 生成 IP 不因本次归档改变许可。
