# C10 架构级资源重分配决策（2026-10-28）

## 已淘汰的低价值候选

`feature640` 的 fresh graph74 仿真通过了 74/74 算子、63 个卷积、4 个检测和固定 DDR 事务，但 PDS 综合实际为 LUT `116749/159800`、LUTRAM `19417/39500`、DRM `411/415`。综合在 STA 构图阶段出现两次 `Memory alloc failed` 并以 `Program Error Out` 结束，没有可用的完整时序摘要，因此不进入 P&R。它只能作为功能对照，不能宣称释放了 DRM。

`post64` 在第 60 轮仍有 20,624 条未布线和 51,503 条过用网络，且只是候选深度变化，不能作为收敛方案。`MAX_CANDIDATES` 不是当前 DRM 主因，继续围绕它调参的收益低，暂时淘汰。

## 三个候选方案

| 候选 | 结构与理论下界 | 预期收益 | 主要代价/风险 | 最快验证与淘汰条件 |
| --- | --- | --- | --- | --- |
| A：A-bank 4/8-bank 混合映射 | 保留 `32 x 512 x 72` 的逻辑容量（1,179,648 bit，容量下界约 32 个 36K DRM）；把 32 行打包为 4 或 8 个宽字 RAM，分别测试 block_ram 与 lut_ram | LUTRAM 方案有机会释放约 64 个物理 DRM；打包方案也可能改善 bank 级布线 | 9-bit byte enable、部分行写入、同步读和同址 read-first 必须完全等价；LUTRAM 可能增加 LUT/布线和扇出，宽 RAM 可能不被合法推断 | 先跑本目录的随机/同址等价仿真，再跑 4/8-bank × block/LUTRAM 四份独立 PDS 综合。若 LUTRAM 资源、关键路径或控制复杂度明显恶化，立即淘汰；只有 DRM 有实测下降且功能等价才进入整机筛选 |
| B：Tensor/Weight phase-exclusive pool | 按 graph74 的 Fence、Prefetch、两个 Context 建立生命周期表，在不改 DDR 地址和 1R1W 合同的前提下复用不同时段的 B/weight bank | 目标是消除重复常驻页，理论上可节省 10~30 个 DRM，且不改变计算阵列 | 需要证明两个 Context 不重叠、half-write mask 和回读期间不覆盖；错误会造成跨层数据污染 | 先生成生命周期/峰值表，再做地址不变量和 full74 Golden；任一 overlap 或 DDR 事务变化即淘汰 |
| C：计算并行度/存储联合设计空间 | 保留完整 74 算子，比较 1024 products/cycle 与较低并行度的资源、周期和 DDR 流量模型，不立即改阵列 | 可能显著降低 APM/DRM/布线压力，换取 NPU 延迟 | 吞吐下降、DDR 压力上升，容易把结构问题变成性能回退；模型不能替代 RTL/P&R | 先用现有 cycle/DDR 计数建立轻量模型；只有 A/B 均无效时再进入 RTL 单变量实验 |

## 当前决策

排名第一的是 A-bank 4/8-bank 混合映射，因为它能在不改变 graph74 或 DDR 语义的情况下，用最小隔离模块快速测出“DRM 换 LUTRAM 是否真实可行”。本轮只做模块级等价检查和快速综合，不启动整机 P&R。A-bank 通过后再做 B 的生命周期分析；C 仅作为后备，不提前牺牲计算吞吐。

所有结果必须标明模块级或整机级范围。任何模块综合结果都不能替代完整 SoC P&R、多角 STA、bitstream 或实板验收。NPU100 时钟恢复候选仍保持独立，CPU 频率不与 NPU 频率混淆；本轮不 Push、不改 main、不修改冻结 V1 或 CPU175 基线。

## A-bank 实测结果与决策（2026-10-28）

四个同源隔离模块综合均完成，且 4-bank/8-bank、Block RAM/LUTRAM 四种组合的 RTL 合同仿真全部通过：32 行 × 512 深度 × 72 bit、每行 8 个 9-bit lane、一拍同步读、部分 lane 写、同址 read-first。4-bank 与 8-bank 在本器件上的资源结果完全相同。

| 方案 | DRM | LUTRAM | LUT | FF | 模块 Fmax | 综合结论 |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| 4/8-bank Block RAM | 32 | 0 | 0 | 0 | 94.509 MHz | 资源最省，但 100 MHz 端口模型 Setup -0.581 ns |
| 4/8-bank 全 LUTRAM | 0 | 18,432 | 26,644 | 2,304 | 127.877 MHz | 合法推断，但整机投影 LUT/LUTRAM 和布线压力过高，淘汰 |
| 4-bank 2-bank LUTRAM 混合 | 16 | 9,216 | 13,318 | 1,152 | 94.509 MHz | 保留为下一轮整机快速综合候选 |

全 LUTRAM 相对当前整机综合基线约释放 32 DRM，但会把整机 LUT 从约 108.7k 推向约 135.3k，并把 LUTRAM 推向约 31.8k；此前失败布线已在约 131.4k LUT 时严重拥塞，因此不直接替换。半混合方案的粗略投影为 DRM 394、LUT 122.0k、LUTRAM 22.6k、FF 102.0k；这只是算术投影，必须经过完整 graph74、快速整机综合和真实 P&R 才能成立。

## NPU100 恢复审计

NPU100 PLL/FDC 合同已恢复并完成快速综合，但 NPU100→CPU125 Setup WNS `-0.736 ns`、NPU100 同域 Setup WNS `-0.055 ns`，资源仍为 DRM `410/415`。因此 NPU100 不是当前可直接 P&R 的候选，50 MHz 只保留为 Bring-up 对照；详细数值见 `docs/NPU100_CLOCK_RECOVERY_CN.md` 和 `evidence/C10_NPU100_SYNTHESIS_20261028.json`。

机器可读的 A-bank 原始结果、网表哈希和资格边界见 `evidence/C10_ABANK_MAPPING_20261028.json`。本轮没有修改正式 C10 顶层、没有启动整机 P&R，也没有生成 bitstream 或改变实板资格。
