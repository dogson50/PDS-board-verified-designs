# 可关闭 DOT4 对照实验

起点 `f9b5dd8`。本轮接受 `ENABLE_CUSTOM_DOT4=1` 作为可选扩展，默认仍为 0。
性能配置和标准 RV32IM 软件完全不依赖它。这里的加速比来自 RTL cycle 测量，
没有用仿真结果预测 FPGA Fmax、DSP 或 LUT 成本。

## 指令与实现边界

custom-0 opcode=0x0b，funct3=0，funct7=0，R-type：

```text
rd = sum(i=0..3, signed8(rs1[8*i+:8]) * signed8(rs2[8*i+:8]))
```

返回符号扩展 INT32，用普通 ADD 累加；没有第三读端口或隐藏 accumulator。
四个 8x8 乘积通过 17/18-bit 加法树求和，能表示四组 (-128)*(-128)=65536。
复用现有 multiplier 的操作数寄存器、hold、E1 bypass 和写回时序，不改流水线。
关闭时 decoder 将该编码判为 illegal；开启时未分配的 funct 编码仍 illegal。
MISA 继续描述标准 RV32IM 子集，软件通过构建配置显式选择扩展，不自动探测。
独立 isa_sim 尚不解码 DOT4；本实验用软件数学参考和两个 RTL simulator 验证，
不宣称 DOT4 与该 ISS 的逐指令 lockstep 或官方 compliance。

控制参数贯穿 riscv_core、TCM/cache wrapper 和 competition_top。PDS 尚未测量
四个 8-bit multiplier、加法树及结果选择 mux 的时序/资源影响。可选扩展不是
已经取得物理收益的最终比赛配置。

## 相同软件条件的三组对照

GCC 13.2.0、RV32IM/Zicsr/Zifencei、ILP32、-O2、-mno-relax。
两个 simulator 都使用 predictor OFF / MUL E1 bypass ON。三种 backend：

0. 纯 RV32IM 标量参考；
1. 相同 packed layout，但用普通指令解包并做四次标量乘法；
2. 相同 layout，使用硬件 DOT4。

所有 backend 都在同一开启 DOT4 的 RTL 配置上测量，后两者用相同的软件
打包方式。测量区间包括实际 gather/pack、寻址、循环、load/store 和 FC
requantization；初始化和独立参考计算在区间之外。权重按既定 byte layout
存放，官方 FC 的常量 input-zero-point 修正在所有 backend 都预先折入 bias。
compiler memory barrier 防止重复 workload 被 hoist 为一次调用。

| Workload | 标量 cycles / retired | packed 标量 cycles | DOT4 cycles / retired | 加速比 |
| --- | --- | ---: | --- | ---: |
| 64-element dot，16 次 | 8461 / 7391 | 13597 | 2573 / 2015 | 3.2884x |
| 8x8 output、3x3 conv，16 次 | 108426 / 99196 | 171924 | 39808 / 35698 | 2.7237x |
| 官方 micro_speech FC，含 requantization | 128257 / 112224 | 208261 | 36257 / 28224 | 3.5374x |
| YOLO layer-12 代表 tile | 148113 / 129594 | 240309 | 42129 / 32826 | 3.5157x |

逐项 CPI、load/store、checksum 和 .text bytes 见
[固定结果](int8-custom-results.json)。WSL 与 ModelSim 的 cycle/retired/checksum
逐项完全一致；12 组运行都有明确 PASS。CPI 可能升高，例如 dot 从约 1.145 到
1.277，但动态指令数大幅减少，总 cycles 更低，因此不能只以 CPI 排名。

官方 FC 使用 pinned micro_speech 模型的 4000-element 真实 activation 和
4x4000 真实权重，逐个比较四个 requantized logits。它只覆盖真实模型的 FC
kernel，不冒充整个 micro_speech 获得同样加速。

YOLO tile 保留最重层的 512 input channels、3x3 filter 和 5x5 输入图，只计算
中心一个输出位置、4 个 output channels；18432 MAC。使用固定 signed INT8
输入/权重，是真实拓扑的代表 kernel，不是完整 YOLO 层或检测输出验证。输入
按照 NHWC、权重按照 OHWI 放置，与拟定 accelerator layout 一致。

## 失败与接受理由

初始通用 3x3 packing 在热循环用除法/取模算坐标，DOT4 版本反而达到 872186
cycles，明显慢于标量的 108426。profile 显示 18432 次 DIV 和大量 divider
hold。这版没有接受。最终按固定 3x3 拓扑 gather，仍在计时区间内完成 packing，
消除不必要的运行时除法，得到表中结果。表中 packed-scalar 仍明显慢于原始
scalar，说明收益来自正确的数据组织加上实际硬件 dot，而不是单纯改数组布局。

收益已跨 dot、conv、真实 FC 和 YOLO 代表 kernel；默认开启仍不合适，因为
CoreMark 没有受益、目标 FPGA 资源/时序未知。后续重点是整层 reuse、DDR
traffic 和完整模型替换，不能把 kernel 加速直接换算成 FPS。

## 正确性与复现

25 组符号/极值向量、x0、相邻依赖、rd/rs 重叠、wrong-path write 抑制、关闭时
illegal trap、开启时 reserved encoding trap 均覆盖。独立 contract 检查
mcause=2、mepc、mtval 和 MRET。65 runnable ISA tests 在扩展开/关配置和双环境
中保持 PASS；扩展开启时 CoreMark 仍为 375356/315450（有 marker）。

```bash
bash verification/ai_model/prepare_model_sources.sh
bash verification/int8_custom/run_wsl.sh
bash verification/int8_custom/run_enabled_gates.sh
```

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File verification/int8_custom/run_modelsim.ps1
```

设置 MODELSIM_HOME 后运行 Windows 命令，再在 WSL 执行
`bash verification/int8_custom/check.sh`，要求 DOT4_DUAL_ENVIRONMENT_PASS。
run_wsl.sh 默认重建 RTL；SKIP_RTL_BUILD 仅供已确认同参数的本地重复测量使用。

`run_cache.sh` 在同一个超过 DCache 容量的 YOLO tile 上开启 DOT4，额外验证
miss/backpressure 时的 hold 语义。WSL 结果为 54624 cycles / 32826 retired，
checksum=3058614272，且 cache/AXI accounting PASS。它不代替默认关闭配置，
也不增加 ModelSim Cache 功能覆盖的声明。
