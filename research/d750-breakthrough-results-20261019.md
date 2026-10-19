# D750 v0.4 突破分析阶段结果（2026-10-19）

本记录只描述 `feat/d750-l2-fmax` 上的独立实验。没有修改 `main`、v0.5、历史 verified bitstream/evidence，也没有生成可用于共享板卡的 180 MHz 生产 bitstream。

## 当前 Fmax 结论

170 MHz seed9 的完整 P&R/多角 STA 已通过既有约束，SoC slow setup 余量为 **+0.138 ns**，最小 hold 为 **+0.055 ns**（全局最小 hold 约 +0.020 ns，位于 DDR 跨时钟路径）。这说明 seed9 是有效的布局种子，但不能从 170 MHz 余量直接外推 180 MHz。

把 generated clock 诊断约束改为 180 MHz 后，完整流程仍能完成综合、布局、布线、hold 修复、STA 和诊断 bitstream 生成，但结果为约束失败：

| 项目 | 结果 |
|---|---:|
| 目标周期 | 5.5556 ns |
| 估计频率 | 161.0435 MHz |
| slow setup WNS/TNS | **−0.327 ns / −14.897 ns** |
| setup failing endpoints | 208 / 76359 |
| slow hold WNS | +0.050 ns |
| 诊断 bitstream SHA256 | `654cedec2f6e9409b544a5d94d0cda7d2e65abd54fc03db15be74a9c62ce736f` |

180 MHz 最差路径是 SD 接收状态逻辑的半周期路径，数据到达 10.649 ns、所需 10.322 ns，route 占数据延迟约 74.6%。CPU 内部最差样本约 **−0.253 ns**，落在 late ALU/RS1/JALR carry/compare 路径；另有 L1D RAM 返回、寄存器文件和 Boot SRAM/L2 bridge 路径接近目标周期。因而 Fmax 的第一突破点是物理路径和时钟 skew/拥塞，不能先做大范围流水线重构。

## 当前 L2 与 R2 结论

CoreMark 小工作集的 L2 统计仍为：performance **106/366 = 22.4576%**，validation **82/366 = 18.3036%**。366 次 miss 全部对应不同的 32-byte line，其中 346 次来自取指、20 次来自数据；当前窗口没有重复 miss。hit latency 为 5 cycles，miss latency 为 26 cycles。因此命中率本身暂时不能证明容量、way 或 set conflict 是瓶颈。

已有 AXI 行为模型将 DDR 32-bit beat 间隔从 2 cycles 改为 1 cycle，CRC、协议和请求数均保持一致，CoreMark 周期只减少：

| 模式 | 基线周期 | beat=1 周期 | 减少 | 相对减少 |
|---|---:|---:|---:|---:|
| performance | 1,943,432 | 1,941,470 | 1,962 | 0.1010% |
| validation | 1,953,134 | 1,951,044 | 2,090 | 0.1070% |

这证明当前固定 CoreMark 窗口对 fill beat pacing 不敏感，尚不足以支持立即修改生产 adapter。

新增的 2-entry elastic-buffer 周期模型覆盖了 `RVALID/RREADY` 背压、payload/ID/RESP/RLAST 稳定性、气泡和 366 个八拍 burst。测量形状（无气泡、无背压）下没有收益；在独立的 10% source bubble + 20% consumer stall 压力模型下，elastic2 比直通模型分别减少 715 cycles（beat 间隔 2）和 513 cycles（beat 间隔 1），三个场景 CRC 都为 `1658080c`。这些数字是协议级行为模型结果，不能当作物理 DDR 或 CoreMark 加速结论。

## 优先级与下一轮实验

1. **P0：Fmax 物理收敛。** 先做 target175 对照和少量 seed/placement-decongestion sweep；按路径族统计 SD 半周期、late-ALU/JALR、L1D return、Boot SRAM/L2 bridge 的 WNS、route 占比和 skew。只有完整 setup/hold/CDC 通过后，才评估局部 register slice 或旁路改动。
2. **P1：R2 端到端观测。** 在同一 miss 序号记录 `O_R2_tvalid`、`I_R2_tready`、`R2_rdusedw`、adapter 输入/输出握手、AXI AR/首个 R/最后一个 R、L2 response 和 CPU 恢复周期，区分真实 FIFO 供数、背压和 CPU 暴露等待。
3. **P2：小范围 L2 fill 优化。** 若 P1 证明等待确实由供数气泡造成，再以 2-entry elastic buffer 为第一 RTL 候选；随后才评估 critical-word-first/early restart。next-line prefetch 需要单独测量污染、准确率、发起时机和 arbitration，不能从约 90% 地址相邻率直接宣称收益。
4. **暂缓：** 扩大 L2、增加 way、引入 MSHR 或重构 CPU 流水线。当前 unique miss 和低 exposed wait 证据不足以支持这些高风险改动。

复现入口：

- 180 MHz 诊断：`evidence/pnr_target/target180-seed9/RESULT.json`
- 2-entry 模型：`evidence/axi_fill/elastic_model/RESULT.json`
- 模型脚本：`experiments/d750-baseline-20261019/tools/model_r2_elastic.py`
- 既有路径/next-line 分析：`research/d750-breakthrough-plan-20261019.md`
