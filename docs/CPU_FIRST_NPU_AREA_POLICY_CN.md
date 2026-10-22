# v0.6 CPU 性能恢复参考策略（阶段二；阶段一 SoC 功能优先）

更新时间：2026-10-22
**阶段状态：本文件保留为第二阶段恢复 175 MHz CPU / 5.35 CoreMark/MHz 的性能参考。用户最新明确要求是先完成可上板、能工作的完整 SoC，可以阶段性降低 CPU/NPU 频率、并行度、吞吐与必要缓存参数。当前优先执行 `docs/SOC_FIRST_BRINGUP_POLICY_CN.md` 和 `docs/ACTIVE_GOAL_CN.md`。本文件任何“禁止降频/CPU 降配”的旧表述均不得阻碍第一阶段功能候选。**
适用范围：`A:\PDS-D750-175-camera-touch` 的 `feat/d750-175-camera-touch-integration`。

## 核心决策（最高优先级）

**性能恢复阶段优先争取 D750 CPU 独立已验证的 175 MHz、CoreMark/MHz 约 5.351276755；但当前第一阶段优先保证 NPU=1 完整 SoC 的合法 P&R、实板 Boot、NPU 实算、视频 HDMI 人脸画框。阶段一可暂降低 CPU/NPU 性能并记录指标，不得把历史 CPU 指标当作整机成绩。**

- 175 MHz 与约 5.35 CoreMark/MHz 是已验证的独立 CPU **基线/整机验收目标**，不是当前 v0.6 整机已通过的性能。最终整机仍须同一 RTL/PLL/FDC/bitstream 实测并重新跑 CoreMark（含 CRC、编译选项、CoreMark/s、CoreMark/MHz）。
- **阶段一允许可回退的 CPU L1/L2 Cache 容量/路数参数实验及较低 CPU 频率，以尽快实现可运行的完整 SoC**；必须保持 ISA、Boot、软件兼容、DDR/NPU/视频正确性，清楚记录与原 CPU 高性能基线的差异。禁止悄悄覆盖旧 175 MHz 工程或伪称指标不变。阶段二再按本文件恢复并验证 CPU 性能。
- CPU 关键结构、原 175 MHz 物理实现和优化成果优先保护；要检查 CPU L1D/L2 BRAM 是否因 NPU 占据 DRM 而被挤成 LUTRAM，并将所需块 RAM 优先留给 CPU。
- 正式整合必须 `ENABLE_NPU=1`、真实 NPU 计算功能存在，不能留 MMIO 空壳、假完成信号、常量运算或只综合空模块。主机 YuNet 画框不能冒充 FPGA NPU 推理。

## 必须优先复用以前成功的 175 MHz 布局布线与时序约束

原始只读物理基线：`A:\PDS-D750-lab-20261020\real175-seed2-decon0-route-h20-10\D750.pds` 及 `prj_tasks\pnr_1\place_route\colorbar2hdmi_ddr_test_route.adf`；原 CPU 性能与 Fmax 证据：`A:\PDS-D750-CPU-work\experiments\d750-baseline-20261019\evidence\fmax_20261020`。

1. 首先审计原工程与 v0.6 的 RTL SHA256、L1/L2、PMA/地址映射、CPU PLL、FDC、RAM 推断、PDS 综合/布局布线参数、关键 BRAM/FF 的物理位置及原多角 STA 路径。以原始验证结果作 A/B 基准。
2. 在隔离副本验证 PDS 2025.2 是否支持 routed ADF/PDS 数据库恢复、合法增量实现或 Floorplan/关键资源位置约束；**尽可能保留已验证的 CPU Cache/关键路径优良物理布置，而不是一概重新随机布局**。不触碰原始物理工程和证据。
3. 工具不支持时必须记录命令、错误和网表差异；改为迁移仍有效的 PLL/FDC、时钟/IO 约束、综合选项、RAM 推断及 Placement/Route 参数，并优先稳定 CPU RAM/关键路径；不得强行锁死与新网表不兼容的物理资源。
4. 只有旧 FDC 中对完整 SoC 依然正确的部分才可继承。补足 NPU 50 MHz、DDR/RGMII/HDMI、CDC 与新增接口的真实约束；任何复用均以重新完成 Setup/Hold/Recovery/Removal 和完整 v0.6 板级验证为准。
5. NPU 面积让步与 CPU 物理继承同步推进：给 CPU L1/L2 优先保留 DRM，不用降配 Cache/CPU 核心来装 NPU。允许 NPU 更慢和低并行度，但需要 NPU Golden PASS 及资源/时序对比。

## 资源优化排序与允许的 NPU 性能取舍

1. **先排除配置/综合映射问题**：核对 CPU/NPU PLL 与 FDC 匹配、RAM 推断/双口读写语义、无意的存储复制、NPU scratchpad/tensor/weight/IM2COL/YOLO Post、视频 FIFO/R0 诊断缓存的综合报告；按照真实 RAM 实例归因 DRM/LUTRAM/LUT。
2. **NPU 优先换面积**：允许减少 PE/MAC 并行通道数或同时执行单元、降低 tile/batch 大小、缩小可安全缩小的 scratchpad、时分复用计算单元与存储端口、流式/分块处理并复用中间存储，必要时将合适的中间张量转移到 DDR；接口 ready/valid、DMA 仲裁和反压必须正确。
3. 可以接受 NPU 执行更慢、延迟增加、吞吐量下降；**不能牺牲计算结果正确性、必要的算子支持、Golden Reference、DMA/MMIO/IRQ 或影响 CPU/视频链路**。量化每项 NPU 吞吐损失（任务周期、吞吐量、访存带宽）及资源收益。
4. NPU 时钟频率降低有助于 NPU 时序，但**不会自动减少 RAM/LUT 资源**；必须以 RTL 面积变化和 PDS 综合资源实测证明是否节省。NPU 保持合法独立时钟与 CDC。
5. 附属视频诊断/R0 缓冲可在不影响真实 USB 摄像头→B044→DDR→HDMI 画框验收的前提下考虑精简；不得破坏用户要求的主视频功能。
6. 不把不同 PLL、不同 RTL/FDC、NPU=0、不同综合参数或旧版证据混作一次 A/B；不要继续盲目扫 Seed。

## 收敛与验证闭环

- 当前阻塞基线：NPU=1/175 MHz 综合 LUT 208432/159800、LUTRAM 104185/39500、DRM 414.5/415，已超器件资源，必须先解决面积/存储映射才能合法 P&R。
- 先查现存 PDS 实验/进程再开展新的运行；旧 `A:\PDS-D750-pds-scratch-150-fix2-20261022` 已完成且资源超限，保留为对照。**阶段一低频合法配置本身可以作为现场可验收的完整 SoC 功能候选**，用户验收通过后再根据目标恢复 175 MHz 性能；频率不达旧性能必须如实标注。
- 每轮：RAM/单元归因 → 最小独立 RTL 改动 → NPU Golden/CPU+NPU/共享 DMA 回归 → 相同配置综合资源对照 → 资源合法后 P&R、多角 STA → 实板 CPU 175 MHz/CoreMark/DDR/NPU/视频并发验证。先追求明确的大幅资源回收，避免长期抠低价值微优化。
- 对 CPU 性能的验收必须对照原 175 MHz 基线，解释 CoreMark/MHz、CoreMark/s、CPU Cache、DDR 带宽、视频/NPU 争用和运行稳定性；任何无法维持目标的结果标为 FAIL/PENDING，不虚报。
- 保留独立 175 MHz 已验证数据库、历史 bitstream 和重要证据。当前开发仅允许本地 commit；**用户现场验证 HDMI 实时人脸画框并明确批准前，禁止 push、合并 main、Tag/Release 和删除分支**；发布后删除历史分支仍须用户另行批准。

## 执行指令

Codex 当前/新会话必须先读 `docs/SOC_FIRST_BRINGUP_POLICY_CN.md`、`docs/ACTIVE_GOAL_CN.md`、`docs/ACTIVE_PROGRESS_CN.md` 和 `evidence/ACTIVE_PROGRESS.json`，继续现有唯一整合主线。**现阶段先使完整 SoC 资源合法、真实上板与视频画框通过，允许 CPU/NPU 性能让步；此文件仅作为后续性能恢复参考**，不得停留在仅有分析或汇报。
