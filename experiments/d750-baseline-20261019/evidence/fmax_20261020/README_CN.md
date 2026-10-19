# D750 v0.4 Fmax 实验归档（2026-10-20）

本目录保存 `feat/d750-l2-fmax` 的独立候选证据。所有结果均来自 PDS 2025.2 的真实 placement、route、route_optimize 和多角 STA；没有新增 false path 或 multicycle path。`estimated_mhz` 是共享 `soc_clk_170` setup 报告换算值，不能单独当作 CPU 独立 Fmax，也不能替代 bitstream 和实板验证。

## 已完成的真实实现

| 候选 | 目标时钟 | setup WNS | setup 估算频率 | 全约束 | 判断 |
|---|---:|---:|---:|---|---|
| `seed4-map` | 170 MHz | +181 ps | 175.3973 MHz | PASS | 当前 170 MHz 物理最佳；优势主要来自 seed/布局 |
| `seed8-map` | 170 MHz | +179 ps | 175.3358 MHz | FAIL（DDR setup −1 ps） | 不能作为部署候选 |
| `seed9-lut6d` | 170 MHz | +146 ps | 174.3271 MHz | PASS | 170 MHz 候选；含 `logic_optimize_lut6d` |
| `target175-correct-seed9` | 175 MHz | −184 ps | 169.5405 MHz | FAIL | 175 MHz 诊断失败 |
| `target175-f128-lut6d-v2` | 175 MHz | −153 ps | 170.4363 MHz | FAIL | 相对 fanout64 对照追回 31 ps，仍失败 |
| `target175-f128-seed4` | 175 MHz | −219 ps | 168.5404 MHz | FAIL | 同一映射下 seed4 不适合 175 MHz |
| `target175-f128-seed8` | 175 MHz | −26 ps | 174.2073 MHz | FAIL | 当前最佳 175 MHz 诊断；同一映射、seed8、decongestion=1 |
| `target175-f128-seed9-lut6d` | 175 MHz | −243 ps | 167.8613 MHz | FAIL | seed9 加 LUT6D 反而恶化 |
| `target175-f128-seed8-decon0` | 175 MHz | −70 ps | 172.8821 MHz | FAIL | decongestion=0 使 seed8 恶化 |
| `target175-f128-seed7-decon0` | 175 MHz | −66 ps | 173.0017 MHz | FAIL | decongestion=0 对 seed7 也未通过 |
| `target175-f128-seed10` | 175 MHz | −95 ps | 172.1381 MHz | FAIL | seed10 未超过 seed8 |
| `target175-f128-seed11` | 175 MHz | −421 ps | 162.9910 MHz | FAIL | seed11 明显恶化 |
| `target175-jalr-region` | 175 MHz | −321 ps | 165.6918 MHz | FAIL | 局部区域锁定使结果恶化，已止损 |
| `target175-seed9` | 182.2917 MHz | −483 ps | 167.5385 MHz | FAIL | 旧比例错误的失败诊断，不能算 175 MHz |

`seed4-map` 报告 SHA256 为 `9d09cb52028af7fb41fd2fc1f3faa6d0ef4d2a1cd02d9899766d48418767a56d`；`target175-f128-seed4` 报告 SHA256 为 `9c8b1cc8afeb1d4230ff7e9caf129ad8ba4b71cccbc16023b98fb9f715503267`。每个候选目录中的 `RESULT.json`、`timing.rtr.gz`、P&R 日志和 `SHA256.json` 可独立复核。

PDS 的 `RefinePlacement Iteration` 合法范围是 10–50；尝试 100 在启动阶段被工具拒绝，没有产生实现结果。

## 综合快速筛选

本轮在完整 P&R 前并行跑了两个隔离 generated-RTL 候选，均以 fanout128、seed4、LUT6D 选项为共同基线：

| 候选 | 综合 setup WNS | 综合估算 Fmax | LUT | FF | 结论 |
|---|---:|---:|---:|---:|---|
| `rtl-jalr-csel-synth` | −285 ps | 162.1437 MHz | 24978 | 28675 | 比 fanout128 基线 167.1023 MHz 更差，止损 |
| `rtl-load-dup-synth` | −102 ps | 167.1023 MHz | 24906 | 29060 | 报告 SHA 与基线完全一致，复制寄存器被综合吸收 |
| `rtl-load-dup-keep-synth` | −102 ps | 167.1023 MHz | 24906 | 29060 | 加 `keep` 后仍与基线逐字一致，继续止损 |

JALR 8/24 位 carry-select 需要更多逻辑且没有综合收益；load 数据同边沿复制没有改变网表。两者都没有进入完整 P&R。

## 关键路径解释

175 MHz fanout128/LUT6D 路径从 `d2el_cache_data_q` 经 L1D load 返回、写回/旁路、RS1 选择到 `d2el_jalr_target_q`，12 级逻辑，logic 约 2.301 ns、route 约 3.000 ns。最大单段路由约 1.026 ns，说明当前主要问题是 load-to-JALR 旁路的物理距离和拥塞，单纯改写加法器不足以追回 317 ps 的 170→180 MHz 周期差。

## 结论与下一步

当前没有 175 MHz、180 MHz 或更高频率的通过候选，也没有为失败诊断 bitstream 上板。下一步先完成正在运行的同一映射 seed sweep；若没有通过，优先研究旁路网络的物理复制/局部化和 load 返回寄存器边界，再做带功能回归的 RTL 流水线改动。L2 统计和 CoreMark 本轮未变化，仍以基线 performance 22.45763%、validation 18.30357% 为准。
