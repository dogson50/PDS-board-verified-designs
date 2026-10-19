# 全程序 O3 与测评期间正常交互

全应用源码使用 O3：FreeRTOS、GUI、驱动使用 O3+LTO；CoreMark 使用独立
O3/no-LTO 与原裸机 inline/unroll 参数，canonical 算法来源哈希通过。
应用在私有缓存 DDR 0x84300000 执行，下载包内含 1620 字节 SRAM 加载器。
现有编译/UART/比特流三个任务入口保留。硬件 bit、SD 文件均无需更新。

按用户最新要求，计时函数只读取 mstatus，不屏蔽中断、不锁调度。
测评时触摸、导航、其他任务正常；离开 CPU 页不取消后台测评，完成不强制
切回 CPU 页。仅禁止同时重复启动。界面只建议减少交互。
GUI 与 UART 均用真实64位 mcycle；包含全部调度、绘图和交互耗时，未减开销、
未套用历史分数。以下是当前系统实测，不能标成无中断裸机成绩。

| 轮次 | 模式 | 迭代 | 实际 cycles | 秒 | 次/秒 | CoreMark/MHz |
|---|---|---|---|---|---|---|
| 1 | performance | 11000 | 2042654971 | 12.015617 | 915.475216 | 5.385148327 |
| 1 | validation | 11000 | 2052120721 | 12.071298 | 911.252433 | 5.360308430 |
| 2 | performance | 11000 | 2179005545 | 12.817680 | 858.189647 | 5.048174396 |
| 2 | validation | 11000 | 2052059826 | 12.070940 | 911.279475 | 5.360467497 |

四次标准 CRC 全部通过，每次实际计时超过10秒，GUI整数算分与 UART 小数报告
均独立复算通过。每个 performance/validation 阶段均持续收到真实系统 tick。
第二轮 performance 中捕获真实 GT911 触摸、首页与 CPU 页切换及重绘，发生在
本轮完成之前，详见 `evidence/board_20261019_221251/benchmark_2.uart`。
此次现场切页增加了实测周期，不用固定系数将其修正到空闲成绩。
测后 tick 继续递增，irq_faults=0，串口/板卡锁已释放。

生产 UI C 的主机测试覆盖两种模式中触摸切页/返回、重复启动拒绝、完成时
保留诊断页、CRC失败禁止有效分数、原 BMP/字体/边界检查；主机分数为合成
夹具，不能当成 FPGA 成绩。重试/64位算分策略11项、生产下载加载器7种场景
及11个损坏下载包拒绝均通过；最终 ELF 计时函数反汇编确认不写 mstatus。

最终下载包 `fc806f4e5851a67328595b02e88144f93f46171ef8cfc1890aec6b24dbf82825`，128900 字节。
DDR应用 `c33fc28dabfbb89200887d554445e43d15ea28687005eb290e87a28c447c9df4`，127248 字节。
ELF `29d5a4772ca465bec286611c2f87fce688c792ec0c3d1fb78296d5ab9c115ac8`。精确 bit `4bd0ff0c9999505b7d7dc1a734ff361ef6099d1ef4920916852163e9fbe3a1d7`。
软件源码/脚本及逐文件身份保留在 verified_sources.zip 和 SOURCE_SHA256.json。
未写 Flash/SD；只通过 UART 更新 Boot SRAM 与 CPU 私有 DDR。
现有 SD 卡仍缺 SYSTEM/VERSION.TXT，使用内置页面；中文字体 CRC 正常。

此前独占 O3 版本及两轮板测保留在
evidence/coremark_o3_20261019_214117/candidate_fractional 与
evidence/board_20261019_220210，属于已被用户新交互要求替代的历史记录。
冻结硬件发布包的内置固件身份保持原值；活动 UART 软件见 SOFTWARE_RELEASE.json。
