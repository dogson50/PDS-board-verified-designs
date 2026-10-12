# v0.4.0 · C09 缓存地址修复 / NPU可选 SoC

**ENABLE_NPU=0：200 MHz 全系统布局布线时序通过，功能实板验收通过，CoreMark 实板长测 12/12 通过。**

器件：Logos2 PG2L200H-6FBB676；PDS 2025.2 ADS build 211867。沿用 S30 来源 CPU 与 R17 标准统一 L2，新增正式缓存地址策略、DMA软件所有权交接与 NPU 编译开关。本目录是新的冻结归档，旧 R17 保留。

![SoC架构](docs/soc-architecture.svg)

## 相对 R17 更新了什么

1. **修复 Boot D-cache 覆盖问题**：Boot SRAM 明确进入 L1D；private DDR 进入 L1/L2。通过共享 `soc_cache_regions.vh` 保持 CPU、D-cache、L2 对地址属性的判定一致。
2. **明确可执行范围**：Boot 与 private DDR 可执行；MMIO、视频及 DMA 数据区按地址属性处理，阻止把数据缓冲误当代码运行。
3. **新增 managed cached-DMA 窗口**：`0x98000000–0x9BFFFFFF` 使用 L1/L2，软件通过 `soc_dma_buffer.h` 的 clean/invalidate/fence 和 CPU/device 所有权交接处理非一致 DMA。原 NPU共享区其余地址继续 uncached；没有物理地址 alias，也没有硬件 snoop。
4. **C09 时序实现**：保留 C09 已迭代完成的映射优化；本次从 C09 派生的唯一 RTL文件改动为顶层 NPU generate/tie-off 与相同 Boot 镜像路径本地化，详见 `evidence/changes.diff`。本版不重写 CPU 微架构，不把分数变化归功于流水线升级。
5. **NPU编译开关**：顶层 `parameter integer ENABLE_NPU=0`，仅 `==1` 实例化 NPU/PLL/CDC/复位链路；关闭后网表无 NPU，NPU MMIO 返回 DECERR 并产生正常 CPU access fault。包含 NPU 源码与单独的开启构建脚本，但本发布的合格 bit 是 **关闭版本**。
6. **证据升级**：三轮 UART/SD/缓存实板验收、405,624次可靠性检查、managed SD DMA，以及两组规定种子×两种存储位置×三轮的 CoreMark 长测。保留失败采集器日志及修正说明。

## 实测摘要

| 项目 | 结果 |
|---|---|
| 主时钟 / P&R | 200 MHz；normal、seed 1；94 条 Slow/Fast 时序汇总全部通过 |
| 主域 Slow setup / Slow hold | +0.103 ns / +0.062 ns |
| 主域 Fast setup / Fast hold | +1.086 ns / +0.049 ns |
| 综合 LUT / FF / DRM36K等效 / DSP | 21,561 / 24,892 / 141 / 4 |
| 物理 LUT槽 / FF / DRM网格 / APM | 25,373 / 24,780 / 142 / 4 |
| Boot BRAM CoreMark/MHz | **2.076773922**；3次完全相同，10,000迭代约24.076秒 |
| private DDR CoreMark/MHz | **2.072571243**；3次中位数，10,000迭代约24.125秒 |
| CoreMark全部规定种子检查 | 12/12通过；每次五CRC正确，累计计时290.191秒 |
| UART/SD/L2/缓存可靠性 | 三轮通过；405,624次检查 |
| cached-DMA SD实测 / NPU关闭异常 | 9次通过 / 48次load与48次store access fault符合预期 |

CoreMark 使用固定 EEMBC 原始六文件、2000B、单上下文、performance/validation规定种子、64位mcycle；分数直接由实板周期计算。它不是 EEMBC 已提交/认证成绩。精确同窗口 IPC/事件未采集，项目额外的完整性能评估资格仍未全满足。旧1迭代短测2.065198仅作诊断，长测使用新的64位移植层和ELF，详见[长测说明](docs/coremark.md)。

## 中文文档与原始资料

- [架构、模块接口与地址表](docs/architecture.md) · [模块连接 SVG](docs/module-connections.svg)
- [数据流、启动和DMA所有权](docs/dataflow.md) · [数据流 SVG](docs/dataflow.svg)
- [PPA与完整验收范围](docs/ppa-validation.md)
- [CoreMark原始计数、编译配置、计时规则与复现](docs/coremark.md)
- [打开工程、迁移目录、重建和下载](docs/reproduce.md)
- [原始实板报告](evidence/REPORT_CN.md) · [上板结果](evidence/BOARD_RESULT.json)
- [CoreMark完整日志与四套ELF](evidence/coremark_long) · [独立复现压缩包](artifacts/C09_COREMARK_LONG_REPRO_20261013.zip)

## 交付目录

```text
project/      原始已验证PDS与RTL/IP/约束、NPU可选源码、软件、构建脚本
bitstream/    C09_NPU0_soc200_verified.sbit（实际下载的相同bit）
evidence/     功能/时序/上板/长测原始证据，完整时序报告无损gzip
docs/         中文讲解、3张SVG、PPA、计分与复现方法
tools/        哈希校验、工作副本迁移、CoreMark构建与原始审计器
artifacts/    ELF/编译命令/原始串口等复现包
SHA256SUMS.json  发布文件哈希
```

合格 bit SHA256：`fa3fe08b10523ce4f05da21ae0888423d5b4b0866d014a7e8af06d6b5e06217f`。

NPU=1 只完成该参数分支的 PDS compile；其时序、当前bit、CoreMark及上板资格不得从 NPU=0 继承。视频RTL保留，本轮未新增物理HDMI画面验收；未测功耗或温压极限。测试后已恢复原Boot软件并从SD自动启动APP，未写FPGA Flash或SD。

原始证据中的机器路径保留追溯用途；迁移与便携复现方法见文档。源码许可证/声明保持原样，沿用仓库 [LICENSING.md](../../LICENSING.md)；CoreMark保留EEMBC LICENSE.md，PDS生成IP未重新许可。
