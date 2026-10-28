# C10 Tensor/Weight 生命周期与 Bank 复用审计（2026-10-28）

本表直接按 `p125_graph74_frontend.sv` 的正式 RTL 常量和 Fence/相位检查建立。它描述当前实现的真实语义，不把容量下界或静态推测当成资源实测。

| 生命周期阶段 | 当前存储所有者 | 同时存活/端口合同 | 已有保护 |
| --- | --- | --- | --- |
| Reset/SPPF 初始化 | A upper pool 与 bias | A 行只由初始化/上层路径写入 | `upper_phase`、复位同步 |
| Context 权重预取 | B pages 0–4，必要时 pages 5–8 | 两个 Context 各自 1R1W；half-write mask 保留 | `weight_wa/weight_ra`、owner 选择 |
| Packet phase | B pages 5–8 的四个 packet queue | 四个独立 1R1W queue；权重访问必须避开 packet 页 | `packet_phase`，仿真 `$fatal` 检查 |
| Generic weight phase | 同一 B pool 的 offset 0/4608 | 完成的 Context 释放后由 generic slot 复用 | `generic_weight_phase/slot` |
| 双 Context 并发 | A context0 `[0,32)`、context1 `[32,96)`；B1 从 `1024` 起 | 两个执行 Context 的 stripe/weight 不得越界或重叠 | `a_collision`、`weight_collision` |

当前 B-pool 由 `PAGES=9`、`B1_BASE=1024`、`POOL_WORDS=9216` 构成。pages 0–3 已经以两组 `2048 x 256` RAM 配对；page 4 是 weight-only；pages 5–8 在 packet phase 承担队列、其余相位可被 weight 使用。这说明相位复用已经存在，不能把“把 packet 页改成可复用”重复宣传成新收益。

## 可验证的后续假设

1. **P4/P5 深度合并**：把 page 4 与一个 packet page 组合成 `2048 x 256` 物理 Bank，使用相位位选择地址，只有在 Fence 保证两者不会同周期访问时才允许共享 1R1W 端口。容量下界从两个独立 page 的约 16 个 36K DRM 降到约 15 个，理论收益最多 1 DRM；代价是页选择 mux、地址 remap 和 packet/weight CDC 反压验证。任一 full74 DDR 事务、half-write、queue 顺序或时序变化即淘汰。
2. **P4–P8 五页深度打包**：把五个 `1024 x 256` page 作为一个 `5120 x 256` 物理池，保留页号作为高地址，并在 packet phase 与 weight phase 间复用。容量下界约 36 个 36K DRM，相比五个独立 page 的约 40 个有最多 4 DRM 的理论空间；非二次幂深度会增加译码、端口仲裁和布线压力，只有在 PDS 真实映射显示收益时才值得继续。

这两个方案都不改变 DDR 地址、74 个算子或输出语义；当前尚未修改 RTL，也没有 Golden/PDS 证据。下一步顺序固定为：静态地址不变量 → 定向 B-pool 仿真 → fresh full74 nominal → 快速整机综合。任一阶段出现生命周期重叠、DDR 事务变化、功能校验差异或资源/关键路径恶化，立即淘汰，不进入完整 P&R。
