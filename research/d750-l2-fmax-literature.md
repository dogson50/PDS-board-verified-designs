# D750 L2 / Fmax 文献与可复现实验资料

检索日期：2026-10-19。来源按“同行评审论文/标准”“可复现模拟器或 RTL”“工程参考”分级。论文只用于提出可检验机制，不能替代 D750 自己的 RTL、ModelSim、PDS STA 和实板证据。

本轮通过 Crossref/DOI 元数据复核下表 11 个 DOI，修正了作者与会议/期刊归属。元数据核对不等于读完论文或复现其代码；右列为拟采用的方法，不声称所有来源都已经验证了 D750 的具体优化。

## 与 L2 miss、填充和访存并行度直接相关的论文

| 来源 | 类型与链接 | 对 D750 的可用结论 | 复现路径 |
|---|---|---|---|
| Kroft, *Lockup-free instruction fetch/prefetch cache organization* | ISCA 经典论文的 1998 精选重印版，ACM DOI [10.1145/285930.285979](https://doi.org/10.1145/285930.285979) | 以 miss status 保存未完成 miss，使缓存和流水线在 miss 期间继续工作；对应 D750 是否需要 MSHR/多 outstanding 的理论依据。 | 先用 trace 估算同时未完成 miss 数，再决定是否值得引入结构状态。 |
| Chen and Baer, *Reducing memory latency via non-blocking and prefetching caches* | ASPLOS 1992，ACM DOI [10.1145/143365.143486](https://doi.org/10.1145/143365.143486) | 非阻塞 cache 的收益取决于 memory-level parallelism（MLP），不是单看 miss rate；适合解释 D750 L2 miss 很多但 CPU 周期增幅有限。 | 用每个 miss 的开始/返回周期计算 overlap、exposed wait 和 MLP。 |
| Jouppi, *Improving direct-mapped cache performance by addition of a small fully-associative cache and prefetch buffers* | ISCA 1990，ACM 检索入口 [10.1145/325096.325162](https://doi.org/10.1145/325096.325162) | victim cache、prefetch buffer 主要针对冲突/短期复用；D750 当前窗口 366 次 miss 对应 366 条不同 line，不能先假定扩大 way 或 victim cache 有收益。 | 先求 line reuse distance、set conflict 和相邻 line 比例。 |
| Sahuquillo et al., *Impact of reducing miss write latencies in multiprocessors with two level cache* | EUROMICRO，IEEE DOI [10.1109/EURMIC.1998.711822](https://doi.org/10.1109/EURMIC.1998.711822) | 对比 early restart、critical-word-first 等降低 miss 暴露延迟的方法；D750 目前必须等待 8 beat 完整返回，属于可验证方向。 | 先在行为模型中记录 critical word offset，再做 early-restart 对照，保持 CRC 不变。 |
| Xu et al., *MiCache: An MSHR-inclusive Non-blocking Cache Design for FPGAs* | FPGA'24，ACM DOI [10.1145/3626202.3637571](https://doi.org/10.1145/3626202.3637571) | 直接讨论 FPGA 上 MSHR-inclusive non-blocking cache 的面积、时序和吞吐权衡；比直接搬用 ASIC cache 方案更接近 D750。 | 只作为第二阶段结构改动参考；先量化 MSHR 数量与 BRAM/route 代价。 |
| Aasaraai and Moshovos, *NCOR: An FPGA-Friendly Nonblocking Data Cache for Soft Processors with Runahead Execution* | IJRC，DOI [10.1155/2012/915178](https://doi.org/10.1155/2012/915178) | 展示软核上非阻塞 cache、runahead 和 FPGA 资源之间的折中；用于评估 D750 是否能通过有限并行度隐藏 DDR 等待。 | 只复现其测量方法，不直接移植架构。 |
| Bakhshalipour et al., *A Survey on Recent Hardware Data Prefetching Approaches with an Emphasis on Servers* | arXiv [2009.00715](https://arxiv.org/abs/2009.00715) | 用准确率、覆盖率、污染率和带宽开销评价 prefetch；“miss 率低/高”本身不足以证明预取值得做。 | 为 D750 trace 增加 prefetched、used、late、pollution 四类计数。 |
| ARM, *AMBA AXI and ACE Protocol Specification* | AXI4 官方规范，[IHI0022](https://developer.arm.com/documentation/ihi0022/latest) | AXI burst、VALID/READY、outstanding ID 和响应保持规则；用于检查 line burst、背压和多个 ID 的合法性。 | 任何 AXI 改动都必须保持 burst 边界、`RLAST`、ID 和 back-pressure 回归。 |

## 内存和 FPGA 时序研究的参考

| 来源 | 类型与链接 | 用途 |
|---|---|---|
| Binkert et al., *The gem5 simulator* | ACM SIGARCH Computer Architecture News，DOI [10.1145/2024716.2024718](https://doi.org/10.1145/2024716.2024718)；代码 [gem5/gem5](https://github.com/gem5/gem5) | 可配置 cache、prefetch、队列和 CPU 模型；适合做较长 workload 的机制对照。 |
| Kim et al., *Ramulator: A Fast and Extensible DRAM Simulator* | IEEE CAL，DOI [10.1109/LCA.2015.2414456](https://doi.org/10.1109/LCA.2015.2414456)；代码 [CMU-SAFARI/ramulator](https://github.com/CMU-SAFARI/ramulator) | 快速比较 DDR 行缓冲、调度和不同延迟；适合把 D750 的 AXI trace 转成 DRAM 请求流。 |
| Luo et al., *Ramulator 2.0* | IEEE CAL，DOI [10.1109/LCA.2023.3333759](https://doi.org/10.1109/LCA.2023.3333759)；代码 [CMU-SAFARI/ramulator2](https://github.com/CMU-SAFARI/ramulator2) | 模块化 memory-system 建模；用于多 outstanding、读写调度的敏感性分析。 |
| Li et al., *DRAMsim3: A Cycle-Accurate, Thermal-Capable DRAM Simulator* | IEEE CAL，DOI [10.1109/LCA.2020.2973991](https://doi.org/10.1109/LCA.2020.2973991)；代码 [umd-memsys/DRAMsim3](https://github.com/umd-memsys/DRAMsim3) | 独立验证 DDR 延迟和带宽假设，避免把简单行为模型的结果误认为 PHY 实际结果。 |
| ChampSim | 可复现 trace simulator，代码 [ChampSim/ChampSim](https://github.com/ChampSim/ChampSim) | 快速扫 prefetch、replacement、MSHR 和 queue 参数；适合筛选方向，最终仍需回到 D750 RTL。 |
| *A Flat Timing-Driven Placement Flow for Modern FPGAs* | DAC 2019，ACM DOI [10.1145/3316781.3317743](https://doi.org/10.1145/3316781.3317743) | 支持“先做 placement/congestion/route 优化，再决定是否改流水线”的 Fmax 顺序。 |
| VTR | FPGA CAD 开源框架，[verilog-to-routing/vtr-verilog-to-routing](https://github.com/verilog-to-routing/vtr-verilog-to-routing) | 用公开 CAD flow 研究布局、拥塞和 timing-driven placement；不能替代 PDS，但可用于解释物理优化机制。 |

## 直接可复现的 RTL / AXI 参考实现

- [alexforencich/verilog-axi](https://github.com/alexforencich/verilog-axi)：MIT 许可的 AXI interconnect、FIFO、register slice 和 burst 组件，适合验证 VALID/READY 与 outstanding 设计。
- [enjoy-digital/litex](https://github.com/enjoy-digital/litex)：包含多种 FPGA SoC 总线和 cache 集成实例，可参考低资源实现的流水和 CDC 边界。
- [chipsalliance/rocket-chip](https://github.com/chipsalliance/rocket-chip)：RISC-V cache、TileLink/AXI 适配和参数化队列的工程参考。
- [ucb-bar/chipyard](https://github.com/ucb-bar/chipyard)：可组合 Rocket/BOOM 和 memory-system 的实验框架，适合长 workload 及一致性以外的结构性对照。

## 本轮核实的代码版本与复现成本

通过 GitHub API 核实仓库、许可证元数据和 commit，并获取对应版本 README。**仅完成资料核实，没有声称已构建或运行这些外部项目。** 原始元数据保存在 `research/evidence-20261019/`。下列版本是本次检索时的代码快照，不自动等于论文 artifact 的版本。

| 优先级 | 固定代码快照 | 复现范围与限制 |
|---|---|---|
| 最高 | 本仓库 `run_axi_fill.py` | 已在现有 ModelSim 完成四项对照，直接使用 D750 冻结 RTL 和 CRC；比迁移到新模拟器更快获得可信结论。 |
| 次高 | [verilog-axi / 516bd5d](https://github.com/alexforencich/verilog-axi/tree/516bd5dadc3365b7f9e225d2af8fe0b8d804fe53) | MIT；README 明确提供 cocotb、cocotbext-axi、cocotb-test/pytest 与 Icarus 测试流程。适合借鉴 burst/backpressure 回归。该仓库已声明由 `fpganinja/taxi` 接替维护；新项目的许可证须另查，不能沿用旧项目 MIT 假设。 |
| 后续 | [Ramulator / c6c7a5d](https://github.com/CMU-SAFARI/ramulator2/tree/c6c7a5de0cef35935d6fad7369e6271406798865) | MIT；当前 README 已为 2.1，使用 CMake 构建，并非论文 2.0 代码的原样复现。适合在得到真实 AXI/DDR 请求流后比较行缓冲与调度，不宜先拿默认 CPU 模型替换 D750。 |
| 后续 | [ChampSim / 410cee6](https://github.com/ChampSim/ChampSim/tree/410cee62d9c429c043ea611325ce00e6c303be2a) | Apache-2.0；适合扩大工作集后的 cache/prefetch 对照，需要匹配 trace 格式和 warm-up/measurement 定义。当前 366 条首次触达 line 不值得先迁移整个框架。 |
| 方法研究 | [VTR / 85b93c8](https://github.com/verilog-to-routing/vtr-verilog-to-routing/tree/85b93c84905489884eafeaadfa266b89ae9b6442) | README 说明主体 MIT、ABC 使用独立宽松许可；可研究 placement/QoR 方法，但没有本板 Pango 器件的等价模型，不能把 VTR Fmax 当作 PDS 签核结果。 |

当前最有价值的文献顺序是：DAC placement 方法与 PDS 路径对照 → AXI 规范及可运行协议测试 → ASPLOS 非阻塞/预取机制 → FPGA MiCache。MiCache 的论文出处已核实，尚未核实与论文对应的公开代码 artifact；不将“有论文”写成“代码已复现”。

这些项目的版本、配置和工具链必须固定后再比较；GitHub star 数不是性能证据。D750 本轮只引用接口和实验方法，不把外部项目的 benchmark 数字移植成 D750 结论。

## 对 D750 的证据映射

1. 当前 D750 64 KiB、2-way、32B line 的 miss 窗口内没有重复 line，故扩大容量/way/victim cache 暂不排在前面。
2. `l2_line_axi_bridge.v` 固定 `ARLEN=7`、`ARSIZE=2`、INCR；`l2_cache_core.v` 通过单一 line request/response 状态机等待整条 256-bit line，符合“单 outstanding、整线返回”的结构描述。
3. D750 performance/validation 的 miss latency 都为 26 cycles、hit latency 都为 5 cycles；增加 DDR 首拍 10 cycles 只使总周期增加 0.14829%/0.15140%，说明存在明显 overlap，不能把 366 次 miss 全部乘以 21 cycles 当成可实现收益。
4. Fmax 最差 CPU setup 余量约 10 ps，关键路径 route 延迟约占 61.8%；因此先做布局/拥塞/route 对照，和上述 L2 trace 采集并行推进。
