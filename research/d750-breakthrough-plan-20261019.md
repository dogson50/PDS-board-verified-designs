# D750 v0.4 下一阶段突破路线

本文根据当前 D750 v0.4 的 ModelSim、AXI 填充和 PDS 多角时序证据，安排下一阶段的研究顺序。范围限定在 `feat/d750-l2-fmax`；不修改 `main`、历史 verified bitstream/evidence、v0.5 工程或 LCD/触摸屏工程。

## 先给结论

下一阶段应把 **Fmax 物理收敛作为主线**，把 **L2 fill/AXI 端到端测量作为低风险并行线**。暂时不扩大 L2、不增加 way、不引入 MSHR，也不改 CPU 流水线。原因是：

- 本次新增 seed9 完整 P&R/多角 STA：CPU setup **+138 ps**，全局 setup **+49 ps**（DDR），全局 hold **+20 ps**；全部已约束检查通过。相比 seed5 的 CPU +10 ps 改善 128 ps，比 seed7 的 +45 ps 改善 93 ps。尚无新 bitstream 或高频板测。
- 当前 CoreMark 计时窗口的 366 次 L2 miss 对应 366 条不同 cache line，346 次是取指 miss，占 94.54%；没有重复 miss，不能把低命中率直接解释成容量或冲突不足。
- 行为 RAM 从 2 cycles/beat 改为 1 cycle/beat，只让总周期下降 0.101%～0.107%。冻结版生产 `axi32_dma_axis_adapter` 的 `ST_WAIT`/`ST_OUT` 交替又证明了两拍一个 32-bit beat 的结构性吞吐上限，因此值得验证 fill path，但收益要先以真实 FIFO 供数和 CPU 暴露等待为准。

## P0：Fmax 物理收敛

### 量化目标

170 MHz 周期约 5.882 ns，180 MHz 周期约 5.556 ns，差 0.3268 ns。seed9 的 +0.138 ns 对应剩余算术缺口 **0.1888 ns**；`1000/(1000/170−0.138)≈174.08 MHz` 只是相同路径/skew 假设下的估计，不是 174 MHz 或 180 MHz 签核。不能把全局 DDR 的 +49 ps 代入 CPU Fmax。

**现在就值得做 175/180 MHz 目标约束的诊断性 P&R**，不必先等 170 MHz 下出现 +330 ps。工具会按目标周期改变布局和优化决策；先对已布线网表重新 STA 可以定位缺口，之后以真实 PLL 参数和目标约束完整重跑才能验证实现。只改时序报告里的频率数字不能产生 180 MHz 时钟。CDC、UART/计时器频率参数和 CoreMark 时间换算也必须随频率核对。

seed7 最差路径的 route 延迟约占 62.7%，seed5 约 61.8%。seed9 的最差路径迁移到 L1D RAM → way hit 选择 → cache data mux → 返回寄存器：4 级逻辑、logic 2.200 ns、route 3.035 ns、clock skew −0.236 ns。其 RAM 输出首段 net 延迟 1.398 ns、fanout 仅 2，不能把长线都归因于高扇出或拥塞。

紧随其后是 Boot SRAM → SoC 数据路由 → L2 bridge，余量 +144 ps；其中第一段 net 延迟 2.208 ns、fanout 仅 1、skew −0.316 ns。seed9 前十条路径中七条属于 Boot SRAM 返回到 L2，另有一条 Boot SRAM 返回到同步端口。应优先研究 RAM 列位置、返回 mux/寄存器距离和时钟 skew，并与原旁路/JALR 路径一起比较。实际 CPU 是 `source/d2el/VexiiRiscv.v`；工程中保留的 biRISC-V 源码不能当作当前活动核分析。

本次从原始报告解析了 seed5/7/9 的 2000/200/200 条同域 slow setup 路径。seed9 样本中 92 条 slack 小于 0.3268 ns，其中端点名称分类为 Boot SRAM 34、L1D 9、寄存器堆 11、其余 38。**这是报告样本，不能当成全设计 180 MHz 失败端点数；不同报告截断数量也不能直接横向比较。** 布线占比支持优先物理分析，但不足以证明拥塞是唯一根因。

### 实验顺序

1. seed9 已完成并归档。后续预算限定为少量 seed11/13 和目标周期对照；相同 map、`plc_decongestion=1`、16 线程，避免无界 seed 搜索。每次保存工具/输入哈希、多角时序、路径和资源。当前仅三个 decongestion=1 的 seed，尚不足以宣称收益稳定。
2. 将每个候选的前 100 条 `soc_clk_170 -> soc_clk_170` 路径按起点、终点和模块族聚类，区分 late-ALU/JALR、移位、除法旁路、SD 和 DDR 跨时钟路径。不能只看一条 WNS 路径。
3. 核查 PDS 2025.2 实际支持的 place strategy、`place_worst_slack`、复制和 LUT 优化选项后再试，一次只改变一个变量；合成/映射选项改变时必须重新综合映射，不能继续复用旧 map。对低扇出长线优先考虑软布局局部性，强行聚簇可能恶化拥塞。
4. 先做 175/180 MHz 诊断，记录 WNS/TNS 和失败路径族，再决定物理改动或局部 retiming。不能放松 uncertainty、增加 false/multicycle exception 来制造通过；原有 CDC 例外也需核对适用端点。当前 All Constraints Met 仅覆盖既有约束，不能代替 CDC 功能证明。

### 可能的 RTL 方向（仅在 P&R 证据之后）

若有限物理对照仍不能收敛目标周期，再比较局部方案，按新关键路径而非固定频率阈值选择：

- 在 late-ALU 到 JALR/写回旁路之间拆分一个局部寄存器，评估分支目标延迟、旁路选择和 CoreMark CRC 的影响；
- 优先研究 Boot SRAM 返回路径的局部 register slice，以及 L1D 命中选择/数据返回的分段。必须量化新增返回周期对 CPI 的代价。
- JALR 目标为 `(rs1 + sign_extend(imm12)) & ~1`，并非 PC+immediate；当前 RTL 已有早期目标寄存器。只能评估 RS1 旁路选择和加法边界，必须保留数据相关、flush 和异常语义。

这些候选可能增加返回延迟、分支气泡或改变异常/旁路语义，必须先做小范围 RTL 仿真，再做完整 P&R。禁止直接重构整条流水线。

最终目标是 `吞吐 ∝ f / CPI`。若 170→180 MHz，周期增长必须低于 5.882% 才有净收益；若 CPI 上升 3%，理想净收益约 `180/170/1.03−1=2.80%`。DDR 频率不变时 CPU 周期数也会变化，因此不能只比较 MHz 或假定 CoreMark/MHz 固定。新增 retire/分支误预测/load-use/issue 空泡统计应绑定当前 Vexii 活动核，重叠 stall 不能直接相加。

## P1：L2 miss 填充与 AXI 传输

### 先补齐真实观测

下一轮 monitor 应在同一个 miss 序号上记录：

`CPU/L1 请求周期、原始 byte offset、L2 line 地址、I/D owner、L2 miss、line AR 握手、R 首拍/末拍、L2 response、CPU 真正恢复周期、AXI RVALID/RREADY、R2 FIFO O_R2_tvalid/I_R2_tready、R2_rdusedw`。

已测 26-cycle miss 分解是行为模型的 `5 + 4 + 14 + 3`，没有真实 DDR PHY/FIFO。生产端到端监视还需记录 DMA 命令接受、仲裁、256-bit DDR 返回、FIFO 写入/读出和 CDC，两端各自时钟及统一仿真时间；不能把 DDR cycles 当成 CPU cycles。26→19 只证明 beat spacing 敏感性。应先用真实 DMA/FIFO RTL 接行为 DDR AXI 从机测控制链，之后才校准物理 DDR；不要为等待 PHY 全仿真而停掉前者。

### 首选候选：两条目 elastic buffer

冻结版 `axi32_dma_axis_adapter` 只有一个 `data_q`，接收 DMA word 后进入 `ST_OUT`，CPU 接收后才返回 `ST_WAIT`。因此理想连续输入也只能两拍输出一个 32-bit beat。应先在 testbench 中建立 2-entry skid/FIFO 模型：

- `dma_tready` 由 FIFO 空间决定，允许 push 和 pop 同周期发生；
- 输出侧保持 AXI `RVALID`、payload、ID、RESP、RLAST，背压时完全稳定；
- 统计 FIFO occupancy、DMA 供数间隔和 CPU 侧实际输出间隔；
- 对 1-cycle、2-cycle、随机气泡和受控 `RREADY` 背压分别回归 CRC。

如果 R2 FIFO 稳定每拍供数，模型目标是把首末 beat 间隔从 14 压到 7 cycles；当前行为 CoreMark 收益约 0.1%。若供数稳定且恰好两拍一次，连续吞吐上限不会改善；若气泡有突发性，缓冲仍可能减少对齐等待，需测量而非一概否定。状态机重构还要覆盖 TLAST 提前/滞后、无效请求、drain、reset 中断和错误响应；不能仅用一个正常 burst 的 CRC 验证。

### 第二候选：取指侧 next-line prefetch

现有 trace 的 330/331 个 next-line 关联中，I→I 各 317 个；关联比例约 90%，但不是可实现 coverage。若只在 demand miss 上触发预取，成功的 A→B 会消除 B miss，原 trace 上 B→C 的触发也会消失；简单把关联数相加会高估收益。

新增时间诊断：从源 miss response 到目标 line 请求，中位提前量只有 **13 cycles**。假定预取在源 response 后发起、固定原 trace 时间戳、耗时 26 cycles，能在目标请求前结束的仅 69/77 个；要求在**下一次任意 demand** 前结束则仅 45/41 个。假定耗时 19 cycles 时后者为 117/112 个。这里未模拟仲裁、有限 buffer、pollution 和 CPU 提前发请求，不能当作预测成功率。

因此先做 fill path，再用周期模型比较 idle-only next-line、prefetch-hit 继续触发及可丢弃的独立 stream buffer。单 outstanding 可以在空闲时串行预取，但已经发出的 burst 仍可能阻塞后来 demand；并非只加第二个 buffer 就能并行。按需求 miss 降幅、prefetch accuracy、late、额外字节数和总周期评价，不能仅看混合 hit rate。

### 第三候选：early restart / critical-word-first

当前 `l2_cache_core` 只在完整 256-bit line response 到达后提交，`l2_line_axi_bridge` 也只在收齐 8 个 32-bit beat 后输出。early restart 是按原顺序收到关键字即可恢复，critical-word-first 则改变传输顺序，两者不能混称。L2 接口已经把地址对齐到 32B line，必须从 L1/CPU 原始请求采集关键字 offset 后才能设计协议。现有算术模型在关键字 offset 均匀、所有等待都暴露的极限下，收益约 0.132%；这不足以支持现在就改协议。

## P2：只有证据充分才增加并行度

容量/way 与 MSHR 解决不同问题，不应共用一组必要条件：容量/way 需要复用距离及 set conflict 证据；MSHR 需要独立请求并行潜力，即使全是 compulsory miss 也可能受益。当前单 outstanding 会抑制实际 MLP，必须观察上游积压或做放宽限制的模型，不能要求在现有 L2 先测出多个在途事务。进入结构研究前应获得：

1. 容量候选：完整参考流、复用距离和 set conflict；仅 miss trace 不足以重建替换行为；
2. MSHR 候选：上游存在独立 miss 潜力，且 L1/桥/DMA 的串行约束有端到端解法；
3. 对齐统计窗口后的 CPU 暴露等待和反事实延迟对照，不将 pending 时间直接等同为可节省时间；
4. 行为模型收益在 CoreMark 长迭代和至少一个数据密集 workload 上稳定。

否则保持当前单 outstanding L2，优先减少 fill latency 和控制路径风险。

## 必须补充的 workload

先增加测量能力再谈 L2 结构：固定 CoreMark 原标准参数做长迭代/分阶段冷暖观察；新增独立 memcpy/stream、随机 pointer-chase、多条独立访问链，以及从小于 L1 到超过 64 KiB L2 的工作集扫描。pointer-chase 测串行延迟，独立链测 MLP，stream 测持续带宽，三者不可混用。再按覆盖空缺选少量 Embench 项目；不为扩充列表运行与现有小热工作集重复的 benchmark。所有非标准改参只列为微基准，不冒充标准 CoreMark 提分。

L2 hit rate 是过滤掉 L1 命中后的局部比例；需同时给 L1 miss、L2 demand miss/千条退休指令和每次 miss 暴露周期。预热可能让绝对 miss 大降，却不保证局部 L2 hit rate 变高。当前 366×21 cycles 约占短仿真 0.396%，只是在固定请求、延迟可加假设下的服务时间预算，不能当物理 DDR 或所有优化的严格性能上限。

资料清单和固定代码版本见[文献复核](d750-l2-fmax-literature.md)，本轮沿用已核实来源，不声称新增论文已全文阅读或外部 artifact 已运行。优先把阅读变成实验：

| 来源 | 本项目可复现问题 |
|---|---|
| [DAC 2019 placement](https://doi.org/10.1145/3316781.3317743) | 固定网表下比较路径局部性/拥塞/时钟 skew；使用 PDS 做器件验证，VTR 仅作方法研究 |
| [AXI 规范](https://developer.arm.com/documentation/ihi0022/latest)、[verilog-axi 固定版本](https://github.com/alexforencich/verilog-axi/tree/516bd5dadc3365b7f9e225d2af8fe0b8d804fe53) | 两条目缓冲同拍进出、背压稳定及边界错误回归；不必迁移整个 SoC |
| [Jouppi ISCA 1990](https://doi.org/10.1145/325096.325162) | 分开评估 stream buffer 与 victim cache；先解决及时性和触发链改变 |
| [Chen/Baer ASPLOS 1992](https://doi.org/10.1145/143365.143486)、[MiCache FPGA 2024](https://doi.org/10.1145/3626202.3637571) | 在独立访问链 workload 上研究非阻塞 cache 的潜力及 FPGA 面积/时序代价；MiCache 对应代码尚未核实 |

只有得到真实 DDR 请求时序后才优先引入 Ramulator；当前无需先迁移 gem5/ChampSim 全平台。开源代码是协议/实验方法参考，不提供 D750 性能保证。

## 决策门槛

| 观察结果 | 下一步 |
|---|---|
| seed9 CPU +138 ps，但目标仍有约 189 ps 算术缺口 | 进入目标周期诊断和 L1D/Boot SRAM 返回路径分析；少量 seed 用于确认可重复性 |
| 175/180 MHz 目标重跑完成 | 按全角 setup/hold、约束覆盖、CPI 和正确性联合选择；不按 170 MHz WNS 外推签核 |
| R2 FIFO 大多数周期 `VALID && READY`，adapter 是唯一瓶颈 | 做 2-entry elastic buffer 行为模型，再决定 RTL |
| R2 FIFO 本身有气泡 | 区分固定供数上限与突发气泡，比较缓冲/供数改动的增量收益 |
| miss 仍几乎全是 unique line，exposed wait < 0.5% | 暂缓容量/way/MSHR/prefetch |
| 重复 line、连续流和 exposed wait 明显增加 | 先做 I-side prefetch 或有限 MSHR 行为模型 |
| CRC/协议不正确或目标时序不满足 | 不进入候选板测；保留失败证据。WNS 较旧值降低但仍通过不必自动否决，应比较净性能 |

本次新增成果是 seed9 的 170 MHz P&R/STA、路径分组及预取时间诊断。完整 DMA/FIFO 端到端仿真、elastic buffer RTL、175/180 MHz 重约束以及新 bitstream 板测均尚未执行。

证据：[seed9](../experiments/d750-baseline-20261019/evidence/pnr_sweep/seed9-map/RESULT.json)、[诊断 JSON](../experiments/d750-baseline-20261019/evidence/breakthrough/RESULT.json)。复现：`D:\Anaconda\python.exe experiments/d750-baseline-20261019/tools/analyze_breakthrough.py --pnr-root A:/PDS-D750-lab-20261019/pnr-sweep --trace-root experiments/d750-baseline-20261019/evidence/axi_fill --output A:/PDS-D750-lab-20261019/breakthrough-recheck.json`。SHA256 清单覆盖归档时原始字节，文本经 Git EOL 转换后应按原始换行核对。
