# 当前竞赛交付状态

当前入口为 main 的稳定上板前基线；历史 f9b5dd8 是本轮起点。
READY_FOR_BOARD=YES，含义是稳定 TCM competition_top 可以开始板级 bring-up，
不等于 cache/DDR/YOLO 整机已经完成。发布与实际 SHA 见
[pre-board 记录](verification/preboard-baseline.md)。

| 项目 | 状态 | 证据 |
| --- | --- | --- |
| RV32IM、流水线与 hazard | DONE，限当前矩阵 | 两环境 71 total / 65 PASS / 0 FAIL / 2 unsupported / 4 not tested |
| UART/GPIO/timer/IRQ | DONE for RTL | competition_top 双环境 PASS，cycles=1123 |
| CoreMark | DONE for software/measurement | 无 marker 375330/315440；有 marker 375356/315450；长区间 CPI 与 UART 路径验证 |
| 通用 CPU 微优化 | 本轮无新增接受项 | timed profile 仍以 redirect/load RAW 为主 |
| 2-way I/D Cache / AXI burst | DONE for WSL workload gate | basic、dirty eviction、CoreMark、AI graph、YOLO tile 与统计守恒 |
| ModelSim Cache | PARTIAL | 声明顺序/ID width 问题已修复；compile+elaboration PASS，尚无纯 HDL 功能回归 |
| Dynamic predictor | DONE for optional RTL behavior | BTB/BHT/recovery 已验证，默认 OFF |
| INT8 DOT4 | DONE for optional simulation gate | 四类 kernel 2.72–3.54x cycle 收益，编码/依赖/开关契约通过；默认 OFF |
| 官方 micro_speech | DONE for feature inference | 三组输入、完整图及双环境 counters/output 一致 |
| YOLOv3-tiny INT8 host | DONE for conversion/golden | 320x320、三张固定图片、INT8 golden、原始 Darknet C 对照 |
| YOLO 视觉整机 | PARTIAL | host 图仍有 FP32 衔接/后处理；独立精度、DDR/accelerator/IO 待集成 |
| 配置与地址图 | DONE for interface contract | competition/preboard-configs.json；TCM 与应用配置分开 |
| PDS 资源/时序 | BLOCKED_BY_PDS | 没有真实 device/constraints/implementation 报告 |
| 物理启动、DDR、正式时长指标 | BLOCKED_BY_BOARD | 没有实体板测试证据 |

当前最有价值的后续方向是 DDR 仲裁/uncached MMIO 接入、tiled INT8 模型执行、
板端时序/资源与整机数据。停止无限扩 predictor 或改变流水线。

可重复入口：
- WSL：verification/preboard/run_wsl.sh。
- Windows：verification/preboard/run_modelsim.ps1。
- YOLO host：verification/yolo/run_host.sh。
- DOT4 对照：verification/int8_custom/ 下的 run_wsl.sh、run_modelsim.ps1、check.sh。

Timer 描述统一：旧式 core CSR mtimecmp/mcycle 路径仍有 directed 测试；
板级软件使用 competition 外设的 64-bit MMIO mtime/mtimecmp，驱动 timer_intr_i。
两者不是完整 CLINT/PLIC。普通 FENCE、dirty eviction 和 CSR 编码存在也不能
代替 DMA coherency 验证。

CoreMark FPGA 镜像采用 UART 输出、无仿真 marker，返回后驻留 WFI；预设 3000
iterations / 50 MHz 只是构建参数，正式测量必须确认实际时钟和 >=10 秒。
