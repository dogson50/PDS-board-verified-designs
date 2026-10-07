# 稳定上板前基线

main 的执行版本、工具、镜像 hash 与发布范围见
[发布证据](preboard-release-evidence.md)。

本轮起点：f9b5dd8d3a506cdb64d70983e968362fe700e8af。
合并前 main：05cd052774f3e0849fdf06d623ab25db2e7b62e5。
上游 lineage：7ae6f803e30f78c6ea3121e73c3adf50ff912730。
最终发布目标由 annotated tag `v0.3.0-pre-board` 解析；验证后保持 main 为唯一
本地/竞赛 origin 工作分支，保留 upstream remote 与旧 tags，不 squash/rebase。

## 配置和结论

默认 RV32IM / Machine mode / MMU off / 64 KiB TCM；direct redirect 与 MUL
E1 bypass 开启，predictor/DOT4 关闭。READY_FOR_BOARD=YES 表示可以交给队友
准备 TCM 顶层上板。完整 Cache/DDR/MMIO/DMA/视觉 IO 集成仍为 PARTIAL。

本轮没有接受通用 CPU 微优化。DOT4 接受为可关闭扩展，四类 kernel 的 cycle
收益经过同软件、双环境对照。它不是完整模型加速或已测 FPGA 时序/资源收益。
Cache 仅做声明顺序与 ID width 兼容修复，未改 policy/状态机。

## 实测门槛

| 门槛 | 结果与范围 |
| --- | --- |
| WSL / ModelSim ISA | 均 71 total / 65 PASS / 0 FAIL / 2 unsupported / 4 not tested |
| DOT4 enabled ISA | 两环境同样 65/65 PASS |
| competition_top | 双环境 UART/GPIO/64-bit timer/IRQ PASS，1123 cycles |
| CoreMark 单次 | 无 marker 375330/315440；有 marker 375356/315450，CRC PASS |
| CoreMark 16 iterations | 6007495 cycles / 5048919 retired，cpi_x1000=1189，双环境一致 |
| AI kernels / graph | 既有 checksum 和单次 TCM 测量保持不变 |
| 长 AI graph，MODEL_REPEAT=32 | 8165575 cycles / 7459985 retired，cpi_x1000=1094，双环境一致 |
| micro_speech | 真实模型三组完整 feature inference，exact output 与 counters 双环境一致 |
| DOT4 controlled workloads | 12 组 backend/workload，2.72–3.54x cycle 收益；编码/依赖/开关契约通过 |
| Cache WSL | basic、dirty eviction、CoreMark、AI、YOLO tile，AXI/cache 统计守恒 |
| Cache ModelSim | compile+elaboration，0 errors / 0 warnings；未声明纯 HDL 功能 PASS |
| YOLO host | 320x320 INT8 golden 三张图；FP32 export 与原始 Darknet 最大误差 <5.1e-5 |
| FPGA CoreMark image | UART、无 simulation marker/exit CSR、WFI 结束，构建 PASS |

CoreMark/AI 的长区间回归覆盖了原先 32-bit cycles*1000 溢出的问题。修复只在
结果打印路径使用 64-bit 算术并链接 libgcc，计时区间保持不变。因镜像布局改变，
cache 计数略有变化；这不是 Cache 性能优化，当前值见 cache-functional-evidence.md。
短跑和软件设定的 CLOCK_HZ 不代表正式 CoreMark score。

## 环境与准备

已验证：Windows ModelSim SE-64 2020.4；Ubuntu-A WSL；Verilator 5.020；
SystemC 2.3.4；RISC-V GCC 13.2.0；Windows Python 3；WSL Python 3.12。
Ubuntu 基础依赖包括 build-essential、Verilator、SystemC headers/library、libelf
和 binutils development library，以及提供 RV32IM/ILP32 的 RISC-V GCC。

ModelSim 安装路径使用 MODELSIM_HOME / -ModelSimHome 或 PATH 中的 vsim.exe。
Windows 调用 WSL 时可用 RISCV_WSL_DISTRO 或各脚本的 -WslDistribution 选择发行版。
仿真 work 目录默认 ProgramData/pango-riscv-sim；RISCV_SIM_ROOT 可覆盖，需为
ASCII 路径。源工作区建议 ASCII 且不含空格，以兼容旧 ModelSim/上游 Makefile。
脚本不再硬编码本机用户名、盘符或 Vivado 附带工具链。

WSL 默认在当前用户的 $HOME/.local/riscv-tools/usr/bin 寻找交叉工具链，也可设置
RISCV_TOOLCHAIN_BIN。Python/model/C++ headers 按固定版本/hash 下载到 .build/；
首次需要网络，后续重复运行复用这些依赖。没有修改全局 Python 或替换系统编译器。

```bash
bash verification/ai_model/prepare_model_sources.sh
bash verification/ai_model/prepare_cpp_headers.sh
bash verification/yolo/prepare.sh
```

官方模型使用上游参考 kernel 和固定 RV32IM C++ header 配置；依赖详情见
doc/competition/ai-model-selection.md。YOLO 的独立环境与量化范围见
doc/competition/yolo-host-golden.md。

## 固定回归入口

从仓库根目录串行执行，避免两个流程同时重建同一软件或 testbench 输出目录。

```bash
bash verification/preboard/run_wsl.sh
bash verification/yolo/run_host.sh
```

```powershell
$env:MODELSIM_HOME = 'D:\tools\modelsim'
powershell.exe -NoProfile -ExecutionPolicy Bypass -File verification/preboard/run_modelsim.ps1
```

要求 PREBOARD_WSL_PASS、PREBOARD_MODELSIM_PASS、YOLO_HOST_INT8_GOLDEN_PASS、
YOLO_DARKNET_CROSSCHECK_PASS。每个子门槛都检查 CPU/program 结果；Cache ModelSim
例外只检查编译/elaboration，并在名字和文档中明确标出。

结果在 .build/preboard-wsl 与 .build/preboard-modelsim，包含运行时 commit.txt、
worktree.txt 和逐门槛日志。只有 worktree.txt 为空的记录可用于发布冻结。
开发阶段 dirty candidate 日志不能伪装成其父 commit 的正式验证。

额外交叉检查：

```bash
python3 verification/ai_model/check_micro_speech.py \
  .build/preboard-wsl/micro-speech.log .build/preboard-modelsim/micro-speech.log
bash verification/int8_custom/check.sh
```

DOT4 enabled 的全 ISA + CoreMark 用 run_enabled_gates.sh 和 Windows
run_riscv_regression.ps1 -EnableCustomDot4 1 / run_modelsim_coremark.ps1
-EnableCustomDot4 1。关闭/保留编码、mtval/mepc/mcause、MRET 与 wrong-path
contract 不计入原来的 71 项矩阵，避免混淆总数。

## 卫生与未完成项

下载模型、固定输入图片、生成数组、ONNX、toolchain archive、ELF/MEMH、waveform、
work、Python 环境均忽略；仅小型固定 reference JSON 入库。保留上游原有的
isa_sim/images/basic.elf、linux.elf，后者不作为当前 Machine-mode Linux PASS。
旧 .git/info/exclude 隐藏的未使用 RV64UM/linker 参考片段已保存在忽略的
.build/untracked-upstream-reference，未删除内容；正式源码不依赖这些片段。

没有新增 Xilinx/Vivado 依赖。上游保留的可选 SUPPORT_REGFILE_XILINX 名称不代表
当前配置使用该路径。未发现新增凭据，Git history、上游 LICENSE 与旧 tags 保留。

仍需实板/PDS：器件、引脚、时钟/CDC、DDR 校准、Fmax、资源、正式 CoreMark/MHz、
CoreMark/LUT。仍需系统软件/硬件集成：DDR 仲裁、uncached MMIO、DMA ownership、
INT8 算子衔接/后处理、独立视觉精度、sensor/display。

队友首次上板顺序：reset/时钟/装载 -> UART/GPIO/timer/IRQ -> CRC 与 exact outputs
-> 实际频率/资源 -> >=10 秒 CoreMark（精确 cycles）-> DDR/Cache 数据 -> 模型 IO
与 latency/FPS。不要在初次上板同时开启多个未测可选功能。
