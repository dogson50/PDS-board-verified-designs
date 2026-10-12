# C09缓存地址修复 / NPU可选 SoC · 200MHz实板验收

在R17归档之后新增冻结C09设计：修复Boot L1D与正式缓存范围，新增managed cached-DMA的软件所有权交接；顶层仅ENABLE_NPU==1时综合NPU。此次发布并实际上板验证的是ENABLE_NPU=0版本，NPU开启分支仅PDS compile通过，尚未完成其时序/板测验收。

## PPA与时序

PDS 2025.2 ADS、PG2L200H-6FBB676；SoC200MHz；normal seed1。94条Slow/Fast时序汇总全部通过，主域Slow setup +0.103ns、Slow hold +0.062ns。

综合：21,561 LUT /24,892 FF /141等效DRM36K /4DSP。物理：25,373全LUT槽 /24,780FF /142DRM网格 /4APM；物理与综合口径分别列出，未测功耗。

## 实板与性能

- UART/SD大程序、L2维护及三轮缓存可靠性通过，合计405,624次检查；9次managed cached-DMA SD测试通过。
- NPU关闭窗口产生符合预期的48次load和48次store access fault。
- CoreMark：固定官方源码、2000B、规定performance/validation种子、64位mcycle；10000迭代约24秒，Boot/DDR两位置各三轮，总计12/12通过，五项CRC均正确，累计计时290.191秒。
- performance中位数：Boot **2.076773922**、private DDR **2.072571243 CoreMark/MHz**，均由实板周期计算，非估分。
- 未做EEMBC提交/认证；精确同窗口IPC/事件未采集，项目额外完整性能资格仍未全满足；不把受控L2复用倍数当成CoreMark加速。

## 附件与文档

仓库新版本目录含完整PDS/RTL/IP/软件、中文架构与地址表、3张SVG（架构/模块/数据流）、PPA、完整时序报告gzip、上板原始日志、四套CoreMark ELF/源码/编译命令、SHA256及迁移脚本。发布前已在独立目录重建四套BIN，全部与实测BIN逐字节相同；工程迁移和SVG视觉检查通过。

附件包括实际下载的C09_NPU0_soc200_verified.sbit、CoreMark复现包、完整设计包及SHA256SUMS.json。bit SHA256：fa3fe08b10523ce4f05da21ae0888423d5b4b0866d014a7e8af06d6b5e06217f。

旧R17及标签保持不变；仓库可见性不变。测试后已恢复原Boot并从SD自动启动APP，未写Flash或SD。
