# D750 v0.6 整合仓库 — Codex 当前生效规则

在本仓库工作前，必须先阅读：
- `docs/ACTIVE_GOAL_CN.md`（唯一主目标与用户验收）
- `docs/CPU_FIRST_NPU_AREA_POLICY_CN.md`（最新 CPU 优先/NPU 换面积规则）
- `docs/ACTIVE_PROGRESS_CN.md`、`evidence/ACTIVE_PROGRESS.json`（实时断点；不得覆盖其他正在运行的 PDS 进程）
- `designs/v0.6.0-d750-175-camera-touch-integration/docs/RELEASE_AND_BRANCH_GATE_CN.md`（发布门禁）

**最高优先级**：保留已验证的 D750 175 MHz、约 5.351 CoreMark/MHz CPU 能力，允许降低 NPU 并行度/吞吐率、增加 NPU 延迟及复用 NPU 内存，以便 NPU=1 的 v0.6 SoC 资源/时序尽快收敛。未经用户批准不得降配 CPU 微架构、L1/L2 Cache 或把 125/150 MHz CPU 作为最终交付；独立 CPU 成果不等于整机已验证。正式 NPU 不得关闭、假计算或放弃 Golden 一致性。

**优先继承之前通过 175 MHz 实测的 CPU 物理布局及约束成果**：读取原 `A:\PDS-D750-lab-20261020\real175-seed2-decon0-route-h20-10\D750.pds` 和已布线 ADF，只在原工程副本上尝试 PDS 支持的增量实现、Floorplan、关键 RAM/寄存器位置继承；如果工具不支持，提供明确证据后尽量复用原 PLL/FDC、有效约束、存储推断、已成功的综合和 P&R 参数。严禁照搬失效路径例外或覆盖原工程。详细步骤见 `docs/ACTIVE_GOAL_CN.md` 和 `docs/CPU_FIRST_NPU_AREA_POLICY_CN.md`。

真实 RTL 资源优化须先定位 NPU/CPU/视频 RAM 映射，再做 NPU 面积优先方案，通过 RTL 回归、PDS 综合、完整 P&R/STA 和 FPGA 实板验证。不要凭 DRM 警告就简单删 CPU Cache 或扫 Seed。

**用户现场验证前不允许任何 GitHub push、main 合并、Tag/Release 或删除分支**。允许本地修改、本地 commit、真实仿真和共享板卡易失 JTAG 测试；保护原 175 MHz 物理基线、历史 verified 结果与未提交证据。必须让用户看到真实 USB 摄像头→YuNet 主机画框→Ethernet→FPGA DDR→物理 HDMI 人脸画框，并独立实测 NPU 硬件运算；现场由用户明确批准后才可发布。
