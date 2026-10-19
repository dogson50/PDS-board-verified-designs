# D750 v0.4 下一阶段突破路线

本文根据当前 D750 v0.4 的 ModelSim、AXI 填充和 PDS 多角时序证据，安排下一阶段的研究顺序。范围限定在 `feat/d750-l2-fmax`；不修改 `main`、历史 verified bitstream/evidence、v0.5 工程或 LCD/触摸屏工程。

## 先给结论

下一阶段应把 **Fmax 物理收敛作为主线**，把 **L2 fill/AXI 端到端测量作为低风险并行线**。暂时不扩大 L2、不增加 way、不引入 MSHR，也不改 CPU 流水线。原因是：

- P&R seed7 在相同综合和约束下把 CPU setup 从 +10 ps 提到 +45 ps，已经证明布局随机性和拥塞优化有可观收益；但 180 MHz 仍需要追回约 281 ps，单个 seed 的 +35 ps 远远不够。
- 当前 CoreMark 计时窗口的 366 次 L2 miss 对应 366 条不同 cache line，346 次是取指 miss，占 94.54%；没有重复 miss，不能把低命中率直接解释成容量或冲突不足。
- 行为 RAM 从 2 cycles/beat 改为 1 cycle/beat，只让总周期下降 0.101%～0.107%。冻结版生产 `axi32_dma_axis_adapter` 的 `ST_WAIT`/`ST_OUT` 交替又证明了两拍一个 32-bit beat 的结构性吞吐上限，因此值得验证 fill path，但收益要先以真实 FIFO 供数和 CPU 暴露等待为准。

## P0：Fmax 物理收敛

### 量化目标

170 MHz 周期是 5.882 ns。seed7 的最差 CPU setup 为 +0.045 ns，对应路径能力约 171.3 MHz，只能作为 170 MHz 约束下的 P&R 结果，不能作为 180 MHz 签核。180 MHz 周期为 5.556 ns；按 seed7 路径估算仍需约 0.281 ns，按 seed5 基线估算约需 0.317 ns。只有在 170 MHz 约束下稳定获得约 +0.33 ns 的余量后，才有理由直接用 180 MHz 约束重跑。

seed7 最差路径的 route 延迟约占 62.7%，seed5 最差路径约占 61.8%。路径起点和终点会随布局迁移：seed5 主要落在 late adder/写回旁路/JALR 目标计算，seed7 则落在 execute control 到控制节点。这说明当前瓶颈是关键控制网、旁路扇出和物理距离的组合，而不是一条固定 LUT 链。

### 实验顺序

1. 在 `plc_decongestion=1` 和 16 线程下完成 seed9、seed11、seed13 的独立 place/route/route_optimize；每个目录保存输入哈希、PDS 版本、12 组 setup/hold summary、前 10 条 CPU path、logic/route delay、资源和拥塞信息。
2. 将每个候选的前 100 条 `soc_clk_170 -> soc_clk_170` 路径按起点、终点和模块族聚类，区分 late-ALU/JALR、移位、除法旁路、SD 和 DDR 跨时钟路径。不能只看一条 WNS 路径。
3. 对最好的两个 seed 扫描有限的 place strategy、`place_worst_slack`、高扇出复制和 LUT/逻辑优化选项；一次只改变一个变量，避免把 seed、策略和约束改动混在一起。
4. 对稳定候选用 180 MHz 目标约束重新做完整多角 setup/hold、CDC 和 bitstream 生成。即使 180 MHz 约束失败，也要记录新的 WNS/TNS，作为局部 RTL retiming 的输入。

### 可能的 RTL 方向（仅在 P&R 证据之后）

若物理优化的稳定上限仍低于约 174～175 MHz，再比较两个局部方案：

- 在 late-ALU 到 JALR/写回旁路之间拆分一个局部寄存器，评估分支目标延迟、旁路选择和 CoreMark CRC 的影响；
- 将 JALR 目标的 PC+immediate 计算提前到已有解码/早期执行边界，减少写回旁路参与目标计算的扇出。

两者都可能增加分支气泡或改变异常/旁路语义，必须先做小范围 RTL 仿真，再做完整 P&R。禁止直接重构整条流水线。

## P1：L2 miss 填充与 AXI 传输

### 先补齐真实观测

下一轮 monitor 应在同一个 miss 序号上记录：

`CPU/L1 请求周期、原始 byte offset、L2 line 地址、I/D owner、L2 miss、line AR 握手、R 首拍/末拍、L2 response、CPU 真正恢复周期、AXI RVALID/RREADY、R2 FIFO O_R2_tvalid/I_R2_tready、R2_rdusedw`。

这组数据可以把 26-cycle miss 分成：L2 接受到 AR、AR 到 DDR 首拍、FIFO/适配器供数、最后一拍到完整 line response，以及真正暴露给 CPU 的等待。当前 26→19 的行为模型只证明了 beat spacing 的敏感性，尚未证明真实 DDR FIFO 每拍都能供数。

### 首选候选：两项 elastic fill 优化

冻结版 `axi32_dma_axis_adapter` 只有一个 `data_q`，接收 DMA word 后进入 `ST_OUT`，CPU 接收后才返回 `ST_WAIT`。因此理想连续输入也只能两拍输出一个 32-bit beat。应先在 testbench 中建立 2-entry skid/FIFO 模型：

- `dma_tready` 由 FIFO 空间决定，允许 push 和 pop 同周期发生；
- 输出侧保持 AXI `RVALID`、payload、ID、RESP、RLAST，背压时完全稳定；
- 统计 FIFO occupancy、DMA 供数间隔和 CPU 侧实际输出间隔；
- 对 1-cycle、2-cycle、随机气泡和受控 `RREADY` 背压分别回归 CRC。

如果 R2 FIFO 已经稳定每拍供数，2-entry 模型可把 8 beat 的传输段从约 14 个周期压到约 7 个周期；在当前 CoreMark 上理论收益仍只有约 0.1%，但流式、大数据集和取指连续段可能更明显。如果 R2 本身只能两拍供数，增加 adapter 缓冲不会产生收益。

### 第二候选：取指侧 next-line prefetch

现有 trace 显示后续出现 `line+32` 的比例约 90%，紧邻下一条 miss 约 79%～81%。这只是地址局部性上限，不是预取收益。若真实工作集确认取指流仍然成立，应只在 I-side 先做一个有限深度的 prefetch buffer，并记录 `issued/used/late/pollution/cancelled`。当前 L2 单 outstanding，直接用同一请求通道做预取会延迟 demand miss；因此必须先有第二个 buffer 或明确的请求优先级。

### 第三候选：early restart / critical-word-first

当前 `l2_cache_core` 只在完整 256-bit line response 到达后提交，`l2_line_axi_bridge` 也只在收齐 8 个 32-bit beat 后输出。early restart 是按原顺序收到关键字即可恢复，critical-word-first 则改变传输顺序，两者不能混称。L2 接口已经把地址对齐到 32B line，必须从 L1/CPU 原始请求采集关键字 offset 后才能设计协议。现有算术模型在关键字 offset 均匀、所有等待都暴露的极限下，收益约 0.132%；这不足以支持现在就改协议。

## P2：只有证据充分才增加并行度

MSHR、request queue、way/容量扩展和 victim cache 都会增加 BRAM、控制状态、AXI ID 重排和布线压力。只有在更长 workload 的 trace 同时证明以下条件，才进入候选：

1. 重复 miss 或 set conflict 明显增加；
2. 存在两个以上可独立重叠的未完成 miss；
3. CPU exposed wait 超过约 1%，而且不是单纯计时窗口边界；
4. 行为模型收益在 CoreMark 长迭代和至少一个数据密集 workload 上稳定。

否则保持当前单 outstanding L2，优先减少 fill latency 和控制路径风险。

## 必须补充的 workload

CoreMark 小集合主要测到首次取指触达，不能单独决定 cache 结构。建议固定工具链和固件哈希，依次加入 CoreMark 长迭代、Dhrystone、Embench 中的整数/分支项目、连续 memcpy/stream、随机 pointer-chase 和大于 L1 的数组扫描。每个 workload 同时记录 cold/warm、I/D miss、reuse distance、set occupancy、dirty eviction、AXI 背压、MLP 和 CPU exposed wait。

外部资料只用于方法：Kroft/Chen-Baer 用来定义 non-blocking cache 和 MLP，Jouppi 用来定义 victim/prefetch buffer，AMBA AXI 规范用于 VALID/READY、RLAST、ID 和背压检查，MiCache 和 DAC placement 论文用于 FPGA 资源/布局权衡。`research/d750-cache-fmax-literature-20261019.md` 中的 gem5、Ramulator、DRAMsim3、ChampSim、verilog-axi 和 VTR 仅作为可复现实验参考，不能把它们的 benchmark 数值移植成 D750 结果。

## 决策门槛

| 观察结果 | 下一步 |
|---|---|
| seed sweep 的中位 CPU WNS ≥ +30 ps，最佳 ≥ +100 ps | 固化物理策略，继续少量 seed；暂不改 RTL |
| 170 MHz WNS 稳定 ≥ +330 ps | 用 180 MHz 约束做完整 P&R/STA |
| R2 FIFO 大多数周期 `VALID && READY`，adapter 是唯一瓶颈 | 做 2-entry elastic buffer 行为模型，再决定 RTL |
| R2 FIFO 本身有气泡 | 先优化 DDR/DMA 供数或 burst 调度，adapter 改动延后 |
| miss 仍几乎全是 unique line，exposed wait < 0.5% | 暂缓容量/way/MSHR/prefetch |
| 重复 line、连续流和 exposed wait 明显增加 | 先做 I-side prefetch 或有限 MSHR 行为模型 |
| 任一候选破坏 CRC、AXI 协议、P&R WNS 或板级恢复 | 立即回退，不进入实板 |

因此当前最有价值的突破不是追逐一个漂亮的 L2 hit-rate 数字，而是先把 Fmax 的物理瓶颈和 L2 的真实暴露等待测量清楚。这样每一项 RTL 改动都能在性能收益、时序代价和验证成本之间做出可审计的取舍。
