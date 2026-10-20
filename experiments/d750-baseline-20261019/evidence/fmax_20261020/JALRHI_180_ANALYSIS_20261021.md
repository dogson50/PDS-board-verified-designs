# D750 v0.4 JALR 高半字路径实验（2026-10-21）

EQ8 的真实 P&R 最差 CPU 路径落在 `lane0 writeback/late add -> lane1 JALR target -> d2el_jalrbad_chunks_1[1]`。本候选保留原 32 位 `d2el_jalr_target_q_1` 状态和完整目标地址，只把高半字误预测判定改为：低 16 位加法产生 17 位进位，再由高 16 位加法消费该进位。这样不改变 ISA、流水线时序或 JALR 目标寄存器，只给综合器一个可局部放置的高半字锥形。

ModelSim `vlog` 编译、performance 和 validation 回归均通过，并与 EQ8 基线 exact match：performance 为 `1,943,432` cycles、L2 `106/366`；validation 为 `1,953,134` cycles、L2 `82/366`；CRC 五项全部一致。该回归使用行为 AXI DDR 模型，不含物理 DDR PHY。

另外用 200,000 组确定性随机 32 位源操作数和 12 位有符号立即数对比原 32 位加法与分段 16+16 加法，结果全部一致。

本轮尚未运行 PDS 综合/P&R：当前会话找不到 `D:\pango\PDS_2025.2-ads\bin\pds_shell.exe`，因此没有综合 Fmax、STA、bitstream 或实板结论。候选只有在 PDS 多角 STA 重新完成后才可进入下一步；180 MHz 仍未宣称通过。

下一步应在 PDS 工具恢复后先做综合网表筛选，检查 `d2el_jalr_hi_sum_fast_1` 是否真正脱离原全宽目标加法器，再对通过综合的候选运行完整 P&R。若关键路径仍是跨 lane 旁路布线，应转向局部旁路复制或受控流水化，而不是继续堆叠等值比较树。
