# v0.4.0 · D750 / D715-D635 CPU · 170 MHz

**D750 是当前仓库中已完成 P&R 时序通过并成功上板验证的 D715-D635 CPU 版本。** 目标器件为 Logos2 `PG2L200H-6-FBB676`，CPU、总线和 UART/SD 用户时钟标称 170 MHz，NPU 关闭。最终比特流来自 PDS ADS 2025.2 build 211867，配置为 normal、seed 5、strategy 0、fanout guide 64。

![D750 SoC 架构](docs/soc-architecture.svg)

## 这版交付了什么

- 保留 D715-D635 的六级 VexiiRiscv 流水线、分支预测、乘除法旁路和同步存储响应。
- L1 I/D 各 16 KiB、2-way、32-byte line；CPU 私有 DDR 窗口接入统一 L2。
- 统一 L2 为 64 KiB、2-way、1024 sets、32-byte line，物理 tag、write-back/write-allocate、non-inclusive，单条未完成 line transaction。
- RTL 与 STA 主约束保持 D715 原样；D750 只将 hold 优化目标收紧到 cross-SRB 100 ps、clock-tree 50 ps，以保住 DDR PHY 跨时钟 setup 余量。
- 完整保留冻结源代码、输入约束、实现数据库、原始报告、比特流和板级验证证据。

## 关键验收结果

| 项目 | 结果 |
|---|---|
| CPU / 总线时钟 | 170 MHz，周期 5.8824 ns |
| 最差 CPU slow setup | **+0.010 ns** |
| 最差 DDR PHY 跨时钟 setup | **+0.006 ns** |
| 全局最小 hold | **+0.021 ns** |
| recovery / removal | +0.257 / +0.164 ns |
| skew / minimum pulse width | +0.211 / +0.035 ns |
| 多角 summary | 12 组全部通过，TNS/THS=0 |
| 板上实测 CPU 频率 | 170.204729–170.247939 MHz，中值约 170.226334 MHz |
| CoreMark performance | 5.351274493 CoreMark/MHz，10000 iterations，CRC 全通过 |
| CoreMark validation | 5.325321794 CoreMark/MHz，10000 iterations，CRC 全通过 |
| DDR stress | 0x86000000，1 MiB×4 pattern/4 rounds，通过 |

CoreMark 数值是本板固定 170 MHz、私有 DDR 地址 `0x84000000` 的实测结果，未作官方 CoreMark 认证提交。频率见证使用 Windows QPC 与 UART 边界估计，尚未做温压扫描。

## 文档导航

- [CPU 与 SoC 架构](docs/architecture.md) · [模块连接图](docs/module-connections.svg)
- [取指、缓存、DDR 与维护数据流](docs/dataflow.md) · [数据流图](docs/dataflow.svg)
- [时序、资源、CoreMark、DDR stress 与缓存仿真](docs/performance.md)
- [PPA 与验证口径](docs/ppa-validation.md)
- [打开工程、校验和、复现边界](docs/reproduce.md)
- [RTL 中文旁注与代码入口](docs/rtl-annotations-cn.md)

## 目录

```text
project/       frozen_source.zip 解出的干净输入、RTL、IP、约束和 Tcl
archives/      frozen_source.zip 与 frozen_project.zip 原始归档
bitstream/     实际下载并验证过的 D750 .sbit
evidence/      P&R 报告、实现数据库、板级结果、缓存仿真摘要
docs/          中文说明和三个独立 SVG 图
tools/         发布校验脚本
SHA256SUMS.json 逐文件 SHA-256 清单
```

`frozen_project.zip` 是 PDS 生成的最小实现归档，内部包含 route/place 数据库；发布目录本身不展开 `prj_tasks` 或 ModelSim `work`。重新布局布线不会自动继承本次比特流的时序和板级资格。

已验证比特流 SHA256：

```text
89a49046ca96af5225f8c041b645aae85308128dd3ceadb09e49f1a0766885ed
```

## 范围和限制

本版声明的是 **NPU=0、现有 CDC/reset 例外和外部 IO 约束保持不变** 的 CPU/SoC 结果。NPU-on、温压寿命、外部 IO 全覆盖签核和官方 CoreMark 认证不属于本归档结论。首版 DDR stress 固件使用了该 CPU 不支持的 `cbo.flush`，失败证据仍保留；兼容的 eviction + `fence.i` + L2 maintenance 版本已通过并作为正式结果。

许可遵循源码中的 SPDX/Copyright 以及仓库根目录 [LICENSING.md](../../LICENSING.md)。
