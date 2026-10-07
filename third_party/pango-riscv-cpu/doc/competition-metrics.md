# 赛题指标台账

当前上板前基线的源码和验证记录见 [pre-board](verification/preboard-baseline.md)。
历史对照保留在各实验文档；这里仅列当前配置与可复现实测。

## 配置与门槛

RV32IM / Machine mode / MMU off / 64 KiB TCM。
direct redirect、MUL E1 bypass 开启；predictor 和 DOT4 默认关闭。
WSL 与 ModelSim 均为 TOTAL=71 PASS=65 FAIL=0 UNSUPPORTED=2 NOT_TESTED=4。
competition_top UART/GPIO/64-bit timer/IRQ 双环境 PASS，cycles=1123。

cycle=delta(mcycle)，retired=delta(minstret)，CPI=cycle/retired。
显示字段 cpi_x1000 向下取整，1189 不能当成精确小数 1.189。

## CoreMark 与既有 AI 基线

| 工作负载 | Cycles | Retired | 解释 |
| --- | ---: | ---: | --- |
| CoreMark validation 1 iteration，无 marker | 375330 | 315440 | CPI 约 1.1899 |
| 同配置，有 marker | 375356 | 315450 | cpi_x1000=1189 |
| CoreMark validation 16 iterations | 6007495 | 5048919 | 跨过 32-bit cycles*1000 溢出阈值，CPI 输出仍为 1189 |
| dot_i8，AI_REPEAT=16 | 12368 | 11322 | checksum 4656 |
| gemm_i8，AI_REPEAT=16 | 125841 | 117564 | checksum 49 |
| conv_i8，AI_REPEAT=16 | 159922 | 150621 | checksum -3 |
| relu_i8，AI_REPEAT=16 | 18000 | 16891 | checksum 158 |
| synthetic AI graph | 220672 | 198605 | class 1，checksum 133 |
| 官方 micro_speech ramp | 8166130 | 7200149 | exact output -128,-122,-116,110 |

以上均不是正式 CoreMark score。旧 predictor-on 410143 cycles 是历史配置，
不能当作本轮新实验或与不同 MUL bypass 条件混算增益。默认继续 OFF。

## 可选 INT8 扩展

| 独立对照 workload | RV32IM cycles | DOT4 cycles | Speedup |
| --- | ---: | ---: | ---: |
| dot | 8461 | 2573 | 3.2884x |
| 3x3 conv，包含 gather/pack | 108426 | 39808 | 2.7237x |
| 官方 micro_speech FC，含 requantization | 128257 | 36257 | 3.5374x |
| YOLO 代表 tile | 148113 | 42129 | 3.5157x |

这是另一组 controlled workloads，不与既有 AI_REPEAT=16 程序交叉比较。
retired、CPI、load/store、代码大小与 packed-scalar 对照全部保存在
[固定结果](verification/int8-custom-results.json)。加速比是 cycle 收益，不含
尚未测量的 FPGA 频率/资源变化，不能直接换算完整模型或 FPS。

## Cache / YOLO

CoreMark/AI graph 的 I/D hit/miss 与 burst 数据见
[Cache 证据](verification/cache-functional-evidence.md)。追加的 YOLO tile：
I access/hit/miss=148104/148093/11，
D access/hit/miss=36908/36351/557；D writeback=105，
I/D read beats=88/4456，write beats=840，D miss service=14822 cycles。
这是低延迟 BFM 和有限 tile，不是外部 DDR 实测。

官方 micro_speech：模型 18800 bytes，weights 16640 + bias 48，静态 tensor
5968、预留 stack 8192 bytes；上游 28584-byte arena 为其他平台估计，不是本机测量。

固定 YOLOv3-tiny 320x320：INT8 QDQ ONNX 8930064 bytes，dense MAC=1646438400，
计划 live INT8 activation peak=2048000，32-byte 对齐 OHWI weights=8845504。
计划 payload traffic 下界=18853588 bytes/frame，实际 DDR/临时空间另测。
host golden 不等于板端推理或独立准确率评估。

## 等待 PDS / 实板

Fmax、LUT/FF/BRAM/DSP、WNS/TNS、CoreMark/MHz、CoreMark/LUT、DDR 带宽、
板端模型 latency/FPS 均未测。

正式运行应由实际时钟和精确 cycles 计算时间/成绩。当前无浮点 port 的
Total time/Iterations per second 使用整数显示，不能用取整后的秒数替代精确
cycle 计算。软件区间目前读取计数器 low 32 bits，必须保证区间小于 2^32 cycles；
FPGA 镜像预设 3000 iterations / 50 MHz，但是否满足十秒须以上板输出为准。
