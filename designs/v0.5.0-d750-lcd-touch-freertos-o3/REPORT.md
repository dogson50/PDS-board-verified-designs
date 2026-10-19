# 星枢 D750 LCD/GT911 集成

父版固定为 Git commit `89e824e27698325afe5d637d88cdbc143a571e9d` 中的
`v0.4.0-d750-d715-cpu170`。独立目录，不修改 CPU 优化工程或原 LCD 工程。

## 实现

- 保留 D750/D715 的 VexiiRiscv CPU、L1/L2、DDR、DMA、SD、UART 下载及 HALT 排空逻辑。
- 移植原 LCD 8080 寄存器、CPU 背光控制、GT911 GPIO/中断、32 路 IRQ 控制器。
- 保留 L2 维护地址 `0x10004000`，LCD/触摸迁至 `0x10006000`，IRQ 为 `0x10005000`。
- 新增 `0x10007000` 64 位机器定时器，使用 D750 原有 rdtime 时基；FreeRTOS 标称 170 MHz、1 kHz tick。
- 将原 CPU 私有 CSR 定时/粘滞 mip 操作改为标准 MEIP/MTIP 和 MMIO compare，生成的 CPU RTL保持原样。
- 保留星枢 UI、FatFs、SD 中文字体、CoreMark 测评和重测状态机。LCD MADCTL 保持板上确认的 `0x48`。
- I2C 和 LCD 初始化延时按 mcycle 换算，避免换 CPU 后循环延时失真。
- GUI/字库/画布在私有缓存 DDR；任务栈与测评区位于 `0x84200000..0x8420ffff`，继续使用 SD FIFO CPU 读取路径。

## 已完成验证

`evidence/INTEGRATION_AUDIT.json` 确认仅修改 3 个 D750 RTL 集成边界，443 个
继承 RTL/IP 文件逐字节相同，原时钟/区域约束逐字节相同。

`evidence/directed_r1/RESULT.json`：6 组通过，包含 32 路 IRQ、优先级/嵌套、
触摸同步/边沿、定时器回绕/重装/非法写，以及真实 D750 CPU 经缓存和总线执行
LCD/L2 MMIO、两次触摸 IRQ2、UART IRQ0、机器定时中断、claim/EOI/mret。
真实 CPU 测试没有替换 CPU、没有内部 force。

`evidence/freertos_smoke_r2/RESULT.json`：真实 D750 CPU + 生产 FreeRTOS 内核、
移植层和定时器辅助代码通过，两任务执行 yield/vTaskDelay，栈上下文检查通过，
至少 5 个真实 1 kHz MTIP 周期。测试栈在 SRAM，不代表已仿真 GUI/DDR 外设。
首轮 240 秒墙钟超时保留于 r1；r2 保持原时钟/tick 配置，实际耗时约 621 秒。

`evidence/host_verify_r1/RESULT.json`：生产 UI/存储加载 C 的主机回归通过，
覆盖 BMP 全部 153600 像素、方向、文件错误、字体 CRC、页面/按钮、重测和失败状态。
主机测评数据是合成测试夹具，不能作为真实 CPU 成绩。

r6 硬件冻结时的首版固件为 53416 字节，SHA256：
`26b065719241beaad8a2137307d9586c8f6f8c27dbe26f89d05851f45b8574a9`。
该身份保留为 bit 内置程序来源；当前 UART 软件已切换为全应用 O3 与 DDR
执行，软件发布单独记录在 `evidence/SOFTWARE_RELEASE.json`，不改写旧冻结包。

## 物理实现

PDS ADS 2025.2、PG2L200H-6/FBB676，CPU/总线标称 170 MHz，NPU0。
EDA 串行、最多 8 线程，normal 模式、fanout64/retiming；保持 hold 修复开启，
额外目标 100/50 ps。未新增 false-path/multicycle，也未降低时序要求。

种子 5：slow setup −0.150 ns、TNS −0.388 ns、6 个失败端点；其余 11 组时序
通过。主要违例为 BTB 到 I-cache 地址路径。该轮拒绝，不生成/下载比特流。
原始数据库、报告、源身份及判决保留在
`evidence/pds_route_20261019_183452/physical_checkpoint.zip`。

种子 4：slow CPU setup −0.034 ns、DDR PHY setup −0.050 ns，仍拒绝；
其余 11 组通过。证据与原数据库归档于
`evidence/pds_route_20261019_185006/physical_checkpoint.zip`。

种子 3：CPU setup +0.164 ns，DDR PHY 一个端点 −0.006 ns；拒绝。
保持该布局/初始布线、将额外 hold 目标改为 50/25 ps 后，DDR 仍为 −0.006 ns，
fast hold 最小裕量由 +0.041 ns 降到 +0.012 ns，没有获益，同样拒绝。
证据分别在 `evidence/pds_route_20261019_185812` 和
`evidence/pds_route_20261019_190534`，均保留物理数据库归档。

种子 2：CPU setup +0.061 ns；DDR PHY 最差 −0.009 ns、3 个失败端点；
其余 11 组通过，仍拒绝。证据在 `evidence/pds_route_20261019_191557`。
种子 1 在排队阶段按用户新要求取消，未运行。当前转向可复用物理约束，
见 `PHYSICAL_PLAN.md`；后续 r6 的时序与板测通过，具体见下面的记录。
只有全部 12 组新鲜快慢角报告通过，才允许生成比特流；精确版本以
`evidence/RELEASE.json` 为准。在该文件生成前，不能视为上板版本。

## 边界

2026-10-19 物理约束续进：r2 的 15 个 DDR 锚点/5 个区域及最终位置通过检查，
但 CPU −0.388 ns、DDR −0.006 ns，拒绝。r3 增加原生 CPU 组锚点和 DDR CA
控制锚点，DDR +0.061 ns，CPU −0.072 ns / 4 个端点，且 1 个 FF 子位置被工具
改写，严格位置检查为 49/50，仍拒绝。r4 的 RAM 拆分名不能在逻辑约束阶段识别，
已记录解析失败，未布局。r5 改为复用精确相同的 r3 SYN/MAP，使用映射后 PCF
固定 15 个前端 RAM 并修正 FF 子位置；r5b 修复主控预处理问题后完成实现。
r5b 的 65 个最终位置全部通过，CPU −0.002 ns / 2 端点、DDR −0.029 ns /
2 端点，仍拒绝。证据在 `evidence/pds_route_20261019_205338`。
r6 继续使用同一网表/种子，增加操作数及 PC 通路四个局部锚点，并调整 DDR
写使能 FF，合计 69 点。`evidence/pds_route_20261019_210735` 的全部 12 组
新鲜时序报告通过，69/69 个最终位置通过；CPU setup +0.046 ns、DDR 最小
+0.020 ns、所有快慢角 hold 最小 +0.041 ns。已生成并下载精确 bit，
SHA256 `4bd0ff0c9999505b7d7dc1a734ff361ef6099d1ef4920916852163e9fbe3a1d7`。
`evidence/board_20261019_211906` 的 FreeRTOS、GUI DDR 访问、LCD、GT911、
FatFs 与字体 CRC 检查通过；用户现场确认画面和触摸均正常。
两轮 CoreMark performance/validation CRC 通过，均实际运行至少 20 秒。
板测记录及现场确认分别见 `BOARD_RESULT.json`、`ONSITE_CONFIRMATION.json`；
SD 缺少 SYSTEM/VERSION.TXT，沿用现有资源 fallback，并非新硬件故障。
这些版本没有修改 CPU RTL、软件和时钟要求；不是种子轮换实验。
区域限制/位置约束已经验证部分阶段；固定连线与增量布线加速尚未取得证明。
详情和实际阶段门禁见 `PHYSICAL_PLAN.md`。

不继承父版的时序、CoreMark 分数或上板资格。NPU 关闭。
IRQ 控制器有嵌套硬件，当前 FreeRTOS ISR 保持 MIE 关闭。
原外部异步 IO 约束覆盖范围不扩展为全部外部引脚 STA 签核。
板测只使用 FPGA/Boot SRAM 与 CPU 私有 DDR，遵守共享板卡锁，结束释放串口/JTAG；不写 Flash/SD。

## CoreMark 分数对照

2026-10-19 在当前 r6 bit 上，父版裸机原二进制复测 performance
5.351275234/MHz、validation 5.325321794/MHz，与父版板测一致。
成组控制实验中，O3/inline/unroll + DDR 为 5.347947934/MHz，
Os/LTO + DDR 为 3.224218686/MHz；同样配置改为 Boot SRAM 分别为
5.346438612/MHz、3.224218249/MHz。主要差别来自编译配置，存储位置影响很小。
界面按完整 64 位 cycles 独立复算，原有约 3.23/MHz 分数正确，
不能直接与 O3 裸机分数当作同条件结果比较。GUI 包含任务与中断负载，
不把两个配置分数之差当作 RTOS 纯开销，也未修改生产公式来抬高分数。
详细 raw UART、CRC、构建命令、源码与二进制身份见
`evidence/coremark_audit_20261019_212615/REPORT.md` 和 `RESULT.json`。

## 全应用 O3 软件

用户要求 FreeRTOS、GUI、驱动及 CoreMark 都使用 O3，已统一配置。系统部分
O3+LTO；CoreMark 保持独立 O3/no-LTO 与父版 inline/unroll 参数，canonical
算法不变。应用代码放在私有缓存 DDR 0x84300000，原 GUI、字体、任务栈和
测评 arena 布局保留。硬件 bit、时钟与 SD 文件不变。

UART 下载以一个 XSFWDDR1 包携带 SRAM 小加载器和 DDR 应用。包 CRC、数据包
CRC、目标地址边界及完整应用读回 CRC 全部检查后才启动，并执行 fence.i。
现有三个任务入口保留；新格式不受原 56 KiB raw SRAM 程序上限限制。

第一版 O3 曾在计时区间屏蔽 MIE，其两轮板测记录保留于
`evidence/board_20261019_220210`。用户随后要求测评中可以正常切页，当前版本
已取消该屏蔽：保持中断与 FreeRTOS 调度，触摸和导航正常，只建议减少交互。
切页不中止后台测评，完成不强制切回 CPU 页。原始 mcycle 包含全部调度、
绘图与交互耗时，不暂停、不扣除开销、不换算系数。全应用 O3 与 DDR 执行保留。
标准 UART 报告也改为软件浮点小数秒，只在校准/打印使用，整数算法计时区间不变。
最新实机成绩、恢复检查、host UI 和下载错误场景见
`evidence/coremark_interactive_20261019_221017/REPORT.md`；活动软件身份单独记录在
`evidence/SOFTWARE_RELEASE.json`，不改写冻结硬件包内置程序身份。
