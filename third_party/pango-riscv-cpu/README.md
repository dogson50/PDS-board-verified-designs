# 紫光同创 RISC-V CPU 竞赛工程

面向 **2026 全国大学生嵌入式芯片与系统设计竞赛 FPGA 创新设计赛道、紫光同创赛题一**。
工程基于 ultraembedded/riscv，保留上游历史和 BSD 许可证，形成可复现的 CPU、
存储系统、量化模型及上板前验证基线。

当前状态：**稳定上板前基线（pre-board verified baseline）**。
READY_FOR_BOARD 表示可以交付稳定 TCM 顶层开始上板，不表示 DDR/视觉整机已经完成。
正式开发起点以 main 和 annotated tag `v0.3.0-pre-board` 为准。

## 当前完成情况

| 要求 | 状态 | 已有证据与边界 |
| --- | --- | --- |
| RV32I / RV32M | 已完成当前验证范围 | 71 项验证矩阵，65 runnable 双环境通过；不是完整 compliance 声明 |
| 多级流水线、数据/控制冒险 | 已完成当前验证范围 | 分支恢复、依赖、旁路、LSU 和异常测试 |
| UART / GPIO / timer | 已完成 RTL 集成 | competition_top 双环境通过；物理引脚等待板卡 |
| 异常 / machine interrupt | 已完成当前验证范围 | ECALL、EBREAK、非法/非对齐访问、外部及 timer IRQ、MRET |
| 2-way I/D Cache、AXI burst | 部分完成 | WSL 功能/负载通过；ModelSim 编译与 elaboration 通过，尚无纯 HDL Cache 功能回归 |
| 动态分支预测 | 可选功能完成 | 16-entry BTB/BHT 与恢复验证；性能配置默认关闭 |
| CoreMark | 软件与测量通路完成 | CRC、cycle/retired、长区间 CPI 输出、UART 镜像已验证 |
| INT8 / 官方 micro_speech | 模型执行验证完成 | 真实权重、完整 feature inference、三组输入双环境一致；不含音频前处理 |
| 可选 DOT4 | 仿真验证完成 | 四类 kernel 获得 2.72–3.54x cycle 加速；默认关闭，物理资源/时序未测 |
| YOLOv3-tiny INT8 | 主机前置完成 | 固定 320x320、三张图片、INT8 golden 和原始 Darknet 对照；板端推理未完成 |

Supervisor/MMU/PMP、A/C/F/D 不属于正式配置。现有两个 unsupported 和四个
not-yet-tested 项保持原分类，未以模块或参数存在替代实际 PASS。

## CPU 架构与配置

32-bit、顺序执行、single issue。fetch/decode 连接 issue/scoreboard，执行路径
包含 E1/E2/WB、LSU、CSR 和寄存器堆；各单元独立处理 hold、bypass 和 squash，
不能简单按目录名称套用教科书五级流水。

- direct redirect 缩短 taken branch 的重定向路径。
- MUL E1 bypass 允许乘法结果更早参与依赖旁路。
- predictor 与 DOT4 均可关闭；DOT4 复用乘法单元时序，用普通 ADD 累加。
- RTL 使用通用 Verilog；正式配置不依赖 Xilinx/Vivado primitive 或 IP。

| 配置 | 内容 |
| --- | --- |
| 性能配置 | competition_top，64 KiB TCM，RV32IM，MUL bypass 开启，predictor/DOT4 关闭 |
| 应用配置 | I/D Cache、规划中的 DDR/MMIO 互连、AI 软件；DOT4 可选，整机接线尚未完成 |

配置源：[preboard-configs.json](competition/preboard-configs.json)。
UART/GPIO/timer 保持 0x10000000 / 0x10000010 / 0x10000020。
[最终内存图](doc/competition/final-memory-map.md) 固定 cacheable DDR、uncached buffer
及未来 accelerator/DMA 窗口，并列出仲裁、适配、启动和一致性边界。

## 验证体系

Windows 使用 ModelSim + HDL testbench；WSL 使用 Verilator + SystemC，
competition 顶层另有直接 Verilator 验证。

| 验证层 | 当前门槛 |
| --- | --- |
| ISA 矩阵 | 两环境均 TOTAL=71 PASS=65 FAIL=0 UNSUPPORTED=2 NOT_TESTED=4 |
| 系统 | UART/GPIO/64-bit MMIO timer、timer IRQ、MRET 和完成标记 |
| 测量 | CoreMark CRC、marker-free/marker-enabled、16-iteration CPI 溢出边界 |
| AI | 四个 INT8 kernel、代表 graph、官方 micro_speech、DOT4 对照及编码契约 |
| Cache | basic、dirty eviction、CoreMark、AI graph、YOLO 代表卷积；hit/miss 与 AXI 统计守恒 |
| YOLO 主机 | 固定 INT8 检测结果、FP32 ONNX 与原始 Darknet C 的输出对照 |

矩阵外的 benchmark/模型测试独立统计。定时区间以 mcycle/minstret 差值为准，
profile 是解释瓶颈的诊断数据，不能将重叠事件重复累加。

## 当前性能

下列均为仿真中的架构计数，**不是 FPGA Fmax 或正式 CoreMark score**。

| 工作负载 | Cycles | Retired | 说明 |
| --- | ---: | ---: | --- |
| CoreMark validation，1 iteration，无 marker | 375330 | 315440 | CPI 约 1.1899 |
| 同配置，有 marker | 375356 | 315450 | CPI×1000 的整数输出为 1189 |
| dot_i8，既有回归 | 12368 | 11322 | AI_REPEAT=16 |
| conv_i8，既有回归 | 159922 | 150621 | AI_REPEAT=16 |
| 官方 micro_speech，ramp fixture | 8166130 | 7200149 | 输出 -128,-122,-116,110 |

CoreMark 主要剩余成本约为 39046 次 redirect 和 20832 个 load-use RAW 周期。
本轮没有接受新的通用 CPU 微优化；predictor 继续默认 OFF。

DOT4 的独立、同条件对照：

| Kernel | 纯 RV32IM cycles | DOT4 cycles | 加速比 |
| --- | ---: | ---: | ---: |
| dot | 8461 | 2573 | 3.29x |
| 3x3 conv，含 packing | 108426 | 39808 | 2.72x |
| 官方模型 FC，含 requantization | 128257 | 36257 | 3.54x |
| YOLO 代表卷积 tile | 148113 | 42129 | 3.52x |

这组程序与上表既有 microbenchmark 不同，不能混用 before/after。
[对照记录](doc/verification/int8-custom-experiment.md) 包含 packed-scalar、
load/store、代码大小、失败的初始 packing 和扩展开/关检查。

低延迟 Cache BFM 中，CoreMark I/D 命中率约为 99.96% / 99.98%；YOLO 代表 tile 的
DCache 命中率约 98.49%，有 557 次 refill 和 105 次 dirty writeback。
这些结果不代表共享 DDR 带宽或实板 miss penalty。

## AI 路线

micro_speech 是真实量化模型执行能力证明：18800-byte 官方模型、5968 bytes
静态 tensor、8192 bytes 预留栈，完整 feature graph 已通过双环境。
它不是最终视觉应用，也没有音频识别精度结论。

最终候选是 **320x320 YOLOv3-tiny INT8**。已固定模型来源、量化方式、图片与
检测 golden；INT8 QDQ ONNX 为 8930064 bytes，规划约 1.646 G MAC/frame、
2.048 MB live INT8 activation，需要外部内存和 tiled reuse。
主机图仍含 FP32 算子衔接/后处理，三张校准兼回归图片不构成独立 mAP 测试。
[主机参考](doc/competition/yolo-host-golden.md) 记录每层 shape、lifetime、
quantization、权重布局和 traffic 下界；尚无板端 YOLO latency/FPS。

## 快速验证

需已有 RISC-V GCC 13.2.0、SystemC 2.3.4、Verilator 5.020 和 Windows Python。
ModelSim 路径使用 MODELSIM_HOME 或 -ModelSimHome；RISCV_WSL_DISTRO 可覆盖默认 Ubuntu-A。
完整准备说明见 [上板前验证流程](doc/verification/preboard-baseline.md)。

WSL 中首次准备模型依赖，然后执行整套默认配置验证：

~~~bash
bash verification/ai_model/prepare_model_sources.sh
bash verification/ai_model/prepare_cpp_headers.sh
bash verification/preboard/run_wsl.sh
bash verification/yolo/run_host.sh
~~~

Windows PowerShell：

~~~powershell
$env:MODELSIM_HOME = 'D:\tools\modelsim'
powershell.exe -NoProfile -ExecutionPolicy Bypass -File verification/preboard/run_modelsim.ps1
~~~

仿真临时目录默认位于 ProgramData/pango-riscv-sim，可用 RISCV_SIM_ROOT 指定
ASCII 路径。WSL 工具链路径使用 RISCV_TOOLCHAIN_BIN 或当前用户的
$HOME/.local/riscv-tools/usr/bin。共享构建目录的流程应串行执行。

## 仓库结构

| 目录 | 用途 |
| --- | --- |
| core/ | CPU、流水线控制、LSU、CSR、寄存器堆、可选扩展 |
| competition/ | 稳定外设顶层和上板前地址/配置约定 |
| top_tcm_axi/ | TCM 顶层及 SystemC 验证环境 |
| top_cache_axi/ | I/D Cache、AXI 路径及验证环境 |
| verification/ | ISA、CoreMark、INT8、模型、Cache 和整套回归入口 |
| doc/ | 架构、实验、测量边界、交接记录 |
| third_party/ | 保留许可证的测试和 CoreMark 源码 |
| .build/ | 忽略的模型、工具、图像、ELF、日志和生成文件 |

## 等待紫光 PDS / 实板测量

Fmax、LUT/FF/BRAM/DSP、CoreMark/MHz、CoreMark/LUT、DDR 带宽和板端
YOLO latency/FPS 当前全部未测。第一批上板先验证 reset/装载/时钟/UART，
再记录真实频率、资源、CRC、至少 10 秒的 CoreMark 及 memory-system 数据。
DDR/MMIO/DMA 整机集成、独立视觉精度评估与 sensor/display 仍为部分完成。

上游：[ultraembedded/riscv](https://github.com/ultraembedded/riscv)，基线
7ae6f803e30f78c6ea3121e73c3adf50ff912730。保留 BSD [LICENSE](LICENSE)。
第三方 benchmark/模型来源及许可分别记在对应文档；仓库不包含下载模型和工具链。
