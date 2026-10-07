# v0.3.0-pre-board 发布证据

日期：2026-10-04。

- 本轮 Start：f9b5dd8d3a506cdb64d70983e968362fe700e8af。
- 原 main：05cd052774f3e0849fdf06d623ab25db2e7b62e5。
- 开发分支提交已推送至 69f870d1ab7c76d83b71dee4ebfc098c3085e902，然后 fast-forward 合入 main。
- main 完整回归提交：**b558b1978908551e85de49d745d241df7feffd58**。
- 最终提交仅补充本证据、引用及空 worktree 快照写入；CPU、软件 kernel 和测试判定未改变。
- 最终发布提交由 `git rev-parse v0.3.0-pre-board^{commit}` 确认，annotated tag 记录其精确 SHA 和最终 baseline 结果。
- 上游：7ae6f803e30f78c6ea3121e73c3adf50ff912730，LICENSE 与完整 ancestry 保留。

## 在 main 实际执行

```text
bash verification/preboard/run_wsl.sh
bash verification/yolo/run_host.sh
powershell.exe -NoProfile -ExecutionPolicy Bypass -File verification/preboard/run_modelsim.ps1
```

三套流程串行执行，固定同一 main 源码；没有在验证期间修改 CPU/kernel。
WSL、ModelSim 的 commit.txt 均记录 b558b1978908551e85de49d745d241df7feffd58。
Windows 与 WSL Git 均确认源工作树干净。早先 CRLF 造成的伪修改已通过
`.gitattributes: * text=auto` 修正，没有批量改写源码或二进制。

PowerShell 的空管道原先不产生 worktree.txt；最终版本显式保存空文件。
此修复只影响状态记录，不改变测试参数或判定。最终提交再执行两条原始 baseline，
结果写入 annotated tag；完整长门槛对应上述 main 代码提交。

| 门槛 | main 结果 |
| --- | --- |
| WSL ISA | TOTAL=71 PASS=65 FAIL=0 UNSUPPORTED=2 NOT_TESTED=4 |
| ModelSim ISA | TOTAL=71 PASS=65 FAIL=0 UNSUPPORTED=2 NOT_TESTED=4 |
| competition_top | 两环境 PASS，cycles=1123，gpio_out=600d0001 |
| CoreMark marker-free | 两环境 375330 cycles / 315440 retired / cpi_x1000=1189，CRC PASS |
| CoreMark marker-enabled | 两环境 375356 / 315450 / 1189，CRC PASS |
| CoreMark 16 iterations | 两环境 6007495 / 5048919 / 1189；覆盖 CPI 乘法溢出边界 |
| CoreMark UART | ModelSim UART/CRC PASS；板用 image 构建 PASS，无仿真退出 CSR |
| INT8 kernels | dot/GEMM/conv/ReLU 双环境 PASS |
| AI graph | 双环境 PASS；32-repeat 8165575 / 7459985 / 1094 |
| 官方 micro_speech | 三组完整 feature inference、exact output 与 counters 双环境一致 |
| DOT4 | 12 组 kernel/backend 双环境一致；开/关编码契约、依赖和 wrong path PASS |
| Cache WSL | basic、dirty eviction、CoreMark、AI、YOLO tile 全部 PASS |
| Cache ModelSim | compile/elaboration PASS，0 errors / 0 warnings；无 CPU 功能 PASS 声明 |
| YOLO host | INT8 golden PASS；原始 Darknet 对照最大误差 <5.1e-5 |

额外核对命令已通过：

```text
MICRO_SPEECH_DUAL_ENVIRONMENT_PASS fixtures=3
DOT4_DUAL_ENVIRONMENT_PASS
PREBOARD_WSL_PASS
PREBOARD_MODELSIM_PASS
YOLO_HOST_INT8_GOLDEN_PASS
YOLO_DARKNET_CROSSCHECK_PASS
```

## 工具与镜像

Verilator 5.020、SystemC 2.3.4（Ubuntu libsystemc 2.3.4-3build1）、
RISC-V GCC 13.2.0（13.2.0-11ubuntu1+12）、WSL Python 3.12.3、
ModelSim SE-64 2020.4、Windows Python 3.8.1、Git 2.51.0.windows.1。

SHA256：

| 镜像 | Hash |
| --- | --- |
| 上游 basic.elf | fd5dd0d0280fb3b009cdd39af5cab34bcf5475fc7dee1ddc3322c67be5a439b8 |
| 本轮 CoreMark marker-free ELF | 1106c449534719157da6fd8432a3b3a3deebbc380f57e737181d2a1c8e7c3629 |
| 本轮官方 micro_speech ELF | 9c899c1e900e11ab9840589d0539b57c66f33b16e666a0fe037bbe65af133134 |

完整日志、生成镜像、模型与工具依赖位于忽略的 .build/；固定 reference JSON
和复现脚本入库。没有把生成的 ELF/MEMH、waves、下载模型、图片或凭据加入 Git。

## 冻结范围

默认性能配置：RV32IM、Machine mode、MMU off、64 KiB TCM、direct redirect /
MUL E1 bypass ON、predictor/DOT4 OFF。可选 DOT4 的 cycle 收益已验证，物理时序
和资源未测。没有本轮通用 CPU 微优化，也没有 PDS、实体/远程 FPGA 操作。

READY_FOR_BOARD=YES，可以让队友拉 main 作为 TCM 上板起点；器件/引脚/时钟/
装载适配尚需目标板输入。Cache/DDR/MMIO/DMA 的完整集成、独立视觉精度与板端
YOLO latency/FPS 仍为后续工作。正式 CoreMark/MHz、CoreMark/LUT、Fmax、
LUT/FF/BRAM/DSP 均等待 PDS 与实板，不能从这里的仿真结果冒充。
