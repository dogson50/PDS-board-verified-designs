# D750 v0.6 整合仓库 — Codex 当前生效规则

在本仓库工作前，必须先阅读：
- `docs/ACTIVE_GOAL_CN.md`（唯一主目标与用户验收）
- `docs/SOC_FIRST_BRINGUP_POLICY_CN.md`（**用户最新：先做完整可上板 SoC，性能可以阶段性降低，合理映射 BRAM/DRM/LUTRAM**）
- `docs/CPU_FIRST_NPU_AREA_POLICY_CN.md`（第二阶段恢复 175 MHz CPU/CoreMark 性能参考）
- `docs/ACTIVE_PROGRESS_CN.md`、`evidence/ACTIVE_PROGRESS.json`（实时断点；不得覆盖其他正在运行的 PDS 进程）
- `designs/v0.6.0-d750-175-camera-touch-integration/docs/RELEASE_AND_BRANCH_GATE_CN.md`（发布门禁）

**当前最高优先级：尽快做出并上板验证完整的 NPU=1 v0.6 SoC。** 允许阶段性降低 CPU 到真实时序通过的 125/150 MHz 等合法频率，降低 NPU 吞吐/并行度，并允许可回退、有功能验证的 CPU Cache 参数权衡；**不以独立 CPU 175 MHz、5.351 CoreMark/MHz 的历史指标阻碍首次整机布通上板**。优先优化 NPU/CPU/视频的存储映射、合理利用块 RAM（PDS DRM）、LUTRAM 和 DDR，注意 DRM 接近满额不可将所有 LUTRAM 强行改为块 RAM。完整 CPU/DDR/摄像头/HDMI/NPU 真功能和 Golden 正确性不可删减或伪造；性能恢复在第二阶段完成。

**尽可能复用但不得阻塞第一阶段上板：之前通过 175 MHz 实测的 CPU 物理布局及约束成果**：读取原 `A:\PDS-D750-lab-20261020\real175-seed2-decon0-route-h20-10\D750.pds` 和已布线 ADF，只在原工程副本上尝试 PDS 支持的增量实现、Floorplan、关键 RAM/寄存器位置继承；如果工具不支持，提供明确证据后尽量复用原 PLL/FDC、有效约束、存储推断、已成功的综合和 P&R 参数。严禁照搬失效路径例外或覆盖原工程。详细步骤见 `docs/ACTIVE_GOAL_CN.md` 和 `docs/CPU_FIRST_NPU_AREA_POLICY_CN.md`。

真实 RTL 资源优化须先定位 NPU/CPU/视频 RAM 映射，再做 NPU 面积优先方案，通过 RTL 回归、PDS 综合、完整 P&R/STA 和 FPGA 实板验证。不要凭 DRM 警告就简单删 CPU Cache 或扫 Seed。

**用户现场验证前不允许任何 GitHub push、main 合并、Tag/Release 或删除分支**。允许本地修改、本地 commit、真实仿真和共享板卡易失 JTAG 测试；保护原 175 MHz 物理基线、历史 verified 结果与未提交证据。必须让用户看到真实 USB 摄像头→YuNet 主机画框→Ethernet→FPGA DDR→物理 HDMI 人脸画框，并独立实测 NPU 硬件运算；现场由用户明确批准后才可发布。
