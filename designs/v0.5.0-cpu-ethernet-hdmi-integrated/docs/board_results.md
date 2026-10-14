# r12 实板结果与剩余门槛

2026-10-14，小俊电脑连接的PG2L200H完成r12的三次易失配置下载，均返回Done=1。CPU、UART加载、SD自动启动、DDR/Cache/L2应用和四次CoreMark长测通过。**视频链路及物理HDMI尚未实测，整体仍为CANDIDATE_UNVERIFIED，不创建verified tag。**

三次下载使用同一Bitstream：`4b19f871c35c16441bc5ffaded6afb4028de71f528dd52b189aa1bf240bf8b58`。每次先验证文件哈希、取得既有Windows字节锁、检查活动下载进程并独占CP210x COM7（921600 baud），最后释放锁。未写Flash，未修改或格式化SD。

## 基础运行与缓存

| 检查 | 实板结果 | 原始证据 |
|---|---|---|
| JTAG扫描、下载、Done | PASS，器件PG2L200H，三次Done=1 | [启动结果](../evidence/board/board_smoke/RESULT.json)、后两轮program_start日志 |
| CPU Boot、UART、SD自动启动 | PASS：XINGSHU_BOOT_V1 READY / SD_BOOT_OK | [原始UART](../evidence/board/board_smoke/boot.uart) |
| SD加载DDR应用 | PASS：128 KiB，hash=2440adc5 | [最终SD启动](../evidence/board/board_cache/final_sd_app.uart) |
| L2维护诊断 | PASS：DDR、D-cache flush、line clean/invalidate、L2 checksum=308cf000 | [L2日志](../evidence/board/board_cache/L2_MAINT_DIAG/run.uart) |
| 缓存可靠性四轮 | PASS：最终累计检查计数0x21028 | [可靠性日志](../evidence/board/board_cache/RELIABILITY/run.uart) |
| Cache benchmark / L2 benefit | PASS | [五应用汇总](../evidence/board/board_cache/RESULT.json) |

第一次UART原始文件包含重新配置前按旧码率采到的字节；新的可读启动序列位于偏移31958，原始文件完整保留。后续两次测试均在同一锁内重新下载r12并读取新启动日志。结束后恢复了原Boot软件及SD自动APP，FPGA仍加载r12，锁已释放。

## CoreMark

使用冻结C09相同的EEMBC源码、编译选项和镜像，2 KiB工作集，每项10000迭代，各执行一次。Boot/DDR均分别检查performance和validation种子；四次官方CRC判定全部正确，计数差值、打印时间、主机耗时和至少10秒要求均通过。

| 位置 / 种子 | cycles | 实测时长约/s | CoreMark/MHz |
|---|---:|---:|---:|
| Boot / performance | 4,815,160,617 | 24.073 | **2.07677392** |
| DDR / performance | 4,824,902,956 | 24.122 | **2.07258055** |
| Boot / validation | 4,848,068,290 | 24.238 | 校验模式 |
| DDR / validation | 4,857,906,560 | 24.287 | 校验模式 |

与C09基线Boot 2.07677 / DDR 2.07257基本一致；本轮每项一次，不作为重复性统计或长期稳定性验收。退休计数采用较宽观测窗口，未据此计算IPC。

独立Windows QPC与UART采样的实际CPU时钟交集为 **199.991661～200.048833 MHz**，覆盖3个约10秒区间，累计cycle差超过32位。该区间包含200 MHz，UART/OS延迟计入上下界；不是实验室频率校准。各次运行时长保守下界均超过24秒。

完整结果：[CoreMark汇总](../evidence/board/board_coremark/RESULT.json)、[时钟采样](../evidence/board/board_coremark/clock/RESULT.json)。镜像、源码和编译记录在[输入归档](../evidence/board/coremark_inputs/)，五个Cache/DDR应用在[镜像目录](../evidence/board/cache_firmware/)，其来源为冻结[C09 board_r1](../../v0.4.0-c09-cache-regions-npu-optional/evidence/board_r1/)。

一次迭代的ModelSim CoreMark仍只算功能CRC PASS、性能INVALID。这里的有效长测成绩来自新r12 Bitstream的真实FPGA，不能将两类证据合并成同一种成绩。

## 视频与其他待验项目

只读[网络检查](../evidence/board/network_preflight_20261014.json)发现：既有视频地址169.254.82.148不存在，历史直连网卡未就绪；UDP 5001由进程7568绑定。没有修改网络配置、抢占端口或终止该进程，也没有发送视频测试包。

以下项目保持PENDING：无摄像头合成视频实板回传、真实PC摄像头30/60秒测试、物理HDMI画面、实际视频FPS与端到端实板像素一致性、CPU＋视频同时运行的实板压力，以及板级HDMI/RGMII TX外部时序预算。RTL联合仿真通过不能替代这些项目。

后续恢复视频连接后，先重新核对共享锁、端口归属和bit哈希，沿用[实板入口](board_acceptance.md)。完整视频和实板门槛通过前，不推送verified正式tag或宣称已验证发布。
