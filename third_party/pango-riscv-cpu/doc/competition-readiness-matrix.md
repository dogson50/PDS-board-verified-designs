# 竞赛完成度矩阵

状态必须与证据范围一起阅读。DONE 表示相应本地门槛通过；PARTIAL 表示仍有
本地集成/覆盖缺口；BLOCKED_BY_BOARD / BLOCKED_BY_PDS 表示需要真实外部条件。
本地 READY_FOR_BOARD=YES 对应稳定 TCM 上板起点。

| 项目 | 状态 | 当前边界 |
| --- | --- | --- |
| RV32I / RV32M | DONE for current validation matrix | 71 total，65 runnable 双环境 PASS；不宣称完整 compliance |
| 多级流水线、数据/控制冒险 | DONE for covered cases | branch recovery、旁路、LSU、trap 路径 |
| UART / GPIO / timer | DONE for RTL | MMIO 映射不变，competition_top 双环境验证 |
| Machine 异常/中断 | DONE for covered cases | ECALL/EBREAK/illegal/misalignment、MEIP/MTIP、MRET |
| Supervisor/MMU/PMP、A/C/F/D | Unsupported in baseline | 不将源码存在误标为已验证 |
| 2-way I/D Cache | DONE for WSL workloads | refill、dirty eviction、writeback、CoreMark/AI/YOLO tile |
| ModelSim Cache compile/elaboration | DONE | 前向声明/ID width 兼容修复，无功能逻辑重写 |
| ModelSim Cache CPU 功能回归 | NOT_STARTED | 不能用 elaboration PASS 替代 CPU 执行 PASS |
| AXI 8-beat burst | DONE for current BFM | beats/bursts 与 cache events 守恒 |
| 共享 DDR/MMIO/DMA | PARTIAL | 地址/接口已规划，实际互连、CDC、ownership 验证待做 |
| Dynamic predictor | DONE for optional RTL behavior | 默认 OFF，已有性能负收益结论 |
| DOT4 | DONE for optional RTL experiment | 参数默认 OFF，四类 kernel 双环境收益与 exact output；PDS 成本未测 |
| CoreMark 单次/长区间 | DONE for measurement path | CRC、计数及 CPI overflow 回归 |
| CoreMark UART/FPGA image | DONE locally | marker-free、UART 输出、WFI 结束路径 |
| 正式 CoreMark score / CoreMark/MHz | BLOCKED_BY_BOARD | 实际频率、至少十秒、精确 cycles |
| Fmax / LUT/FF/BRAM/DSP | BLOCKED_BY_PDS | 不从 RTL 仿真估算为实测结果 |
| CoreMark/LUT | BLOCKED_BY_BOARD + BLOCKED_BY_PDS | 需正式成绩与资源 |
| INT8 kernels / synthetic graph | DONE | 双环境 checksum PASS |
| 官方 micro_speech feature inference | DONE | 真实权重、三组 tensor、完整输出与计数一致 |
| micro_speech 音频前处理/准确率 | NOT_STARTED | 不再扩为最终语音应用 |
| YOLO host export / INT8 golden | DONE | 320x320、固定图片、模型/依赖/hash、Darknet 对照 |
| 独立视觉精度 / 板端 YOLO | PARTIAL | 校准兼回归图片不等于 mAP；尚无 FPGA inference |
| Sensor/display 物理 IO | BLOCKED_BY_BOARD | 应用驱动与整机软件仍需集成 |
| 中文 README / 复现流程 | DONE | 首页与详细记录分开，工具路径可配置 |

矩阵保持 TOTAL=71 PASS=65 FAIL=0 UNSUPPORTED=2 NOT_TESTED=4。
模型、扩展契约、benchmark 和 cache workload 是额外门槛，不改变 ISA 总数。
实际 SHA、命令、工具版本和 main 验证见
[上板前基线](verification/preboard-baseline.md)。
