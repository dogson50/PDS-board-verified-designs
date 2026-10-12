# CoreMark实板长测与可复现证据

**12/12 长测通过**：同一已达标 200 MHz bit，Boot/DDR × performance/validation × 3 次；每次 10000 迭代，约 24 秒。

| 位置与用途 | 三次 cycles | CoreMark/MHz 中位数 | 计时秒数（标称 200 MHz） |
|---|---|---:|---|
| boot_performance | 4815160617, 4815160617, 4815160617 | 2.076773922 | 24.075803, 24.075803, 24.075803 |
| boot_validation | 4848068290, 4848068290, 4848068290 | 2.062677215 | 24.240341, 24.240341, 24.240341 |
| ddr_performance | 4824924418, 4824924611, 4824925720 | 2.072571243 | 24.124622, 24.124623, 24.124629 |
| ddr_validation | 4857927030, 4857925266, 4857927700 | 2.058491191 | 24.289635, 24.289626, 24.289638 |

仅 performance 行作为性能成绩；validation 行用于规定种子的正确性检查，不与 performance 平均。

累计基准计时 290.191207 秒；全部五项 CRC 对上固定官方源码的独立 native CRC oracle，全部运行跨过 mcycle 低 32 位回绕。

## 官方方法与计时

依据 EEMBC CoreMark 固定 commit `1f483d5b8316753a742cbf5590caf5bd0a4e4777`：

- 六个规范算法/main/header 文件与本地 Git commit object 逐字节一致，无 profile hook。
- TOTAL_DATA_SIZE=2000、单上下文；每个算法实际子块 666 字节属于官方拆分方式。
- performance seeds 0,0,0x66；validation seeds 0x3415,0x3415,0x66；两组全部 CRC 正确。
- 同一构建内所有编译源用同一组优化选项；裸机 timer/printf/startup/linker 是移植支持。
- start_time/stop_time 使用 64 位 mcycle，hi/lo/hi 一致读取；取完整周期差计算 `1000000 * 10000 / cycles`，不估分、不按主机等待时间计分。
- 装载、初始程序/数据准备、结果 CRC 检查与 UART 输出在计时外；官方 iterate 内的初始化仍计时，计时调用开销保留。

Windows QPC + UART 独立频率见证区间为 199.990946–200.044339 MHz；串口和调度延迟纳入上下界。这是独立交叉检查，不是实验室校准。所有长测即使按频率上界计算也超过 10 秒。

官方 core_main.c 的 `Total ticks` 打印会在 RV32 转为 32 位 unsigned long；它是显示截断。原文件保持不改，真实完整 64 位周期记录在 `CM_COUNTERS cycles=...`，秒数和分数由完整值换算，采集器已逐次独立核对。

## 运行与编译环境

- C09 NPU 可选版、ENABLE_NPU=0，CPU/L1/L2/DDR/SD/视频 RTL 与该冻结 bit 相同。本轮不改硬件或约束。
- S30 来源 CPU；顶层参数原样保留：EXTRA_DECODE_STAGE=1、REGISTER_MEM_COMPLETE=1、REGISTERED_BRANCH_REDIRECT=1，分支预测/redirect 开启；load/mul bypass 开，MUL_E1_BYPASS 关。完整 RTL 以 snapshot 和 INPUTS_SHA256.json 为准。
- Boot：代码、静态数据和栈位于 Boot BRAM；L1I/L1D 开，Boot 访问绕过 L2；BRAM/cache/core=1:1。
- DDR：代码、静态数据和栈位于 private DDR 0x84000000；L1I/L1D 和统一 L2 开，实际 DDR/AXI 延迟；native DDR UI:core=125:200，cache:core=1:1。该比例是控制器 native UI，并非 DDR 芯片 CK 频率。
- 保留 SoC 自带视频/DDR 后台逻辑；未添加 NPU 负载或额外压力 DMA。CoreMark 工作集小，不能据此声称覆盖 DDR 全容量、持续带宽或 L2 全部功能。
- xPack GCC 15.2.0；RV32IM_Zicsr_Zifencei / ilp32；-O3 -finline-functions -finline-limit=1000 -funroll-loops -funroll-all-loops；统一 function/data sections 与 linker GC；完整 argv 在各 BUILD.json/COMMAND.json。

## 资格与边界

这是按官方基准算法、种子与时长规则完成的实际硬件测量，不是 EEMBC 已提交或认证成绩。

项目自身的完整性能评估门比 EEMBC 的 score 计算更严格，还要求同窗口退休数和事件归因。本轮 CSR retired 的窗口比 cycles 稍宽，exact retired/IPC/events 标为未采集；共享 source_compliance.py 因这项缺口保留 local official_valid_result=false，其源码/预处理、bit/固件身份、时钟/长计时、种子及 CRC 门均通过。不得将较宽窗口 retired 除以 cycles 冒充精确 IPC，也不宣称完整项目性能资格通过。

前次 1 iteration 的 2.0651983107 仅为短测，原始 duration ERROR 保留；本次约 2.07 是实测长测。两次 ELF 不同：本次含 64 位 timer、小数输出、section/GC 和不同布局，不能把差异全部归因于迭代次数或热缓存，也不能用于宣称 RTL 加速。

本轮验证约 4.8 分钟的累计基准负载和三次重载重复性；不等于温压极限、整夜老化或完整 SoC 状态覆盖。测试后已恢复原 Boot 软件并由 SD 自动启动 APP。未写 FPGA Flash，未写 SD。

## 复现与原始证据

证据根：`D:/PDS_builds/C09_NPU_OPTIONAL_20261013/coremark_long_r3`。各 boot_performance/boot_validation/ddr_performance/ddr_validation 目录含 ELF、BIN、源码、BUILD.json、COMMAND.json、objdump、预处理文件及宏；board_*_* 目录含未加工 run.uart 和 RESULT.json。

复现实板：在独占 COM7/JTAG 条件下，使用保存的同 bit 和相应 ELF/BIN，按 run_board.py 中 UART loader/XBI 步骤执行；若重新运行脚本，必须创建独立新目录并更新 O，不能覆盖已有结果。run_board.py 本身以 exist_ok=False 防止误覆盖。

构建脚本 BUILD_RUNNER_FROZEN.py 保存精确构建过程和原绝对路径；原目录存在时不可直接重跑该脚本，应使用独立工作目录，并按 COMMAND.json 重放四套编译。

官方规则：https://github.com/eembc/coremark/blob/1f483d5b8316753a742cbf5590caf5bd0a4e4777/README.md

官方裸机移植：https://github.com/eembc/coremark/blob/1f483d5b8316753a742cbf5590caf5bd0a4e4777/barebones_porting.md

## 本归档的便携入口

四套源/ELF/BIN/COMMAND.json/反汇编在[这里](../evidence/coremark_long)，每次未加工串口在`board_*`子目录。完整计数来自`CM_COUNTERS`，不要使用RV32截断的`Total ticks`字段。

`python tools/build_coremark.py --compiler <riscv-none-elf-gcc.exe绝对路径> --destination <不存在的新目录>`可把四套源码复制到独立目录，迁移COMMAND.json里的工作路径并重放实际编译/objcopy。编译器版本和哈希会记录，不能默认新工具链得到相同ELF或分数。原始板测脚本保留为追溯记录，含机器路径；它们不随意自动占用读者的板卡。`tools/original_board/board_access_guard.py`也一并保留。
