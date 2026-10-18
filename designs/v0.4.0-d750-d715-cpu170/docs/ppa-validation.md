# PPA 与验证口径

## 本版 PPA 口径

D750 的保留目标是 **不改 RTL、不改真实 STA 例外，在 D715 已完成布线基础上修复 hold 并保住 170 MHz setup**。因此本版的主要 PPA 证据是实现数据库和原始 PDS 报告，而不是重新综合后的估算值：

- `evidence/database/colorbar2hdmi_ddr_test_pnr.adf`
- `evidence/database/colorbar2hdmi_ddr_test_route.adf`
- `evidence/reports/timing_summary.txt`
- `evidence/reports/RESULT.json`

`RESULT.json` 未记录独立 LUT/FF/BRAM 汇总字段，本页面不臆造资源数字。重新打开 PDS 查看资源时，应使用上述冻结数据库或同一 PDS build；新的综合/P&R 结果必须单独标识，不能替代 D750 bit 的时序证据。

## 功能验证分层

| 层级 | 输入/范围 | 结论 |
|---|---|---|
| P&R STA | 12 组多角 summary，CPU/DDR/控制时钟 | 全部通过，TNS/THS=0 |
| 比特流配置 | D750 `.sbit`，JTAG done | 通过，hash 与 RESULT 一致 |
| 时钟见证 | 独立 QPC + UART 周期采样 | 170.204729–170.247939 MHz |
| CoreMark | 实板私有 DDR，10000 iterations，performance/validation | 两组 CRC 全通过 |
| DDR stress | 1 MiB、4 pattern、4 rounds、L2 maintenance | 通过 |
| RTL/cache 仿真 | ModelSim，10 iteration，AXI memory model | 通过；不等同物理 DDR/P&R |

## 解释边界

本版本没有 NPU-on 结果、温压扫描、长时间 endurance、官方 CoreMark 认证或外部 IO 全覆盖签核。6 ps setup 余量很小；任何修改 CPU 参数、L2、CDC/reset、地址缓存属性或时序约束的实验都必须重新完成上述验证链。
