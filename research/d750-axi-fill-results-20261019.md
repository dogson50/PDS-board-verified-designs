# D750 L2 预热与 AXI 填充实测

本轮已在 ModelSim 2020.4 完成四项 CPU/L1/L2/CoreMark 仿真。冻结的 CPU、L1、L2 RTL 与固件未改动，仅在独立实验副本中将行为 RAM 的 DDR 读返回间隔由 2 cycles/beat 改为 1 cycle/beat。两项基线精确重现发布周期；四项全部通过五组 CRC、`CM_DONE`、burst 长度和 `RLAST` 检查。

这不是 DDR PHY 仿真，也不是生产 RTL 优化成果，更不是 early restart 或 critical-word-first 实现。

## 总周期与填充路径

| 项目 | performance | validation |
|---|---:|---:|
| 原始 2 cycles/beat 总周期 | 1,943,432 | 1,953,134 |
| 连续 1 cycle/beat 总周期 | 1,941,470 | 1,951,044 |
| 减少周期 | 1,962 | 2,090 |
| 总周期降幅 | 0.10096% | 0.10701% |
| L2 hit / miss（两种配置相同） | 106 / 366 | 82 / 366 |
| 每次 L2 hit 延迟（两种配置相同） | 5 cycles | 5 cycles |
| 每次 L2 miss 延迟 | 26 → 19 cycles | 26 → 19 cycles |

逐项比较计时窗口内的 `port/write/address/miss/beats/arlen/arsize`，472 / 448 个请求的顺序和字段完全相同。performance CRC final 为 `fcaf`，validation 为 `c64e`；完整五组 CRC 见 JSON。这是短仿真固件，不能与长时间实板测试的 CRC 或分数混为一谈。

新的 monitor 直接记录时钟上升沿处 VALID && READY 握手，得到所有 366 个读 burst 的同一分解：

| 路径段 | 原始行为 RAM | 连续返回行为 RAM |
|---|---:|---:|
| L2 请求接受 → AXI AR 接受 | 5 | 5 |
| AXI AR 接受 → 首个 R 接受 | 4 | 4 |
| 首个 R 接受 → 末个 R 接受 | 14 | 7 |
| 末个 R 接受 → L2 响应接受 | 3 | 3 |
| 合计 | 26 | 19 |

全部为 `ARLEN=7`、`ARSIZE=2`，8 个 32-bit beat；本次观察到的 R 通道背压为 0。`RVALID`/payload 保持检查虽已加入，但这里没有制造背压，不能据此宣称完成背压、错误响应或 ID 重排的完整协议验证。

名义 L2 等待总量减少 `366×7=2,562` cycles，总程序周期减少较少，说明填充等待变化没有一比一转换为程序周期收益。不能将二者的差值直接命名为某条 CPU stall 信号，因为还有指令重叠、计时边界和流水线调度。`stats_active` 窗口与固件 cycle counter 的起止也不同，报告分别保留两者。

## 缓存预热与地址规律

- 计时前分别记录 256 / 252 个 L2 请求；计时中的 366 条 miss line 没有一条出现在这些前序请求中，计时窗口内也没有重复 miss。
- 两种模式的 miss 均为 **346 次取指、20 次数据访问**，取指占 94.54%。旧 trace 将 I/D 归属混淆，不应继续引用其 port 字段。
- performance 的命中全部为取指，取指请求共 452 次；validation 的取指请求共 428 次。数据请求各 20 次且全 miss。这里只统计进入 L2 的请求，绝不能据此说 CPU 全部数据访问都 miss。
- 连续 miss 中，相邻地址差为 32B 的比例仍为 295/365、289/365，复核了旧 trace 中有效的地址统计。
- L2 请求地址的 byte offset 全部为 0，这是接口传入对齐 line 的结果。CPU 原始关键字位置尚未采集，不能假设它均匀分布，也不能把 offset 0 当作关键字一定在第一拍。

因此，当前低 L2 命中率主要表现为这个小工作负载的首次触达，而非已证实的容量/冲突瓶颈。这里的“预热”指计时前的自然执行过程；尚未做主动预热、逐 CoreMark 算法阶段或更长工作集的对照。

## 优先级及下一步

1. **主线：Fmax 的完整 P&R 与布局对照。** 170→180 MHz 的理论总吞吐空间为 5.88%，但必须通过实际多角 setup/hold，不能将理论比例当作已实现收益。
2. **L2：先确认生产路径的填充效率。** 行为 RAM 的 7 个空拍已显示约 0.1% 的程序周期空间；模块级仿真进一步证明冻结版 `axi32_dma_read_adapter` 的 WAIT/OUT 状态交替本身就以两拍一个 32-bit CPU beat 输出。因此这 7 个间隔不能再视为纯行为 RAM 假设；仍需核对真实 DMA R2 FIFO 是否在每个 WAIT 周期提供数据，以及物理 DDR 返回到适配器的拆分、排队和 `VALID/READY`。
3. **采集 CPU 关键字与真实暴露等待，再建 early-restart 对照。** 当前首拍在 L2 请求后 9 cycles 到达，既有算术估算中的 12 cycles 是保留其它开销的等效响应假设，不是实测首拍时间。端到端 L1/64↔32 适配/整线响应可能阻止 CPU 提前恢复。
4. **暂缓 MSHR、容量/way 与 CPU 流水线改动。** 当前 miss 量和收益不足以支持先付出结构、面积和时序成本。若较大工作集暴露不同瓶颈，再重新排序。

冻结版 `axi32_dma_read_adapter` 的短仿真确认了生产适配器的结构限制：对理想连续 AXIS 32-bit 输入，8 个字在 15 个周期内完成，首个输入握手到末个输入握手间隔为 14 cycles，CPU 输出也按两拍一个 beat 交替。原因是 `ST_WAIT` 接收一个 DMA 字后进入 `ST_OUT`，下一拍 CPU 接收后才回到 `ST_WAIT`；适配器本身因此形成两拍/beat 的吞吐下限。加入受控 `RREADY` 背压后，payload 保持、ID、响应码和 `RLAST` 均通过检查，记录到 5 个背压周期。该测试仍是模块级理想 AXIS 源，尚未覆盖真实 DMA4DDR 控制器的 FIFO 供数间隔，因此下一步应在完整 Dmemory/DMA R2 边界做同样的握手计数。

## 复现与证据

独立输出目录：`A:/PDS-D750-lab-20261019/axi_fill`。仓库归档位于 `experiments/d750-baseline-20261019/evidence/axi_fill`，包括四份 RESULT/INPUTS、CSV、编译与仿真日志，以及文件 SHA256 清单。这些是新增实验记录，不属于历史 verified evidence。

运行前须在新的 `D750_OUTPUT` 下执行已有 `run_baseline.py`，生成并核对冻结输入；脚本拒绝覆盖已有实验目录。

```powershell
$env:D750_OUTPUT = 'A:/PDS-D750-new-lab'
$env:D750_MODELSIM = 'A:/modletech64_2020.4/win64'
D:\Anaconda\python.exe experiments/d750-baseline-20261019/tools/run_baseline.py
D:\Anaconda\python.exe experiments/d750-baseline-20261019/tools/run_axi_fill.py
```

本轮未修改生产 RTL，未配置 FPGA，未写 Flash/SD。
