# CoreMark 实机对照与界面计分核验

同一个已通过时序的 D750 + LCD/GT911 bit，CPU/总线 170 MHz，NPU0。所有成绩来自板上 UART 原始 64 位 mcycle。

界面公式正确：`CoreMark/MHz = iterations × 1,000,000 / cycles`；`CoreMark/s = iterations × 170,000,000 / cycles`。显示保留三位小数，采用截断。

| 对照固件 | cycles | CoreMark/MHz | mcycle 秒数 | PC 墙钟秒数 |
|---|---:|---:|---:|---:|
| reference_o3_ddr_performance | 1868713449 | 5.351275234 | 10.992432 | 10.985000 |
| reference_o3_ddr_validation | 1877820794 | 5.325321794 | 11.046005 | 11.046000 |
| control_o3_ddr_performance | 1869876095 | 5.347947934 | 10.999271 | 10.984000 |
| control_os_ddr_performance | 3101526594 | 3.224218686 | 18.244274 | 18.187000 |
| control_o3_boot_performance | 1870403969 | 5.346438612 | 11.002376 | 11.000000 |
| control_os_boot_performance | 3101527015 | 3.224218249 | 18.244277 | 18.219000 |

六组对照全部完成 10000 次、真实计时至少 10 秒，标准 performance/validation CRC 通过。父版两个二进制逐字节复制，其余四组使用与 GUI manifest 完全一致的算法源码；完整参数及源码哈希见 controls_r2。

成组编译配置由 O3/inline/unroll 改为 Os/LTO 后，分数下降 39.711%。同配置代码由 DDR 改到 Boot SRAM，O3 差异 0.02822%，Os 差异 0.00001%。这说明本次主要差距是编译配置，不能归咎于新外设、DDR 指令位置或分数公式。

不能将裸机控制组与 GUI 直接相减当作 RTOS 纯开销：移植层、全局数据位置和链接布局仍不同。界面包含调度、tick、触摸与重绘负载；第二轮旧日志的 validation 期间捕获触摸，分数可受运行负载影响。

| GUI UART | 模式 | iterations | cycles | 精确分数/MHz | 界面分数/MHz | 公式 |
|---|---|---:|---:|---:|---:|---|
| evidence/board_20261019_211906/benchmark_1.uart | performance | 11000 | 3400350529 | 3.234960604 | 3.234 | PASS |
| evidence/board_20261019_211906/benchmark_1.uart | validation | 11000 | 3407507371 | 3.228166164 | 3.228 | PASS |
| evidence/board_20261019_211906/benchmark_2.uart | performance | 11000 | 3400101683 | 3.235197363 | 3.235 | PASS |
| evidence/board_20261019_211906/benchmark_2.uart | validation | 11000 | 3547143728 | 3.101086633 | 3.101 | PASS |
| evidence/board_20261019_213528/benchmark_1.uart | performance | 11000 | 3400345486 | 3.234965401 | 3.234 | PASS |
| evidence/board_20261019_213528/benchmark_1.uart | validation | 11000 | 3407752671 | 3.227933792 | 3.227 | PASS |

本次未修改生产软件的计算公式、优化参数和执行环境。无需重新生成 bit 或修改 SD 文件。板卡恢复原 GUI 固件，LCD/GT911/DDR/系统 tick 正常，IRQ faults=0，串口/JTAG/共享板卡锁已释放。

第一轮控制构建因父版 checkout 换行与 canonical manifest 的逐字节差异而停止，未上板。controls_r2 从生产 canonical 目录复制并逐项校验后构建；算法未改动。失败准备目录保留。

精确二进制、源码、构建命令、raw UART、PC 墙钟和 SHA256 见本目录 `RESULT.json` 及 `board_compare_*`。硬件与原始固件发布档案保持独立。
