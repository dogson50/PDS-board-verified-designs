# 星枢 D750 LCD/GT911 工程

- 只在本目录开发。保留 `E:/PDS_CPU` CPU/NPU 优化工程、
  `E:/PDS_test_project/lcd_zjy350p20ctg21` 原 LCD 工程及 `d750_upstream` 父版。
- 不使用子代理。EDA 串行，最多 8 线程。使用 `tasks/run_pds.ps1`，持有共享
  `E:/PDS_fpga_projects/npu_200pro_50m50k_goal_20261007/logs/standalone_pds_lease.lock`；
  不删除、不绕过共享锁，避免与其他 PDS 进程重叠。
- PDS 2025.2：`D:/pango/PDS_2025.2-ads/bin/pds_shell.exe`；固件 GCC：
  `D:/riscv_toolchains/xpack-riscv-none-elf-gcc-15.2.0-1/bin`。
- 活动工程：`project/D750_LCD_TOUCH.pds`。打开 `Xingshu-D750.code-workspace`
  使用本目录编译/UART/比特流三个任务；原根目录任务仍针对原 LCD 工程。
- 父版 commit：`89e824e27698325afe5d637d88cdbc143a571e9d`，D750/D715 170 MHz、NPU0。
  新集成版本不继承父版时序、分数或板测资格。详见 `REPORT.md`。
- UART/SD/LED/NPU/L2/IRQ/LCD+触摸/MTIME 地址分别为
  `0x10000000/10001000/10002000/10003000/10004000/10005000/10006000/10007000`。
  保留 L2 维护接口，严禁用旧 LCD 地址 `0x10004000` 编译集成版驱动。
- 保持原 J3 引脚、MADCTL=0x48、私有缓存 DDR GUI/栈布局、SD 文件格式。
  定时器使用标准 MEIP/MTIP 和新 MMIO；不访问旧 CPU CSR 0x7c0。
- 实现运行期间冻结 RTL/IP/约束/Boot 初始化镜像及流程文件；先归档完整失败证据，
  再做下一轮独立物理试验。不能清理活动构建、打开的 GUI 工程或原父版。
- `evidence/PROGRESS.json` 和各轮 `TIMING_CHECK.json` 记录当前状态。
  只有真实功能仿真、FreeRTOS 仿真、来源校验和全部 12 组新鲜时序报告通过，
  才能生成比特流。不得将工具退出码 0 当作时序/功能通过。
- 板测使用 `tools/board_session.py`，沿用 CPU 工程 `board_access_guard.exclusive()`。
  串口 COM7/921600，DTR/RTS=false。整个下载/采集持锁，结束释放；忙时等待。
  当前用户已授权迁移过程中的易失性下载测试，无需重复询问。
- 不写 Flash/SD。板测只配置 FPGA SRAM、CPU Boot SRAM 与 CPU 私有 DDR；SD 只读。
- 2026-10-19 软件已切换为全应用 O3：GUI/FreeRTOS/驱动 O3+LTO，CoreMark
  O3+no-LTO+原裸机 inline/unroll 参数。应用位于 0x84300000..0x8433ffff，
  GUI/栈/arena 的旧私有 DDR 布局保留。按用户最新要求，测评期间保持中断、
  FreeRTOS 调度、触摸和页面切换正常，只建议减少交互；不得长时间屏蔽 MIE
  或锁调度。真实64位周期包含调度/交互，不减去开销、不乘分数系数。切页不
  取消测评，完成不强制跳页；只禁止同时重复启动。此前独占版本保留为历史。
  freertos_demo.bin 是 XSFWDDR1 包，不能直接当作 SRAM 初始化/raw 镜像。
  使用现有编译/UART 任务：先将 O3 小加载器载入 0x2000，再由其接收 DDR 应用，
  包 CRC/逐块 CRC/全图读回 CRC 全部通过后 fence.i 跳转。无需改 SD 或硬件 bit。
- 2026-10-19 用户要求停止以换种子搜索作为主要收敛办法。当前转向稳定 DDR PHY
  位置/局部布线与模块区域约束，见 `PHYSICAL_PLAN.md`。种子 1 已在排队阶段取消。
  位置锁定、固定布线与区域约束须分别实证；不得把导出成功当成导入生效或时序通过。
  修改 SoC 后检查对象/连接和约束命中，再重新完成全时序与板测。
