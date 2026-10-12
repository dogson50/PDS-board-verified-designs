# PPA与验收范围

PDS 2025.2 ADS；PG2L200H-6FBB676；真实SoC周期5ns；16线程；默认资源共享、Retiming默认关闭。P&R normal、seed1。此器件流程不使用不支持的performance字符串，不改时序预算来制造通过。

| 阶段 | LUT | FF | 块RAM | DSP/APM |
|---|---:|---:|---|---:|
| 综合 | 21,561 /159,800=13.49% | 24,892 /319,600=7.79% | 141 DRM36K等效 /415=33.98% | 4 /740 |
| 布局布线 | 25,373 全物理LUT槽=15.88% | 24,780 | 138 DRM36K + 6 DRM18K；142物理DRM网格 | 4 |

等效容量与物理网格是不同口径，不能把141与142看成矛盾。物理LUT槽包括逻辑/RAM/常量/旁路，不能直接与综合LUT比较收益。未测板级功耗。

## 时序

设计结论All Constraints Met；94条Slow/Fast汇总无失败端点，含DDR/IO、setup/hold、recovery/removal及minimum pulse width。主域Slow setup+0.103ns、Fast setup+1.086ns、Slow hold+0.062ns、Fast hold+0.049ns。综合主域setup+0.118ns属于综合估算，与路由结果分开。

机器可读[全部时序行](../evidence/ALL_CLOCK_ROWS.json)和[物理结果](../evidence/PHYSICAL_RESULTS.json)保留；`evidence/timing/*.rtr.gz`为原始完整时序/例外报告无损压缩，附压缩前后SHA256。`*.rur`/`*.ror`为物理资源报告。

## 上板

- 同bit三次重新配置，三轮×五应用全部通过；最终再次恢复Boot并SD自动启动APP。
- 405,624次缓存可靠性检查；L2全局及逐行clean/invalidate、DDR数据检查。
- 12次SD PIO/DMA，以及9次0x98020000 managed cached-DMA实测。
- 48次load、48次store的NPU关闭access fault符合地址/原因，无挂死。
- 标准L2受控复用：24KiB先驱逐L1，再比较L2冷/暖；三次倍数3.1647/3.1925/3.1911。仅说明特定复用负载，不是CoreMark或通用程序加速。
- CoreMark新长测12次全部正确，累计290.191秒；详细周期、官方规则和资格边界见[长测说明](coremark.md)。

`evidence/EXTRA_R1_DISPOSITION.json`保留原采集器把1迭代短测误要求为正式成绩导致的失败；原始ERROR/日志保留，修正资格分类后独立重跑三轮，未改RTL/bit。两次长测构建体积溢出也保留在本地历史，本发布采用成功r3；没有把编译失败结果上板。

## NPU资格与限制

NPU=0综合网表无NPU；参数0/1/2语法与generate检查通过，未解析厂商原语的Icarus展开不是完整硬件仿真。NPU=1已通过真实PDS compile，仅此一项，不继承关闭版本时序或上板结果。含NPU父C09综合82,065 LUT/83,392 FF/331.5 DRM36K等效/261 DSP只是父版同阶段参考，不能冒充本发布新NPU=1综合。

当前bit的200MHz通过与本次有限负载板测有效；不扩展为所有温度/电压、整夜老化、DDR全容量、任意DMA并发或新增物理HDMI验收。CoreMark精确同窗口退休/IPC和事件分区未采集，项目完整性能资格门仍不通过；这些未采集项不填零。
