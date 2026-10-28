# C10 资源归因与下一步策略

更新时间：2026-10-28。当前正式候选保持 CPU 125 MHz、NPU 50 MHz、`ENABLE_NPU=1`、完整 Cache 和完整 graph74。逐项机器可读数据见 `evidence/C10_RESOURCE_INVENTORY_20261028.json`。

当前综合网表为 LUT 107620/159800、LUTRAM 13396/39500、FF 101026/319600、DRM 410/415、APM 569/740。CPU 综合 Fmax 140.5086 MHz、NPU 综合 Fmax 86.3782 MHz；这些只是综合结果，不能代替 P&R/STA。post64 已在第 60 轮保全后停止，仍有 20624 条未布线和 51503 条过用，不能作为布线通过。

存储归因表明，优先级最高的是 `p125_graph74_frontend` 的权重页池和 A-bank，其次是 feature storage、upper-SPPF 和 mirror pool。`MAX_CANDIDATES` 的后处理记录并不是当前 DRM 主因，继续缩小候选深度不是首要路线。

已经完成一次 fresh full74 nominal 回归：74/74 算子 checkpoint、63 个卷积、4 个检测、DDR `AW/B/AR=18404/18404/42172`、校验字节 17555200，CPU 周期 5329519，结果与固定上游输入一致。该结果是 C10 endpoint + shared DMA 行为模型资格，不代表完整 SoC P&R、厂商 DDR、bitstream 或实板资格。

下一轮只做一个结构变量：审计权重页和两个 runtime context 的实际生命周期，在保留 DDR 地址、1R1W 端口、half-write mask、Fence 和完整 graph74 语义的前提下，验证 phase-exclusive B-pool 复用。先定向断言和 full74，再快速综合；没有明显 DRM 余量就不进入完整 P&R。
