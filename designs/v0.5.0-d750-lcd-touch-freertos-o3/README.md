# 星枢 D750 + LCD/触摸 + FreeRTOS · 全程序 O3

2026-10-19 实板验证完成。基于 D750/D715 170 MHz CPU SoC，集成 J3 上的
ST7796 LCD、GT911 触摸中断、FreeRTOS、FatFs 中文字库与星枢控制台。
本版本 NPU 关闭；模型/视觉入口用于后续集成，未声称完成神经网络推理。

| 验证项 | 本版本证据 |
|---|---|
| 时序 | floorplan_r6，12/12 组通过，69/69 位置检查通过 |
| 裕量 | CPU setup +0.046 ns，DDR setup +0.020 ns，hold 最小 +0.041 ns |
| 显示/触摸 | 用户现场确认，UART 捕获真实 GT911 触摸及测评中途页面切换 |
| 软件 | FreeRTOS/GUI/驱动 O3+LTO；CoreMark 独立 O3/no-LTO；DDR 执行 |
| CPU 实测 | 未主动交互 5.385148327/MHz；切页重绘一轮 5.048174396/MHz |
| 校验 | 两轮 performance/validation 标准 CRC 全通过，真实64位cycles计分 |

测评期间正常调度、触摸和切页，只建议减少交互。退出 CPU 页后在后台继续测评，
完成不强制跳页。成绩包含系统及交互开销，不能将其标为无中断裸机结果。

## 下载和运行

在本版本目录打开 `Xingshu-D750.code-workspace`，沿用三个任务：编译最新 CPU
软件、UART 下载 CPU 软件、下载时序通过的比特流。先下载 bit，再运行 UART
任务，即可使用当前 O3 程序。bit 内置固件仍是硬件冻结时的首版；两者身份
分别保存在 `evidence/RELEASE.json` 与 `evidence/SOFTWARE_RELEASE.json`。

当前 UART 包为 `software/freertos_demo/build/freertos_demo.bin`（128900字节），
含 SRAM 加载器和 DDR 应用。使用本版下载工具，不能把这个包直接当作 raw
SRAM 初始化镜像。逐包 CRC 和完整应用读回 CRC 通过后才启动。

SD 资源在 `sdcard/xingshu_v2/SYSTEM`，把 SYSTEM 文件夹普通复制到 FAT 卡根目录，
即可得到 `/SYSTEM/VERSION.TXT`、UI、模型目录及字体；无需写原始扇区。
现场当前卡缺少 VERSION.TXT，因此此次板测使用内置页面；字库 CRC 正常。
SD 资源全量 BMP 加载已有生产 C 主机验证，不把主机截图当作板上拍摄。

本机环境：PDS ADS 2025.2、GCC 15.2.0、COM7/921600。保留原工作路径
`E:/PDS_test_project/d750_lcd_touch` 的冻结工程与脚本；复现实物建议恢复到此目录，
或先核对绝对路径。SD 资源可从此目录的 sdcard 子目录复制到工作目录的同级
`sdcard/xingshu_v2`，以运行原主机测试脚本。
`tools/board_access_guard.py` 是独立后备共享锁适配，可设置 XINGSHU_BOARD_LOCK；
默认与原 CPU 工程共用同一个锁文件。不要删除锁文件或绕过占用检测。

## 精确来源与恢复边界

- FPGA bit：`D750_LCD_TOUCH.sbit`，SHA256
  `4bd0ff0c9999505b7d7dc1a734ff361ef6099d1ef4920916852163e9fbe3a1d7`。
- 当前 UART 包：SHA256
  `fc806f4e5851a67328595b02e88144f93f46171ef8cfc1890aec6b24dbf82825`。
- 当前 ELF：SHA256
  `29d5a4772ca465bec286611c2f87fce688c792ec0c3d1fb78296d5ab9c115ac8`。
- `evidence/frozen_integration.zip` 保留硬件冻结时的源码/Boot固件；
  当前 GUI 软件在本目录 software 中及当前软件 verified_sources.zip 中。
- `evidence/pds_route_20261019_210735/physical_checkpoint.zip` 保存精确物理数据库；
  同目录有完整时序判决及 raw_timing_text.zip。
- 当前软件报告：`evidence/coremark_interactive_20261019_221017/REPORT.md`；
  实板原始日志：`evidence/board_20261019_221251`。
- `SHA256SUMS.json` 是本发布目录逐文件校验清单，不依赖 Git 文本换行转换。

本次发布没有重新综合、布局布线或访问板卡；没有 Flash/SD 写入。重新实现硬件
必须重新通过功能/时序门禁，不能继承本 bit 的资格。部分脚本和报告含本机
历史路径；失败的种子探索数据库留在本地，发布仅保留通过版本的完整 checkpoint。

以下保留工作目录说明。

---

# 星枢 D750 + LCD/GT911 集成工程

独立工作目录：`E:\PDS_test_project\d750_lcd_touch`。
CPU、L1/L2、DDR、DMA、SD和UART下载通路基于用户指定的 D750/D715 170 MHz 版本。
LCD、GT911中断、星枢界面、FatFs中文字体和CPU实测来自原显示工程。
NPU保持父版的关闭配置；后续NPU整合需重新验证。

## 集成合同

| MMIO | 功能 |
|---|---|
| 0x10000000 | UART |
| 0x10001000 | SD |
| 0x10002000 | LED |
| 0x10003000 | NPU保留，当前关闭 |
| 0x10004000 | D750 L2维护接口，保持原地址 |
| 0x10005000 | 32路IRQ，claim/EOI，固定优先级与嵌套硬件 |
| 0x10006000 | LCD、背光、GT911 GPIO和触摸IRQ配置 |
| 0x10007000 | 64位machine timer/compare，供FreeRTOS 1 kHz tick |

旧显示工程的LCD地址0x10004000与D750 L2维护冲突，集成版LCD移至0x10006000。
GT911使用IRQ2，UART使用IRQ0；外部NPU保留IRQ1。
VexiiRiscv接收标准MEIP/MTIP电平，软件不再访问旧CPU的0x7c0 CSR或清除粘滞mip。
定时器使用D750既有64位rdtime计数器；分段比较寄存后输出MTIP。
CPU和外设时钟配置170 MHz；LCD接线、MADCTL=0x48及SD资源格式沿用原项目。
GUI数据、任务栈仍使用0x84010000..0x8420ffff私有缓存DDR。
应用代码/普通数据使用0x84300000..0x8433ffff，启动加载器位于Boot SRAM 0x2000。

## 验证边界

加入外设后属于新SoC，父版本的时序、CoreMark分数和上板资格不自动继承。
验证状态和精确来源见evidence。CPU优化工程及原LCD工程各自保留。
只在集成工程内编译；EDA串行，板测使用共享锁并在结束后释放。

当前 r6 已通过全部 12 组时序、69/69 位置检查及板测，现场确认画面/触摸正常。
CPU setup +0.046 ns、DDR 最小 setup +0.020 ns、hold 最小 +0.041 ns。
父版 O3 裸机复测为 5.351275/MHz。迁移首版 GUI 使用 Os/LTO，约 3.23/MHz，
该差距的控制实验见 `evidence/coremark_audit_20261019_212615/REPORT.md`。
当前软件统一为全应用 O3：FreeRTOS/GUI/驱动使用 O3+LTO，CoreMark 使用
O3+no-LTO 与原裸机 inline/unroll 参数。测评期间保持中断、FreeRTOS 调度、触摸
和页面切换正常，只提示“测评可切页，建议减少交互”。切页后后台继续测评，
完成时保留当前页面；仅禁止同时重复启动。仍按真实64位cycles计分，包含所有
调度与交互影响，不扣除开销。最新软件资格和实测见 `evidence/SOFTWARE_RELEASE.json`。

## 使用

在 VS Code/Codex 中单独打开本目录，运行任务：

- `星枢 D750：编译最新 CPU 软件`
- `星枢 D750：UART 下载 CPU 软件`（先编译最新代码）
- `星枢 D750：下载时序通过的比特流`

下载任务会等待并持有与 CPU 优化工程相同的板卡锁，结束后释放 JTAG、串口和锁。
下载前要求本工程 `evidence/RELEASE.json` 记录全部时序检查通过及比特流 SHA256。
只下载 FPGA SRAM/Boot SRAM/CPU私有DDR；不写 Flash/SD。原项目的任务文件保持不变。
LCD/GT911 的 J3 杜邦线接法和 SD 文件沿用原显示工程，不需要重新制作 SD 卡。

普通软件更新：

```powershell
.\tasks\compile_cpu.ps1
```

`make_pds_flow.py` 是首次生成原始候选的历史入口；当前已有冻结候选时不要重跑。
当前硬件物理候选为 r6：复用经过身份检查的 r3 SYN/MAP，映射后合并前端 RAM、
关键操作数与 PC 重定向位置约束。运行 `tasks/run_stable_physical.ps1`，由主控检查
69 个位置，并调用固定 seed3/8线程/normal 的 `project/route_floorplan_r6.tcl`。
该候选的输入和运行状态见 `evidence/PROGRESS.json`，最终发布资格以 RELEASE 为准。
普通软件更新使用三个现有任务，无需重建硬件。
首次生成工具会冻结当时的软件到 FPGA 初始化镜像；
已运行候选的 RTL、约束、初始化镜像及流程文件不得在物理实现期间修改。
普通软件更新只需编译并 UART 下载；硬件 MMIO/时钟/引脚变更才需要重新实现。

最新 `software/freertos_demo/build/freertos_demo.bin` 为单文件 XSFWDDR1 下载包。
现有 UART 任务自动把约 1.6 KB 的 O3 加载器写到 SRAM，再把完整 O3 应用写到
私有 DDR，逐包和全图 CRC 检查通过后 fence.i 并启动。无需重做 SD 卡或硬件。
应用 ELF 为 DDR 地址；包本身不是可直接放进 Boot SRAM 初始化 ROM 的 raw 镜像。
比特流内置程序仍是硬件冻结时的首版，重新下载 bit 后运行现有 UART 任务即可更新。

物理约束、命中检查和复用边界见 `PHYSICAL_PLAN.md`。
修改 SoC 时保留稳定模块名，按独立候选重新冻结输入。源级区域/位置约束位于
`project/stable_floorplan_r3.fdc`；映射后位置合同见 `project/frontend_physical_r6.json`。
RTL 变化后必须产生新的 SYN/MAP，核对 RAM 类型、拆分名称及连接，再重新绑定。
特别是 `N706_3_3` 等工具生成名称只适用于当前冻结网表，不能跨综合结果盲目复用。
变化模块应先解除对应细粒度约束，再保留适用区域重新实现。旧 ADF 和旧时序资格
不能直接套给新 RTL。当前位置约束仍需重新布线，尚不承诺增量布线或固定加速比。

## 来源和已知边界

Git commit 固定为 `89e824e27698325afe5d637d88cdbc143a571e9d`。
上游检出文件受 Git 换行转换影响，原始逐字节校验失败保留于
`evidence/PARENT_HASH_CHECK.json`；对照校验通过的上游冻结 ZIP 后，工程源文件
只有换行差异，证明见 `evidence/PARENT_INPUT_AUDIT.json`。
四份未用于构建的历史 UART 日志仍存在字节校验差异，未标作全 manifest 通过。
当前 NPU 关闭；模型入口不代表推理硬件已完成。
FreeRTOS 在中断期间保持 MIE 关闭；IRQ 控制器具有嵌套硬件，当前 OS 未启用 ISR 嵌套。
