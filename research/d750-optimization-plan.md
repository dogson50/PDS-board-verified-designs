# D750 v0.4 下一轮优化顺序与研究计划

更新：本文件保留早期计划；以[最新突破计划](d750-breakthrough-plan-20261019.md)为当前优先顺序。seed9 CPU setup 已达 +138 ps，且新增预取及时性诊断。以下早期 1%/20 ps 门槛是当时的筛选建议，不作为当前候选的绝对验收规则；应按目标时序、净性能和正确性联合评估。

本文件只安排分析和可回归实验，不修改历史 verified bitstream、证据或 v0.5 工程。所有 RTL 变更继续限定在 `feat/d750-l2-fmax`，并且必须通过 ModelSim CRC、PDS 全流程和实板复测后才能宣称结果。

## 优先级

### P0：两条无 RTL 研究线并行

**Fmax 线（主线）**

- 在冻结 D750 RTL 上做受控的 seed、placement strategy、congestion/route optimization 对照，至少保存每次的工具版本、约束、seed、WNS/TNS、关键路径、logic/route delay 和资源利用率。
- 当前物理结果：seed5 + `plc_decongestion=1` 的 CPU setup 为 +10 ps；seed7 + `plc_decongestion=1` 提升到 +45 ps；seed5 + `plc_decongestion=0` 降至 +3 ps。三者 hold 均为 +21 ps，说明本轮应保留 decongestion 与 seed7 组合继续研究。
- 重点观察 `late adder → 写回旁路 → RS1/JALR target` 路径，同时记录 SD、除法旁路、移位 partial 和 DDR PHY 跨时钟的最差 setup/hold。
- 当前需要从 170 MHz 到 180 MHz 缩短约 0.3168 ns；如果物理优化不能稳定追回至少 0.10–0.15 ns，再评估局部旁路重构或在 late-ALU/JALR 之间加流水级。没有完整 synth/place/route/STA 和板测，不报告“180 MHz 成功”。

**L2 线（低风险证据线）**

- 保持现有 RTL，只在 testbench 增加事件 trace：`cycle, port(I/D), line_addr, set, tag, hit/miss, request_to_response, AR handshake, first R, last R, critical-word offset`。
- 将统计窗口拆成 cold/warm-up、steady-state 和 CoreMark 各阶段；同时记录 unique line、reuse distance、相邻 line 比例、set occupancy、dirty eviction、AXI 背压、I/D 等待及 outstanding 数。
- 当前 366 次 miss 全部是不同 32B line，不能据此推断“容量不够”；必须通过更长迭代和扩大数据集观察重复 line 后，才讨论 prefetch 或 way/容量。

### P1：优先验证 L2 miss 填充和 AXI 效率

只有 P0 trace 显示 miss 等待确实暴露给 CPU，才按以下顺序做行为模型对照：

1. **基线**：整线 8 beat、单 outstanding、等待完整 line 后响应。
2. **AXI 传输效率**：先对照行为 RAM 的 2-cycle/beat 与连续 1-cycle/beat，量化首拍、传输、提交各段开销；随后核对生产路径的 32-bit burst 与 DDR 256-bit 接口之间的打包、拆分和背压。行为 RAM 的气泡不等于真实 DDR 的气泡。
3. **early restart / critical-word-first**：前者保持顺序传输，关键字到达即恢复；后者改变传输起点或顺序，优先返回关键字，不能混称。两者都需要端到端处理 L2 整线接口、64/32-bit 适配和 L1 的响应语义，不能只改 `RREADY`。L2 收到的对齐 line 地址不代表 CPU 原始关键字 offset。
4. **有限并行度**：有实际未隐藏等待和并发请求证据后，再评估 2 个 MSHR 或 request queue，测量 BRAM、LUT、route delay 和 AXI ID/响应重排成本。

L2 候选只有在以下条件同时满足时进入 RTL：CoreMark 周期改善达到 1% 以上或在长 workload 上有稳定收益；CRC、L1/L2 计数和 AXI 协议全部通过；PDS 时序没有让 CPU WNS 恶化超过 20 ps；资源和功耗在板卡预算内。

### P2：必要时再做 CPU 流水线改动

如果 P1 证明 memory-side 优化收益低于 1%，保持 L2 结构冻结。只有 P&R 证据表明 180 MHz 的收益超过布局优化可达范围，才设计局部 retiming；先比较旁路选择器、JALR 目标计算和 late adder 的分割方案，禁止无证据的大范围流水线重构。

## 为什么 Fmax 排在 L2 结构改动前

- 170→180 MHz 的理论总吞吐增益约为 5.882%；在每周期效率不变的假设下，总 CoreMark 约从 909.72 到 963.23，归一化 CoreMark/MHz 仍为 5.351274493。频率增加不能直接改善 CoreMark/MHz，实际 DDR/CPU 频率比例和流水线代价仍需复测。
- 当前窗口即使把 366 次 miss 的 21-cycle hit/miss 差全部消除，理论上限也只有 `366×21 / 1,943,432 ≈ 0.396%`，而且已有 DDR 敏感性实验证明其中相当部分与 CPU 工作重叠。
- AXI/DMA 模块级证据显示冻结版 `axi32_dma_read_adapter` 的 WAIT/OUT 交替本身形成两拍/32-bit beat 吞吐下限；行为 RAM 的 2-cycle/beat 对照与该结构一致，但仍需完整 DMA4DDR R2 FIFO 供数 trace 才能量化真实 DDR 端的贡献。
- L2 busy 约占统计窗口 0.517%，I/D pending 也必须和 CPU 真正 exposed stall 区分；因此低命中率本身不是扩大 L2 的充分理由。

## 下一轮实验的固定输出

每个实验目录必须包含：

1. `inputs.json`、RTL/firmware/工具哈希和完整命令行；
2. 原始 trace 与汇总 JSON，明确 cold/warm、I/D、hit/miss、AXI beat 和等待周期定义；
3. CoreMark 五项 CRC、总周期、L1/L2/DDR 计数；
4. PDS synth/place/route/STA 报告及关键路径截图或文本；
5. 若使用板卡，注明共享锁、易失配置、bitstream SHA256、CPU 频率、运行时间及恢复状态。

## 判定门槛

| 结果 | 决策 |
|---|---|
| P&R seed/布局稳定追回 ≥0.10 ns | 先固化物理约束/策略，再重复全 STA 和实板验证。 |
| P&R 只能追回 <0.05 ns | 研究局部旁路/retiming，仍不宣称 180 MHz。 |
| L2 trace 显示大多数 miss 非重复且 exposed wait <0.5% | 暂缓容量/way/prefetch，保持基线。 |
| L2 trace 显示连续线、较高 reuse 或明显 AXI 背压 | 先做 critical-word-first / fill buffer 的行为模型。 |
| 任一候选破坏 CRC、AXI 协议或 WNS | 立即回退，不进入实板。 |
