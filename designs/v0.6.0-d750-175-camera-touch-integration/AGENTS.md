# D750 175 MHz 摄像头/触摸整合候选规则

- 只在本目录开发；`main`、历史 verified 目录、v0.5 和队友 CPU 分支保持冻结。
- D750 175 MHz CPU-only、D750 LCD/GT911 和 B044 视频的证据分开记录；新整合版必须重新验证。
- **最新用户目标（覆盖旧 NPU 关闭策略）**：正式 v0.6 必须 `ENABLE_NPU=1`；CPU 优先保持已实板验证的 175 MHz 和约 5.35 CoreMark/MHz 能力，允许牺牲 NPU 的并行度、吞吐量、延迟和缓冲规模来降低 DRM/LUTRAM/LUT 资源。禁止未经批准降配 CPU L1/L2 Cache、CPU 核心或用 125/150 MHz CPU 直接替代最终 175 MHz 目标。
- 每次继续任务先读仓库根目录 `docs/ACTIVE_GOAL_CN.md`、`docs/CPU_FIRST_NPU_AREA_POLICY_CN.md`、`docs/ACTIVE_PROGRESS_CN.md` 与 `evidence/ACTIVE_PROGRESS.json`；原 175 MHz 独立 CPU 结果只能作性能基线，当前完整 SoC 必须重新测时序和 CoreMark。
- **原 175 MHz PDS/ADF 布局布线、PLL、FDC、有效时序约束和 CPU 关键 BRAM/FF 位置必须优先审计并尽可能复用**。只在原物理工程副本上尝试合法增量实现或位置继承；不支持时记录工具证据，再复用合法约束与成功的综合/P&R 参数。完整 v0.6 必须重新完成多角 STA 和实板验收；详见根目录 `docs/ACTIVE_GOAL_CN.md`、`docs/CPU_FIRST_NPU_AREA_POLICY_CN.md`。
- NPU RTL 允许面积优先优化：降低 PE 并行度、共享 SRAM 和流式/分块计算；保持 NPU 真实计算、Golden 一致和 CPU/DDR/视频功能，逐轮仿真+PDS 实测；严禁用关闭 NPU、假计算或未经验证的时序约束造 PASS。
- 主机端默认使用远端 Windows USB 摄像头 index 0、`169.254.82.148 -> 169.254.82.2:5000`；不要在 Rubber 上伪造板卡实测。
- PDS 流程串行运行并使用已有共享锁；不删除其他工作树、不写 Flash/SD。
- 重要提交使用 Conventional Commits，README 和实验记录使用中文。
