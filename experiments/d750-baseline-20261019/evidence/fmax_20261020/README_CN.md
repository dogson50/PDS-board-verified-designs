# D750 v0.4 Fmax 实验证据索引（2026-10-21）

本目录保存 `feat/d750-l2-fmax` 的独立候选、PDS 2025.2 实现报告和板级复测证据。历史 verified 工程、`main`、v0.5 以及触摸屏代码均未修改。本页只把已经完成的实验与仍然存在的边界分开记录。

## 当前定版候选

| 项目 | 结果 |
|---|---|
| 候选 | `real175-seed2-decon0-route-h20-10` |
| PLL | `125 / 5 × 42 / 6 = 175 MHz`，与 bitstream 同一候选 |
| P&R 175 MHz setup | CPU `+84 ps`；全局最小 setup/hold `+15/+8 ps` |
| P&R 估算 Fmax | `177.611 MHz` |
| 多角 STA | `All Constraints Met` |
| bitstream SHA256 | `3ed5eb78f6299e6759d26742ea4a6b84cdc6d808a352cdbb091a0aca0f078ac3` |

P&R 证据位于 [`real175-seed2-decon0-route-h20-10/`](real175-seed2-decon0-route-h20-10/)，其中 `RESULT.json`、`timing_summary.txt`、`cpu_paths.txt`、route-opt Tcl 和 `SHA256.json` 可独立复核。没有新增 false path、multicycle path 或放宽时钟约束。

## FPGA 实板复测

完整记录见 [`REAL175_BOARD_RETEST_20261021.md`](REAL175_BOARD_RETEST_20261021.md)，结构化结果见 [`real175-board-retest-20261021/BOARD_RETEST_RESULT.json`](real175-board-retest-20261021/BOARD_RETEST_RESULT.json)。Rubber 通过既有 SSH 和共享锁访问 `Xiaojun`，只做易失 JTAG SRAM 配置；Flash、SD 均未写入，结束后恢复 `boot_exact.bin`。

上电后同一 bitstream 的 FPGA 计数器由 Windows QPC 独立时基校准，三段约 10 秒窗口得到：

| 指标 | 实测结果 |
|---|---:|
| 最小频率 | `174.994197 MHz` |
| 最大频率 | `175.035016 MHz` |
| 中值 | `175.014607 MHz` |
| 计数器跨度 | 超过 32 位 |

这确认 CPU 实际工作在约 175 MHz，且与该 bitstream 的 PLL 和 P&R 约束一致。DDR stress 在 `0x86000000` 连续执行 4×1 MiB，维护命令 `0x10000`，全部通过。

10000 次、私有 DDR `0x84000000` 的 CoreMark 结果如下；固件、工具链和 CRC 与 170 MHz 基线一致：

| 模式 | cycles | CoreMark/MHz | CRC（seed/list/matrix/state/final） |
|---|---:|---:|---|
| performance | `1,868,712,918` | `5.351276755` | `e9f5/e714/1fd7/8e3a/988c` |
| validation | `1,877,820,794` | `5.325321794` | `18f2/e3c1/0747/8d84/d1af` |

配置后的 Boot smoke 观察到 `CM_DONE`，但只运行 10 次，低于 CoreMark 的 10 秒有效时长，故其 `program_175_power/RESULT.json` 保留为无效短测；上表的 10000 次 DDR performance/validation 和 DDR stress 才是本次功能、访存和性能证据。当前只完成一次上电后的成功易失加载，尚未采集多次独立断电重启，因此定性为 **175 MHz board-validated candidate（单次上电）**，不宣称长期稳定性或官方提交。

## 仿真与 L2 统计

ModelSim CPU/L1/L2/AXI + behavioral DDR 回归的 performance/validation 均与基线 exact match。CoreMark 窗口内 L2 统计没有改善：

| 模式 | L2 hit/miss | 命中率 | miss latency |
|---|---:|---:|---:|
| performance | `106/366` | `22.45763%` | `26 cycles` |
| validation | `82/366` | `18.30357%` | `26 cycles` |

366 次 miss 对应 366 条不同 32-byte cache line；把 DDR 首拍等待增加 10 cycles 后，总周期只增加约 0.15%。当前证据仍不支持为 CoreMark 扩大 L2，后续应先分析预热、miss 地址规律、fill/AXI 供数和 CPU 可见等待。

## 与 170 MHz 基线的比较

170 MHz 实板见证中值为 `170.226442 MHz`，performance/validation 为 `5.351276775/5.325321794 CoreMark/MHz`。175 MHz 候选的每 MHz 得分和周期、CRC 保持一致，CoreMark/s 由频率带来的理论提升约 `2.81%`。因此本轮是实际频率提升，不能把 177.611 MHz P&R 估算当作板上工作频率。

## 冻结边界

180 MHz 的 EQ8/JALR 等候选没有通过完整 P&R，不能作为高频定版。本阶段已冻结，不再启动新的综合、布局布线、RTL 或板卡实验。若以后重新冲击 180 MHz，应从新的候选目录和新的提交开始，并重新完成完整多角 STA、功能回归、匹配 PLL/bitstream 和板级复测。详细候选对照见 [冻结报告](FREEZE_20261021.md)。

历史实验详见 [`REAL175_PASS_20261020.md`](REAL175_PASS_20261020.md)、[`EQ8_180_ANALYSIS_20261020.md`](EQ8_180_ANALYSIS_20261020.md) 和 [`JALRHI_180_ANALYSIS_20261021.md`](JALRHI_180_ANALYSIS_20261021.md)。
