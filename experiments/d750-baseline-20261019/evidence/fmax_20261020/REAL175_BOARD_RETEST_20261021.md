# D750 v0.4 175 MHz 实板复测记录（2026-10-21）

本次复测针对 `real175-seed2-decon0-route-h20-10`。候选 bitstream 是 `d750_real175_board_20261021.sbit`，SHA256 为 `3ed5eb78f6299e6759d26742ea4a6b84cdc6d808a352cdbb091a0aca0f078ac3`。候选 P&R/多角 STA 已通过：175 MHz setup slack `+84 ps`，全局最小 setup/hold 为 `+15/+8 ps`，估算 Fmax `177.611 MHz`，PLL 参数为 `125 / 5 × 42 / 6 = 175 MHz`。

## 连接与安全边界

- Rubber 通过 SSH 连接 `xj_desktop@xiaojun.tail1d9244.ts.net`，远端主机名为 `Xiaojun`，身份验证成功。
- 远端共享锁 `E:\PDS_CPU\handoff_20261009\work\soc200_scratch\volatile_board_access.lock` 存在；本次使用独立目录 `E:/PDS_CPU/experiments/d750_real175_board_20261021`。
- 远端 PDS 配置工具为 `D:/pango/PDS_2025.2-ads/bin/cdt_cfg_shell.exe`。
- 仅使用易失 JTAG SRAM 配置。`Flash/SD` 均未写入；测试结束后已恢复 `boot_exact.bin`，两个测试脚本的 `restored_initialization_program` 均为 true。

## 上电与配置

板卡断电时第一次扫描只看到配置 cable，`cfg_scan_chain` 返回 `JtagServer-0306: No devices were detected`。用户打开电源后重新扫描成功识别 `PG2L200H`，候选 bitstream 配置完成，done bit 为 `1`。这解释了前一次失败：它发生在 bitstream 写入前，与候选 RTL、PLL 或哈希无关。

远端枚举到 UART `COM7`（CP2102）以及 JTAG 的 FTDI `USB Serial Converter A/B`。第一次失败日志保留在 `real175-board-retest-20261021/program_175/scan.log`；成功配置与 UART 证据在 `program_175_power/`。

## 实测频率

候选专用频率脚本沿用 170 MHz 基线的 UART 计数器和 Windows QPC 独立时基，只把合法判定范围扩展到 173–177 MHz。三段约 10 秒间隔的计数窗口得到：

| 指标 | 结果 |
|---|---:|
| 最小频率 | 174.994197 MHz |
| 最大频率 | 175.035016 MHz |
| 中值 | 175.014607 MHz |
| 计数器跨度 | 超过 32 位 |

这确认 FPGA CPU 实际工作频率约为 175 MHz，与候选 PLL 和 P&R 约束一致。

## CoreMark 与 DDR

两组均为原版固件、私有 DDR `0x84000000`、10000 iterations，CRC 与 170 MHz 基线一致：

| 模式 | cycles | CoreMark/MHz | CRC（seed/list/matrix/state/final） |
|---|---:|---:|---|
| performance | 1,868,712,918 | 5.351276755 | e9f5/e714/1fd7/8e3a/988c |
| validation | 1,877,820,794 | 5.325321794 | 18f2/e3c1/0747/8d84/d1af |

DDR stress 使用 `0x86000000`，每轮 1 MiB，共 4 轮，维护命令 `0x10000`，全部通过。CoreMark 和 stress 的完整 JSON、UART 原始日志与哈希均保存在本目录。

## 结论与边界

现在可以确认：该候选已经完成真实 175 MHz PLL、完整 P&R/多角 STA、ModelSim 功能回归以及一次上电后的 FPGA 易失配置、实际频率、DDR stress 和 10000 次 CoreMark。配置后的 Boot smoke 确实观察到 `CM_DONE`，但只运行 10 次，低于 CoreMark 的 10 秒有效时长，因此不把这次短测作为有效 CoreMark 成绩；后续私有 DDR 的 10000 次 performance/validation 才是功能与性能证据。相较 170 MHz 基线，CoreMark/MHz 基本保持不变；CoreMark/s 按频率从约 170.226 MHz 提升到约 175.015 MHz，理论提升约 `2.81%`，周期数和 CRC 保持一致。

本次没有采集独立断电重启次数，`official_submission=false` 仍保留。若要升级为更强的长期稳定性结论，应在共享板卡上追加多次独立电源循环；当前证据已经足以把该版本定为 `175 MHz board-validated candidate`，后续开发可从此 bitstream/PLL/实现数据库继续向 180 MHz 优化。

结构化结果见 `real175-board-retest-20261021/BOARD_RETEST_RESULT.json`。
